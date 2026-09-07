import 'dart:io';

import 'package:photo_manager/photo_manager.dart';

import '../core/device_channel.dart';

enum MediaKind { image, video }

class GalleryItem {
  const GalleryItem({
    required this.id,
    required this.kind,
    required this.createdAt,
    required this.displayName,
    this.path,
    this.asset,
    this.width,
    this.height,
    this.duration,
    this.isFavorite = false,
    this.albumName,
    this.contentUri,
    this.osTrashed = false,
  });

  final String id;
  final MediaKind kind;
  final DateTime createdAt;
  final String displayName;
  final String? path;
  final AssetEntity? asset;
  final int? width;
  final int? height;
  final Duration? duration;
  final bool isFavorite;
  final String? albumName;
  final String? contentUri;
  final bool osTrashed;

  bool get isVideo => kind == MediaKind.video;
  bool get isImage => kind == MediaKind.image;

  GalleryItem copyWith({bool? isFavorite}) {
    return GalleryItem(
      id: id,
      kind: kind,
      createdAt: createdAt,
      displayName: displayName,
      path: path,
      asset: asset,
      width: width,
      height: height,
      duration: duration,
      isFavorite: isFavorite ?? this.isFavorite,
      albumName: albumName,
      contentUri: contentUri,
      osTrashed: osTrashed,
    );
  }

  /// Display aspect for peek / contain-fit. Uses oriented pixels when known.
  double get displayAspect {
    final w = width ?? 0;
    final h = height ?? 0;
    if (w > 0 && h > 0) return w / h;
    return isVideo ? 16 / 9 : 3 / 4;
  }

  /// Readable bytes for share / One Drop. Prefer a real filesystem path; on
  /// Android videos often only expose a `content://` URI, so fall back to a
  /// cache copy. Slow on Honor/MagicOS for HEIC. Use [contentUri] +
  /// [ThumbCache] for on-screen preview.
  Future<File?> resolveFile() async {
    try {
      final local = path;
      if (local != null &&
          local.isNotEmpty &&
          !local.startsWith('content:') &&
          File(local).existsSync()) {
        return File(local);
      }
      final entity = asset;
      if (entity != null) {
        try {
          final origin = await entity.originFile;
          if (origin != null && origin.existsSync()) return origin;
        } catch (_) {}
        try {
          final file = await entity.file;
          if (file != null && file.existsSync()) return file;
        } catch (_) {}
      }
      final uri = contentUri ?? await playbackUrl();
      if (uri != null && uri.startsWith('content:')) {
        return DeviceChannel.copyContentUri(uri, displayName);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Playback URL for the system player. On Android this is a `content://`
  /// MediaStore URI — no copy of the clip into app cache.
  Future<String?> playbackUrl() async {
    final entity = asset;
    if (entity == null) return null;
    try {
      return await entity.getMediaUrl();
    } catch (_) {
      return null;
    }
  }

  Future<int> byteLength() async {
    final local = path;
    if (local != null) {
      final file = File(local);
      if (file.existsSync()) return file.length();
    }
    final url = await playbackUrl();
    if (url != null && url.startsWith('content:')) {
      return DeviceChannel.mediaStoreSize(url);
    }
    return 0;
  }
}

class GalleryAlbumInfo {
  const GalleryAlbumInfo({
    required this.id,
    required this.name,
    required this.count,
    this.cover,
    this.isFavorites = false,
    this.isUser = false,
  });

  final String id;
  final String name;
  final int count;
  final GalleryItem? cover;
  final bool isFavorites;
  final bool isUser;
}
