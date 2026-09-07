import 'dart:io';

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../widgets/image_editor_chrome.dart';
import '../widgets/media_image_layout.dart';

const _kCropAccent = Color(0xFF1A73E8);

/// Rectangular crop with 8 grab points (4 L-corners + 4 edges).
class ImageCropScreen extends StatefulWidget {
  const ImageCropScreen({super.key, required this.imagePath});

  final String imagePath;

  @override
  State<ImageCropScreen> createState() => _ImageCropScreenState();
}

class _ImageCropScreenState extends State<ImageCropScreen> {
  bool _exporting = false;
  Size? _imageSize;
  late String _workingPath;
  Rect _crop = const Rect.fromLTWH(0, 0, 1, 1);
  _CropDrag? _drag;

  static const _minNorm = 0.05;
  static const _hitSlop = 44.0;

  @override
  void initState() {
    super.initState();
    _workingPath = widget.imagePath;
    _loadImageSize();
  }

  Future<void> _loadImageSize() async {
    final size = await MediaImageLayout.sizeOfFile(_workingPath);
    if (size == null || !mounted) return;
    setState(() => _imageSize = size);
  }

  Future<void> _transformImage(img.Image Function(img.Image) transform) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final bytes = await File(_workingPath).readAsBytes();
      var decoded = img.decodeImage(bytes);
      if (decoded == null) return;
      decoded = img.bakeOrientation(decoded);
      decoded = transform(decoded);
      final outImage = decoded;
      final dir = await getTemporaryDirectory();
      final out = p.join(
        dir.path,
        'xfm_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await File(out).writeAsBytes(img.encodeJpg(outImage, quality: 92));
      if (!mounted) return;
      setState(() {
        _workingPath = out;
        _crop = const Rect.fromLTWH(0, 0, 1, 1);
        _imageSize = Size(
          outImage.width.toDouble(),
          outImage.height.toDouble(),
        );
      });
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _rotate90() =>
      _transformImage((i) => img.copyRotate(i, angle: -90));

  Future<void> _flipHorizontal() => _transformImage(img.flipHorizontal);

  Future<void> _flipVertical() => _transformImage(img.flipVertical);

  Future<void> _applyCrop() async {
    if (_exporting || _imageSize == null) return;
    setState(() => _exporting = true);
    try {
      final bytes = await File(_workingPath).readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final baked = img.bakeOrientation(decoded);
      final left = (_crop.left * baked.width).round().clamp(0, baked.width - 1);
      final top = (_crop.top * baked.height).round().clamp(0, baked.height - 1);
      final right =
          (_crop.right * baked.width).round().clamp(left + 1, baked.width);
      final bottom =
          (_crop.bottom * baked.height).round().clamp(top + 1, baked.height);
      final cropped = img.copyCrop(
        baked,
        x: left,
        y: top,
        width: right - left,
        height: bottom - top,
      );
      final dir = await getTemporaryDirectory();
      final out = p.join(
        dir.path,
        'crop_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await File(out).writeAsBytes(img.encodeJpg(cropped, quality: 90));
      if (mounted) Navigator.of(context).pop(out);
    } catch (_) {
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  MediaImageLayout? _layout(Size containerSize) {
    if (_imageSize == null) return null;
    return MediaImageLayout.contain(_imageSize!, containerSize);
  }

  Rect _cropPx(MediaImageLayout layout) {
    final d = layout.displayRect;
    return Rect.fromLTRB(
      d.left + _crop.left * d.width,
      d.top + _crop.top * d.height,
      d.left + _crop.right * d.width,
      d.top + _crop.bottom * d.height,
    );
  }

  void _onPanStart(Offset local, MediaImageLayout layout) {
    final cropPx = _cropPx(layout);
    const hit = _hitSlop;
    final handles = <(_CropDrag, Offset)>[
      (_CropDrag.topLeft, cropPx.topLeft),
      (_CropDrag.topRight, cropPx.topRight),
      (_CropDrag.bottomLeft, cropPx.bottomLeft),
      (_CropDrag.bottomRight, cropPx.bottomRight),
      (_CropDrag.top, Offset(cropPx.center.dx, cropPx.top)),
      (_CropDrag.bottom, Offset(cropPx.center.dx, cropPx.bottom)),
      (_CropDrag.left, Offset(cropPx.left, cropPx.center.dy)),
      (_CropDrag.right, Offset(cropPx.right, cropPx.center.dy)),
    ];
    _CropDrag? best;
    var bestDist = hit;
    for (final (kind, point) in handles) {
      final d = (local - point).distance;
      if (d < bestDist) {
        bestDist = d;
        best = kind;
      }
    }
    if (best != null) {
      _drag = best;
      return;
    }
    if (cropPx.inflate(8).contains(local)) {
      _drag = _CropDrag.move;
    } else {
      _drag = null;
    }
  }

  void _onPanUpdate(Offset delta, MediaImageLayout layout) {
    if (_drag == null) return;
    final dw = delta.dx / layout.displayRect.width;
    final dh = delta.dy / layout.displayRect.height;
    setState(() {
      var l = _crop.left;
      var t = _crop.top;
      var r = _crop.right;
      var b = _crop.bottom;
      final w = r - l;
      final h = b - t;
      switch (_drag!) {
        case _CropDrag.topLeft:
          l = (l + dw).clamp(0.0, r - _minNorm);
          t = (t + dh).clamp(0.0, b - _minNorm);
        case _CropDrag.topRight:
          r = (r + dw).clamp(l + _minNorm, 1.0);
          t = (t + dh).clamp(0.0, b - _minNorm);
        case _CropDrag.bottomLeft:
          l = (l + dw).clamp(0.0, r - _minNorm);
          b = (b + dh).clamp(t + _minNorm, 1.0);
        case _CropDrag.bottomRight:
          r = (r + dw).clamp(l + _minNorm, 1.0);
          b = (b + dh).clamp(t + _minNorm, 1.0);
        case _CropDrag.top:
          t = (t + dh).clamp(0.0, b - _minNorm);
        case _CropDrag.bottom:
          b = (b + dh).clamp(t + _minNorm, 1.0);
        case _CropDrag.left:
          l = (l + dw).clamp(0.0, r - _minNorm);
        case _CropDrag.right:
          r = (r + dw).clamp(l + _minNorm, 1.0);
        case _CropDrag.move:
          var nl = l + dw;
          var nt = t + dh;
          nl = nl.clamp(0.0, 1.0 - w);
          nt = nt.clamp(0.0, 1.0 - h);
          l = nl;
          t = nt;
          r = l + w;
          b = t + h;
      }
      _crop = Rect.fromLTRB(l, t, r, b);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: kEditorToolbarInsets.copyWith(bottom: 6),
                  child: Row(
                    children: [
                      EditorRoundButton(
                        icon: Icons.close_rounded,
                        onPressed: _exporting
                            ? null
                            : () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      EditorRoundButton(
                        icon: Icons.check_rounded,
                        selected: true,
                        onPressed: _exporting || _imageSize == null
                            ? null
                            : _applyCrop,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: kEditorCropInsets,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final layout = _layout(constraints.biggest);
                        if (layout == null) {
                          return const Center(child: BirdLoader(size: 72));
                        }
                        return GestureDetector(
                          onPanStart: (d) =>
                              _onPanStart(d.localPosition, layout),
                          onPanUpdate: (d) => _onPanUpdate(d.delta, layout),
                          onPanEnd: (_) => _drag = null,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Center(
                                child: Image.file(
                                  File(_workingPath),
                                  key: ValueKey(_workingPath),
                                  fit: BoxFit.contain,
                                  width: constraints.maxWidth,
                                  height: constraints.maxHeight,
                                ),
                              ),
                              CustomPaint(
                                painter: _CropPainter(
                                  displayRect: layout.displayRect,
                                  crop: _crop,
                                ),
                                size: constraints.biggest,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: kEditorToolbarInsets.copyWith(
                    bottom: kEditorToolbarInsets.bottom +
                        MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          EditorRoundButton(
                            icon: Icons.rotate_left_rounded,
                            onPressed: _exporting ? null : _rotate90,
                          ),
                          const SizedBox(width: 8),
                          EditorRoundButton(
                            icon: Icons.flip_rounded,
                            onPressed: _exporting ? null : _flipHorizontal,
                          ),
                          const SizedBox(width: 8),
                          EditorRoundButton(
                            icon: Icons.swap_vert_rounded,
                            onPressed: _exporting ? null : _flipVertical,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Drag corners or edges to crop',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_exporting) const EditorBusyScrim(),
          ],
        ),
      ),
      ),
    );
  }
}

enum _CropDrag {
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
  top,
  bottom,
  left,
  right,
  move,
}

class _CropPainter extends CustomPainter {
  _CropPainter({required this.displayRect, required this.crop});

  final Rect displayRect;
  final Rect crop;

  @override
  void paint(Canvas canvas, Size size) {
    final cropPx = Rect.fromLTRB(
      displayRect.left + crop.left * displayRect.width,
      displayRect.top + crop.top * displayRect.height,
      displayRect.left + crop.right * displayRect.width,
      displayRect.top + crop.bottom * displayRect.height,
    );

    final dim = Paint()..color = Colors.white.withValues(alpha: 0.42);
    canvas.drawRect(
      Rect.fromLTRB(
        displayRect.left,
        displayRect.top,
        cropPx.left,
        displayRect.bottom,
      ),
      dim,
    );
    canvas.drawRect(
      Rect.fromLTRB(
        cropPx.right,
        displayRect.top,
        displayRect.right,
        displayRect.bottom,
      ),
      dim,
    );
    canvas.drawRect(
      Rect.fromLTRB(cropPx.left, displayRect.top, cropPx.right, cropPx.top),
      dim,
    );
    canvas.drawRect(
      Rect.fromLTRB(
        cropPx.left,
        cropPx.bottom,
        cropPx.right,
        displayRect.bottom,
      ),
      dim,
    );

    final border = Paint()
      ..color = _kCropAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(cropPx, border);

    final handle = Paint()
      ..color = _kCropAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    const arm = 22.0;
    const edgeLen = 28.0;

    void cornerL(Offset corner, double sx, double sy) {
      canvas.drawLine(corner, corner + Offset(sx * arm, 0), handle);
      canvas.drawLine(corner, corner + Offset(0, sy * arm), handle);
    }

    cornerL(cropPx.topLeft, 1, 1);
    cornerL(cropPx.topRight, -1, 1);
    cornerL(cropPx.bottomLeft, 1, -1);
    cornerL(cropPx.bottomRight, -1, -1);

    final half = edgeLen / 2;
    canvas.drawLine(
      Offset(cropPx.center.dx - half, cropPx.top),
      Offset(cropPx.center.dx + half, cropPx.top),
      handle,
    );
    canvas.drawLine(
      Offset(cropPx.center.dx - half, cropPx.bottom),
      Offset(cropPx.center.dx + half, cropPx.bottom),
      handle,
    );
    canvas.drawLine(
      Offset(cropPx.left, cropPx.center.dy - half),
      Offset(cropPx.left, cropPx.center.dy + half),
      handle,
    );
    canvas.drawLine(
      Offset(cropPx.right, cropPx.center.dy - half),
      Offset(cropPx.right, cropPx.center.dy + half),
      handle,
    );
  }

  @override
  bool shouldRepaint(covariant _CropPainter old) =>
      old.crop != crop || old.displayRect != displayRect;
}
