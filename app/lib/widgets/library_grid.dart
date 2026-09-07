import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/chrome_icons.dart';
import '../core/gallery_prefs.dart';
import '../core/range_select.dart';
import '../models/media_item.dart';
import '../services/thumb_cache.dart';
import 'media_thumb.dart';
import 'timeline_rail.dart';

/// Floating multi-select dock height above the home indicator.
const kSelectionBarExtent = 216.0;

/// Bottom padding so Recents can scroll the last thumbs clear of chrome.
double galleryGridBottomInset({
  required double safeBottom,
  required bool filterPill,
  required bool selectionBar,
  required bool dropBanner,
}) {
  var pad = safeBottom + 20;
  if (filterPill) pad += 56;
  if (selectionBar) pad += kSelectionBarExtent;
  if (dropBanner) pad += 56;
  return pad;
}

class LibraryGrid extends StatefulWidget {
  const LibraryGrid({
    super.key,
    required this.items,
    required this.columns,
    required this.selectionMode,
    required this.selectedIds,
    required this.onOpen,
    required this.onToggle,
    required this.onReplaceSelection,
    required this.onPeek,
    required this.onEndPeek,
    required this.onPeekScrub,
    this.leadingSlivers = const [],
    this.timelineTopInset = 0,
    this.bottomInset = 108,
    this.controller,
  });

  final List<GalleryItem> items;
  final int columns;
  final bool selectionMode;
  final Set<String> selectedIds;
  final ValueChanged<GalleryItem> onOpen;
  final ValueChanged<GalleryItem> onToggle;
  final ValueChanged<Set<String>> onReplaceSelection;
  final ValueChanged<GalleryItem> onPeek;
  final VoidCallback onEndPeek;
  final ValueChanged<double> onPeekScrub;
  final List<Widget> leadingSlivers;
  final double timelineTopInset;
  final double bottomInset;
  final ScrollController? controller;

  @override
  State<LibraryGrid> createState() => _LibraryGridState();
}

class _LibraryGridState extends State<LibraryGrid>
    with SingleTickerProviderStateMixin {
  ScrollController? _owned;
  final _railKey = GlobalKey<GalleryTimelineRailState>();
  final _viewportKey = GlobalKey();
  final _gridKey = GlobalKey();
  late final Ticker _ticker;

  bool _ranging = false;
  int? _anchor;
  int? _hover;
  Set<String> _baseline = {};
  Offset? _lastGlobal;
  Duration _tickElapsed = Duration.zero;

  ScrollController get _scroll => widget.controller ?? _owned!;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _owned = ScrollController();
    }
    _ticker = createTicker(_onRangeTick);
  }

  @override
  void didUpdateWidget(covariant LibraryGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_ranging && !widget.selectionMode) {
      _stopRange(rebuild: false);
    }
    if (oldWidget.controller == widget.controller) return;
    if (widget.controller == null) {
      _owned ??= ScrollController();
    } else {
      _owned?.dispose();
      _owned = null;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _owned?.dispose();
    super.dispose();
  }

  void _startRange(int index, Offset global) {
    if (!widget.selectionMode || widget.items.isEmpty) return;
    final last = widget.items.length - 1;
    final anchor = index.clamp(0, last);
    _ranging = true;
    _anchor = anchor;
    _hover = anchor;
    _lastGlobal = global;
    _baseline = {...widget.selectedIds, widget.items[anchor].id};
    _tickElapsed = Duration.zero;
    _emit(anchor);
    if (!_ticker.isActive) _ticker.start();
    setState(() {});
  }

  void _onRangePointer(Offset global) {
    if (!_ranging) return;
    _lastGlobal = global;
    _hoverFromPointer(global);
  }

  void _endRange() {
    if (!_ranging) return;
    _stopRange(rebuild: true);
  }

  void _stopRange({required bool rebuild}) {
    _ranging = false;
    _anchor = null;
    _hover = null;
    _baseline = {};
    _lastGlobal = null;
    _tickElapsed = Duration.zero;
    if (_ticker.isActive) _ticker.stop();
    if (rebuild && mounted) setState(() {});
  }

  void _emit(int end) {
    widget.onReplaceSelection(
      rangeSelectIds(
        orderedIds: [for (final item in widget.items) item.id],
        baseline: _baseline,
        anchor: _anchor ?? end,
        end: end,
      ),
    );
  }

  void _hoverFromPointer(Offset global) {
    final hit = _indexAt(_clampedHit(global));
    if (hit == null || hit == _hover) return;
    _hover = hit;
    HapticFeedback.selectionClick();
    _emit(hit);
  }

  Offset _clampedHit(Offset global) {
    final box = _viewportKey.currentContext?.findRenderObject();
    if (box is! RenderBox) return global;
    final local = box.globalToLocal(global);
    final h = box.size.height;
    final w = box.size.width;
    final top = math.max(4.0, MediaQuery.paddingOf(context).top);
    final bottom = math.max(top, h - widget.bottomInset - 8);
    return box.localToGlobal(
      Offset(local.dx.clamp(0.0, w), local.dy.clamp(top, bottom)),
    );
  }

  int? _indexAt(Offset global) {
    final ctx = _gridKey.currentContext;
    if (ctx == null) return null;
    final box = ctx.findRenderObject();
    if (box is! RenderBox) return null;
    final result = BoxHitTestResult();
    box.hitTest(result, position: box.globalToLocal(global));
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData && target.metaData is int) {
        return target.metaData as int;
      }
    }
    return null;
  }

  void _onRangeTick(Duration elapsed) {
    if (!_ranging || !mounted) return;
    final global = _lastGlobal;
    final prev = _tickElapsed;
    _tickElapsed = elapsed;
    if (global == null) return;
    if (prev != Duration.zero) {
      final dt = (elapsed - prev).inMicroseconds / 1e6;
      if (dt > 0 && dt <= 0.05) {
        final box = _viewportKey.currentContext?.findRenderObject();
        if (box is RenderBox && _scroll.hasClients) {
          final local = box.globalToLocal(global);
          final speed = rangeEdgeScrollSpeed(
            y: local.dy,
            height: box.size.height,
            topInset: MediaQuery.paddingOf(context).top,
            bottomInset: widget.bottomInset,
          );
          if (speed != 0) {
            final next = (_scroll.offset + speed * dt).clamp(
              0.0,
              _scroll.position.maxScrollExtent,
            );
            if (next != _scroll.offset) {
              _scroll.jumpTo(next);
            }
          }
        }
      }
    }
    _hoverFromPointer(global);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return CustomScrollView(
        controller: _scroll,
        slivers: [
          ...widget.leadingSlivers,
          const SliverFillRemaining(
            hasScrollBody: false,
            child: _LibraryEmpty(),
          ),
        ],
      );
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final groups = <DateTime, List<GalleryItem>>{};
    for (final item in widget.items) {
      final day = DateTime(
        item.createdAt.year,
        item.createdAt.month,
        item.createdAt.day,
      );
      groups.putIfAbsent(day, () => []).add(item);
    }
    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    final weekday = DateFormat.EEEE();
    final monthDay = DateFormat.MMMd();
    final fullDay = DateFormat.yMMMd();
    final cell = _cellSize(context, widget.columns);
    const gap = _thumbGap;
    final counts = [for (final day in days) groups[day]!.length];

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        return _railKey.currentState?.onScroll(notification) ?? false;
      },
      child: Stack(
        key: _viewportKey,
        clipBehavior: Clip.none,
        children: [
          CustomScrollView(
            key: _gridKey,
            controller: _scroll,
            physics: _ranging ? const NeverScrollableScrollPhysics() : null,
            slivers: [
              ...widget.leadingSlivers,
              ..._daySlivers(days, groups, today, weekday, monthDay, fullDay, cell, gap),
              SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset)),
            ],
          ),
          IgnorePointer(
            ignoring: _ranging,
            child: GalleryTimelineRail(
              key: _railKey,
              controller: _scroll,
              days: days,
              counts: counts,
              columns: widget.columns,
              cell: cell,
              topInset: widget.timelineTopInset,
              bottomInset: widget.bottomInset,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _daySlivers(
    List<DateTime> days,
    Map<DateTime, List<GalleryItem>> groups,
    DateTime today,
    DateFormat weekday,
    DateFormat monthDay,
    DateFormat fullDay,
    double cell,
    double gap,
  ) {
    final slivers = <Widget>[];
    var start = 0;
    for (final day in days) {
      final dayItems = groups[day]!;
      slivers.add(
        SliverToBoxAdapter(
          child: _DayHeader(
            title: _dayTitle(day, today, weekday, monthDay, fullDay),
            count: dayItems.length,
          ),
        ),
      );
      slivers.addAll(_dayBody(dayItems, cell, gap, start));
      start += dayItems.length;
    }
    return slivers;
  }

  Widget _indexedCell({
    required int index,
    required GalleryItem item,
    bool featured = false,
  }) {
    return MetaData(
      metaData: index,
      behavior: HitTestBehavior.opaque,
      child: _Cell(
        item: item,
        selected: widget.selectedIds.contains(item.id),
        selectionMode: widget.selectionMode,
        featured: featured,
        onOpen: widget.onOpen,
        onToggle: widget.onToggle,
        onRangeStart: _startRange,
        onRangeUpdate: _onRangePointer,
        onRangeEnd: _endRange,
        onPeek: widget.onPeek,
        onEndPeek: widget.onEndPeek,
        onPeekScrub: widget.onPeekScrub,
        index: index,
      ),
    );
  }

  List<Widget> _dayBody(
    List<GalleryItem> dayItems,
    double cell,
    double gap,
    int start,
  ) {
    final mosaic = widget.columns == 3 && dayItems.length >= 3;
    final rest = mosaic ? dayItems.sublist(3) : dayItems;
    return [
      if (mosaic)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, _thumbGap),
            child: SizedBox(
              height: cell * 2 + gap,
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: _indexedCell(
                      index: start,
                      item: dayItems[0],
                      featured: true,
                    ),
                  ),
                  SizedBox(width: gap),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: _indexedCell(
                            index: start + 1,
                            item: dayItems[1],
                          ),
                        ),
                        SizedBox(height: gap),
                        Expanded(
                          child: _indexedCell(
                            index: start + 2,
                            item: dayItems[2],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      if (rest.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 4),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: widget.columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final item = rest[index];
              return RepaintBoundary(
                child: _indexedCell(
                  index: start + (mosaic ? 3 : 0) + index,
                  item: item,
                ),
              );
            }, childCount: rest.length),
          ),
        ),
    ];
  }
}

const _thumbGap = 2.0;

/// Logical pixel side of one Recents cell at [columns] across.
double galleryCellSize(BuildContext context, int columns) {
  return _cellSize(context, columns);
}

double _cellSize(BuildContext context, int columns) {
  final width = MediaQuery.sizeOf(context).width;
  return (width - _thumbGap * (columns - 1)) / columns;
}

String _dayTitle(
  DateTime day,
  DateTime today,
  DateFormat weekday,
  DateFormat monthDay,
  DateFormat fullDay,
) {
  final yesterday = today.subtract(const Duration(days: 1));
  if (day == today) return 'Today';
  if (day == yesterday) return 'Yesterday';
  if (today.difference(day).inDays < 7) return weekday.format(day);
  if (day.year == today.year) return monthDay.format(day);
  return fullDay.format(day);
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final ink = AmlTheme.inkOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: ink,
                fontSize: 20,
                letterSpacing: -0.45,
                height: 1.05,
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AmlTheme.pastels[4],
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: AmlTheme.sky.withValues(alpha: 0.22)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Text(
                '$count',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  color: AmlTheme.mutedOf(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.index,
    required this.item,
    required this.selected,
    required this.selectionMode,
    required this.onOpen,
    required this.onToggle,
    required this.onRangeStart,
    required this.onRangeUpdate,
    required this.onRangeEnd,
    required this.onPeek,
    required this.onEndPeek,
    required this.onPeekScrub,
    this.featured = false,
  });

  final int index;
  final GalleryItem item;
  final bool selected;
  final bool selectionMode;
  final bool featured;
  final ValueChanged<GalleryItem> onOpen;
  final ValueChanged<GalleryItem> onToggle;
  final void Function(int index, Offset global) onRangeStart;
  final ValueChanged<Offset> onRangeUpdate;
  final VoidCallback onRangeEnd;
  final ValueChanged<GalleryItem> onPeek;
  final VoidCallback onEndPeek;
  final ValueChanged<double> onPeekScrub;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerUp: (_) => onEndPeek(),
      onPointerCancel: (_) {
        if (selectionMode) onRangeEnd();
        onEndPeek();
      },
      child: GestureDetector(
        onTap: () => selectionMode ? onToggle(item) : onOpen(item),
        onLongPressStart: (details) {
          HapticFeedback.lightImpact();
          if (selectionMode) {
            onRangeStart(index, details.globalPosition);
          } else {
            onPeek(item);
          }
        },
        onLongPressMoveUpdate: (details) {
          if (selectionMode) {
            onRangeUpdate(details.globalPosition);
          } else {
            onPeekScrub(details.offsetFromOrigin.dx);
          }
        },
        onLongPressEnd: (_) {
          if (selectionMode) onRangeEnd();
          onEndPeek();
        },
        onLongPressCancel: () {
          if (selectionMode) onRangeEnd();
          onEndPeek();
        },
        child: MediaThumb(
          item: item,
          decodeWidth: ThumbCache.gridWidth,
          selected: selected,
          hero: featured,
          radius: 3,
        ),
      ),
    );
  }
}

class _LibraryEmpty extends StatelessWidget {
  const _LibraryEmpty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(36, 0, 36, 88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            settingsPastelIcon(Icons.photo_library_rounded, 'empty'),
            const SizedBox(height: 18),
            Text(
              'Nothing here yet',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 20,
                letterSpacing: -0.3,
                color: AmlTheme.inkOf(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Photos and videos from this phone will land in Recents.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                height: 1.35,
                color: AmlTheme.mutedOf(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FilterFlyPill extends StatelessWidget {
  const FilterFlyPill({
    super.key,
    required this.filter,
    required this.onChanged,
  });

  final MediaFilter filter;
  final ValueChanged<MediaFilter> onChanged;

  static const _order = [
    MediaFilter.all,
    MediaFilter.photos,
    MediaFilter.videos,
  ];

  @override
  Widget build(BuildContext context) {
    final dark = AmlTheme.isDark(context);
    final selected = _order.indexOf(filter).clamp(0, 2);
    final accent = switch (filter) {
      MediaFilter.all => AmlTheme.violet,
      MediaFilter.photos => AmlTheme.sky,
      MediaFilter.videos => AmlTheme.pink,
    };
    return Material(
      color: Colors.transparent,
      elevation: 10,
      shadowColor: accent.withValues(alpha: 0.28),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: ColoredBox(
          color: dark ? const Color(0x992E2A38) : const Color(0xB8FFFFFF),
          child: SizedBox(
            width: 232,
            height: 44,
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final slot = constraints.maxWidth / 3;
                  return Stack(
                    children: [
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        left: selected * slot,
                        top: 0,
                        bottom: 0,
                        width: slot,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color.lerp(accent, Colors.white, 0.55)!,
                                Color.lerp(accent, Colors.white, 0.78)!,
                              ],
                            ),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.28),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (final value in _order)
                            Expanded(
                              child: _FilterFlySeg(
                                value: value,
                                selected: value == filter,
                                onTap: () {
                                  if (value == filter) return;
                                  HapticFeedback.selectionClick();
                                  onChanged(value);
                                },
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterFlySeg extends StatelessWidget {
  const _FilterFlySeg({
    required this.value,
    required this.selected,
    required this.onTap,
  });

  final MediaFilter value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, label, accent) = switch (value) {
      MediaFilter.all => (
          Icons.auto_awesome_mosaic_rounded,
          'All',
          AmlTheme.violet,
        ),
      MediaFilter.photos => (Icons.photo_rounded, 'Photos', AmlTheme.sky),
      MediaFilter.videos => (Icons.videocam_rounded, 'Videos', AmlTheme.pink),
    };
    final ink = galleryChromeIconColor(context, accent, selected: selected);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: ink),
            const SizedBox(height: 1),
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 10,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: -0.1,
                height: 1,
                color: ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
