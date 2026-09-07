import 'dart:typed_data';

import 'package:image/image.dart' as img;

enum AlbumShareQuality { sd, hq }

const kAlbumShareSdMaxEdge = 1280;
const kAlbumShareSdJpegQuality = 72;

class AlbumShareCancelled implements Exception {
  const AlbumShareCancelled();

  @override
  String toString() => 'Cancelled';
}

class AlbumShareProgress {
  const AlbumShareProgress({
    required this.completed,
    required this.total,
    required this.fraction,
    required this.label,
  });

  final int completed;
  final int total;
  final double fraction;
  final String label;

  int get percent => (fraction.clamp(0.0, 1.0) * 100).round();
}

class AlbumShareCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get isCancelled => _cancelled;

  void attach(void Function() onCancel) {
    _onCancel = onCancel;
    if (_cancelled) onCancel();
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

/// Isolate-safe: shrink photos for SD, optional 240px cover JPEG.
({Uint8List payload, Uint8List cover}) prepareAlbumImage({
  required Uint8List bytes,
  required bool sd,
  required bool wantCover,
}) {
  var payload = bytes;
  if (sd) {
    payload = encodeSdJpeg(bytes) ?? bytes;
  }
  final cover = wantCover ? encodeCoverJpegOrEmpty(payload) : Uint8List(0);
  return (payload: payload, cover: cover);
}

Uint8List? encodeSdJpeg(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    var sized = decoded;
    final long = decoded.width > decoded.height
        ? decoded.width
        : decoded.height;
    if (long > kAlbumShareSdMaxEdge) {
      final scale = kAlbumShareSdMaxEdge / long;
      sized = img.copyResize(
        decoded,
        width: (decoded.width * scale).round(),
        height: (decoded.height * scale).round(),
      );
    }
    final out = Uint8List.fromList(
      img.encodeJpg(sized, quality: kAlbumShareSdJpegQuality),
    );
    if (long <= kAlbumShareSdMaxEdge && out.length >= bytes.length) {
      return bytes;
    }
    return out;
  } catch (_) {
    return null;
  }
}

Uint8List encodeCoverJpegOrEmpty(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return Uint8List(0);
    final sized = img.copyResize(decoded, width: 240);
    return Uint8List.fromList(img.encodeJpg(sized, quality: 55));
  } catch (_) {
    return Uint8List(0);
  }
}

String albumShareCountLabel(int photos, int videos) {
  if (photos > 0 && videos > 0) {
    return '$photos photos · $videos videos';
  }
  if (videos > 0) {
    return videos == 1 ? '1 video' : '$videos videos';
  }
  return photos == 1 ? '1 photo' : '$photos photos';
}
