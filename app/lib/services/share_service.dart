import 'dart:io';

import 'package:share_plus/share_plus.dart';

import '../core/device_channel.dart';
import '../models/media_item.dart';
import 'album_share_service.dart';

/// Sealed MessageMe album share starts at this many items (more than 5).
const kMessageMeAlbumShareMin = 6;

bool messageMeUsesAlbumShare(int count) => count >= kMessageMeAlbumShareMin;

class ShareService {
  ShareService._();

  static Future<bool> get messageMeInstalled async {
    if (!Platform.isAndroid) return false;
    return DeviceChannel.isMessageMeInstalled();
  }

  static Future<bool> shareSheet(List<GalleryItem> items) async {
    final files = <XFile>[];
    for (final item in items) {
      final file = await item.resolveFile();
      if (file == null) continue;
      files.add(XFile(file.path));
    }
    if (files.isEmpty) return false;
    final result = await Share.shareXFiles(files);
    return result.status == ShareResultStatus.success;
  }

  static Future<void> shareToMessageMe(
    List<GalleryItem> items, {
    String title = 'Album',
    AlbumShareQuality quality = AlbumShareQuality.hq,
    void Function(AlbumShareProgress)? onProgress,
    AlbumShareCancelToken? cancel,
  }) async {
    final result = await AlbumShareService.upload(
      items,
      title: title,
      quality: quality,
      onProgress: onProgress,
      cancel: cancel,
    );
    if (result.count <= 0) {
      throw StateError('Nothing to share');
    }
    await DeviceChannel.shareTextToMessageMe(result.link.shareText);
  }

  static Future<void> shareFilesToMessageMe(List<GalleryItem> items) async {
    final paths = <String>[];
    for (final item in items) {
      final file = await item.resolveFile();
      if (file == null) continue;
      paths.add(file.path);
    }
    if (paths.isEmpty) return;
    await DeviceChannel.shareToMessageMe(paths);
  }
}
