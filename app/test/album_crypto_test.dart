import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/services/album_crypto.dart';
import 'package:gallery/services/gallery_album_link.dart';

void main() {
  test('album seal round-trips', () async {
    final key = await AlbumCrypto.newKey();
    final sealed = await AlbumCrypto.seal(Uint8List.fromList('hello'.codeUnits), key);
    final opened = await AlbumCrypto.open(sealed, key);
    expect(String.fromCharCodes(opened), 'hello');
  });

  test('https album link parses fragment key', () {
    const raw =
        'https://gallery.aml.one/a/abc123?t=tokentokentoken#k=abcdefghijklmnopqrstuvwxyz012345';
    final link = GalleryAlbumLink.tryParse(raw);
    expect(link?.albumId, 'abc123');
    expect(link?.token, 'tokentokentoken');
    expect(link?.keyB64, 'abcdefghijklmnopqrstuvwxyz012345');
  });

  test('deep link parses', () {
    const raw = 'messageme://gallery-album?id=abc&t=tokenvalue123456&k=keyvalue';
    final link = GalleryAlbumLink.tryParse(raw);
    expect(link?.albumId, 'abc');
    expect(link?.token, 'tokenvalue123456');
  });

  test('share text includes photo count', () {
    const link = GalleryAlbumLink(
      albumId: 'abc',
      token: 'tokentokentoken',
      keyB64: 'keyvalue',
      count: 6,
    );
    expect(link.shareText, contains('&n=6'));
    expect(link.shareText, contains('messageme://gallery-album'));
  });

  test('share text includes album title', () {
    const link = GalleryAlbumLink(
      albumId: 'abc',
      token: 'tokentokentoken',
      keyB64: 'keyvalue',
      title: 'Alma',
      count: 3,
    );
    expect(link.shareText, contains('title=Alma'));
    final parsed = GalleryAlbumLink.tryParse(link.shareText);
    expect(parsed?.title, 'Alma');
  });
}
