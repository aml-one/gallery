import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/models/media_item.dart';
import 'package:gallery/services/exif_service.dart';

void main() {
  test('video info uses metadata without copying a file', () async {
    final item = GalleryItem(
      id: 'clip',
      kind: MediaKind.video,
      createdAt: DateTime(2026, 8, 29, 18),
      displayName: 'clip.mp4',
      width: 1920,
      height: 1080,
      duration: const Duration(seconds: 12),
    );
    final info = await ExifService.read(item);
    expect(info.duration, '0:12');
    expect(info.dimensions, '1920 × 1080');
    expect(info.name, 'clip.mp4');
  });
}
