import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/library_service.dart';
import '../widgets/drawing_overlay.dart';

class ImageEditIo {
  ImageEditIo._();

  static Future<String> bakeStrokes(
    String path,
    List<DrawingStroke> strokes,
  ) async {
    if (strokes.isEmpty) return path;
    final bytes = await File(path).readAsBytes();
    final raw = img.decodeImage(bytes);
    if (raw == null) return path;
    final decoded = img.bakeOrientation(raw);
    final w = decoded.width.toDouble();
    final h = decoded.height.toDouble();
    for (final stroke in strokes) {
      final thickness = (stroke.width * w).round().clamp(1, 512);
      final color = img.ColorRgb8(
        (stroke.color.r * 255).round().clamp(0, 255),
        (stroke.color.g * 255).round().clamp(0, 255),
        (stroke.color.b * 255).round().clamp(0, 255),
      );
      for (var i = 1; i < stroke.points.length; i++) {
        final p0 = stroke.points[i - 1];
        final p1 = stroke.points[i];
        img.drawLine(
          decoded,
          x1: (p0.dx * w).round(),
          y1: (p0.dy * h).round(),
          x2: (p1.dx * w).round(),
          y2: (p1.dy * h).round(),
          color: color,
          thickness: thickness,
        );
      }
    }
    return _writeTempJpg(decoded, prefix: 'drawn', quality: 88);
  }

  static Future<String?> transform(
    String path,
    img.Image Function(img.Image) map, {
    int quality = 92,
  }) async {
    final bytes = await File(path).readAsBytes();
    var decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    decoded = img.bakeOrientation(decoded);
    decoded = map(decoded);
    return _writeTempJpg(decoded, prefix: 'edit', quality: quality);
  }

  static Future<bool> saveCopyToLibrary(String path) async {
    final bytes = await File(path).readAsBytes();
    final name =
        'Gallery_${DateTime.now().millisecondsSinceEpoch}.jpg';
    if (Platform.isAndroid) {
      await LibraryService.requestAccess();
      try {
        await PhotoManager.editor.saveImage(
          bytes,
          filename: name,
        );
        return true;
      } catch (_) {
        return false;
      }
    }
    final dest = await _picturesFile(name);
    await dest.writeAsBytes(bytes, flush: true);
    return dest.existsSync();
  }

  static Future<String> _writeTempJpg(
    img.Image image, {
    required String prefix,
    required int quality,
  }) async {
    final dir = await getTemporaryDirectory();
    final out = p.join(
      dir.path,
      '${prefix}_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    await File(out).writeAsBytes(img.encodeJpg(image, quality: quality));
    return out;
  }

  static Future<File> _picturesFile(String name) async {
    final home = Platform.environment['HOME'] ??
        (await getApplicationDocumentsDirectory()).parent.path;
    final dir = Directory(p.join(home, 'Pictures', 'Gallery'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, name));
  }
}
