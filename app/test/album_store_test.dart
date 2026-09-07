import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/services/album_store.dart';

void main() {
  setUp(() => AlbumStore.resetForTest());

  test('nameTaken ignores case and extra spaces', () {
    AlbumStore.resetForTest([
      UserAlbum(id: '1', name: 'Album 1', memberIds: []),
    ]);
    expect(AlbumStore.nameTaken('Album 1'), isTrue);
    expect(AlbumStore.nameTaken('  album  1  '), isTrue);
    expect(AlbumStore.nameTaken('Holiday'), isFalse);
  });

  test('rename may keep the same name', () {
    AlbumStore.resetForTest([
      UserAlbum(id: '1', name: 'Album 1', memberIds: []),
      UserAlbum(id: '2', name: 'Trip', memberIds: []),
    ]);
    expect(AlbumStore.nameTaken('Album 1', exceptId: '1'), isFalse);
    expect(AlbumStore.nameTaken('Trip', exceptId: '1'), isTrue);
  });
}
