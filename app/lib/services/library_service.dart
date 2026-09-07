import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../core/device_channel.dart';
import '../models/media_item.dart';
import 'favorite_store.dart';
import 'library_recents.dart';

typedef LibraryPageCallback = void Function(List<GalleryItem> soFar);

class LibraryService {
  LibraryService._();

  /// MediaStore page size. Not a library cap — we keep paging until empty.
  static const pageSize = 2000;

  /// Honor's MediaStore often needs a second query before Recents has a count.
  static const _emptyRetryDelays = [
    Duration(milliseconds: 400),
    Duration(milliseconds: 1000),
    Duration(milliseconds: 2200),
  ];

  /// MagicOS stores WIDTH/HEIGHT as 0 until metadata is ready. Default
  /// photo_manager size/duration filters then return an empty Recents.
  static String _manufacturer = '';

  static Future<void> _ensureManufacturer() async {
    if (_manufacturer.isNotEmpty || !Platform.isAndroid) return;
    final next = await DeviceChannel.manufacturer();
    if (next.isNotEmpty) _manufacturer = next;
  }

  static FilterOption get _anySize => FilterOption(
    sizeConstraint: SizeConstraint(
      ignoreSize: recentsMustIgnoreAssetSize(_manufacturer),
    ),
    durationConstraint: const DurationConstraint(allowNullable: true),
  );

  static FilterOptionGroup get _newestFirst => FilterOptionGroup(
    // Path-modified join made Honor's first COUNT/list cursor empty.
    containsPathModified: false,
    imageOption: _anySize,
    videoOption: _anySize,
    createTimeCond: DateTimeCond(
      min: DateTime.fromMillisecondsSinceEpoch(0),
      // Some OEM clocks stamp photos a few minutes ahead of "now".
      max: DateTime.now().add(const Duration(days: 365)),
      ignore: true,
    ),
    orders: const [
      OrderOption(type: OrderOptionType.createDate, asc: false),
    ],
  );

  static bool _permissionOk = false;

  static Future<bool> requestAccess({bool force = false}) async {
    await _ensureManufacturer();
    if (!Platform.isAndroid) return true;
    if (!force && _permissionOk) return true;
    final state = await PhotoManager.requestPermissionExtend();
    _permissionOk = state.isAuth || state.hasAccess;
    return _permissionOk;
  }

  static Future<List<GalleryItem>> loadRecents({
    LibraryPageCallback? onPage,
  }) async {
    if (Platform.isAndroid) return _loadAndroid(onPage: onPage);
    return _loadFiles(onPage: onPage);
  }

  static Future<List<GalleryItem>> loadFavorites({
    LibraryPageCallback? onPage,
  }) async {
    await FavoriteStore.ensure();
    final all = Platform.isAndroid
        ? await _loadAndroid(onPage: (soFar) {
            onPage?.call(
              FavoriteStore.applyAll(soFar)
                  .where((item) => item.isFavorite)
                  .toList(),
            );
          })
        : await _loadFiles();
    final favs = FavoriteStore.applyAll(all)
        .where((item) => item.isFavorite)
        .toList();
    onPage?.call(favs);
    return favs;
  }

  static Future<List<GalleryAlbumInfo>> loadFolders() async {
    if (!Platform.isAndroid) return _fileFolders();
    if (!await requestAccess()) return const [];
    await FavoriteStore.ensure();
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      filterOption: _newestFirst,
    );
    final albums = <GalleryAlbumInfo>[];
    for (final path in paths) {
      final count = await path.assetCountAsync;
      if (count == 0) {
        final probe = await path.getAssetListPaged(page: 0, size: 1);
        if (probe.isEmpty) continue;
        albums.add(
          GalleryAlbumInfo(
            id: path.id,
            name: path.name,
            count: 1,
            cover: _fromAsset(probe.first, path.name),
          ),
        );
        continue;
      }
      final coverAssets = await path.getAssetListPaged(page: 0, size: 1);
      albums.add(
        GalleryAlbumInfo(
          id: path.id,
          name: path.name,
          count: count,
          cover: coverAssets.isEmpty ? null : _fromAsset(coverAssets.first, path.name),
        ),
      );
    }
    albums.sort((a, b) => _folderRank(a.name).compareTo(_folderRank(b.name)));
    return albums;
  }

  static int _folderRank(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('dcim') || lower == 'camera') return 0;
    if (lower.contains('download')) return 1;
    if (lower.contains('screenshot')) return 2;
    if (lower.contains('picture')) return 3;
    return 10;
  }

  static Future<List<GalleryItem>> loadFolder(
    String id, {
    LibraryPageCallback? onPage,
  }) async {
    if (!Platform.isAndroid) {
      final items = (await _loadFiles())
          .where((item) => item.albumName == id)
          .toList();
      onPage?.call(items);
      return items;
    }
    if (!await requestAccess()) return const [];
    await FavoriteStore.ensure();
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      filterOption: _newestFirst,
    );
    AssetPathEntity? match;
    for (final path in paths) {
      if (path.id == id) {
        match = path;
        break;
      }
    }
    if (match == null) return const [];
    return _assetsFrom(match, onPage: onPage);
  }

  static Future<List<AssetPathEntity>> _pathList({bool onlyAll = false}) {
    return PhotoManager.getAssetPathList(
      type: RequestType.common,
      onlyAll: onlyAll,
      filterOption: _newestFirst,
    );
  }

  static Future<List<GalleryItem>> _loadAndroid({
    bool Function(GalleryItem item)? keep,
    LibraryPageCallback? onPage,
  }) async {
    if (!await requestAccess()) return const [];
    await FavoriteStore.ensure();
    var items = const <GalleryItem>[];
    for (var attempt = 0; attempt <= _emptyRetryDelays.length; attempt++) {
      if (attempt > 0) {
        await requestAccess(force: true);
        await PhotoManager.clearFileCache();
        await Future<void>.delayed(_emptyRetryDelays[attempt - 1]);
      }
      // Images + Video first. Honor Files is empty; manufacturer may also
      // still be blank on the first cold-start query.
      items = await _assetsFromImagesTable(keep: keep, onPage: onPage);
      if (items.isNotEmpty) return items;
      // Bypass AssetPathEntity.getAssetListRange — it clamps to a 0 count
      // on Honor's first MediaStore query and never reads photos.
      items = await _assetsFromLibrary(keep: keep, onPage: onPage);
      if (items.isNotEmpty) return items;
      items = await _assetsFromImagesTable(keep: keep, onPage: onPage);
      if (items.isNotEmpty) return items;
      if (keep != null) return items;
      try {
        final album = pickRecentsAlbum(await _pathList(onlyAll: true));
        if (album != null) {
          items = await _assetsFrom(album, keep: keep, onPage: onPage);
          if (items.isNotEmpty) return items;
        }
        items = await _loadMergedFolders(keep: keep, onPage: onPage);
        if (items.isNotEmpty) return items;
      } catch (_) {}
      if (keep != null) return items;
    }
    return items;
  }

  static Future<List<GalleryItem>> _assetsFromImagesTable({
    bool Function(GalleryItem item)? keep,
    LibraryPageCallback? onPage,
  }) async {
    if (!await requestAccess()) return const [];
    await FavoriteStore.ensure();
    final rows = await DeviceChannel.listRecentsMedia();
    if (rows.isEmpty) return const [];
    final items = <GalleryItem>[];
    for (final row in rows) {
      final item = _fromMediaStoreRow(row);
      if (item == null) continue;
      if (keep != null && !keep(item)) continue;
      items.add(item);
      if (items.length == 48 || items.length % pageSize == 0) {
        onPage?.call(List<GalleryItem>.of(items));
      }
    }
    if (items.isNotEmpty) onPage?.call(List<GalleryItem>.of(items));
    return items;
  }

  static GalleryItem? _fromMediaStoreRow(Map<String, dynamic> row) {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final video = row['video'] == true;
    final width = (row['width'] as num?)?.toInt() ?? 0;
    final height = (row['height'] as num?)?.toInt() ?? 0;
    if (!recentsKeepZeroSizeRow(
      manufacturer: _manufacturer,
      width: width,
      height: height,
    )) {
      return null;
    }
    final createdMs = (row['createdAtMs'] as num?)?.toInt() ?? 0;
    final durationMs = (row['durationMs'] as num?)?.toInt() ?? 0;
    final name = row['name']?.toString() ?? id;
    final orientation = (row['orientation'] as num?)?.toInt() ?? 0;
    final relativePath = row['relativePath']?.toString();
    final uri = row['uri']?.toString();
    final asset = AssetEntity(
      id: id,
      typeInt: video ? 2 : 1,
      width: width,
      height: height,
      duration: video ? (durationMs / 1000).round() : 0,
      orientation: orientation,
      title: name,
      createDateSecond: createdMs > 0 ? createdMs ~/ 1000 : 0,
      relativePath:
          (relativePath == null || relativePath.isEmpty) ? null : relativePath,
    );
    final createdAt = createdMs > 0
        ? DateTime.fromMillisecondsSinceEpoch(createdMs)
        : DateTime.now();
    return FavoriteStore.apply(
      GalleryItem(
        id: id,
        kind: video ? MediaKind.video : MediaKind.image,
        createdAt: createdAt,
        displayName: name,
        asset: asset,
        width: width,
        height: height,
        duration: video ? Duration(milliseconds: durationMs) : null,
        albumName: 'Recents',
        contentUri: uri ?? _contentUri(asset),
        isFavorite: row['favorite'] == true,
      ),
    );
  }

  static Future<List<GalleryItem>> _assetsFromLibrary({
    bool Function(GalleryItem item)? keep,
    LibraryPageCallback? onPage,
  }) async {
    final items = <GalleryItem>[];
    var start = 0;
    while (true) {
      List<AssetEntity> batch;
      try {
        batch = await PhotoManager.getAssetListRange(
          start: start,
          end: start + pageSize,
          type: RequestType.common,
          filterOption: _newestFirst,
        );
      } catch (_) {
        break;
      }
      if (batch.isEmpty) break;
      for (final asset in batch) {
        final item = _fromAsset(asset, 'Recents');
        if (keep != null && !keep(item)) continue;
        items.add(item);
      }
      onPage?.call(List<GalleryItem>.of(items));
      start += batch.length;
      if (batch.length < pageSize) break;
      await Future<void>.delayed(Duration.zero);
    }
    return items;
  }

  static Future<List<GalleryItem>> _loadMergedFolders({
    bool Function(GalleryItem item)? keep,
    LibraryPageCallback? onPage,
  }) async {
    final seen = <String>{};
    final items = <GalleryItem>[];
    for (final path in await _pathList()) {
      if (path.isAll) continue;
      for (final item in await _assetsFrom(path, keep: keep)) {
        if (seen.add(item.id)) items.add(item);
      }
      if (items.isEmpty) continue;
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      onPage?.call(List<GalleryItem>.of(items));
    }
    return items;
  }

  static Future<List<GalleryItem>> _assetsFrom(
    AssetPathEntity path, {
    bool Function(GalleryItem item)? keep,
    LibraryPageCallback? onPage,
  }) async {
    final items = <GalleryItem>[];
    var page = 0;
    while (true) {
      List<AssetEntity> batch;
      try {
        batch = await path.getAssetListPaged(page: page, size: pageSize);
      } catch (_) {
        break;
      }
      if (batch.isEmpty) break;
      for (final asset in batch) {
        final item = _fromAsset(asset, path.name);
        if (keep != null && !keep(item)) continue;
        items.add(item);
      }
      onPage?.call(List<GalleryItem>.of(items));
      page += 1;
      if (batch.length < pageSize) break;
      await Future<void>.delayed(Duration.zero);
    }
    return items;
  }

  static GalleryItem fromAsset(AssetEntity asset, {String albumName = 'Inbox'}) {
    return _fromAsset(asset, albumName);
  }

  static GalleryItem fromFile(File file, {String albumName = 'Inbox'}) {
    final kind = _kindFor(file.path) ?? MediaKind.image;
    DateTime created;
    try {
      created = file.statSync().modified;
    } catch (_) {
      created = DateTime.now();
    }
    return GalleryItem(
      id: file.path,
      kind: kind,
      createdAt: created,
      displayName: p.basename(file.path),
      path: file.path,
      albumName: albumName,
    );
  }

  static GalleryItem _fromAsset(AssetEntity asset, String albumName) {
    return FavoriteStore.apply(
      GalleryItem(
        id: asset.id,
        kind: asset.type == AssetType.video ? MediaKind.video : MediaKind.image,
        createdAt: asset.createDateTime,
        displayName: asset.title ?? asset.id,
        asset: asset,
        // MediaStore WIDTH/HEIGHT are encoded pixels. Portrait phone clips
        // are often 1920×1080 with orientation 90 — peek/viewer must use
        // the oriented size so the card is tall, not a landscape pillarbox.
        width: asset.orientatedWidth,
        height: asset.orientatedHeight,
        duration: asset.type == AssetType.video
            ? Duration(seconds: asset.duration)
            : null,
        isFavorite: asset.isFavorite,
        albumName: albumName,
        contentUri: _contentUri(asset),
      ),
    );
  }

  static String _contentUri(AssetEntity asset) {
    final base = asset.type == AssetType.video
        ? 'content://media/external/video/media/'
        : 'content://media/external/images/media/';
    return '$base${asset.id}';
  }

  static Future<List<GalleryItem>> _loadFiles({
    LibraryPageCallback? onPage,
  }) async {
    await FavoriteStore.ensure();
    final roots = await _scanRoots();
    final items = <GalleryItem>[];
    for (final root in roots) {
      if (!root.existsSync()) continue;
      await for (final entity in root.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final kind = _kindFor(entity.path);
        if (kind == null) continue;
        final stat = entity.statSync();
        items.add(
          FavoriteStore.apply(
            GalleryItem(
              id: entity.path,
              kind: kind,
              createdAt: stat.modified,
              displayName: p.basename(entity.path),
              path: entity.path,
              albumName: p.basename(root.path),
            ),
          ),
        );
        if (items.length % pageSize == 0) {
          onPage?.call(List<GalleryItem>.of(items));
        }
      }
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    onPage?.call(List<GalleryItem>.of(items));
    return items;
  }

  static Future<List<GalleryAlbumInfo>> _fileFolders() async {
    final items = await _loadFiles();
    final grouped = <String, List<GalleryItem>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.albumName ?? 'Other', () => []).add(item);
    }
    return [
      for (final entry in grouped.entries)
        GalleryAlbumInfo(
          id: entry.key,
          name: entry.key,
          count: entry.value.length,
          cover: entry.value.isEmpty ? null : entry.value.first,
        ),
    ];
  }

  static Future<List<Directory>> _scanRoots() async {
    final home = Platform.environment['HOME'] ??
        (await getApplicationDocumentsDirectory()).parent.path;
    return [
      Directory(p.join(home, 'Pictures')),
      Directory(p.join(home, 'Videos')),
      Directory(p.join(home, 'Downloads')),
      Directory(p.join(home, 'DCIM')),
    ];
  }

  static MediaKind? _kindFor(String path) {
    final ext = p.extension(path).toLowerCase();
    const images = {'.jpg', '.jpeg', '.png', '.webp', '.heic', '.gif', '.bmp'};
    const videos = {'.mp4', '.mkv', '.webm', '.mov', '.avi', '.3gp'};
    if (images.contains(ext)) return MediaKind.image;
    if (videos.contains(ext)) return MediaKind.video;
    return null;
  }
}
