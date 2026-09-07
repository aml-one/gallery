import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/device_channel.dart';
import '../models/media_item.dart';

class TrashEntry {
  TrashEntry({
    required this.id,
    required this.name,
    required this.path,
    required this.deletedAt,
    this.kind = 'image',
  });

  final String id;
  final String name;
  final String path;
  final DateTime deletedAt;
  final String kind;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'path': path,
        'deletedAt': deletedAt.toIso8601String(),
        'kind': kind,
      };

  static TrashEntry fromJson(Map<String, dynamic> json) {
    return TrashEntry(
      id: json['id'] as String,
      name: json['name'] as String,
      path: json['path'] as String,
      deletedAt: DateTime.parse(json['deletedAt'] as String),
      kind: json['kind'] as String? ?? 'image',
    );
  }

  GalleryItem toGalleryItem() {
    return GalleryItem(
      id: id,
      kind: kind == 'video' ? MediaKind.video : MediaKind.image,
      createdAt: deletedAt,
      displayName: name,
      path: path,
    );
  }
}

class TrashService {
  TrashService._();

  static List<TrashEntry> _entries = [];
  static bool _loaded = false;

  static Future<File> _index() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, 'trash.json'));
  }

  static Future<Directory> _bin() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory(p.join(root.path, 'trash'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static GalleryItem? osItemFrom(Map<String, dynamic> row) {
    final id = '${row['id'] ?? ''}';
    if (id.isEmpty) return null;
    final video = row['video'] == true;
    final deletedMs = row['deletedAtMs'];
    final durationMs = row['durationMs'];
    final width = row['width'];
    final height = row['height'];
    return GalleryItem(
      id: id,
      kind: video ? MediaKind.video : MediaKind.image,
      createdAt: deletedMs is num
          ? DateTime.fromMillisecondsSinceEpoch(deletedMs.toInt())
          : DateTime.now(),
      displayName: '${row['name'] ?? id}',
      width: width is num ? width.toInt() : null,
      height: height is num ? height.toInt() : null,
      duration: durationMs is num && durationMs > 0
          ? Duration(milliseconds: durationMs.toInt())
          : null,
      albumName: 'Recently deleted',
      contentUri: '${row['uri'] ?? ''}'.ifEmpty(null),
      osTrashed: true,
    );
  }

  static List<GalleryItem> merge({
    required List<GalleryItem> os,
    required List<TrashEntry> local,
  }) {
    final ids = {for (final item in os) item.id};
    final names = {
      for (final item in os) item.displayName.toLowerCase(),
    };
    final extra = <GalleryItem>[];
    for (final entry in local) {
      if (ids.contains(entry.id)) continue;
      if (names.contains(entry.name.toLowerCase())) continue;
      extra.add(entry.toGalleryItem());
    }
    final merged = [...os, ...extra];
    merged.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return merged;
  }

  static Future<List<GalleryItem>> visible() async {
    final osRows = await DeviceChannel.listTrashedMedia();
    final os = [
      for (final row in osRows) ?osItemFrom(row),
    ];
    final local = await all();
    return merge(os: os, local: local);
  }

  static Future<List<TrashEntry>> all() async {
    await _ensure();
    _entries.removeWhere((entry) {
      final age = DateTime.now().difference(entry.deletedAt);
      if (age.inDays > 30) {
        final file = File(entry.path);
        if (file.existsSync()) file.deleteSync();
        return true;
      }
      return false;
    });
    await _save();
    return List.unmodifiable(_entries);
  }

  static List<String> _refs(List<GalleryItem> items) {
    return [
      for (final item in items) item.contentUri ?? item.id,
    ];
  }

  static List<bool> _videos(List<GalleryItem> items) {
    return [for (final item in items) item.isVideo];
  }

  static Future<void> move(GalleryItem item) => moveMany([item]);

  /// One MediaStore trash prompt for the whole selection. Looping
  /// [move] made Honor ask Allow once per photo.
  static Future<void> moveMany(List<GalleryItem> items) async {
    if (items.isEmpty) return;
    final live = [for (final item in items) if (!item.osTrashed) item];
    if (live.isEmpty) return;
    if (Platform.isAndroid) {
      try {
        await DeviceChannel.trashUris(_refs(live), videos: _videos(live));
        return;
      } catch (_) {}
    }
    for (final item in live) {
      await _copyToBin(item);
    }
  }

  static Future<void> restore(List<GalleryItem> items) async {
    if (items.isEmpty) return;
    final os = items.where((item) => item.osTrashed).toList();
    final local = items.where((item) => !item.osTrashed).toList();
    if (os.isNotEmpty && Platform.isAndroid) {
      try {
        await DeviceChannel.restoreUris(_refs(os), videos: _videos(os));
      } catch (_) {}
    }
    for (final item in local) {
      await _restoreLocal(item.id);
    }
  }

  static Future<void> deleteForever(List<GalleryItem> items) async {
    if (items.isEmpty) return;
    final os = items.where((item) => item.osTrashed).toList();
    final local = items.where((item) => !item.osTrashed).toList();
    if (os.isNotEmpty && Platform.isAndroid) {
      try {
        await DeviceChannel.deleteUris(_refs(os), videos: _videos(os));
      } catch (_) {}
    }
    for (final item in local) {
      await _forgetLocal(item.id);
    }
  }

  static Future<void> _copyToBin(GalleryItem item) async {
    await _ensure();
    final source = await item.resolveFile();
    if (source == null) return;
    final bin = await _bin();
    final dest = File(p.join(bin.path, '${item.id}${p.extension(source.path)}'));
    await source.copy(dest.path);
    _entries.insert(
      0,
      TrashEntry(
        id: item.id,
        name: item.displayName,
        path: dest.path,
        deletedAt: DateTime.now(),
        kind: item.kind.name,
      ),
    );
    await _save();
  }

  static Future<File?> _restoreLocal(String id) async {
    await _ensure();
    TrashEntry? match;
    for (final entry in _entries) {
      if (entry.id == id) {
        match = entry;
        break;
      }
    }
    if (match == null) return null;
    final file = File(match.path);
    if (!file.existsSync()) {
      _entries.removeWhere((entry) => entry.id == id);
      await _save();
      return null;
    }
    final pictures = await getApplicationDocumentsDirectory();
    final dest = File(p.join(pictures.path, match.name));
    await file.copy(dest.path);
    await file.delete();
    _entries.removeWhere((entry) => entry.id == id);
    await _save();
    return dest;
  }

  static Future<void> _forgetLocal(String id) async {
    await _ensure();
    TrashEntry? match;
    for (final entry in _entries) {
      if (entry.id == id) {
        match = entry;
        break;
      }
    }
    if (match != null) {
      final file = File(match.path);
      if (file.existsSync()) file.deleteSync();
    }
    _entries.removeWhere((entry) => entry.id == id);
    await _save();
  }

  static Future<File?> restoreEntry(TrashEntry entry) => _restoreLocal(entry.id);

  static Future<void> _ensure() async {
    if (_loaded) return;
    final file = await _index();
    if (file.existsSync()) {
      final raw = jsonDecode(file.readAsStringSync()) as List<dynamic>;
      _entries = raw
          .map((item) => TrashEntry.fromJson(item as Map<String, dynamic>))
          .toList();
    }
    _loaded = true;
  }

  static Future<void> _save() async {
    final file = await _index();
    await file.writeAsString(
      jsonEncode(_entries.map((item) => item.toJson()).toList()),
    );
  }
}

extension on String {
  String? ifEmpty(String? fallback) => isEmpty ? fallback : this;
}
