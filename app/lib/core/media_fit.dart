import 'dart:ui';

/// Fits [aspectRatio] (width/height) inside max bounds like BoxFit.contain.
Size fitMediaContainSize(double maxW, double maxH, double aspectRatio) {
  if (aspectRatio <= 0 || maxW <= 0 || maxH <= 0) return Size(maxW, maxH);
  var w = maxW;
  var h = w / aspectRatio;
  if (h > maxH) {
    h = maxH;
    w = h * aspectRatio;
  }
  return Size(w, h);
}
