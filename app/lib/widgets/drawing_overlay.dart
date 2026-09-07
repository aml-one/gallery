import 'package:flutter/material.dart';

/// One freehand stroke on a photo.
///
/// [width] is a fraction of the image width (same space as [points]), so
/// preview and the baked JPEG stay the same visual thickness.
class DrawingStroke {
  const DrawingStroke({
    required this.points,
    required this.color,
    required this.width,
  });

  final List<Offset> points;
  final Color color;
  final double width;
}

double strokeDisplayWidth(
  double normalizedWidth,
  Rect? imageRect,
  Size canvasSize,
) {
  if (imageRect != null) return normalizedWidth * imageRect.width;
  return normalizedWidth * canvasSize.width;
}

double normalizeStrokeWidth(double displayWidth, double displayImageWidth) {
  if (displayImageWidth <= 0) return 0;
  return displayWidth / displayImageWidth;
}

class StrokePainter extends CustomPainter {
  StrokePainter({
    required this.strokes,
    required this.current,
    required this.color,
    required this.width,
    this.imageRect,
  });

  final List<DrawingStroke> strokes;
  final List<Offset> current;
  final Color color;
  final double width;
  final Rect? imageRect;

  Offset _map(Offset normalized, Size size) {
    if (imageRect != null) {
      return Offset(
        imageRect!.left + normalized.dx * imageRect!.width,
        imageRect!.top + normalized.dy * imageRect!.height,
      );
    }
    return Offset(normalized.dx * size.width, normalized.dy * size.height);
  }

  @override
  void paint(Canvas canvas, Size size) {
    void drawStroke(List<Offset> points, Color c, double normalizedWidth) {
      if (points.length < 2) return;
      final paint = Paint()
        ..color = c
        ..strokeWidth = strokeDisplayWidth(normalizedWidth, imageRect, size)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()
        ..moveTo(_map(points.first, size).dx, _map(points.first, size).dy);
      for (var i = 1; i < points.length; i++) {
        final p = _map(points[i], size);
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }

    canvas.saveLayer(Offset.zero & size, Paint());
    for (final s in strokes) {
      drawStroke(s.points, s.color, s.width);
    }
    if (current.length > 1) {
      drawStroke(current, color, width);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant StrokePainter old) =>
      old.strokes != strokes ||
      old.current != current ||
      old.color != color ||
      old.width != width ||
      old.imageRect != imageRect;
}
