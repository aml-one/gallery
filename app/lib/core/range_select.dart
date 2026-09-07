import 'dart:math' as math;

/// Inclusive id range from [anchor] to [end] in list order, unioned with
/// [baseline] so items selected before the gesture stay selected.
Set<String> rangeSelectIds({
  required List<String> orderedIds,
  required Set<String> baseline,
  required int anchor,
  required int end,
}) {
  if (orderedIds.isEmpty) return Set<String>.of(baseline);
  final last = orderedIds.length - 1;
  final a = anchor.clamp(0, last);
  final e = end.clamp(0, last);
  final lo = a < e ? a : e;
  final hi = a < e ? e : a;
  final next = Set<String>.of(baseline);
  for (var i = lo; i <= hi; i++) {
    next.add(orderedIds[i]);
  }
  return next;
}

/// Auto-scroll speed in logical pixels / second.
///
/// Negative scrolls toward the top (older offset). Zero inside the grid.
/// Speed starts near zero at the inner edge of [band] and rises with the
/// square of how far the finger is past that edge — including past the
/// visible top/bottom into the share panel or status bar.
double rangeEdgeScrollSpeed({
  required double y,
  required double height,
  double topInset = 0,
  double bottomInset = 0,
  double band = 52,
  double maxSpeed = 2200,
}) {
  if (height <= 0 || band <= 0) return 0;
  final top = topInset + band;
  if (y < top) {
    final overflow = top - y;
    return -_speedForOverflow(overflow, band, maxSpeed);
  }
  final bottom = height - bottomInset - band;
  if (y > bottom) {
    final overflow = y - bottom;
    return _speedForOverflow(overflow, band, maxSpeed);
  }
  return 0;
}

double _speedForOverflow(double overflow, double band, double maxSpeed) {
  if (overflow <= 0) return 0;
  final t = (overflow / band).clamp(0.0, 2.6);
  // t=0.25 (just in the band) → ~2% of max; t=1 (at the border) → 15%;
  // t=2 (one band past the border) → 59%; t=2.6 → 100%.
  final curved = t * t / (2.6 * 2.6);
  const floor = 48.0;
  return math.min(maxSpeed, floor + (maxSpeed - floor) * curved);
}
