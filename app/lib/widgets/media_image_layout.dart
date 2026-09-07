import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

/// Maps between touch coordinates and normalized (0–1) image space for
/// [BoxFit.contain]. Same contract as MessageMe’s crop and draw editors.
class MediaImageLayout {
  const MediaImageLayout({
    required this.imageSize,
    required this.displayRect,
  });

  final Size imageSize;
  final Rect displayRect;

  static MediaImageLayout? contain(Size imageSize, Size containerSize) {
    if (imageSize.isEmpty || containerSize.isEmpty) return null;
    final fitted = applyBoxFit(BoxFit.contain, imageSize, containerSize);
    final displayRect = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & containerSize,
    );
    return MediaImageLayout(imageSize: imageSize, displayRect: displayRect);
  }

  static Future<MediaImageLayout?> fromFile(
    String path,
    Size containerSize,
  ) async {
    final size = await sizeOfFile(path);
    if (size == null) return null;
    return contain(size, containerSize);
  }

  static Future<Size?> sizeOfFile(String path) async {
    final bytes = await File(path).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final baked = img.bakeOrientation(decoded);
    return Size(baked.width.toDouble(), baked.height.toDouble());
  }

  Offset? normalizeTouch(Offset local) {
    if (!displayRect.contains(local)) return null;
    return Offset(
      (local.dx - displayRect.left) / displayRect.width,
      (local.dy - displayRect.top) / displayRect.height,
    );
  }
}
