import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/services/thumb_cache.dart';

void main() {
  tearDown(ThumbCache.instance.resetForTest);

  test('bucket snaps nearby sizes onto the same cache key', () {
    expect(ThumbCache.bucket(220), 256);
    expect(ThumbCache.bucket(250), 256);
    expect(ThumbCache.bucket(360), 384);
    expect(ThumbCache.keyFor('a', 220), ThumbCache.keyFor('a', 250));
  });

  test('decodeWidthFor follows cell size times device pixel ratio', () {
    // Phone 3-up: ~137 logical px at 3.5x ≈ 480 physical → 512 bucket.
    expect(ThumbCache.decodeWidthFor(137, 3.5), 512);
    // Featured Recents tile is ~2 cells: ~280 logical at 3.2x ≈ 896 → 1024.
    expect(ThumbCache.decodeWidthFor(280, 3.2), 1024);
    expect(ThumbCache.decodeWidthFor(400, 3.2), 1440);
    expect(ThumbCache.decodeWidthFor(280, 2.25), 720);
    // Dense 5-up phone: ~80 logical at 3.5x ≈ 280 → 256 bucket.
    expect(ThumbCache.decodeWidthFor(80, 3.5), 256);
    expect(ThumbCache.decodeWidthFor(120, 1), 160);
    expect(ThumbCache.decodeWidthFor(400, 3), ThumbCache.stillMax);
    // Videos stay on OEM MINI so 4K HEVC is not decoded for the grid.
    expect(ThumbCache.decodeWidthFor(400, 3, video: true), ThumbCache.sourceMax);
  });

  test('featured stills may request larger than OEM MINI', () {
    expect(ThumbCache.stillMax, greaterThan(ThumbCache.sourceMax));
    expect(ThumbCache.decodeWidthFor(280, 3.2), greaterThan(ThumbCache.sourceMax));
  });

  test('fullscreen stills upgrade OEM MINI before sampling the original', () {
    expect(ThumbCache.viewerFastWidth, ThumbCache.sourceMax);
    expect(ThumbCache.viewerSharpWidth, ThumbCache.stillMax);
    expect(ThumbCache.viewerFastWidth, lessThan(ThumbCache.viewerSharpWidth));
  });

  test('peek hits after put and LRU still returns the same bytes', () {
    final bytes = Uint8List.fromList(List<int>.generate(16, (i) => i));
    ThumbCache.instance.putForTest('photo-1', 240, bytes);
    expect(ThumbCache.instance.peek('photo-1', 240), bytes);
    expect(ThumbCache.instance.peek('photo-1', 220), bytes);
    expect(ThumbCache.instance.peek('missing', 240), isNull);
  });

  test('peek reuses a larger cached bucket instead of missing', () {
    final bytes = Uint8List.fromList(List<int>.generate(16, (i) => i));
    ThumbCache.instance.putForTest('photo-2', 256, bytes);
    expect(ThumbCache.instance.peek('photo-2', 160), bytes);
    expect(
      ThumbCache.instance.peek('photo-2', 512, allowSmaller: false),
      isNull,
    );
  });

  test('peek can fall back to a smaller cached bucket', () {
    final bytes = Uint8List.fromList(List<int>.generate(16, (i) => i));
    ThumbCache.instance.putForTest('photo-3', 256, bytes);
    expect(ThumbCache.instance.peek('photo-3', 512), bytes);
  });

  test('load does not treat a smaller RAM thumb as the requested size', () async {
    final small = Uint8List.fromList(List<int>.generate(8, (i) => i));
    ThumbCache.instance.putForTest('photo-4', 160, small);
    expect(
      ThumbCache.instance.peek('photo-4', 256, allowSmaller: false),
      isNull,
    );
    expect(ThumbCache.instance.peek('photo-4', 256), small);
  });

  test('gridWidth fallback still maps to the 256 disk bucket', () {
    expect(ThumbCache.bucket(ThumbCache.gridWidth), 256);
    expect(ThumbCache.bucket(160), 160);
  });
}
