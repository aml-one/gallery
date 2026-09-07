import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/chrome_icons.dart';

void main() {
  test('light Recents accents are a little more saturated than the raw pastel', () {
    final lifted = liftLightChromeAccent(AmlTheme.sky);
    expect(HSLColor.fromColor(lifted).saturation,
        greaterThan(HSLColor.fromColor(AmlTheme.sky).saturation));
    expect(HSLColor.fromColor(lifted).lightness,
        greaterThan(HSLColor.fromColor(AmlTheme.sky).lightness));
  });

  testWidgets('unselected light chrome stays closer to the accent than muted gray',
      (tester) async {
    late Color color;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Builder(
          builder: (context) {
            color = galleryChromeIconColor(
              context,
              AmlTheme.pink,
              selected: false,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final muted = HSLColor.fromColor(AmlTheme.muted).saturation;
    expect(HSLColor.fromColor(color).saturation, greaterThan(muted));
  });
}
