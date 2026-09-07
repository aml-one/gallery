import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/widgets/library_grid.dart';

void main() {
  test('selection bar adds enough inset to clear two dense thumb rows', () {
    const width = 360.0;
    const gap = 2.0;
    const columns = 6;
    final smallCell = (width - gap * (columns - 1)) / columns;
    final twoRows = smallCell * 2 + gap;

    final selecting = galleryGridBottomInset(
      safeBottom: 24,
      filterPill: true,
      selectionBar: true,
      dropBanner: false,
    );
    final idle = galleryGridBottomInset(
      safeBottom: 24,
      filterPill: true,
      selectionBar: false,
      dropBanner: false,
    );

    expect(selecting - idle, kSelectionBarExtent);
    expect(selecting - idle, greaterThan(twoRows));
  });
}
