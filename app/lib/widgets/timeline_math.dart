const kTimelineHeaderHeight = 52.0;
const kTimelineFooterHeight = 108.0;
const kTimelineThumbGap = 2.0;

/// Midline of the Recents rail, measured from the overlay's right edge.
const kTimelineRailCenterRight = 24.0;
const kTimelineTrackWidth = 4.0;
const kTimelineYearDot = 6.0;
const kTimelineGrabColumnWidth = 48.0;

/// `right` for a [width]-wide child so its vertical midline sits on the rail.
double timelineAlignRight(double width) =>
    kTimelineRailCenterRight - width / 2;

double daySectionHeight({
  required int count,
  required int columns,
  required double cell,
}) {
  const gap = kTimelineThumbGap;
  final mosaic = columns == 3 && count >= 3;
  final rest = mosaic ? count - 3 : count;
  var height = kTimelineHeaderHeight;
  if (mosaic) {
    height += cell * 2 + gap + gap;
  }
  if (rest > 0) {
    final rows = (rest / columns).ceil();
    height += rows * cell + (rows - 1) * gap + 4;
  }
  return height;
}

class TimelineStop {
  const TimelineStop({
    required this.day,
    required this.start,
    required this.height,
  });

  final DateTime day;
  final double start;
  final double height;

  double get end => start + height;
}

List<TimelineStop> buildTimelineStops({
  required List<DateTime> days,
  required List<int> counts,
  required int columns,
  required double cell,
}) {
  var y = 0.0;
  final stops = <TimelineStop>[];
  final n = days.length < counts.length ? days.length : counts.length;
  for (var i = 0; i < n; i++) {
    final height = daySectionHeight(
      count: counts[i],
      columns: columns,
      cell: cell,
    );
    stops.add(TimelineStop(day: days[i], start: y, height: height));
    y += height;
  }
  return stops;
}

DateTime dayAtProgress(List<TimelineStop> stops, double t) {
  if (stops.isEmpty) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }
  final total = stops.last.end;
  if (total <= 0) return stops.first.day;
  final y = t.clamp(0.0, 1.0) * total;
  var lo = 0;
  var hi = stops.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (y < stops[mid].end) {
      hi = mid;
    } else {
      lo = mid + 1;
    }
  }
  return stops[lo].day;
}

List<({int year, double t})> yearMarks(List<TimelineStop> stops) {
  if (stops.isEmpty) return const [];
  final total = stops.last.end;
  if (total <= 0) return const [];
  final marks = <({int year, double t})>[];
  int? lastYear;
  for (final stop in stops) {
    if (stop.day.year == lastYear) continue;
    lastYear = stop.day.year;
    marks.add((year: stop.day.year, t: stop.start / total));
  }
  return spacedYearMarks(marks);
}

/// Drops overlapping years so chips stay readable on a short rail.
List<({int year, double t})> spacedYearMarks(
  List<({int year, double t})> marks, {
  double minGap = 0.045,
}) {
  if (marks.length <= 2) return marks;
  final kept = <({int year, double t})>[marks.first];
  for (var i = 1; i < marks.length - 1; i++) {
    if (marks[i].t - kept.last.t < minGap) continue;
    if (marks.last.t - marks[i].t < minGap) continue;
    kept.add(marks[i]);
  }
  kept.add(marks.last);
  return kept;
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String timelineDateLabel(DateTime day) {
  return '${day.year} ${_months[day.month - 1]} ${day.day}';
}
