import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/models/media_item.dart';
import 'package:gallery/widgets/peek_card.dart';

void main() {
  test('fitPeekSize keeps aspect inside the max box', () {
    final landscape = fitPeekSize(
      maxSize: const Size(400, 500),
      aspectRatio: 16 / 9,
    );
    expect(landscape.width / landscape.height, closeTo(16 / 9, 0.001));
    expect(landscape.width, lessThanOrEqualTo(400));
    expect(landscape.height, lessThanOrEqualTo(500));

    final portrait = fitPeekSize(
      maxSize: const Size(400, 500),
      aspectRatio: 9 / 16,
    );
    expect(portrait.width / portrait.height, closeTo(9 / 16, 0.001));
    expect(portrait.height, 500);
  });

  test('peekScrubPosition maps 70% of width to the whole clip', () {
    expect(
      peekScrubPosition(
        origin: Duration.zero,
        duration: const Duration(seconds: 10),
        dx: 140,
        trackWidth: 400,
      ),
      const Duration(seconds: 5),
    );
    expect(
      peekScrubPosition(
        origin: Duration.zero,
        duration: const Duration(seconds: 10),
        dx: 280,
        trackWidth: 400,
      ),
      const Duration(seconds: 10),
    );
    expect(
      peekScrubPosition(
        origin: const Duration(seconds: 4),
        duration: const Duration(seconds: 10),
        dx: -400,
        trackWidth: 400,
      ),
      Duration.zero,
    );
  });

  test('displayAspect uses pixel size instead of a 3:4 default', () {
    final wide = GalleryItem(
      id: 'w',
      kind: MediaKind.image,
      createdAt: DateTime(2026, 8, 29),
      displayName: 'wide',
      width: 4000,
      height: 2250,
    );
    expect(wide.displayAspect, closeTo(16 / 9, 0.001));
  });

  test('displayAspect keeps a portrait video tall', () {
    final portrait = GalleryItem(
      id: 'p',
      kind: MediaKind.video,
      createdAt: DateTime(2026, 8, 30),
      displayName: 'portrait.mp4',
      width: 1080,
      height: 1920,
    );
    expect(portrait.displayAspect, closeTo(9 / 16, 0.001));

    final fitted = fitPeekSize(
      maxSize: const Size(400, 720),
      aspectRatio: portrait.displayAspect,
    );
    expect(fitted.height, greaterThan(fitted.width));
    expect(fitted.width / fitted.height, closeTo(9 / 16, 0.001));
  });
}
