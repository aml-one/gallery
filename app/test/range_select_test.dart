import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/range_select.dart';

void main() {
  const ids = ['a', 'b', 'c', 'd', 'e'];

  test('range covers every id between the held tile and the finger', () {
    expect(
      rangeSelectIds(
        orderedIds: ids,
        baseline: {'b'},
        anchor: 1,
        end: 4,
      ),
      {'b', 'c', 'd', 'e'},
    );
    expect(
      rangeSelectIds(
        orderedIds: ids,
        baseline: {'e'},
        anchor: 4,
        end: 2,
      ),
      {'c', 'd', 'e'},
    );
  });

  test('pulling back drops tiles that were only in the drag range', () {
    const baseline = {'a', 'c'};
    final wide = rangeSelectIds(
      orderedIds: ids,
      baseline: baseline,
      anchor: 2,
      end: 4,
    );
    expect(wide, {'a', 'c', 'd', 'e'});
    final narrow = rangeSelectIds(
      orderedIds: ids,
      baseline: baseline,
      anchor: 2,
      end: 2,
    );
    expect(narrow, {'a', 'c'});
    expect(narrow.contains('d'), isFalse);
  });

  test('empty list keeps the baseline', () {
    expect(
      rangeSelectIds(
        orderedIds: const [],
        baseline: {'x'},
        anchor: 0,
        end: 3,
      ),
      {'x'},
    );
  });

  test('edge scroll is still in the middle of the grid', () {
    expect(
      rangeEdgeScrollSpeed(y: 200, height: 800, bottomInset: 200),
      0,
    );
  });

  test('scroll starts slow at the band and speeds up past the border', () {
    const height = 800.0;
    const inset = 216.0;
    const band = 52.0;
    final inner = rangeEdgeScrollSpeed(
      y: height - inset - band + 8,
      height: height,
      bottomInset: inset,
      band: band,
    );
    final atBorder = rangeEdgeScrollSpeed(
      y: height - inset,
      height: height,
      bottomInset: inset,
      band: band,
    );
    final past = rangeEdgeScrollSpeed(
      y: height - inset + band,
      height: height,
      bottomInset: inset,
      band: band,
    );
    expect(inner, greaterThan(0));
    expect(atBorder, greaterThan(inner));
    expect(past, greaterThan(atBorder));
    expect(past, lessThanOrEqualTo(2200));
  });

  test('top overflow scrolls up, bottom overflow scrolls down', () {
    expect(
      rangeEdgeScrollSpeed(y: -20, height: 800, band: 52),
      lessThan(0),
    );
    expect(
      rangeEdgeScrollSpeed(y: 790, height: 800, bottomInset: 0, band: 52),
      greaterThan(0),
    );
  });
}
