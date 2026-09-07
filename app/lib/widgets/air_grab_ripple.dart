import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_shaders/flutter_shaders.dart';

import '../core/device_channel.dart';
import '../core/media_fit.dart';
import '../core/pond_snapshot.dart';
import '../models/media_item.dart';
import '../services/air_grab_session.dart';
import 'media_thumb.dart';

/// GPU pond: the grabbed photo shrinks to half (the picture only — not
/// letterbox bars), rings run off the screen, then the photo slides up
/// when the send starts.
class AirGrabRippleStage extends StatefulWidget {
  const AirGrabRippleStage({super.key});

  @override
  State<AirGrabRippleStage> createState() => _AirGrabRippleStageState();
}

class _AirGrabRippleStageState extends State<AirGrabRippleStage>
    with TickerProviderStateMixin {
  static const _shaderAsset = 'shaders/air_grab_ripple.frag';

  late final AnimationController _settle;
  late final AnimationController _lift;
  Ticker? _clock;
  var _seconds = 0.0;
  GalleryItem? _item;
  File? _file;
  var _visible = false;
  var _flipY = 0.0;

  AirGrabSession get _session => AirGrabSession.instance;

  bool get _holding => _session.hud == AirGrabHud.holding;

  bool get _active =>
      _holding || _session.hud == AirGrabHud.pick;

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 920),
    )..addListener(_tick);
    _lift = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    )..addListener(_tick);
    _session.addListener(_onSession);
    unawaited(ShaderBuilder.precacheShader(_shaderAsset));
    unawaited(_loadFlipY());
    _onSession();
  }

  Future<void> _loadFlipY() async {
    final maker = await DeviceChannel.manufacturer();
    if (!mounted) return;
    final next = pondSamplerFlipsY(maker) ? 1.0 : 0.0;
    if (next == _flipY) return;
    setState(() => _flipY = next);
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _clock?.dispose();
    _settle.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _startClock() {
    _clock ??= createTicker((elapsed) {
      _seconds = elapsed.inMilliseconds / 1000.0;
      if (mounted) setState(() {});
    });
    if (!(_clock?.isActive ?? false)) {
      _seconds = 0;
      _clock!.start();
    }
  }

  void _stopClock() {
    _clock?.stop();
    _clock?.dispose();
    _clock = null;
    _seconds = 0;
  }

  void _onSession() {
    if (!mounted) return;
    if (_active) {
      final next = _session.senderItems.isEmpty
          ? null
          : _session.senderItems.first;
      if (next != null && next.id != _item?.id) {
        _item = next;
        _file = _localFile(next);
        unawaited(_load(next));
      } else if (_item == null && next != null) {
        _item = next;
        _file = _localFile(next);
        unawaited(_load(next));
      }
      if (!_visible) {
        _visible = true;
        _startClock();
        _settle.forward(from: 0);
        setState(() {});
      }
    } else if (_visible) {
      _stopClock();
      _settle.value = 0;
      _lift.value = 0;
      setState(() {
        _visible = false;
        _item = null;
        _file = null;
      });
    }
  }

  File? _localFile(GalleryItem item) {
    final path = item.path;
    if (path != null && File(path).existsSync()) return File(path);
    return null;
  }

  Future<void> _load(GalleryItem item) async {
    final file = await item.resolveFile();
    if (!mounted || _item?.id != item.id) return;
    setState(() => _file = file);
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible || _item == null) return const IgnorePointer();
    final settle = Curves.easeOutCubic.transform(_settle.value);
    final lift = Curves.easeInCubic.transform(_lift.value);
    final scale = 1.0 - settle * 0.5;
    final tilt = -0.14 * settle;
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fitted = fitMediaContainSize(
            constraints.maxWidth,
            constraints.maxHeight,
            _item!.displayAspect,
          );
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final minX = w > 0 ? (w - fitted.width) / 2 / w : 0.0;
          final minY = h > 0 ? (h - fitted.height) / 2 / h : 0.0;
          final maxX = w > 0 ? minX + fitted.width / w : 1.0;
          final maxY = h > 0 ? minY + fitted.height / h : 1.0;
          return Stack(
            fit: StackFit.expand,
            children: [
              Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.00135)
                  ..rotateX(tilt),
                child: ShaderBuilder(
                  (context, shader, child) {
                    return AnimatedSampler(
                      (image, size, canvas) {
                        shader
                          ..setFloat(0, size.width)
                          ..setFloat(1, size.height)
                          ..setFloat(2, _seconds)
                          ..setFloat(3, scale)
                          ..setFloat(4, lift * 1.35)
                          ..setFloat(5, 0.55 + settle * 0.7)
                          ..setFloat(6, minX)
                          ..setFloat(7, minY)
                          ..setFloat(8, maxX)
                          ..setFloat(9, maxY)
                          ..setFloat(10, _flipY)
                          ..setImageSampler(0, image);
                        canvas.drawRect(
                          Offset.zero & size,
                          Paint()..shader = shader,
                        );
                      },
                      child: child ?? const SizedBox.expand(),
                    );
                  },
                  assetKey: _shaderAsset,
                  child: _PondPhoto(item: _item!, file: _file),
                ),
              ),
              CustomPaint(
                painter: _RingPainter(time: _seconds, amp: 0.4 + settle * 0.6),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PondPhoto extends StatelessWidget {
  const _PondPhoto({required this.item, required this.file});

  final GalleryItem item;
  final File? file;

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fitted = fitMediaContainSize(
            constraints.maxWidth,
            constraints.maxHeight,
            item.displayAspect,
          );
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final cache = (fitted.width * dpr).round().clamp(480, 1080);
          Widget photo;
          if (item.isVideo || file == null) {
            photo = MediaThumb(
              item: item,
              decodeWidth: cache,
              showVideoBadge: false,
              radius: 0,
            );
          } else {
            photo = Image.file(
              file!,
              width: fitted.width,
              height: fitted.height,
              cacheWidth: cache,
              fit: BoxFit.fill,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
            );
          }
          return Center(
            child: SizedBox(
              width: fitted.width,
              height: fitted.height,
              child: photo,
            ),
          );
        },
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.time, required this.amp});

  final double time;
  final double amp;

  @override
  void paint(Canvas canvas, Size size) {
    final origin = Offset(size.width / 2, size.height / 2);
    final maxR = math.sqrt(
          size.width * size.width + size.height * size.height,
        ) *
        0.72;
    for (var i = 0; i < 5; i++) {
      final t = time - i * 0.22;
      if (t <= 0) continue;
      final u = (t * 0.62).clamp(0.0, 1.45);
      final fade = (1.0 - (u / 1.45)).clamp(0.0, 1.0);
      if (fade <= 0) continue;
      final radius = u * maxR;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (2.4 - i * 0.25).clamp(1.0, 2.4)
        ..color = Color.fromRGBO(
          210,
          230,
          255,
          fade * amp * 0.55,
        );
      canvas.drawOval(
        Rect.fromCenter(
          center: origin,
          width: radius * 2,
          height: radius * 2 * 0.82,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.time != time || old.amp != amp;
}
