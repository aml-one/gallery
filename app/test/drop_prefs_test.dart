import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/gallery_prefs.dart';
import 'package:gallery/services/album_share_encode.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    GalleryPrefs.resetForTest();
    await GalleryPrefs.ensure();
  });

  test('Ask never auto-accepts', () async {
    await GalleryPrefs.setDropAcceptMode(DropAcceptMode.ask);
    expect(GalleryPrefs.autoAccepts('peer-a'), isFalse);
  });

  test('Known auto-accepts remembered peers only', () async {
    await GalleryPrefs.setDropAcceptMode(DropAcceptMode.known);
    expect(GalleryPrefs.autoAccepts('peer-a'), isFalse);
    await GalleryPrefs.rememberPeer(
      DropKnownPeer(id: 'peer-a', name: 'Kitchen', lastAt: DateTime.now()),
    );
    expect(GalleryPrefs.autoAccepts('peer-a'), isTrue);
    expect(GalleryPrefs.autoAccepts('peer-b'), isFalse);
    await GalleryPrefs.forgetPeer('peer-a');
    expect(GalleryPrefs.autoAccepts('peer-a'), isFalse);
  });

  test('Everyone auto-accepts', () async {
    await GalleryPrefs.setDropAcceptMode(DropAcceptMode.everyone);
    expect(GalleryPrefs.autoAccepts('anyone'), isTrue);
  });

  test('Air grab auto-accepts even in Ask, and stays off by default', () async {
    expect(GalleryPrefs.airGrabEnabled, isFalse);
    expect(GalleryPrefs.airGrabOff, isTrue);
    await GalleryPrefs.setDropAcceptMode(DropAcceptMode.ask);
    expect(
      GalleryPrefs.shouldAutoAccept(peerId: 'pc', airGrab: true),
      isFalse,
    );
    await GalleryPrefs.setAirGrabOff(false);
    expect(GalleryPrefs.airGrabEnabled, isTrue);
    expect(GalleryPrefs.airGrabOff, isFalse);
    expect(
      GalleryPrefs.shouldAutoAccept(peerId: 'pc', airGrab: true),
      isTrue,
    );
    expect(
      GalleryPrefs.shouldAutoAccept(peerId: 'pc', airGrab: false),
      isFalse,
    );
    await GalleryPrefs.setAirGrabOff(true);
    expect(GalleryPrefs.airGrabEnabled, isFalse);
    expect(GalleryPrefs.airGrabOff, isTrue);
  });

  test('Drop has no device name until the user saves one', () {
    expect(GalleryPrefs.hasDropDisplayName, isFalse);
    expect(GalleryPrefs.dropDisplayName, 'Gallery');
  });

  test('saved Drop name is what nearby devices see', () async {
    await GalleryPrefs.setDropDisplayName('  Kitchen phone  ');
    expect(GalleryPrefs.hasDropDisplayName, isTrue);
    expect(GalleryPrefs.dropDisplayName, 'Kitchen phone');
  });

  test('album share quality defaults to HQ and persists', () async {
    expect(GalleryPrefs.albumShareQuality, AlbumShareQuality.hq);
    await GalleryPrefs.setAlbumShareQuality(AlbumShareQuality.sd);
    expect(GalleryPrefs.albumShareQuality, AlbumShareQuality.sd);
  });
}
