import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/services/album_share_encode.dart';
import 'package:image/image.dart' as img;

void main() {
  Uint8List jpeg(int width, int height, {int quality = 95}) {
    final src = img.Image(width: width, height: height);
    img.fill(src, color: img.ColorRgb8(200, 40, 40));
    return Uint8List.fromList(img.encodeJpg(src, quality: quality));
  }

  test('SD shrinks the long edge to 1280', () {
    final bytes = jpeg(2000, 1000);
    final out = encodeSdJpeg(bytes)!;
    final decoded = img.decodeImage(out)!;
    expect(decoded.width, 1280);
    expect(decoded.height, 640);
    expect(out.length, lessThan(bytes.length));
  });

  test('HQ prepare keeps original bytes', () {
    final bytes = jpeg(400, 300);
    final out = prepareAlbumImage(bytes: bytes, sd: false, wantCover: false);
    expect(identical(out.payload, bytes) || out.payload.length == bytes.length, isTrue);
    expect(out.cover, isEmpty);
  });

  test('cover jpeg is a small JPEG', () {
    final bytes = jpeg(800, 600);
    final cover = encodeCoverJpegOrEmpty(bytes);
    expect(cover, isNotEmpty);
    final decoded = img.decodeImage(cover)!;
    expect(decoded.width, 240);
  });

  test('count label', () {
    expect(albumShareCountLabel(1, 0), '1 photo');
    expect(albumShareCountLabel(6, 0), '6 photos');
    expect(albumShareCountLabel(0, 1), '1 video');
    expect(albumShareCountLabel(4, 2), '4 photos · 2 videos');
  });
}
