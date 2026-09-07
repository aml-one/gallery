import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/gallery_prefs.dart';

void main() {
  test('pinch-out enlarges thumbs (fewer columns)', () {
    expect(GalleryPrefs.columnsForPinch(3, 2), 2);
    expect(GalleryPrefs.columnsForPinch(4, 2), 2);
  });

  test('pinch-in packs more thumbs (more columns)', () {
    expect(GalleryPrefs.columnsForPinch(3, 0.5), 6);
    expect(GalleryPrefs.columnsForPinch(2, 0.5), 4);
  });

  test('identity scale keeps the starting column count', () {
    expect(GalleryPrefs.columnsForPinch(3, 1), 3);
  });
}
