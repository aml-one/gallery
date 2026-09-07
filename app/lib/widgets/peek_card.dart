import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:video_player/video_player.dart';

import '../models/media_item.dart';

Size fitPeekSize({required Size maxSize, required double aspectRatio}) {
  final ar = aspectRatio <= 0 ? 1.0 : aspectRatio;
  var width = maxSize.width;
  var height = width / ar;
  if (height > maxSize.height) {
    height = maxSize.height;
    width = height * ar;
  }
  return Size(width, height);
}

/// Fraction of screen width that maps to the full clip, so a short swipe
/// can reach either end without lifting (peek dismisses on lift).
const kPeekScrubSpanFactor = 0.7;

Duration peekScrubPosition({
  required Duration origin,
  required Duration duration,
  required double dx,
  required double trackWidth,
  double spanFactor = kPeekScrubSpanFactor,
}) {
  if (duration <= Duration.zero || trackWidth <= 0) return origin;
  final span = trackWidth * spanFactor;
  if (span <= 0) return origin;
  final nextMs =
      origin.inMilliseconds +
      (duration.inMilliseconds * (dx / span)).round();
  return Duration(milliseconds: nextMs.clamp(0, duration.inMilliseconds));
}

class PeekCard extends StatefulWidget {
  const PeekCard({
    super.key,
    required this.item,
    required this.scrubDx,
  });

  final GalleryItem item;
  final ValueListenable<double> scrubDx;

  @override
  State<PeekCard> createState() => _PeekCardState();
}

class _PeekCardState extends State<PeekCard> {
  File? _file;
  int _gen = 0;
  double? _playbackAspect;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant PeekCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _file = null;
      _playbackAspect = null;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final gen = ++_gen;
    final file = await widget.item.resolveFile();
    if (!mounted || gen != _gen) return;
    setState(() => _file = file);
  }

  void _onPlaybackAspect(double aspect) {
    if (aspect <= 0 || !mounted) return;
    final stored = widget.item.displayAspect;
    // Phone videos are often encoded landscape with a 90° flag. The player
    // may still report that encoded size; never flatten a tall card back
    // to landscape. Do adopt a portrait player size when MediaStore was wide.
    if (stored < 1 && aspect >= 1) return;
    final current = _playbackAspect ?? stored;
    if ((aspect - current).abs() / current < 0.04) return;
    setState(() => _playbackAspect = aspect);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final size = MediaQuery.sizeOf(context);
    final fitted = fitPeekSize(
      maxSize: Size(size.width - 40, size.height * 0.72),
      aspectRatio: _playbackAspect ?? item.displayAspect,
    );
    final file = _file;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: Colors.black,
              elevation: 24,
              shadowColor: Colors.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: fitted.width,
                height: fitted.height,
                child: file == null
                    ? const ColoredBox(color: Color(0xFF1A1430))
                    : item.isVideo
                    ? _PeekVideo(
                        file: file,
                        item: item,
                        scrubDx: widget.scrubDx,
                        onAspect: _onPlaybackAspect,
                      )
                    : Image.file(
                        file,
                        fit: BoxFit.contain,
                        alignment: Alignment.center,
                        filterQuality: FilterQuality.medium,
                        cacheWidth: (fitted.width *
                                MediaQuery.devicePixelRatioOf(context))
                            .round()
                            .clamp(240, 1440),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              item.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 16,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              DateFormat.yMMMd().add_jm().format(item.createdAt),
              style: const TextStyle(
                color: Color(0xE6FFFFFF),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PeekVideo extends StatefulWidget {
  const _PeekVideo({
    required this.file,
    required this.item,
    required this.scrubDx,
    required this.onAspect,
  });

  final File file;
  final GalleryItem item;
  final ValueListenable<double> scrubDx;
  final ValueChanged<double> onAspect;

  @override
  State<_PeekVideo> createState() => _PeekVideoState();
}

class _PeekVideoState extends State<_PeekVideo> {
  VideoPlayerController? _controller;
  Duration? _scrubOrigin;
  Duration? _scrubTarget;
  double _scrubAnchorDx = 0;
  double _lastScrubDx = 0;
  bool _scrubbing = false;
  int _scrubGen = 0;
  Timer? _settleTimer;
  DateTime? _lastSeekAt;

  @override
  void initState() {
    super.initState();
    widget.scrubDx.addListener(_onScrub);
    unawaited(_start());
  }

  @override
  void dispose() {
    _settleTimer?.cancel();
    widget.scrubDx.removeListener(_onScrub);
    final controller = _controller;
    _controller = null;
    controller?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final controller = VideoPlayerController.file(widget.file);
    await controller.initialize();
    if (!mounted) {
      await controller.dispose();
      return;
    }
    await controller.setLooping(true);
    await controller.setVolume(0);
    setState(() => _controller = controller);
    final aspect = controller.value.aspectRatio;
    if (aspect > 0) widget.onAspect(aspect);
    await controller.play();
  }

  void _onScrub() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final dx = widget.scrubDx.value;
    if (dx.abs() < 10 && !_scrubbing) return;
    if (_scrubbing && (dx - _lastScrubDx).abs() < 2) return;
    _lastScrubDx = dx;
    if (!_scrubbing) {
      _scrubbing = true;
      _scrubOrigin = controller.value.position;
      _scrubAnchorDx = dx;
      unawaited(controller.pause());
    }
    final origin = _scrubOrigin ?? controller.value.position;
    final next = peekScrubPosition(
      origin: origin,
      duration: controller.value.duration,
      dx: dx - _scrubAnchorDx,
      trackWidth: MediaQuery.sizeOf(context).width,
    );
    _scrubTarget = next;
    _seek(controller, next);
    final gen = ++_scrubGen;
    _settleTimer?.cancel();
    _settleTimer = Timer(const Duration(milliseconds: 180), () {
      unawaited(_resumeAfterScrub(gen));
    });
  }

  void _seek(VideoPlayerController controller, Duration next) {
    final now = DateTime.now();
    final last = _lastSeekAt;
    if (last != null && now.difference(last) < const Duration(milliseconds: 50)) {
      return;
    }
    _lastSeekAt = now;
    unawaited(controller.seekTo(next));
  }

  Future<void> _resumeAfterScrub(int gen) async {
    final controller = _controller;
    final target = _scrubTarget;
    if (!mounted || controller == null || gen != _scrubGen || target == null) {
      return;
    }
    await controller.seekTo(target);
    if (!mounted || gen != _scrubGen) return;
    _scrubbing = false;
    _scrubOrigin = null;
    await controller.play();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const ColoredBox(color: Color(0xFF1A1430));
    }
    final playback = controller.value;
    final videoSize = playback.size;
    final boxW = videoSize.width <= 0 ? 16.0 : videoSize.width;
    final boxH = videoSize.height <= 0 ? 9.0 : videoSize.height;
    return Stack(
      fit: StackFit.expand,
      children: [
        FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: boxW,
            height: boxH,
            child: VideoPlayer(controller),
          ),
        ),
        const Positioned(
          top: 12,
          right: 12,
          child: Icon(
            Icons.volume_off_rounded,
            color: Colors.white,
            size: 20,
          ),
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: 12,
          child: ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller,
            builder: (context, playback, _) {
              final total = playback.duration.inMilliseconds;
              final progress = total == 0
                  ? 0.0
                  : (playback.position.inMilliseconds / total).clamp(0.0, 1.0);
              return ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: const Color(0x55FFFFFF),
                  color: Colors.white,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
