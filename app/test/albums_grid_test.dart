import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/albums_grid.dart';

void main() {
  test('Recently deleted is the only tile when there are no user albums', () {
    expect(albumsGridTileCount(0), 1);
    expect(isRecentlyDeletedAlbumIndex(0, 0), isTrue);
  });

  test('Recently deleted sits after every user album', () {
    expect(albumsGridTileCount(3), 4);
    expect(isRecentlyDeletedAlbumIndex(0, 3), isFalse);
    expect(isRecentlyDeletedAlbumIndex(2, 3), isFalse);
    expect(isRecentlyDeletedAlbumIndex(3, 3), isTrue);
  });
}
