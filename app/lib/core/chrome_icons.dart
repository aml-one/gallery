import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

/// Recents chrome on light theme: a little more saturation and lift so
/// pastel icons don't wash out on white. Dark theme keeps the raw accent.
Color galleryChromeIconColor(
  BuildContext context,
  Color accent, {
  required bool selected,
}) {
  final color = AmlTheme.isDark(context) ? accent : liftLightChromeAccent(accent);
  if (selected) return color;
  return Color.lerp(
    color,
    AmlTheme.mutedOf(context),
    AmlTheme.isDark(context) ? 0.45 : 0.18,
  )!;
}

@visibleForTesting
Color liftLightChromeAccent(Color accent) {
  final hsl = HSLColor.fromColor(accent);
  return hsl
      .withSaturation((hsl.saturation * 1.22).clamp(0.0, 1.0))
      .withLightness((hsl.lightness + 0.07).clamp(0.0, 0.74))
      .toColor();
}
