import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/gallery_prefs.dart';
import 'package:gallery/models/media_item.dart';
import 'package:gallery/widgets/share_album_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    GalleryPrefs.resetForTest();
    await GalleryPrefs.ensure();
  });

  testWidgets('share album dialog opens for selected photos', (tester) async {
    FlutterError.onError = (details) =>
        fail('${details.exception}\n${details.stack}');

    final items = [
      GalleryItem(
        id: '1',
        kind: MediaKind.image,
        createdAt: DateTime(2026, 8, 1),
        displayName: 'a.jpg',
      ),
      GalleryItem(
        id: '2',
        kind: MediaKind.image,
        createdAt: DateTime(2026, 8, 1),
        displayName: 'b.jpg',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AmlTheme.light(),
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () => showShareAlbumDialog(context, items: items),
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    expect(find.text('Share album'), findsOneWidget);
    expect(find.text('2 photos'), findsOneWidget);
    expect(find.text('SD'), findsOneWidget);
    expect(find.text('HQ'), findsOneWidget);
  });

  testWidgets('share album dialog fits a short phone', (tester) async {
    FlutterError.onError = (details) =>
        fail('${details.exception}\n${details.stack}');
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AmlTheme.light(),
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () => showShareAlbumDialog(
                  context,
                  items: [
                    GalleryItem(
                      id: '1',
                      kind: MediaKind.image,
                      createdAt: DateTime(2026, 8, 1),
                      displayName: 'a.jpg',
                    ),
                  ],
                ),
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    expect(find.text('Share album'), findsOneWidget);
    expect(find.text('1 photo'), findsOneWidget);
  });

  testWidgets('tapping Share does not dump a layout error', (tester) async {
    FlutterError.onError = (details) =>
        fail('${details.exception}\n${details.stack}');

    await tester.pumpWidget(
      MaterialApp(
        theme: AmlTheme.light(),
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () => showShareAlbumDialog(
                  context,
                  items: [
                    GalleryItem(
                      id: '1',
                      kind: MediaKind.image,
                      createdAt: DateTime(2026, 8, 1),
                      displayName: 'a.jpg',
                    ),
                    GalleryItem(
                      id: '2',
                      kind: MediaKind.image,
                      createdAt: DateTime(2026, 8, 1),
                      displayName: 'b.jpg',
                    ),
                  ],
                ),
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Share album'), findsOneWidget);

    await tester.tap(find.text('Share'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Sharing album'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(BirdLoader), findsNothing);

    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
  });
}
