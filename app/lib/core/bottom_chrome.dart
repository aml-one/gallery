import 'dart:math' as math;

/// Phone-portrait width for the selection dock and bottom confirm cards.
///
/// Wide landscape (Honor tablet, phone on its side) keeps this size and
/// left-aligns instead of stretching the chrome across the screen.
const kBottomChromeMaxWidth = 400.0;

/// Side inset matching the home overlay [Positioned] for the selection dock.
const kBottomChromeSideInset = 16.0;

double bottomChromeMaxWidthFor(double screenWidth) {
  final available = screenWidth - kBottomChromeSideInset * 2;
  if (available <= 0) return kBottomChromeMaxWidth;
  return math.min(available, kBottomChromeMaxWidth);
}
