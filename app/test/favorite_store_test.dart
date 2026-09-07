import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/services/favorite_store.dart';

void main() {
  test('local loved wins over the phone flag', () {
    expect(
      FavoriteStore.resolve(
        id: 'a',
        osFavorite: false,
        loved: {'a'},
        unloved: {},
      ),
      isTrue,
    );
  });

  test('local unloved wins over the phone flag', () {
    expect(
      FavoriteStore.resolve(
        id: 'a',
        osFavorite: true,
        loved: {},
        unloved: {'a'},
      ),
      isFalse,
    );
  });

  test('phone flag is used when Gallery has no override', () {
    expect(
      FavoriteStore.resolve(
        id: 'a',
        osFavorite: true,
        loved: {},
        unloved: {},
      ),
      isTrue,
    );
    expect(
      FavoriteStore.resolve(
        id: 'b',
        osFavorite: false,
        loved: {'a'},
        unloved: {},
      ),
      isFalse,
    );
  });
}
