import 'dart:io';

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/drawing_overlay.dart';
import '../widgets/image_editor_chrome.dart';
import '../widgets/media_image_layout.dart';

const kDrawPalette = [
  Color(0xFFFFFFFF),
  Color(0xFF000000),
  Color(0xFFE53935),
  Color(0xFFFF9800),
  Color(0xFFFFEB3B),
  Color(0xFF4CAF50),
  Color(0xFF2196F3),
  Color(0xFF9C27B0),
];

const kDrawBrushDisplayWidths = [3.0, 7.0, 14.0];

class ImageDrawScreen extends StatefulWidget {
  const ImageDrawScreen({
    super.key,
    required this.imagePath,
    this.initialStrokes = const [],
  });

  final String imagePath;
  final List<DrawingStroke> initialStrokes;

  @override
  State<ImageDrawScreen> createState() => _ImageDrawScreenState();
}

class _ImageDrawScreenState extends State<ImageDrawScreen> {
  late List<DrawingStroke> _strokes;
  List<Offset> _currentStroke = [];
  Color _color = kDrawPalette[2];
  double _brushDisplayWidth = kDrawBrushDisplayWidths[1];
  Size? _imageSize;

  @override
  void initState() {
    super.initState();
    _strokes = widget.initialStrokes
        .map(
          (s) => DrawingStroke(
            points: List.of(s.points),
            color: s.color,
            width: s.width,
          ),
        )
        .toList();
    if (_strokes.isNotEmpty) {
      _color = _strokes.last.color;
    }
    MediaImageLayout.fromFile(widget.imagePath, const Size(1, 1)).then((l) {
      if (l != null && mounted) setState(() => _imageSize = l.imageSize);
    });
  }

  void _undo() {
    if (_strokes.isEmpty) return;
    setState(() => _strokes.removeLast());
  }

  double _normalizedBrushWidth(MediaImageLayout layout) {
    return normalizeStrokeWidth(_brushDisplayWidth, layout.displayRect.width);
  }

  void _startStroke(Offset pos, MediaImageLayout layout) {
    final n = layout.normalizeTouch(pos);
    if (n == null) return;
    setState(() => _currentStroke = [n]);
  }

  void _extendStroke(Offset pos, MediaImageLayout layout) {
    if (_currentStroke.isEmpty) return;
    final n = layout.normalizeTouch(pos);
    if (n == null) return;
    setState(() => _currentStroke.add(n));
  }

  void _endStroke(MediaImageLayout layout) {
    if (_currentStroke.length < 2) {
      _currentStroke = [];
      return;
    }
    setState(() {
      _strokes.add(
        DrawingStroke(
          points: List.of(_currentStroke),
          color: _color,
          width: _normalizedBrushWidth(layout),
        ),
      );
      _currentStroke = [];
    });
  }

  MediaImageLayout? _layout(Size containerSize) {
    if (_imageSize == null) return null;
    return MediaImageLayout.contain(_imageSize!, containerSize);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: kEditorToolbarInsets.copyWith(bottom: 6),
              child: Row(
                children: [
                  EditorRoundButton(
                    icon: Icons.undo_rounded,
                    onPressed: _strokes.isEmpty ? null : _undo,
                  ),
                  const Spacer(),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final layout = _layout(constraints.biggest);
                  if (layout == null) {
                    return const Center(child: BirdLoader(size: 72));
                  }
                  final normWidth = _normalizedBrushWidth(layout);
                  return GestureDetector(
                    onPanStart: (d) => _startStroke(d.localPosition, layout),
                    onPanUpdate: (d) => _extendStroke(d.localPosition, layout),
                    onPanEnd: (_) => _endStroke(layout),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Center(
                          child: Image.file(
                            File(widget.imagePath),
                            key: ValueKey(widget.imagePath),
                            fit: BoxFit.contain,
                            width: constraints.maxWidth,
                            height: constraints.maxHeight,
                          ),
                        ),
                        CustomPaint(
                          painter: StrokePainter(
                            strokes: _strokes,
                            current: _currentStroke,
                            color: _color,
                            width: normWidth,
                            imageRect: layout.displayRect,
                          ),
                          size: constraints.biggest,
                        ),
                      ],
                    ),
                  );
                },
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
                      for (var i = 0; i < kDrawBrushDisplayWidths.length; i++) ...[
                        if (i > 0) const SizedBox(width: 14),
                        _BrushSizeButton(
                          displayWidth: kDrawBrushDisplayWidths[i],
                          color: _color,
                          selected:
                              _brushDisplayWidth == kDrawBrushDisplayWidths[i],
                          onTap: () => setState(
                            () => _brushDisplayWidth = kDrawBrushDisplayWidths[i],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      shrinkWrap: true,
                      itemCount: kDrawPalette.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, i) {
                        final c = kDrawPalette[i];
                        final selected = c == _color;
                        return GestureDetector(
                          onTap: () => setState(() => _color = c),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: c,
                              border: Border.all(
                                color: selected ? Colors.white : Colors.white24,
                                width: selected ? 2.5 : 1,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      EditorRoundButton(
                        icon: Icons.close_rounded,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      EditorRoundButton(
                        icon: Icons.check_rounded,
                        selected: true,
                        onPressed: () => Navigator.of(context).pop(_strokes),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _BrushSizeButton extends StatelessWidget {
  const _BrushSizeButton({
    required this.displayWidth,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final double displayWidth;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dot = displayWidth.clamp(4.0, 18.0);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: selected ? 0.18 : 0.08),
              border: Border.all(
                color: selected ? Colors.white : Colors.white24,
                width: selected ? 2 : 1,
              ),
            ),
            child: Center(
              child: Container(
                width: dot,
                height: dot,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: color.computeLuminance() > 0.85
                      ? Border.all(color: Colors.white24)
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
