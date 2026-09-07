import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../core/device_channel.dart';
import '../models/media_item.dart';

/// Memory + disk cache for grid thumbnails.
///
/// On Android, bytes come from [ContentResolver.loadThumbnail] (the same
/// MediaStore cache the stock gallery uses). photo_manager/Glide is only a
/// fallback for still photos — it decodes full 4K HEVC frames for videos.
class ThumbCache {
  ThumbCache._();

  static final ThumbCache instance = ThumbCache._();

  /// Fallback when layout size is unknown (prefetch before first frame,
  /// viewer placeholder). Real grid cells use [decodeWidthFor].
  static const gridWidth = 256;
  /// Video thumbs stay at OEM MINI (~512). Larger sizes make loadThumbnail
  /// miss the cache and decode the original 4K HEVC clip.
  static const sourceMax = 512;
  /// Featured Recents stills sample the original. HyperOS loadThumbnail
  /// still returns MINI (~512) even when asked for 1024.
  static const stillMax = 1440;
  /// Fullscreen stills: OEM MINI first (Honor HEIC origin is multi-second),
  /// then a sampled original. Never `AssetEntity.file` — that copies the
  /// photo into app cache and is what made Honor preview take 2–4s.
  static const viewerFastWidth = sourceMax;
  static const viewerSharpWidth = stillMax;
  static const _buckets = [160, 256, 384, 512, 720, 1024, 1440];
  static const _maxMem = 1500;
  static const _maxDiskFiles = 8000;
  /// Total in-flight OEM/Glide jobs. 10 × 4K HEVC wedges mediaserver.
  static const _maxConcurrent = 4;
  /// Prefetch leaves slots free so newly visible cells can jump the queue.
  static const _maxBackground = 2;
  static const _jpegQuality = 85;
  static const _jpegQualitySmall = 72;
  static const _prefetchCount = 8;
  static const _diskFolder = 'gallery_thumbs_v3';

  final Map<String, Uint8List> _mem = {};
  final Map<String, Future<Uint8List?>> _inflight = {};
  final List<Completer<void>> _priorityWait = [];
  final List<Completer<void>> _backgroundWait = [];
  int _active = 0;
  int _writes = 0;
  Directory? _dir;

  /// Snap requested pixel widths onto a few buckets so pinch/layout jitter
  /// still hits the same cache entry.
  static int bucket(int width) {
    if (width >= 1200) return 1440;
    if (width >= 880) return 1024;
    if (width >= 560) return 720;
    if (width >= 420) return 512;
    if (width >= 300) return 384;
    if (width >= 200) return 256;
    return 160;
  }

  static int capFor({required bool video}) => video ? sourceMax : stillMax;

  /// Decode size for a laid-out cell: logical side × device pixel ratio,
  /// bucketed. Stills may go up to [stillMax] so the 2×2 Recents tile stays
  /// sharp; videos stay at [sourceMax].
  static int decodeWidthFor(
    double logicalSide,
    double devicePixelRatio, {
    bool video = false,
  }) {
    final dpr = devicePixelRatio <= 0 ? 1.0 : devicePixelRatio;
    final px = (logicalSide * dpr).round();
    if (px < 1) return _buckets.first;
    final snapped = bucket(px);
    final cap = capFor(video: video);
    return snapped > cap ? cap : snapped;
  }

  static String keyFor(String id, int width) => '$id@${bucket(width)}';

  static String? _sourceId(GalleryItem item) {
    final uri = item.contentUri;
    if (uri != null && uri.isNotEmpty) return uri;
    return item.asset?.id;
  }

  Future<void> ensure() async {
    if (_dir != null) return;
    try {
      final tmp = await getTemporaryDirectory();
      _dir = Directory(p.join(tmp.path, _diskFolder));
      await _dir!.create(recursive: true);
    } catch (_) {
      _dir = null;
    }
  }

  Uint8List? peek(String id, int width, {bool allowSmaller = true}) {
    final want = bucket(width);
    for (final size in _buckets) {
      if (size < want) continue;
      final key = '$id@$size';
      final hit = _mem.remove(key);
      if (hit == null) continue;
      _mem[key] = hit;
      return hit;
    }
    if (!allowSmaller) return null;
    for (final size in _buckets.reversed) {
      if (size >= want) continue;
      final key = '$id@$size';
      final hit = _mem.remove(key);
      if (hit == null) continue;
      _mem[key] = hit;
      return hit;
    }
    return null;
  }

  Future<Uint8List?> load(
    GalleryItem item,
    int width, {
    bool priority = false,
  }) {
    final key = keyFor(item.id, width);
    final hit = peek(item.id, width, allowSmaller: false);
    if (hit != null) return Future<Uint8List?>.value(hit);
    return _inflight.putIfAbsent(
      key,
      () => _fetch(item, width, key, priority: priority),
    );
  }

  void prefetch(Iterable<GalleryItem> items, [int width = gridWidth]) {
    var n = 0;
    for (final item in items) {
      if (item.asset == null && item.path == null) continue;
      if (peek(item.id, width, allowSmaller: false) != null) continue;
      load(item, width);
      n++;
      if (n >= _prefetchCount) break;
    }
  }

  Future<Uint8List?> _fetch(
    GalleryItem item,
    int width,
    String key, {
    bool priority = false,
  }) async {
    try {
      await ensure();
      final disk = await _readDiskBest(item.id, width);
      if (disk != null) return disk;
      final bytes = await _gate(() => _fromSource(item, width), priority: priority);
      if (bytes != null && bytes.isNotEmpty) {
        _putMem(key, bytes);
        // Keep disk for grid-or-larger only. 160px is a paint-first frame.
        if (bucket(width) >= gridWidth) {
          unawaited(_writeDisk(key, bytes));
        }
        return bytes;
      }
      return _readDiskBest(item.id, width, allowSmaller: true);
    } finally {
      _inflight.remove(key);
    }
  }

  Future<Uint8List?> _fromSource(GalleryItem item, int width) async {
    final cap = capFor(video: item.isVideo);
    final want = bucket(width) > cap ? cap : bucket(width);
    final id = _sourceId(item);
    if (id != null && id.isNotEmpty) {
      final oem = await DeviceChannel.loadThumbnail(
        id: id,
        video: item.isVideo,
        size: want,
      );
      if (oem != null && oem.isNotEmpty) return oem;
      if (!item.isVideo && want > sourceMax) {
        final mini = await DeviceChannel.loadThumbnail(
          id: id,
          video: false,
          size: sourceMax,
        );
        if (mini != null && mini.isNotEmpty) return mini;
      }
    }
    if (item.isVideo) return null;
    final asset = item.asset;
    if (asset != null) {
      try {
        final bytes = await asset.thumbnailDataWithOption(
          ThumbnailOption(
            size: ThumbnailSize.square(want),
            format: ThumbnailFormat.jpeg,
            quality: want <= 160 ? _jpegQualitySmall : _jpegQuality,
          ),
        );
        if (bytes != null && bytes.isNotEmpty) return bytes;
      } catch (_) {}
      if (want > sourceMax) {
        try {
          final mini = await asset.thumbnailDataWithOption(
            ThumbnailOption(
              size: ThumbnailSize.square(sourceMax),
              format: ThumbnailFormat.jpeg,
              quality: _jpegQuality,
            ),
          );
          if (mini != null && mini.isNotEmpty) return mini;
        } catch (_) {}
      }
      return null;
    }
    final path = item.path;
    if (path == null) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  Future<T> _gate<T>(
    Future<T> Function() run, {
    bool priority = false,
  }) async {
    while (true) {
      if (priority) {
        if (_active < _maxConcurrent) break;
      } else if (_active < _maxBackground && _priorityWait.isEmpty) {
        break;
      }
      final wait = Completer<void>();
      (priority ? _priorityWait : _backgroundWait).add(wait);
      await wait.future;
    }
    _active++;
    try {
      return await run();
    } finally {
      _active--;
      _releaseWaiter();
    }
  }

  void _releaseWaiter() {
    if (_priorityWait.isNotEmpty && _active < _maxConcurrent) {
      _priorityWait.removeAt(0).complete();
      return;
    }
    if (_backgroundWait.isNotEmpty && _active < _maxBackground) {
      _backgroundWait.removeAt(0).complete();
    }
  }

  void _putMem(String key, Uint8List bytes) {
    _mem.remove(key);
    _mem[key] = bytes;
    while (_mem.length > _maxMem) {
      _mem.remove(_mem.keys.first);
    }
  }

  Future<Uint8List?> _readDiskBest(
    String id,
    int width, {
    bool allowSmaller = false,
  }) async {
    final want = bucket(width);
    final exact = await _readDisk('$id@$want');
    if (exact != null) {
      _putMem('$id@$want', exact);
      return exact;
    }
    for (final size in _buckets) {
      if (size <= want) continue;
      final bytes = await _readDisk('$id@$size');
      if (bytes == null) continue;
      _putMem('$id@$size', bytes);
      return bytes;
    }
    if (!allowSmaller) return null;
    for (final size in _buckets.reversed) {
      if (size >= want) continue;
      final bytes = await _readDisk('$id@$size');
      if (bytes == null) continue;
      _putMem('$id@$size', bytes);
      return bytes;
    }
    return null;
  }

  Future<Uint8List?> _readDisk(String key) async {
    final file = _fileFor(key);
    if (file == null || !await file.exists()) return null;
    try {
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDisk(String key, Uint8List bytes) async {
    final file = _fileFor(key);
    if (file == null) return;
    try {
      await file.writeAsBytes(bytes, flush: false);
      _writes++;
      if (_writes % 80 == 0) await _trimDisk();
    } catch (_) {}
  }

  File? _fileFor(String key) {
    final dir = _dir;
    if (dir == null) return null;
    final safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_@-]'), '_');
    return File(p.join(dir.path, '$safe.jpg'));
  }

  Future<void> _trimDisk() async {
    final dir = _dir;
    if (dir == null || !dir.existsSync()) return;
    final files = dir.listSync().whereType<File>().toList()
      ..sort((a, b) => a.statSync().modified.compareTo(b.statSync().modified));
    if (files.length <= _maxDiskFiles) return;
    final extra = files.length - _maxDiskFiles + 200;
    for (final file in files.take(extra)) {
      try {
        file.deleteSync();
      } catch (_) {}
    }
  }

  void putForTest(String id, int width, Uint8List bytes) {
    _putMem(keyFor(id, width), bytes);
  }

  void resetForTest() {
    _mem.clear();
    _inflight.clear();
    _priorityWait.clear();
    _backgroundWait.clear();
    _active = 0;
    _writes = 0;
    _dir = null;
  }
}
