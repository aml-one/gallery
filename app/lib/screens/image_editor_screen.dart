import 'dart:io';

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import '../widgets/app_confirm_dialog.dart';
import '../widgets/drawing_overlay.dart';
import '../widgets/image_editor_chrome.dart';
import '../widgets/media_image_layout.dart';
import 'image_crop_screen.dart';
import 'image_draw_screen.dart';
import 'image_edit_io.dart';

class ImageEditorScreen extends StatefulWidget {
  const ImageEditorScreen({super.key, required this.path});

  final String path;

  @override
  State<ImageEditorScreen> createState() => _ImageEditorScreenState();
}

class _ImageEditorScreenState extends State<ImageEditorScreen> {
  late String _path;
  bool _busy = false;
  final _strokes = <DrawingStroke>[];
  Size? _imageSize;

  @override
  void initState() {
    super.initState();
    _path = widget.path;
    _loadImageSize();
  }

  Future<void> _loadImageSize() async {
    final size = await MediaImageLayout.sizeOfFile(_path);
    if (size == null || !mounted) return;
    setState(() => _imageSize = size);
  }

  Future<String> _flattenIfNeeded() async {
    if (_strokes.isEmpty) return _path;
    final baked = await ImageEditIo.bakeStrokes(_path, _strokes);
    if (mounted) {
      setState(() {
        _path = baked;
        _strokes.clear();
      });
    }
    return baked;
  }

  Future<void> _runTransform(img.Image Function(img.Image) map) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _flattenIfNeeded();
      final out = await ImageEditIo.transform(_path, map);
      if (out == null || !mounted) return;
      setState(() => _path = out);
      await _loadImageSize();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDraw() async {
    if (_busy) return;
    final strokes = await Navigator.of(context).push<List<DrawingStroke>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ImageDrawScreen(
          imagePath: _path,
          initialStrokes: _strokes,
        ),
      ),
    );
    if (strokes != null && mounted) {
      setState(() {
        _strokes
          ..clear()
          ..addAll(strokes);
      });
    }
  }

  Future<void> _openCrop() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final baked = await _flattenIfNeeded();
      if (!mounted) return;
      final cropped = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => ImageCropScreen(imagePath: baked),
        ),
      );
      if (cropped != null && mounted) {
        setState(() {
          _path = cropped;
          _strokes.clear();
          _imageSize = null;
        });
        await _loadImageSize();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openResize() async {
    if (_busy) return;
    Size? current = _imageSize;
    current ??= await MediaImageLayout.sizeOfFile(_path);
    if (current == null || !mounted) return;
    final next = await showDialog<Size>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      builder: (ctx) => _ResizeDialog(source: current!),
    );
    if (next == null || !mounted) return;
    final w = next.width.round().clamp(1, 8192);
    final h = next.height.round().clamp(1, 8192);
    if (w == current.width.round() && h == current.height.round()) return;
    await _runTransform(
      (image) => img.copyResize(image, width: w, height: h),
    );
  }

  Future<void> _saveCopy() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await _flattenIfNeeded();
      final ok = await ImageEditIo.saveCopyToLibrary(path);
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the photo')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
                        onPressed: _busy ? null : () => Navigator.pop(context),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: _busy ? null : _saveCopy,
                        child: const Text(
                          'Save copy',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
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
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          Center(
                            child: Image.file(
                              File(_path),
                              key: ValueKey(_path),
                              fit: BoxFit.contain,
                              width: constraints.maxWidth,
                              height: constraints.maxHeight,
                            ),
                          ),
                          if (_strokes.isNotEmpty)
                            CustomPaint(
                              painter: StrokePainter(
                                strokes: _strokes,
                                current: const [],
                                color: Colors.transparent,
                                width: 0,
                                imageRect: layout.displayRect,
                              ),
                              size: constraints.biggest,
                            ),
                        ],
                      );
                    },
                  ),
                ),
                Padding(
                  padding: kEditorToolbarInsets.copyWith(
                    bottom: kEditorToolbarInsets.bottom +
                        MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      EditorToolChip(
                        icon: Icons.crop_rounded,
                        label: 'Crop',
                        onTap: _busy ? null : _openCrop,
                      ),
                      EditorToolChip(
                        icon: Icons.brush_rounded,
                        label: 'Paint',
                        onTap: _busy ? null : _openDraw,
                      ),
                      EditorToolChip(
                        icon: Icons.photo_size_select_large_rounded,
                        label: 'Resize',
                        onTap: _busy ? null : _openResize,
                      ),
                      EditorToolChip(
                        icon: Icons.rotate_90_degrees_ccw_rounded,
                        label: 'Rotate',
                        onTap: _busy
                            ? null
                            : () => _runTransform(
                                (i) => img.copyRotate(i, angle: -90),
                              ),
                      ),
                      EditorToolChip(
                        icon: Icons.flip_rounded,
                        label: 'Flip',
                        onTap: _busy
                            ? null
                            : () => _runTransform(img.flipHorizontal),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_busy) const EditorBusyScrim(),
          ],
        ),
      ),
      ),
    );
  }
}

class _ResizeDialog extends StatefulWidget {
  const _ResizeDialog({required this.source});

  final Size source;

  @override
  State<_ResizeDialog> createState() => _ResizeDialogState();
}

class _ResizeDialogState extends State<_ResizeDialog> {
  late final TextEditingController _width;
  late final TextEditingController _height;
  var _lock = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _width = TextEditingController(
      text: widget.source.width.round().toString(),
    );
    _height = TextEditingController(
      text: widget.source.height.round().toString(),
    );
  }

  @override
  void dispose() {
    _width.dispose();
    _height.dispose();
    super.dispose();
  }

  double get _aspect {
    final h = widget.source.height;
    if (h <= 0) return 1;
    return widget.source.width / h;
  }

  void _applyPercent(double pct) {
    final w = (widget.source.width * pct).round().clamp(1, 8192);
    final h = (widget.source.height * pct).round().clamp(1, 8192);
    setState(() {
      _width.text = w.toString();
      _height.text = h.toString();
      _error = null;
    });
  }

  void _onWidthChanged(String raw) {
    if (!_lock) return;
    final w = int.tryParse(raw.trim());
    if (w == null || w <= 0) return;
    final h = (w / _aspect).round().clamp(1, 8192);
    _height.text = h.toString();
  }

  void _onHeightChanged(String raw) {
    if (!_lock) return;
    final h = int.tryParse(raw.trim());
    if (h == null || h <= 0) return;
    final w = (h * _aspect).round().clamp(1, 8192);
    _width.text = w.toString();
  }

  void _submit() {
    final w = int.tryParse(_width.text.trim());
    final h = int.tryParse(_height.text.trim());
    if (w == null || h == null || w < 1 || h < 1) {
      setState(() => _error = 'Enter a width and height of at least 1');
      return;
    }
    if (w > 8192 || h > 8192) {
      setState(() => _error = 'Keep each side at 8192 px or less');
      return;
    }
    Navigator.pop(context, Size(w.toDouble(), h.toDouble()));
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Resize',
      message:
          'Now ${widget.source.width.round()} × ${widget.source.height.round()}',
      icon: Icons.photo_size_select_large_rounded,
      accent: AmlTheme.sky,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (final pct in const [0.25, 0.5, 0.75, 1.0]) ...[
                if (pct != 0.25) const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _applyPercent(pct),
                    child: Text('${(pct * 100).round()}%'),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _width,
                  keyboardType: TextInputType.number,
                  onChanged: _onWidthChanged,
                  decoration: const InputDecoration(
                    labelText: 'Width',
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _height,
                  keyboardType: TextInputType.number,
                  onChanged: _onHeightChanged,
                  decoration: const InputDecoration(
                    labelText: 'Height',
                    counterText: '',
                  ),
                ),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _lock,
            onChanged: (v) => setState(() => _lock = v),
            title: const Text('Keep aspect ratio'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: const TextStyle(color: Color(0xFFE35D6A), fontSize: 13),
            ),
        ],
      ),
      actions: [
        AppDialogAction(
          label: 'Cancel',
          style: AppDialogActionStyle.cancel,
          onPressed: () => Navigator.pop(context),
        ),
        AppDialogAction(
          label: 'Resize',
          style: AppDialogActionStyle.primary,
          onPressed: _submit,
        ),
      ],
    );
  }
}
