import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/widgets/onedrop_mark.dart';

void main() {
  testWidgets('glyph is a solid tinted droplet without a glass tile',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(child: OneDropGlyph(size: 22, color: Colors.white)),
        ),
      ),
    );
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<AssetImage>());
    expect((image.image as AssetImage).assetName, OneDropGlyph.asset);
    expect(image.color, Colors.white);
    expect(image.colorBlendMode, BlendMode.srcIn);
    expect(find.byType(DecoratedBox), findsNothing);
    expect(find.byType(ColorFiltered), findsNothing);
  });
}
