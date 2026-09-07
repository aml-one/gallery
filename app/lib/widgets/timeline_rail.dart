import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'timeline_math.dart';

class GalleryTimelineRail extends StatefulWidget {
  const GalleryTimelineRail({
    super.key,
    required this.controller,
    required this.days,
    required this.counts,
    required this.columns,
    required this.cell,
    this.topInset = 0,
    this.bottomInset = 96,
  });

  final ScrollController controller;
  final List<DateTime> days;
  final List<int> counts;
  final int columns;
  final double cell;
  final double topInset;
  final double bottomInset;

  @override
  State<GalleryTimelineRail> createState() => GalleryTimelineRailState();
}

class GalleryTimelineRailState extends State<GalleryTimelineRail>
    with TickerProviderStateMixin {
  late final AnimationController _slide;
  late final AnimationController _presence;
  late final ValueNotifier<double> _progress;
  Timer? _hide;
  bool _dragging = false;
  bool _expanded = false;
  List<TimelineStop> _stops = const [];

  static const _hideAfter = Duration(seconds: 3);

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _presence = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _progress = ValueNotifier<double>(0);
    _rebuildStops();
    widget.controller.addListener(_syncFromScroll);
  }

  @override
  void didUpdateWidget(covariant GalleryTimelineRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncFromScroll);
      widget.controller.addListener(_syncFromScroll);
    }
    if (oldWidget.columns != widget.columns ||
        oldWidget.cell != widget.cell ||
        !listEquals(oldWidget.days, widget.days) ||
        !listEquals(oldWidget.counts, widget.counts)) {
      _rebuildStops();
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    widget.controller.removeListener(_syncFromScroll);
    _slide.dispose();
    _presence.dispose();
    _progress.dispose();
    super.dispose();
  }

  void _rebuildStops() {
    _stops = buildTimelineStops(
      days: widget.days,
      counts: widget.counts,
      columns: widget.columns,
      cell: widget.cell,
    );
  }

  void _syncFromScroll() {
    if (_dragging || !widget.controller.hasClients) return;
    final max = widget.controller.position.maxScrollExtent;
    _progress.value = max <= 0
        ? 0
        : (widget.controller.offset / max).clamp(0.0, 1.0);
  }

  void _showHandle() {
    _hide?.cancel();
    if (_presence.status != AnimationStatus.forward && _presence.value < 1) {
      _presence.forward();
    }
  }

  void _expandChrome() {
    _showHandle();
    if (!_expanded) {
      _expanded = true;
      _slide.forward();
    }
  }

  void _dismiss() {
    if (_dragging || !mounted) return;
    _expanded = false;
    _slide.reverse();
    _presence.reverse();
  }

  void _scheduleHide() {
    if (_dragging) return;
    _hide?.cancel();
    _hide = Timer(_hideAfter, _dismiss);
  }

  void _jumpTo(double t) {
    final clamped = t.clamp(0.0, 1.0);
    _progress.value = clamped;
    if (!widget.controller.hasClients) return;
    final max = widget.controller.position.maxScrollExtent;
    widget.controller.jumpTo(clamped * max);
  }

  bool onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;
      if (delta.abs() > 0.4) {
        _showHandle();
      }
    } else if (notification is ScrollEndNotification) {
      _scheduleHide();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([_slide, _presence]),
      builder: (context, child) {
        final expand = Curves.easeOutCubic.transform(_slide.value);
        final presence = Curves.easeOutCubic.transform(_presence.value);
        if (presence < 0.02) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            widget.topInset > 0 ? widget.topInset : padding.top + 12,
            10,
            widget.bottomInset > 0
                ? widget.bottomInset
                : padding.bottom + 96,
          ),
          child: Align(
            alignment: Alignment.centerRight,
            child: _RailBody(
              expand: expand,
              presence: presence,
              progress: _progress,
              stops: _stops,
              onGrabStart: () {
                _dragging = true;
                _expandChrome();
              },
              onGrabAt: _jumpTo,
              onGrabEnd: () {
                _dragging = false;
                _scheduleHide();
              },
              onYear: (yearT) {
                HapticFeedback.selectionClick();
                _jumpTo(yearT);
                _expandChrome();
                _scheduleHide();
              },
            ),
          ),
        );
      },
    );
  }
}

class _RailBody extends StatelessWidget {
  const _RailBody({
    required this.expand,
    required this.presence,
    required this.progress,
    required this.stops,
    required this.onGrabStart,
    required this.onGrabAt,
    required this.onGrabEnd,
    required this.onYear,
  });

  final double expand;
  final double presence;
  final ValueNotifier<double> progress;
  final List<TimelineStop> stops;
  final VoidCallback onGrabStart;
  final ValueChanged<double> onGrabAt;
  final VoidCallback onGrabEnd;
  final ValueChanged<double> onYear;

  static const _handleW0 = 22.0;
  static const _handleH0 = 34.0;
  static const _handleW1 = 36.0;
  static const _handleH1 = 56.0;

  @override
  Widget build(BuildContext context) {
    final marks = yearMarks(stops);
    final chrome = expand;
    return ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (context, t, _) {
        final day = dayAtProgress(stops, t);
        final handleW = _handleW0 + (_handleW1 - _handleW0) * chrome;
        final handleH = _handleH0 + (_handleH1 - _handleH0) * chrome;
        return SizedBox(
          width: 56 * presence + 152 * expand,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final height = constraints.maxHeight;
              final trackTop = 12.0;
              final trackH = (height - 24).clamp(1.0, height);
              final handleY = trackTop + t * trackH;
              final handleTop = (handleY - handleH / 2).clamp(
                8.0,
                height - handleH - 8,
              );
              bool awayFromHandle(double markT) =>
                  (trackTop + markT * trackH - handleY).abs() > 28 + 8 * chrome;
              final expanded = chrome > 0.04;
              final railRight = timelineAlignRight(kTimelineTrackWidth);
              final dotRight = timelineAlignRight(kTimelineYearDot);
              final handleRight = timelineAlignRight(handleW);
              final yearChipRight =
                  kTimelineRailCenterRight + kTimelineTrackWidth / 2 + 14;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (expanded)
                    Positioned(
                      top: trackTop,
                      bottom: 8,
                      right: railRight,
                      child: Opacity(opacity: chrome, child: const _Track()),
                    ),
                  if (expanded)
                    for (final mark in marks)
                      if (awayFromHandle(mark.t))
                        Positioned(
                          top: trackTop +
                              mark.t * trackH -
                              kTimelineYearDot / 2,
                          right: dotRight,
                          child: Opacity(
                            opacity: chrome,
                            child: const IgnorePointer(child: _YearDot()),
                          ),
                        ),
                  if (expanded)
                    for (final mark in marks)
                      if (awayFromHandle(mark.t))
                        Positioned(
                          top: trackTop + mark.t * trackH - 11,
                          right: yearChipRight,
                          child: Opacity(
                            opacity: chrome,
                            child: GestureDetector(
                              onTap: () => onYear(mark.t),
                              child: _YearChip(year: mark.year),
                            ),
                          ),
                        ),
                  if (expanded)
                    Positioned(
                      top: handleTop + (handleH - 30) / 2,
                      right: handleRight + handleW + 8,
                      left: 4,
                      child: Opacity(
                        opacity: chrome,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: _DateChip(label: timelineDateLabel(day)),
                        ),
                      ),
                    ),
                  if (presence > 0.04)
                    Positioned(
                    top: chrome > 0.5 ? 0 : handleTop,
                    bottom: chrome > 0.5 ? 0 : null,
                    height: chrome > 0.5 ? null : handleH,
                    right: timelineAlignRight(kTimelineGrabColumnWidth),
                    width: kTimelineGrabColumnWidth,
                    child: Opacity(
                      opacity: presence,
                      child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) {
                        onGrabStart();
                        final box = context.findRenderObject() as RenderBox?;
                        if (box == null) return;
                        final local = box.globalToLocal(e.position);
                        onGrabAt(((local.dy - trackTop) / trackH).clamp(0, 1));
                      },
                      onPointerMove: (e) {
                        final box = context.findRenderObject() as RenderBox?;
                        if (box == null) return;
                        final local = box.globalToLocal(e.position);
                        onGrabAt(((local.dy - trackTop) / trackH).clamp(0, 1));
                      },
                      onPointerUp: (_) => onGrabEnd(),
                      onPointerCancel: (_) => onGrabEnd(),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            top: chrome > 0.5 ? handleTop : 0,
                            right: handleRight,
                            child: _GrabHandle(
                              width: handleW,
                              height: handleH,
                              expand: chrome,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _Track extends StatelessWidget {
  const _Track();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xE6FFFFFF),
          borderRadius: BorderRadius.circular(4),
          boxShadow: const [
            BoxShadow(color: Color(0x22000000), blurRadius: 6),
          ],
        ),
        child: const SizedBox(width: kTimelineTrackWidth),
      ),
    );
  }
}

class _YearDot extends StatelessWidget {
  const _YearDot();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF9A9A9A),
        borderRadius: BorderRadius.circular(3),
      ),
      child: const SizedBox(
        width: kTimelineYearDot,
        height: kTimelineYearDot,
      ),
    );
  }
}

class _YearChip extends StatelessWidget {
  const _YearChip({required this.year});

  final int year;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xF2FFFFFF),
        borderRadius: BorderRadius.circular(11),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 8,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          '$year',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Color(0xFF5C5C5C),
            height: 1,
          ),
        ),
      ),
    );
  }
}

class _DateChip extends StatelessWidget {
  const _DateChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xF7FFFFFF),
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
              color: Color(0x28000000),
              blurRadius: 12,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1A1A1A),
              height: 1,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ),
    );
  }
}

class _GrabHandle extends StatelessWidget {
  const _GrabHandle({
    required this.width,
    required this.height,
    required this.expand,
  });

  final double width;
  final double height;
  final double expand;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xF7FFFFFF),
        borderRadius: BorderRadius.circular(10 + 6 * expand),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: SizedBox(
        width: width,
        height: height,
        child: Icon(
          Icons.unfold_more_rounded,
          size: 16 + 10 * expand,
          color: const Color(0xFF1A1A1A),
        ),
      ),
    );
  }
}
