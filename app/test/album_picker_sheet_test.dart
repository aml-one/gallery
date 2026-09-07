import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/models/media_item.dart';
import 'package:gallery/services/album_store.dart';
import 'package:gallery/widgets/album_picker_sheet.dart';

void main() {
  testWidgets('album picker shows covers, New album, and existing names', (
    tester,
  ) async {
    FlutterError.onError = (details) =>
        fail('${details.exception}\n${details.stack}');

    final albums = [
      UserAlbum(id: 'a1', name: 'Album 1', memberIds: const ['1']),
    ];
    final items = [
      GalleryItem(
        id: '1',
        kind: MediaKind.image,
        createdAt: DateTime(2026, 8, 1),
        displayName: 'a.jpg',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AmlTheme.light(),
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () => showAlbumPickerSheet(
                  context,
                  albums: albums,
                  library: items,
                  selected: items,
                ),
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Add to album'), findsOneWidget);
    expect(find.text('New album'), findsOneWidget);
    expect(find.text('Album 1'), findsOneWidget);
    expect(find.text('Give it a name'), findsOneWidget);
  });
}
