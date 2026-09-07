import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/models/media_item.dart';
import 'package:gallery/widgets/messageme_mark.dart';
import 'package:gallery/widgets/onedrop_mark.dart';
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

void main() {
  testWidgets('selection dock shows count, One Drop logo, and send actions', (
    tester,
  ) async {
    var share = 0;
    var drop = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectionDock(
            items: [_item('a'), _item('b'), _item('c'), _item('d')],
            messageMe: true,
            onShare: () => share++,
            onDrop: () => drop++,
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
    await tester.pump();

    expect(find.text('4 selected'), findsOneWidget);
    expect(find.text('Love'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('One Drop'), findsOneWidget);
    expect(find.text('MessageMe'), findsOneWidget);
    expect(find.text('Album'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(find.byType(OneDropGlyph), findsOneWidget);
    expect(find.byType(MessageMeGlyph), findsOneWidget);
    expect(find.byType(MessageMeMark), findsNothing);

    await tester.tap(find.text('Share'));
    await tester.tap(find.text('One Drop'));
    expect(share, 1);
    expect(drop, 1);

    final loveDy = tester.getTopLeft(find.text('Love')).dy;
    final shareDy = tester.getTopLeft(find.text('Share')).dy;
    final dropDy = tester.getTopLeft(find.text('One Drop')).dy;
    final deleteDy = tester.getTopLeft(find.text('Delete')).dy;
    expect((shareDy - dropDy).abs(), lessThan(0.5));
    expect((loveDy - shareDy).abs(), lessThan(0.5));
    expect((loveDy - deleteDy).abs(), lessThan(0.5));
  });

  testWidgets('edit stays off unless a single photo is offered', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectionDock(
            items: [_item('a'), _item('b')],
            messageMe: false,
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
    await tester.pump();
    expect(find.text('Edit'), findsNothing);
    expect(find.text('MessageMe'), findsNothing);
    expect(find.text('Delete'), findsOneWidget);
  });
}
