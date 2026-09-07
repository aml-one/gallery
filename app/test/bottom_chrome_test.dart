import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/bottom_chrome.dart';
import 'package:gallery/models/media_item.dart';
import 'package:gallery/widgets/app_confirm_dialog.dart';
import 'package:gallery/widgets/selection_dock.dart';

GalleryItem _item(String id) {
  return GalleryItem(
    id: id,
    kind: MediaKind.image,
    createdAt: DateTime(2026, 8, 30),
    displayName: id,
    width: 100,
    height: 100,
  );
}

Widget _dock({required Size size}) {
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      home: Scaffold(
        body: SelectionDock(
          items: [_item('a'), _item('b')],
          messageMe: true,
          onShare: () {},
          onDrop: () {},
          onMessageMe: () {},
          onAlbum: () {},
          onVault: () {},
          onDelete: () {},
          onFavorite: () {},
          onInfo: () {},
        ),
      ),
    ),
  );
}

void main() {
  test('bottom chrome caps at phone portrait width', () {
    expect(bottomChromeMaxWidthFor(360), 360 - kBottomChromeSideInset * 2);
    expect(bottomChromeMaxWidthFor(1280), kBottomChromeMaxWidth);
  });

  testWidgets('selection dock stays phone-sized and left on landscape', (
    tester,
  ) async {
    const landscape = Size(1280, 800);
    await tester.binding.setSurfaceSize(landscape);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_dock(size: landscape));
    await tester.pump();

    final love = tester.getTopLeft(find.text('Love'));
    final delete = tester.getTopRight(find.text('Delete'));
    expect(delete.dx - love.dx, lessThan(kBottomChromeMaxWidth));
    expect(love.dx, lessThan(48));
    expect(delete.dx, lessThan(kBottomChromeMaxWidth + 32));
  });

  testWidgets('bottom delete confirm stays phone-sized and left on landscape', (
    tester,
  ) async {
    const landscape = Size(1280, 800);
    await tester.binding.setSurfaceSize(landscape);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: landscape),
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    showAppConfirmDialog(
                      context: context,
                      title: 'Delete this photo?',
                      message: 'It will move to Recently deleted.',
                      confirmLabel: 'Delete',
                      destructive: true,
                      fromBottom: true,
                    );
                  },
                  child: const Text('open'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final title = tester.getRect(find.text('Delete this photo?'));
    expect(title.width, lessThan(kBottomChromeMaxWidth));
    expect(title.left, lessThan(80));
    expect(title.right, lessThan(kBottomChromeMaxWidth + 48));
    expect(title.bottom, greaterThan(landscape.height * 0.4));
  });
}
