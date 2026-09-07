import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/models/media_item.dart';
import 'package:gallery/services/trash_service.dart';

void main() {
  test('trash entries become gallery items for Recently deleted', () {
    final entry = TrashEntry(
      id: 'a',
      name: 'shot.jpg',
      path: '/tmp/shot.jpg',
      deletedAt: DateTime(2026, 8, 30),
      kind: 'image',
    );
    final item = entry.toGalleryItem();
    expect(item.id, 'a');
    expect(item.kind, MediaKind.image);
    expect(item.path, '/tmp/shot.jpg');
    expect(item.displayName, 'shot.jpg');
  });

  test('phone trash and local copies merge without duplicates', () {
    final os = [
      GalleryItem(
        id: '12',
        kind: MediaKind.image,
        createdAt: DateTime(2026, 8, 30, 12),
        displayName: 'IMG_1.jpg',
        osTrashed: true,
      ),
    ];
    final local = [
      TrashEntry(
        id: '12',
        name: 'IMG_1.jpg',
        path: '/tmp/copy.jpg',
        deletedAt: DateTime(2026, 8, 30, 11),
      ),
      TrashEntry(
        id: '99',
        name: 'only-ours.jpg',
        path: '/tmp/ours.jpg',
        deletedAt: DateTime(2026, 8, 29),
      ),
    ];
    final merged = TrashService.merge(os: os, local: local);
    expect(merged.map((item) => item.id).toList(), ['12', '99']);
    expect(merged.first.osTrashed, isTrue);
    expect(merged.last.path, '/tmp/ours.jpg');
  });
}
