import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/widgets/timeline_math.dart';

void main() {
  test('daySectionHeight grows with extra rows', () {
    final one = daySectionHeight(count: 1, columns: 4, cell: 100);
    final many = daySectionHeight(count: 8, columns: 4, cell: 100);
    expect(many, greaterThan(one));
    expect(one, kTimelineHeaderHeight + 100 + 4);
    expect(many, kTimelineHeaderHeight + 200 + kTimelineThumbGap + 4);
  });

  test('dayAtProgress walks newest-first stops', () {
    final days = [
      DateTime(2026, 8, 29),
      DateTime(2025, 1, 1),
      DateTime(2023, 8, 16),
    ];
    final stops = buildTimelineStops(
      days: days,
      counts: const [1, 1, 20],
      columns: 4,
      cell: 80,
    );
    expect(dayAtProgress(stops, 0).year, 2026);
    expect(dayAtProgress(stops, 1).year, 2023);
    expect(timelineDateLabel(DateTime(2023, 8, 16)), '2023 Aug 16');
  });

  test('yearMarks keeps the first day of each year', () {
    final stops = buildTimelineStops(
      days: [
        DateTime(2026, 8, 1),
        DateTime(2026, 7, 1),
        DateTime(2025, 1, 1),
      ],
      counts: const [1, 1, 1],
      columns: 3,
      cell: 90,
    );
    final marks = yearMarks(stops);
    expect(marks.map((m) => m.year).toList(), [2026, 2025]);
    expect(marks.first.t, 0);
    expect(marks.last.t, greaterThan(0));
  });

  test('grab handle, year dots, and the rail share one center', () {
    const handleW = 36.0;
    expect(
      timelineAlignRight(kTimelineTrackWidth) + kTimelineTrackWidth / 2,
      kTimelineRailCenterRight,
    );
    expect(
      timelineAlignRight(kTimelineYearDot) + kTimelineYearDot / 2,
      kTimelineRailCenterRight,
    );
    expect(
      timelineAlignRight(handleW) + handleW / 2,
      kTimelineRailCenterRight,
    );
    expect(
      timelineAlignRight(22) + 11,
      kTimelineRailCenterRight,
    );
  });

  test('spacedYearMarks keeps the first and last years', () {
    final spaced = spacedYearMarks([
      (year: 2026, t: 0),
      (year: 2025, t: 0.02),
      (year: 2024, t: 0.5),
      (year: 2015, t: 1),
    ]);
    expect(spaced.first.year, 2026);
    expect(spaced.last.year, 2015);
    expect(spaced.any((m) => m.year == 2024), isTrue);
  });
}
