import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:video_player/video_player.dart';

import '../core/media_fit.dart';
import '../core/video_editor_support.dart';
import '../models/media_item.dart';
import '../services/air_grab_session.dart';
import '../services/share_service.dart';
import '../widgets/air_grab_overlay.dart';
import '../services/thumb_cache.dart';
import '../services/trash_service.dart';
import '../services/favorite_store.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/drop_share.dart';
import '../widgets/media_thumb.dart';
import '../widgets/messageme_mark.dart';
import '../widgets/onedrop_mark.dart';
import 'image_editor_screen.dart';
import 'info_screen.dart';
import 'video_editor_screen.dart';

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({
    super.key,
    required this.items,
    required this.initialIndex,
  });

  final List<GalleryItem> items;
  final int initialIndex;

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  static const _dismissArmPx = 80.0;
  static const _imageControlsHideDelay = Duration(milliseconds: 2500);
  static const _actionBarBody = 68.0;

  late final PageController _pages;
  late List<GalleryItem> _items;
  late int _index;
  double _dragOffset = 0;
  double _dismissAccum = 0;
  bool _dismissEngaged = false;
  bool _pageZoomed = false;
  bool _pageVideoScrubbing = false;
  bool _pinchActive = false;
  bool _videoControlsVisible = true;
  bool _imageControlsVisible = true;
  bool _closing = false;
  bool _messageMe = false;
  bool _didDelete = false;
  bool _didFavorite = false;
  bool _routeCovered = false;
  Timer? _imageControlsHideTimer;

  GalleryItem get _item => _items[_index];

  bool get _currentIsVideo => _item.isVideo;

  bool get _chromeVisible {
    if (_pageZoomed) return false;
    return _currentIsVideo ? _videoControlsVisible : _imageControlsVisible;
  }

  @override
  void initState() {
    super.initState();
    _items = List<GalleryItem>.of(widget.items);
    _index = widget.initialIndex.clamp(0, _items.length - 1);
    _pages = PageController(initialPage: _index);
    unawaited(_probeMessageMe());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_currentIsVideo) _scheduleImageControlsHide();
      unawaited(AirGrabSession.instance.armSender('viewer', [_item]));
    });
  }

  Future<void> _probeMessageMe() async {
    final installed = await ShareService.messageMeInstalled;
    if (!mounted) return;
    setState(() => _messageMe = installed);
  }

  @override
  void dispose() {
    unawaited(AirGrabSession.instance.disarmSender('viewer'));
    _imageControlsHideTimer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _scheduleImageControlsHide() {
    _imageControlsHideTimer?.cancel();
    if (!_imageControlsVisible || _pageZoomed || _currentIsVideo) return;
    _imageControlsHideTimer = Timer(_imageControlsHideDelay, () {
      if (!mounted || !_imageControlsVisible || _pageZoomed || _currentIsVideo) {
        return;
      }
      setState(() => _imageControlsVisible = false);
    });
  }

  void _applyImageControlsVisible(bool visible, {required bool scheduleHide}) {
    _imageControlsHideTimer?.cancel();
    if (_imageControlsVisible != visible) {
      setState(() => _imageControlsVisible = visible);
    }
    if (visible && scheduleHide) _scheduleImageControlsHide();
  }

  void _onImageSurfaceTap() {
    if (_pageZoomed) return;
    if (_imageControlsVisible) {
      _applyImageControlsVisible(false, scheduleHide: false);
      return;
    }
    _applyImageControlsVisible(true, scheduleHide: true);
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.of(context).pop(_didDelete || _didFavorite);
  }

  void _onZoomChanged(bool zoomed) {
    if (_pageZoomed == zoomed) return;
    setState(() => _pageZoomed = zoomed);
    if (zoomed) {
      _imageControlsHideTimer?.cancel();
    } else if (!_currentIsVideo) {
      _applyImageControlsVisible(true, scheduleHide: true);
    }
  }

  void _onVideoScrubbingChanged(bool scrubbing) {
    if (_pageVideoScrubbing == scrubbing) return;
    setState(() => _pageVideoScrubbing = scrubbing);
  }

  void _onPinchActiveChanged(bool active) {
    if (_pinchActive == active) return;
    setState(() => _pinchActive = active);
  }

  void _onDismissDrag(double delta) {
    if (_pageZoomed || _pinchActive) return;
    if (!_dismissEngaged) {
      _dismissAccum += delta;
      if (_dismissAccum.abs() >= _dismissArmPx) {
        _dismissEngaged = true;
        final sign = _dismissAccum.sign;
        final past = _dismissAccum - sign * _dismissArmPx;
        setState(() => _dragOffset = past);
      }
      return;
    }
    setState(() => _dragOffset += delta);
  }

  void _onDismissEnd() {
    if (_pageZoomed || _pinchActive) {
      _dismissEngaged = false;
      _dismissAccum = 0;
      return;
    }
    if (!_dismissEngaged) {
      _dismissAccum = 0;
      return;
    }
    _dismissEngaged = false;
    _dismissAccum = 0;
    final threshold = MediaQuery.sizeOf(context).height * 0.17;
    if (_dragOffset.abs() >= threshold) {
      _close();
      return;
    }
    setState(() => _dragOffset = 0);
  }

  void _onPageChanged(int i) {
    _imageControlsHideTimer?.cancel();
    setState(() {
      _index = i;
      _pageZoomed = false;
      _pageVideoScrubbing = false;
      _pinchActive = false;
      _dragOffset = 0;
      _dismissAccum = 0;
      _dismissEngaged = false;
      _videoControlsVisible = true;
      _imageControlsVisible = true;
    });
    if (!_items[i].isVideo) _scheduleImageControlsHide();
    unawaited(AirGrabSession.instance.armSender('viewer', [_items[i]]));
  }

  String _middleLabel() {
    final time = DateFormat.jm().format(_item.createdAt.toLocal());
    return '${_index + 1} / ${_items.length} · $time';
  }

  void _keepChrome() {
    if (_currentIsVideo) return;
    _applyImageControlsVisible(true, scheduleHide: true);
  }

  double _actionBarInset(BuildContext context) {
    if (!_chromeVisible) return 0;
    return MediaQuery.paddingOf(context).bottom + _actionBarBody;
  }

  Future<void> _toggleFavorite() async {
    _keepChrome();
    final item = _item;
    final next = !item.isFavorite;
    await FavoriteStore.set(item, loved: next);
    if (!mounted) return;
    _didFavorite = true;
    final index = _items.indexWhere((entry) => entry.id == item.id);
    if (index < 0) return;
    setState(() {
      _items[index] = _items[index].copyWith(isFavorite: next);
    });
  }

  Future<void> _share() => ShareService.shareSheet([_item]);

  Future<void> _runBusy(String label, Future<void> Function() work) async {
    showAppDialog<void>(
      context: context,
      barrierDismissible: false,
      title: label,
      icon: Icons.hourglass_top_rounded,
      content: const Center(child: BirdLoader(size: 48)),
      actions: const [],
    );
    try {
      await work();
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
      return;
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
  }

  Future<void> _shareMessageMe() async {
    _keepChrome();
    await _runBusy(
      'Sending to MessageMe',
      () => ShareService.shareFilesToMessageMe([_item]),
    );
  }

  Future<void> _dropSend() async {
    _keepChrome();
    if (!await ensureDropDisplayName(context)) return;
    if (!mounted) return;
    final chosen = await showDropPeerSheet(context, items: [_item]);
    if (chosen == null || !mounted) return;
    await showDropSendDialog(context, peer: chosen, items: [_item]);
  }

  Future<void> _delete() async {
    _keepChrome();
    final kind = _item.isVideo ? 'video' : 'photo';
    final ok = await showAppConfirmDialog(
      context: context,
      title: 'Delete this $kind?',
      message: 'It will move to Recently deleted on this phone, and stay there for 30 days.',
      icon: Icons.delete_rounded,
      confirmLabel: 'Delete',
      destructive: true,
      fromBottom: true,
    );
    if (ok != true || !mounted) return;
    await TrashService.move(_item);
    if (!mounted) return;
    _didDelete = true;
    if (_items.length == 1) {
      unawaited(AirGrabSession.instance.disarmSender('viewer'));
      _close();
      return;
    }
    setState(() {
      _items.removeAt(_index);
      if (_index >= _items.length) _index = _items.length - 1;
      _pageZoomed = false;
      _pageVideoScrubbing = false;
      _pinchActive = false;
      _videoControlsVisible = true;
      _imageControlsVisible = true;
    });
    unawaited(AirGrabSession.instance.armSender('viewer', [_item]));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients) return;
      _pages.jumpToPage(_index);
    });
    if (!_currentIsVideo) _scheduleImageControlsHide();
  }

  Future<void> _coverThen(Future<void> Function() open) async {
    setState(() => _routeCovered = true);
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    try {
      await open();
    } finally {
      if (mounted) setState(() => _routeCovered = false);
    }
  }

  Future<void> _info() async {
    await _coverThen(() {
      return Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => InfoScreen(item: _item)),
      );
    });
  }

  Future<void> _edit() async {
    await _coverThen(() async {
      final file = await _item.resolveFile();
      if (file == null || !mounted) return;
      if (_item.isVideo) {
        final ok = await resolveVideoEditorSupported();
        if (!mounted) return;
        if (!ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Full video editor needs Android 12 or newer.'),
            ),
          );
          return;
        }
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => VideoEditorScreen(path: file.path),
          ),
        );
        return;
      }
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => ImageEditorScreen(path: file.path),
        ),
      );
      if (saved == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved to Recents')),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final dragOpacity = (1 - (_dragOffset.abs() / screenHeight) * 0.65).clamp(
      0.35,
      1.0,
    );
    final lockPaging = _pageZoomed || _pageVideoScrubbing || _pinchActive;

    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _close();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.black.withValues(alpha: dragOpacity),
        body: Stack(
          children: [
            Transform.translate(
              offset: Offset(0, _dragOffset),
              child: Opacity(
                opacity: dragOpacity,
                child: PageView.builder(
                  controller: _pages,
                  physics: lockPaging
                      ? const NeverScrollableScrollPhysics()
                      : const PageScrollPhysics(),
                  itemCount: _items.length,
                  onPageChanged: _onPageChanged,
                  itemBuilder: (context, i) {
                    final entry = _items[i];
                    if (entry.isVideo) {
                      return _VideoPage(
                        key: ValueKey('video-${entry.id}-$i'),
                        item: entry,
                        active: i == _index && !_routeCovered,
                        covered: _routeCovered && i == _index,
                        actionsInset: i == _index ? _actionBarInset(context) : 0,
                        onDismissDrag: _onDismissDrag,
                        onDismissEnd: _onDismissEnd,
                        onScrubbingChanged: _onVideoScrubbingChanged,
                        onControlsVisibilityChanged: i == _index
                            ? (visible) {
                                if (_videoControlsVisible == visible) return;
                                setState(() => _videoControlsVisible = visible);
                              }
                            : null,
                      );
                    }
                    return _ImagePage(
                      key: ValueKey('image-${entry.id}-$i'),
                      item: entry,
                      active: i == _index,
                      onZoomChanged: _onZoomChanged,
                      onPinchActiveChanged: _onPinchActiveChanged,
                      onDismissDrag: _onDismissDrag,
                      onDismissEnd: _onDismissEnd,
                      onToggleControls: i == _index ? _onImageSurfaceTap : null,
                    );
                  },
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedOpacity(
                opacity: _chromeVisible ? dragOpacity : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: !_chromeVisible,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.72),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: SizedBox(
                        height: kToolbarHeight,
                        child: IconTheme(
                          data: const IconThemeData(color: Colors.white),
                          child: NavigationToolbar(
                            leading: IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: _close,
                            ),
                            middle: Text(
                              _middleLabel(),
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Info',
                                  icon: const Icon(Icons.info_outline_rounded),
                                  onPressed: _info,
                                ),
                                IconButton(
                                  tooltip: 'Share',
                                  icon: const Icon(Icons.share_rounded),
                                  onPressed: _share,
                                ),
                                IconButton(
                                  tooltip: 'Edit',
                                  icon: const Icon(Icons.tune_rounded),
                                  onPressed: _edit,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedOpacity(
                opacity: _chromeVisible ? dragOpacity : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: !_chromeVisible,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.78),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: SizedBox(
                        height: _actionBarBody,
                        child: Row(
                          children: [
                            _ViewerAction(
                              icon: _item.isFavorite
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              label: _item.isFavorite ? 'Loved' : 'Love',
                              loved: _item.isFavorite,
                              onTap: _toggleFavorite,
                            ),
                            if (_messageMe)
                              _ViewerAction(
                                iconWidget: const MessageMeGlyph(size: 22),
                                label: 'MessageMe',
                                onTap: _shareMessageMe,
                              )
                            else
                              _ViewerAction(
                                icon: Icons.share_rounded,
                                label: 'Share',
                                onTap: _share,
                              ),
                            _ViewerAction(
                              iconWidget: const OneDropGlyph(
                                size: 24,
                                color: Colors.white,
                              ),
                              label: 'One Drop',
                              onTap: _dropSend,
                            ),
                            _ViewerAction(
                              icon: Icons.delete_rounded,
                              label: 'Delete',
                              danger: true,
                              onTap: _delete,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const Positioned.fill(child: AirGrabOverlay()),
          ],
        ),
      ),
    ),
    );
  }
}

class _ViewerAction extends StatelessWidget {
  const _ViewerAction({
    this.icon,
    this.iconWidget,
    required this.label,
    required this.onTap,
    this.danger = false,
    this.loved = false,
  }) : assert(icon != null || iconWidget != null);

  final IconData? icon;
  final Widget? iconWidget;
  final String label;
  final VoidCallback onTap;
  final bool danger;
  final bool loved;

  @override
  Widget build(BuildContext context) {
    final color = danger
        ? const Color(0xFFFF8A80)
        : loved
        ? const Color(0xFFFF6B81)
        : Colors.white;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              iconWidget ?? Icon(icon!, color: color, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImagePage extends StatefulWidget {
  const _ImagePage({
    super.key,
    required this.item,
    this.active = false,
    this.onZoomChanged,
    this.onPinchActiveChanged,
    this.onDismissDrag,
    this.onDismissEnd,
    this.onToggleControls,
  });

  final GalleryItem item;
  final bool active;
  final ValueChanged<bool>? onZoomChanged;
  final ValueChanged<bool>? onPinchActiveChanged;
  final ValueChanged<double>? onDismissDrag;
  final VoidCallback? onDismissEnd;
  final VoidCallback? onToggleControls;

  @override
  State<_ImagePage> createState() => _ImagePageState();
}

class _ImagePageState extends State<_ImagePage>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  static const _minZoom = 1.0;
  static const _maxZoom = 4.0;
  static const _doubleTapZoom = 2.5;

  final TransformationController _transform = TransformationController();
  late final AnimationController _zoomAnim;
  Animation<Matrix4>? _zoomAnimation;
  Offset? _doubleTapPosition;
  bool _zoomed = false;
  int _pointers = 0;
  Rect _imageRect = Rect.zero;
  Uint8List? _bytes;
  var _failed = false;
  var _sharp = false;
  var _sharpRequested = false;

  @override
  bool get wantKeepAlive => _bytes != null;

  @override
  void initState() {
    super.initState();
    _zoomAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _transform.addListener(_onTransform);
    final cache = ThumbCache.instance;
    final exactSharp = cache.peek(
      widget.item.id,
      ThumbCache.viewerSharpWidth,
      allowSmaller: false,
    );
    _bytes = exactSharp ??
        cache.peek(
          widget.item.id,
          ThumbCache.viewerSharpWidth,
          allowSmaller: true,
        );
    _sharp = exactSharp != null;
    unawaited(_load(sharp: widget.active));
  }

  @override
  void didUpdateWidget(covariant _ImagePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      unawaited(_load(sharp: true));
    }
  }

  Future<void> _load({required bool sharp}) async {
    final cache = ThumbCache.instance;
    final item = widget.item;
    if (cache.peek(item.id, ThumbCache.viewerFastWidth, allowSmaller: false) ==
        null) {
      final fast = await cache.load(
        item,
        ThumbCache.viewerFastWidth,
        priority: true,
      );
      if (!mounted) return;
      if (fast != null &&
          cache.peek(item.id, ThumbCache.viewerSharpWidth, allowSmaller: false) ==
              null) {
        setState(() {
          _bytes = fast;
          _failed = false;
          _sharp = false;
        });
        updateKeepAlive();
      }
    }
    if (!sharp) return;
    if (_sharpRequested &&
        cache.peek(item.id, ThumbCache.viewerSharpWidth, allowSmaller: false) !=
            null) {
      return;
    }
    _sharpRequested = true;
    final full = await cache.load(
      item,
      ThumbCache.viewerSharpWidth,
      priority: true,
    );
    if (!mounted) return;
    setState(() {
      if (full != null) {
        _bytes = full;
        _sharp = true;
      }
      _failed = _bytes == null;
    });
    updateKeepAlive();
  }

  @override
  void dispose() {
    widget.onPinchActiveChanged?.call(false);
    _stopZoomAnimation();
    _zoomAnim.dispose();
    _transform.removeListener(_onTransform);
    _transform.dispose();
    super.dispose();
  }

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
    widget.onZoomChanged?.call(zoomed);
  }

  void _onPointerDown(PointerDownEvent event) {
    _stopZoomAnimation();
    _pointers++;
    if (_pointers >= 2) {
      widget.onPinchActiveChanged?.call(true);
      setState(() {});
    }
  }

  void _onPointerUp(PointerEvent event) {
    final wasMulti = _pointers >= 2;
    _pointers = math.max(0, _pointers - 1);
    if (_pointers < 2) {
      widget.onPinchActiveChanged?.call(false);
      if (wasMulti) setState(() {});
    }
  }

  Matrix4 _clampMatrix(Matrix4 m) {
    if (_imageRect.isEmpty) return m;
    final scale = m.getMaxScaleOnAxis();
    final w = _imageRect.width;
    final h = _imageRect.height;
    final tx = m.storage[12];
    final ty = m.storage[13];
    final clampedTx = tx.clamp(math.min(w * (1 - scale), 0.0), 0.0).toDouble();
    final clampedTy = ty.clamp(math.min(h * (1 - scale), 0.0), 0.0).toDouble();
    return m.clone()..setTranslationRaw(clampedTx, clampedTy, 0);
  }

  Matrix4 _focalZoomMatrix(Matrix4 matrix, Offset viewerFocal, double scaleChange) {
    final currentScale = matrix.getMaxScaleOnAxis();
    final targetScale = (currentScale * scaleChange).clamp(_minZoom, _maxZoom);
    final applied = targetScale / currentScale;
    final focalScene = _transform.toScene(viewerFocal);
    final next = matrix.clone()
      ..translateByDouble(focalScene.dx, focalScene.dy, 0, 1)
      ..scaleByDouble(applied, applied, 1, 1)
      ..translateByDouble(-focalScene.dx, -focalScene.dy, 0, 1);
    return _clampMatrix(next);
  }

  Offset _clampFocal(Offset viewportFocal) {
    if (_imageRect.isEmpty) return viewportFocal;
    return Offset(
      viewportFocal.dx.clamp(_imageRect.left, _imageRect.right),
      viewportFocal.dy.clamp(_imageRect.top, _imageRect.bottom),
    );
  }

  void _handleDoubleTap() {
    if (_imageRect.isEmpty) return;
    if (_transform.value.getMaxScaleOnAxis() > 1.01) {
      _animateZoomTo(Matrix4.identity());
      return;
    }
    final pos = _doubleTapPosition;
    if (pos == null) return;
    final focal = _clampFocal(pos) - _imageRect.topLeft;
    final current = _transform.value.getMaxScaleOnAxis();
    _animateZoomTo(
      _focalZoomMatrix(_transform.value, focal, _doubleTapZoom / current),
    );
  }

  void _animateZoomTo(Matrix4 target) {
    _stopZoomAnimation();
    _zoomAnimation = Matrix4Tween(begin: _transform.value, end: target).animate(
      CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic),
    );
    _zoomAnimation!.addListener(_onZoomTick);
    _zoomAnim.forward(from: 0);
  }

  void _onZoomTick() {
    final anim = _zoomAnimation;
    if (anim == null) return;
    _transform.value = anim.value;
  }

  void _stopZoomAnimation() {
    if (_zoomAnim.isAnimating) _zoomAnim.stop();
    final anim = _zoomAnimation;
    if (anim != null) {
      anim.removeListener(_onZoomTick);
      _zoomAnimation = null;
    }
  }

  double get _aspect {
    final w = widget.item.width;
    final h = widget.item.height;
    if (w != null && h != null && w > 0 && h > 0) return w / h;
    return 3 / 4;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_failed) {
      return _DismissLayer(
        onDismissDrag: widget.onDismissDrag,
        onDismissEnd: widget.onDismissEnd,
        child: const Center(
          child: Icon(Icons.broken_image_rounded, color: Colors.white, size: 64),
        ),
      );
    }
    if (_bytes == null) {
      return _DismissLayer(
        onDismissDrag: widget.onDismissDrag,
        onDismissEnd: widget.onDismissEnd,
        child: const Center(child: BirdLoader(size: 64)),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        final fitted = fitMediaContainSize(maxW, maxH, _aspect);
        _imageRect = Rect.fromLTWH(
          (maxW - fitted.width) / 2,
          (maxH - fitted.height) / 2,
          fitted.width,
          fitted.height,
        );
        final canDismiss = !_zoomed && _pointers < 2;

        return Listener(
          onPointerDown: _onPointerDown,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerUp,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _zoomed ? null : widget.onToggleControls,
            onDoubleTapDown: (details) =>
                _doubleTapPosition = details.localPosition,
            onDoubleTap: _handleDoubleTap,
            onVerticalDragUpdate: canDismiss
                ? (details) => widget.onDismissDrag?.call(details.delta.dy)
                : null,
            onVerticalDragEnd: canDismiss
                ? (_) => widget.onDismissEnd?.call()
                : null,
            child: Center(
              child: SizedBox(
                width: fitted.width,
                height: fitted.height,
                child: InteractiveViewer(
                  transformationController: _transform,
                  boundaryMargin: EdgeInsets.zero,
                  panEnabled: _zoomed,
                  minScale: _minZoom,
                  maxScale: _maxZoom,
                  clipBehavior: Clip.none,
                  child: ClipRect(
                    child: Image.memory(
                      _bytes!,
                      width: fitted.width,
                      height: fitted.height,
                      fit: _sharp ? BoxFit.fill : BoxFit.cover,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(
                          Icons.broken_image_rounded,
                          color: Colors.white,
                          size: 64,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VideoPage extends StatefulWidget {
  const _VideoPage({
    super.key,
    required this.item,
    required this.active,
    this.covered = false,
    this.actionsInset = 0,
    this.onDismissDrag,
    this.onDismissEnd,
    this.onScrubbingChanged,
    this.onControlsVisibilityChanged,
  });

  final GalleryItem item;
  final bool active;
  final bool covered;
  final double actionsInset;
  final ValueChanged<double>? onDismissDrag;
  final VoidCallback? onDismissEnd;
  final ValueChanged<bool>? onScrubbingChanged;
  final ValueChanged<bool>? onControlsVisibilityChanged;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  static const _controlsHideDelay = Duration(milliseconds: 2500);

  VideoPlayerController? _controller;
  double _loadProgress = 0.08;
  bool _failed = false;
  bool _muted = true;
  bool _controlsVisible = true;
  bool _wasPlayingBeforeScrub = false;
  bool _scrubbing = false;
  bool _resumeAfterCover = false;
  Timer? _hideTimer;
  Timer? _progressTimer;
  DateTime? _loadStartedAt;

  @override
  void initState() {
    super.initState();
    if (widget.active) unawaited(_start());
  }

  @override
  void didUpdateWidget(covariant _VideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      if (_controller == null) {
        unawaited(_start());
      } else if (_resumeAfterCover) {
        _resumeAfterCover = false;
        unawaited(_controller!.play());
      }
    } else if (!widget.active && oldWidget.active) {
      final playing = _controller?.value.isPlaying ?? false;
      if (widget.covered) _resumeAfterCover = playing;
      _controller?.pause();
    }
  }

  void _beginProgress() {
    _progressTimer?.cancel();
    _loadStartedAt = DateTime.now();
    _loadProgress = 0.08;
    _progressTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (!mounted || _controller != null) return;
      final started = _loadStartedAt;
      if (started == null) return;
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      final t = 1 - math.exp(-elapsed / 1600);
      final next = 0.08 + 0.80 * t;
      if ((next - _loadProgress).abs() < 0.012) return;
      setState(() => _loadProgress = next);
    });
  }

  void _stopProgress({bool complete = false}) {
    _progressTimer?.cancel();
    _progressTimer = null;
    if (complete && mounted) _loadProgress = 1;
  }

  Future<VideoPlayerController?> _openPlayer() async {
    final local = widget.item.path;
    if (local != null && File(local).existsSync()) {
      return VideoPlayerController.file(File(local));
    }
    final url = await widget.item.playbackUrl();
    if (url != null && url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri != null) {
        if (uri.scheme == 'content' && Platform.isAndroid) {
          return VideoPlayerController.contentUri(uri);
        }
        if (uri.scheme == 'file') {
          return VideoPlayerController.file(File.fromUri(uri));
        }
      }
    }
    final file = await widget.item.resolveFile();
    if (file == null) return null;
    return VideoPlayerController.file(file);
  }

  Future<void> _start() async {
    _failed = false;
    _beginProgress();
    if (ThumbCache.instance.peek(widget.item.id, ThumbCache.gridWidth) ==
        null) {
      await ThumbCache.instance.load(
        widget.item,
        ThumbCache.gridWidth,
        priority: true,
      );
      if (!mounted) return;
      setState(() {});
    }
    VideoPlayerController? controller;
    try {
      controller = await _openPlayer();
      if (controller == null || !mounted) {
        _stopProgress();
        if (mounted) setState(() => _failed = true);
        await controller?.dispose();
        return;
      }
      await controller.initialize();
      if (!mounted) {
        _stopProgress();
        await controller.dispose();
        return;
      }
      await controller.setLooping(false);
      await controller.setVolume(0);
      controller.addListener(_onTick);
      _stopProgress(complete: true);
      setState(() => _controller = controller);
      widget.onControlsVisibilityChanged?.call(true);
      if (widget.active) await controller.play();
      if (mounted) _applyControlsVisible(true, scheduleHide: widget.active);
    } catch (_) {
      _stopProgress();
      await controller?.dispose();
      if (mounted) setState(() => _failed = true);
    }
  }

  void _onTick() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final value = controller.value;
    if (value.duration > Duration.zero &&
        value.isPlaying &&
        value.position >= value.duration - const Duration(milliseconds: 250)) {
      controller.pause();
      controller.seekTo(Duration.zero);
      _hideTimer?.cancel();
      _applyControlsVisible(true, scheduleHide: false);
    }
  }

  void _applyControlsVisible(bool visible, {required bool scheduleHide}) {
    _hideTimer?.cancel();
    if (_controlsVisible != visible) {
      setState(() => _controlsVisible = visible);
      widget.onControlsVisibilityChanged?.call(visible);
    }
    if (visible && scheduleHide) _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    final controller = _controller;
    if (!_controlsVisible || controller == null || !controller.value.isPlaying) {
      return;
    }
    _hideTimer = Timer(_controlsHideDelay, () {
      if (!mounted || !_controlsVisible) return;
      final c = _controller;
      if (c == null || !c.value.isPlaying) return;
      _applyControlsVisible(false, scheduleHide: false);
    });
  }

  void _onSurfaceTap() {
    if (_controlsVisible) {
      _applyControlsVisible(false, scheduleHide: false);
      return;
    }
    final playing = _controller?.value.isPlaying ?? false;
    _applyControlsVisible(true, scheduleHide: playing);
  }

  Future<void> _playPause() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      await controller.pause();
      if (mounted) _applyControlsVisible(true, scheduleHide: false);
    } else {
      await controller.play();
      if (mounted) _applyControlsVisible(true, scheduleHide: true);
    }
  }

  void _toggleMute() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    setState(() => _muted = !_muted);
    controller.setVolume(_muted ? 0 : 1);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _progressTimer?.cancel();
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (widget.covered ||
        controller == null ||
        !controller.value.isInitialized) {
      return _DismissLayer(
        onDismissDrag: widget.onDismissDrag,
        onDismissEnd: widget.onDismissEnd,
        child: _VideoWarmup(
          item: widget.item,
          progress: widget.active ? _loadProgress : 0,
          failed: _failed,
          loading: widget.active && !_failed,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final fitted = fitMediaContainSize(
          constraints.maxWidth,
          constraints.maxHeight,
          controller.value.aspectRatio == 0 ? 16 / 9 : controller.value.aspectRatio,
        );
        final letterbox = math.max(
          0.0,
          (constraints.maxHeight - fitted.height) / 2,
        );
        final scrubLift = math.max(0.0, widget.actionsInset - letterbox);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _onSurfaceTap,
          onVerticalDragUpdate: _scrubbing
              ? null
              : (d) => widget.onDismissDrag?.call(d.delta.dy),
          onVerticalDragEnd: _scrubbing
              ? null
              : (_) => widget.onDismissEnd?.call(),
          child: Center(
            child: SizedBox(
              width: fitted.width,
              height: fitted.height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(child: VideoPlayer(controller)),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: scrubLift,
                    height: fitted.height * 0.38,
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _controlsVisible ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Color(0xB8000000)],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 10 + scrubLift,
                    child: IgnorePointer(
                      ignoring: !_controlsVisible,
                      child: AnimatedOpacity(
                        opacity: _controlsVisible ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: _VideoScrubBar(
                          controller: controller,
                          muted: _muted,
                          onToggleMute: _toggleMute,
                          onPlayPause: _playPause,
                          onScrubbingChanged: (active) {
                            if (_scrubbing == active) {
                              widget.onScrubbingChanged?.call(active);
                              return;
                            }
                            setState(() => _scrubbing = active);
                            widget.onScrubbingChanged?.call(active);
                          },
                          onScrubStart: () {
                            _wasPlayingBeforeScrub = controller.value.isPlaying;
                            controller.pause();
                            _applyControlsVisible(true, scheduleHide: false);
                          },
                          onScrubEnd: () {
                            if (_wasPlayingBeforeScrub) {
                              controller.play();
                              _applyControlsVisible(true, scheduleHide: true);
                            } else {
                              _applyControlsVisible(true, scheduleHide: false);
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VideoWarmup extends StatelessWidget {
  const _VideoWarmup({
    required this.item,
    required this.progress,
    required this.failed,
    required this.loading,
  });

  final GalleryItem item;
  final double progress;
  final bool failed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final fitted = fitMediaContainSize(
          constraints.maxWidth,
          constraints.maxHeight,
          item.displayAspect,
        );
        return Center(
          child: SizedBox(
            width: fitted.width,
            height: fitted.height,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaThumb(
                    item: item,
                    decodeWidth: ThumbCache.gridWidth,
                    showVideoBadge: false,
                    loadIfMissing: false,
                    radius: 0,
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0x99000000)],
                        stops: [0.55, 1],
                      ),
                    ),
                  ),
                  if (loading || failed)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
                        child: failed
                            ? const Text(
                                "Couldn't play this video",
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(
                                  value: progress.clamp(0.05, 1),
                                  minHeight: 5,
                                  backgroundColor: Colors.white.withValues(
                                    alpha: 0.22,
                                  ),
                                  color: Colors.white,
                                ),
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DismissLayer extends StatelessWidget {
  const _DismissLayer({
    required this.child,
    this.onDismissDrag,
    this.onDismissEnd,
  });

  final Widget child;
  final ValueChanged<double>? onDismissDrag;
  final VoidCallback? onDismissEnd;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (d) => onDismissDrag?.call(d.delta.dy),
      onVerticalDragEnd: (_) => onDismissEnd?.call(),
      child: child,
    );
  }
}

class _Frost extends StatelessWidget {
  const _Frost({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    const radius = 28.0;
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Padding(
        padding: padding ?? EdgeInsets.zero,
        child: child,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Platform.isLinux
          ? surface
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: surface,
            ),
    );
  }
}

class _VideoScrubBar extends StatefulWidget {
  const _VideoScrubBar({
    required this.controller,
    required this.muted,
    required this.onToggleMute,
    required this.onPlayPause,
    this.onScrubbingChanged,
    this.onScrubStart,
    this.onScrubEnd,
  });

  final VideoPlayerController controller;
  final bool muted;
  final VoidCallback onToggleMute;
  final Future<void> Function() onPlayPause;
  final ValueChanged<bool>? onScrubbingChanged;
  final VoidCallback? onScrubStart;
  final VoidCallback? onScrubEnd;

  @override
  State<_VideoScrubBar> createState() => _VideoScrubBarState();
}

class _VideoScrubBarState extends State<_VideoScrubBar> {
  String _format(Duration d) {
    final t = d.isNegative ? Duration.zero : d;
    final m = t.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = t.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _seek(double dx, double width, int durationMs) {
    if (width <= 0 || durationMs <= 0) return;
    final frac = (dx / width).clamp(0.0, 1.0);
    widget.controller.seekTo(
      Duration(milliseconds: (durationMs * frac).round()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final durationMs = value.duration.inMilliseconds;
        if (durationMs <= 0) return const SizedBox.shrink();
        final positionMs = value.position.inMilliseconds.clamp(0, durationMs);
        final remaining = value.duration - Duration(milliseconds: positionMs);
        final progress = positionMs / durationMs;

        return _Frost(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              _ScrubIcon(
                icon: value.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                onTap: widget.onPlayPause,
              ),
              _ScrubIcon(
                icon: widget.muted
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                onTap: widget.onToggleMute,
              ),
              Text(
                _format(Duration(milliseconds: positionMs)),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final barWidth = constraints.maxWidth;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) {
                        widget.onScrubbingChanged?.call(true);
                        widget.onScrubStart?.call();
                        _seek(d.localPosition.dx, barWidth, durationMs);
                      },
                      onTapUp: (_) {
                        widget.onScrubbingChanged?.call(false);
                        widget.onScrubEnd?.call();
                      },
                      onTapCancel: () {
                        widget.onScrubbingChanged?.call(false);
                        widget.onScrubEnd?.call();
                      },
                      onHorizontalDragStart: (d) {
                        widget.onScrubbingChanged?.call(true);
                        widget.onScrubStart?.call();
                        _seek(d.localPosition.dx, barWidth, durationMs);
                      },
                      onHorizontalDragUpdate: (d) {
                        _seek(d.localPosition.dx, barWidth, durationMs);
                      },
                      onHorizontalDragEnd: (_) {
                        widget.onScrubbingChanged?.call(false);
                        widget.onScrubEnd?.call();
                      },
                      onHorizontalDragCancel: () {
                        widget.onScrubbingChanged?.call(false);
                        widget.onScrubEnd?.call();
                      },
                      child: SizedBox(
                        height: 28,
                        width: barWidth,
                        child: Center(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: SizedBox(
                              height: 8,
                              width: barWidth,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ColoredBox(
                                    color: Colors.white.withValues(alpha: 0.28),
                                  ),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: progress.clamp(0.0, 1.0),
                                      heightFactor: 1,
                                      child: const ColoredBox(color: Colors.white),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '-${_format(remaining)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ScrubIcon extends StatelessWidget {
  const _ScrubIcon({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 24, color: Colors.white),
        ),
      ),
    );
  }
}
