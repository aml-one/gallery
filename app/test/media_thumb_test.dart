import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/models/media_item.dart';
import 'package:gallery/widgets/media_thumb.dart';

GalleryItem _video() {
  return GalleryItem(
    id: 'cover-video',
    kind: MediaKind.video,
    createdAt: DateTime(2026, 8, 29),
    displayName: 'clip.mp4',
    duration: const Duration(seconds: 13),
  );
}

void main() {
  testWidgets('grid thumbs show video length', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 120,
          height: 120,
          child: MediaThumb(item: _video(), decodeWidth: 120),
        ),
      ),
    );
    expect(find.text('0:13'), findsOneWidget);
  });

  testWidgets('album covers hide video length', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 120,
          height: 120,
          child: MediaThumb(
            item: _video(),
            decodeWidth: 120,
            showVideoBadge: false,
          ),
        ),
      ),
    );
    expect(find.text('0:13'), findsNothing);
  });

  test('video pill shrinks on dense thumbs', () {
    expect(ThumbOverlayMetrics.forSide(72).fontSize, 8);
    expect(ThumbOverlayMetrics.forSide(72).iconSize, 9);
    expect(ThumbOverlayMetrics.forSide(180).fontSize, 11);
    expect(ThumbOverlayMetrics.forSide(180).iconSize, 15);
  });
}
