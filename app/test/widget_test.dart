import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/gallery_prefs.dart';
import 'package:gallery/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GalleryPrefs.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('one.aml.gallery/device'),
          (call) async {
            if (call.method == 'getSdkInt') return 33;
            if (call.method == 'getManufacturer') return 'Xiaomi';
            if (call.method == 'isMessageMeInstalled') return false;
            if (call.method == 'shareTextToMessageMe') return true;
            if (call.method == 'mediaStoreSize') return 0;
            return null;
          },
        );
  });

  testWidgets('Gallery app builds', (tester) async {
    await tester.pumpWidget(const GalleryApp());
    await tester.pump();
    expect(find.text('Gallery'), findsWidgets);
  });

  testWidgets('home back swipe stays on Gallery', (tester) async {
    await tester.pumpWidget(const GalleryApp());
    await tester.pump();
    expect(find.text('Gallery'), findsWidgets);
    final handled = await tester.binding.handlePopRoute();
    await tester.pump();
    expect(handled, isTrue);
    expect(find.text('Gallery'), findsWidgets);
  });
}
