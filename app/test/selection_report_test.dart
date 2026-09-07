import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/models/media_item.dart';
import 'package:gallery/models/selection_report.dart';

void main() {
  GalleryItem item(String id, MediaKind kind) {
    return GalleryItem(
      id: id,
      kind: kind,
      createdAt: DateTime(2026, 8, 29),
      displayName: id,
    );
  }

  test('tally splits photos and videos', () {
    final report = SelectionReport.tally([
      item('a', MediaKind.image),
      item('b', MediaKind.video),
      item('c', MediaKind.image),
    ]);
    expect(report.count, 3);
    expect(report.photos, 2);
    expect(report.videos, 1);
    expect(report.headline, '3 items');
    expect(report.mix, '2 photos · 1 video');
  });

  test('formatBytes uses MB for multi-select totals', () {
    expect(SelectionReport.formatBytes(512), '512 B');
    expect(SelectionReport.formatBytes(2048), '2.0 KB');
    expect(SelectionReport.formatBytes(5 * 1024 * 1024), '5.0 MB');
  });
}
