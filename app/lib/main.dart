import 'dart:async';

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/gallery_prefs.dart';
import 'core/video_editor_support.dart';
import 'screens/home_screen.dart';
import 'services/air_grab_session.dart';
import 'services/drop_listen.dart';
import 'services/thumb_cache.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('GALLERY_ERROR ${details.exceptionAsString()}');
  };
  ErrorWidget.builder = (details) {
    return ColoredBox(
      color: const Color(0xFFFFE8EC),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '${details.exception}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF1A1430),
              fontWeight: FontWeight.w700,
              fontSize: 14,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  };
  await GalleryPrefs.ensure();
  await resolveVideoEditorSupported();
  unawaited(ThumbCache.instance.ensure());
  unawaited(DropListen.instance.attach());
  runApp(const GalleryApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(AirGrabSession.instance.attach());
  });
}

class GalleryApp extends StatelessWidget {
  const GalleryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gallery',
      debugShowCheckedModeBanner: false,
      navigatorKey: galleryNavigatorKey,
      scaffoldMessengerKey: galleryMessengerKey,
      theme: AmlTheme.light(),
      darkTheme: AmlTheme.dark(),
      home: const AnnotatedRegion<SystemUiOverlayStyle>(
        value: AmlTheme.lightStatusBarOverlay,
        child: HomeScreen(),
      ),
    );
  }
}
