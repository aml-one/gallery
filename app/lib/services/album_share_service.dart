import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/gallery_origin.dart';
import '../models/media_item.dart';
import 'album_crypto.dart';
import 'album_share_encode.dart';
import 'gallery_album_link.dart';

export 'album_share_encode.dart';

class _AlbumImageJob {
  const _AlbumImageJob({
    required this.path,
    required this.sd,
    required this.wantCover,
  });

  final String path;
  final bool sd;
  final bool wantCover;
}

({Uint8List payload, Uint8List cover}) _prepareAlbumImageJob(_AlbumImageJob job) {
  final bytes = File(job.path).readAsBytesSync();
  return prepareAlbumImage(
    bytes: bytes,
    sd: job.sd,
    wantCover: job.wantCover,
  );
}

class AlbumShareResult {
  const AlbumShareResult({
    required this.link,
    required this.count,
    required this.coverJpegs,
  });

  final GalleryAlbumLink link;
  final int count;
  final List<String> coverJpegs;
}

class AlbumShareService {
  AlbumShareService._();

  static const _maxMembers = 50;
  static const _maxBytes = 80 * 1024 * 1024;

  static Future<AlbumShareResult> upload(
    List<GalleryItem> items, {
    String title = 'Album',
    AlbumShareQuality quality = AlbumShareQuality.hq,
    void Function(AlbumShareProgress)? onProgress,
    AlbumShareCancelToken? cancel,
  }) async {
    final ready = <({GalleryItem item, File file})>[];
    for (final item in items.take(_maxMembers)) {
      if (item.path != null && item.path!.endsWith('.gvault')) continue;
      File? file;
      try {
        file = await item.resolveFile();
      } catch (_) {
        continue;
      }
      if (file == null) continue;
      try {
        if (!file.existsSync() || file.lengthSync() > _maxBytes) continue;
      } catch (_) {
        continue;
      }
      ready.add((item: item, file: file));
    }
    if (ready.isEmpty) {
      throw StateError('Nothing to share');
    }

    _throwIfCancelled(cancel);

    final client = http.Client();
    cancel?.attach(client.close);
    void report({
      required int completed,
      required double fraction,
      required String label,
    }) {
      onProgress?.call(
        AlbumShareProgress(
          completed: completed,
          total: ready.length,
          fraction: fraction.clamp(0.0, 1.0),
          label: label,
        ),
      );
    }

    try {
      report(completed: 0, fraction: 0.04, label: 'Creating album');

      final key = await AlbumCrypto.newKey();
      _throwIfCancelled(cancel);
      final keyBytes = await key.extractBytes();
      final keyB64 = AlbumCrypto.keyToUrl(keyBytes);

      final created = await client.post(
        Uri.parse('$kGalleryOrigin/api/albums'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'title': title, 'memberCount': ready.length}),
      );
      _throwIfCancelled(cancel);
      if (created.statusCode != 201) {
        throw HttpException('Could not create album (${created.statusCode})');
      }
      final body = jsonDecode(created.body) as Map<String, dynamic>;
      final id = body['id'] as String;
      final token = body['token'] as String;
      final covers = <String>[];

      for (var i = 0; i < ready.length; i++) {
        _throwIfCancelled(cancel);
        final entry = ready[i];
        report(
          completed: i,
          fraction: i / ready.length,
          label: 'Uploading ${i + 1} of ${ready.length}',
        );

        late final Uint8List payload;
        var cover = Uint8List(0);
        if (entry.item.isImage) {
          final sd = quality == AlbumShareQuality.sd;
          final wantCover = covers.length < 3;
          final out = await compute(
            _prepareAlbumImageJob,
            _AlbumImageJob(
              path: entry.file.path,
              sd: sd,
              wantCover: wantCover,
            ),
          );
          payload = out.payload;
          cover = out.cover;
          _throwIfCancelled(cancel);
        } else {
          payload = Uint8List.fromList(await entry.file.readAsBytes());
          _throwIfCancelled(cancel);
        }
        if (cover.isNotEmpty) {
          covers.add(base64Encode(cover));
        }

        report(
          completed: i,
          fraction: (i + 0.55) / ready.length,
          label: 'Uploading ${i + 1} of ${ready.length}',
        );
        _throwIfCancelled(cancel);

        final sealed = await AlbumCrypto.seal(payload, key);
        _throwIfCancelled(cancel);
        final put = await client.put(
          Uri.parse('$kGalleryOrigin/api/albums/$id/members/$i?token=$token'),
          headers: {
            'content-type': 'application/octet-stream',
            'x-kind': entry.item.isVideo ? 'video' : 'image',
            'x-name': entry.item.displayName,
            'x-mime': entry.item.isVideo ? 'video/mp4' : 'image/jpeg',
          },
          body: sealed,
        );
        _throwIfCancelled(cancel);
        if (put.statusCode != 200) {
          throw HttpException('Could not upload photo ${i + 1}');
        }
        report(
          completed: i + 1,
          fraction: (i + 1) / ready.length,
          label: 'Uploaded ${i + 1} of ${ready.length}',
        );
      }

      return AlbumShareResult(
        link: GalleryAlbumLink(
          albumId: id,
          token: token,
          keyB64: keyB64,
          title: title,
          count: ready.length,
        ),
        count: ready.length,
        coverJpegs: covers,
      );
    } on AlbumShareCancelled {
      rethrow;
    } on http.ClientException {
      _throwIfCancelled(cancel);
      rethrow;
    } finally {
      client.close();
    }
  }

  static void _throwIfCancelled(AlbumShareCancelToken? cancel) {
    if (cancel?.isCancelled ?? false) {
      throw const AlbumShareCancelled();
    }
  }
}
