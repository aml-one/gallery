import 'dart:async';
import 'dart:typed_data';

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

import '../models/media_item.dart';
import '../services/thumb_cache.dart';

class MediaThumb extends StatelessWidget {
  const MediaThumb({
    super.key,
    required this.item,
    required this.decodeWidth,
    this.selected = false,
    this.hero = false,
    this.vignette = false,
    this.showVideoBadge = true,
    this.loadIfMissing = true,
    this.radius,
  });

  final GalleryItem item;
  final int decodeWidth;
  final bool selected;
  final bool hero;
  final bool vignette;
  final bool showVideoBadge;
  final bool loadIfMissing;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final curve = BorderRadius.circular(radius ?? (hero ? 22 : 3));
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.hasBoundedWidth && constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : decodeWidth.toDouble();
        final overlay = ThumbOverlayMetrics.forSide(side);
        final pixels = ThumbCache.decodeWidthFor(
          side,
          MediaQuery.devicePixelRatioOf(context),
          video: item.isVideo,
        );
        return ClipRRect(
          borderRadius: curve,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: AmlTheme.pastels[4],
                child: _ThumbPixels(
                  item: item,
                  decodeWidth: pixels,
                  loadIfMissing: loadIfMissing,
                ),
              ),
              if (vignette)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0x99000000)],
                      stops: [0.45, 1],
                    ),
                  ),
                ),
              if (showVideoBadge && item.isVideo)
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Padding(
                    padding: EdgeInsets.all(overlay.inset),
                    child: _VideoChip(
                      duration: item.duration,
                      overlay: overlay,
                    ),
                  ),
                ),
              if (item.isFavorite)
                Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: EdgeInsets.all(overlay.inset),
                    child: _GlassChip(
                      overlay: overlay,
                      child: Icon(
                        Icons.favorite_rounded,
                        size: overlay.heartSize,
                        color: const Color(0xFFFF6B81),
                      ),
                    ),
                  ),
                ),
              if (selected) ...[
                const ColoredBox(color: Color(0x33000000)),
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: curve,
                    border: Border.all(
                      color: Colors.white,
                      width: overlay.borderWidth,
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomRight,
                  child: Padding(
                    padding: EdgeInsets.all(overlay.inset),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AmlTheme.sky.withValues(alpha: 0.4),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(1),
                        child: Icon(
                          Icons.check_circle_rounded,
                          color: AmlTheme.sky,
                          size: overlay.checkSize,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ThumbPixels extends StatefulWidget {
  const _ThumbPixels({
    required this.item,
    required this.decodeWidth,
    required this.loadIfMissing,
  });

  final GalleryItem item;
  final int decodeWidth;
  final bool loadIfMissing;

  @override
  State<_ThumbPixels> createState() => _ThumbPixelsState();
}

class _ThumbPixelsState extends State<_ThumbPixels> {
  Uint8List? _bytes;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _resolve(fromInit: true);
  }

  @override
  void didUpdateWidget(covariant _ThumbPixels oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.decodeWidth != widget.decodeWidth) {
      _resolve();
      return;
    }
    if (_bytes == null) _resolve();
  }

  void _resolve({bool fromInit = false}) {
    final cached = ThumbCache.instance.peek(widget.item.id, widget.decodeWidth);
    if (cached != null) {
      if (fromInit) {
        _bytes = cached;
      } else if (!identical(_bytes, cached)) {
        setState(() => _bytes = cached);
      }
    }
    final exact = ThumbCache.instance.peek(
      widget.item.id,
      widget.decodeWidth,
      allowSmaller: false,
    );
    if (exact != null) return;
    if (!widget.loadIfMissing) return;
    final gen = ++_gen;
    if (cached == null) {
      if (fromInit) {
        _bytes = null;
      } else if (_bytes != null) {
        setState(() => _bytes = null);
      }
    }
    unawaited(_fill(gen, widget.decodeWidth));
  }

  Future<void> _fill(int gen, int want) async {
    if (want > ThumbCache.sourceMax && _bytes == null) {
      final mini = await ThumbCache.instance.load(
        widget.item,
        ThumbCache.sourceMax,
        priority: true,
      );
      if (!mounted || gen != _gen) return;
      if (mini != null && _bytes == null) {
        setState(() => _bytes = mini);
      }
    }
    final bytes = await ThumbCache.instance.load(
      widget.item,
      want,
      priority: true,
    );
    if (!mounted || gen != _gen || bytes == null) return;
    setState(() => _bytes = bytes);
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return const SizedBox.expand();
    return Image.memory(
      bytes,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      cacheWidth: ThumbCache.bucket(widget.decodeWidth),
      errorBuilder: (context, error, stack) => const SizedBox.expand(),
    );
  }
}

/// Overlay sizes that follow the on-screen cell, not the decode bucket.
class ThumbOverlayMetrics {
  const ThumbOverlayMetrics({
    required this.inset,
    required this.chipHPad,
    required this.chipVPad,
    required this.chipRadius,
    required this.iconSize,
    required this.fontSize,
    required this.heartSize,
    required this.checkSize,
    required this.gap,
    required this.borderWidth,
  });

  final double inset;
  final double chipHPad;
  final double chipVPad;
  final double chipRadius;
  final double iconSize;
  final double fontSize;
  final double heartSize;
  final double checkSize;
  final double gap;
  final double borderWidth;

  static ThumbOverlayMetrics forSide(double side) {
    if (side >= 140) {
      return const ThumbOverlayMetrics(
        inset: 7,
        chipHPad: 7,
        chipVPad: 4,
        chipRadius: 11,
        iconSize: 15,
        fontSize: 11,
        heartSize: 13,
        checkSize: 22,
        gap: 2,
        borderWidth: 2.4,
      );
    }
    if (side >= 95) {
      return const ThumbOverlayMetrics(
        inset: 4,
        chipHPad: 5,
        chipVPad: 2,
        chipRadius: 8,
        iconSize: 11,
        fontSize: 9,
        heartSize: 10,
        checkSize: 16,
        gap: 1,
        borderWidth: 1.6,
      );
    }
    return const ThumbOverlayMetrics(
      inset: 2,
      chipHPad: 3.5,
      chipVPad: 1.5,
      chipRadius: 6,
      iconSize: 9,
      fontSize: 8,
      heartSize: 8,
      checkSize: 14,
      gap: 1,
      borderWidth: 1.2,
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.overlay, required this.child});

  final ThumbOverlayMetrics overlay;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(overlay.chipRadius),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: overlay.chipHPad,
          vertical: overlay.chipVPad,
        ),
        child: child,
      ),
    );
  }
}

class _VideoChip extends StatelessWidget {
  const _VideoChip({required this.overlay, this.duration});

  final ThumbOverlayMetrics overlay;
  final Duration? duration;

  @override
  Widget build(BuildContext context) {
    final label = _format(duration);
    return _GlassChip(
      overlay: overlay,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.play_arrow_rounded,
            size: overlay.iconSize,
            color: Colors.white,
          ),
          if (label != null) ...[
            SizedBox(width: overlay.gap),
            Text(
              label,
              style: TextStyle(
                color: Colors.white,
                fontSize: overlay.fontSize,
                fontWeight: FontWeight.w700,
                height: 1,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String? _format(Duration? duration) {
    if (duration == null || duration == Duration.zero) return null;
    final m = duration.inMinutes;
    final s = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
