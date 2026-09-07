import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/widgets/gathering_media.dart';

void main() {
  testWidgets('gathering mark is vertically centered with copy', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AmlTheme.light(),
        home: const Scaffold(body: GatheringMediaMark()),
      ),
    );
    await tester.pump();

    expect(find.text('Gathering media'), findsOneWidget);
    expect(find.text('Photos and videos'), findsOneWidget);
    expect(find.byType(BirdLoader), findsOneWidget);

    final bird = tester.getCenter(find.byType(BirdLoader));
    final size = tester.getSize(find.byType(Scaffold));
    expect(bird.dy, closeTo(size.height / 2 - 18, 24));
  });
}
