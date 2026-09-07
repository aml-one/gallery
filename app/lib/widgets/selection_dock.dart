import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

import '../core/bottom_chrome.dart';
import '../models/media_item.dart';
import '../services/thumb_cache.dart';
import 'media_thumb.dart';
import 'messageme_mark.dart';
import 'onedrop_mark.dart';

class SelectionDock extends StatelessWidget {
  const SelectionDock({
    super.key,
    required this.items,
    required this.messageMe,
    required this.onShare,
    required this.onDrop,
    required this.onMessageMe,
    required this.onAlbum,
    required this.onVault,
    this.onDelete,
    this.onRestore,
    this.onFavorite,
    required this.onInfo,
    this.onEdit,
    this.trashMode = false,
  });

  final List<GalleryItem> items;
  final bool messageMe;
  final VoidCallback onShare;
  final VoidCallback onDrop;
  final VoidCallback onMessageMe;
  final VoidCallback onAlbum;
  final VoidCallback onVault;
  final VoidCallback? onDelete;
  final VoidCallback? onRestore;
  final VoidCallback? onFavorite;
  final VoidCallback onInfo;
  final VoidCallback? onEdit;
  final bool trashMode;

  @override
  Widget build(BuildContext context) {
    final ink = AmlTheme.inkOf(context);
    final dark = AmlTheme.isDark(context);
    final canEdit = onEdit != null;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: bottomChromeMaxWidthFor(MediaQuery.sizeOf(context).width),
        ),
        child: Material(
          color: Colors.transparent,
          elevation: 18,
          shadowColor: AmlTheme.violet.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.none,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: AmlTheme.strokeOf(context)),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? [
                        AmlTheme.darkSurface,
                        Color.lerp(AmlTheme.darkSurface, AmlTheme.violet, 0.1)!,
                      ]
                    : [
                        const Color(0xFAFFFFFF),
                        Color.lerp(Colors.white, AmlTheme.pastels[0], 0.55)!,
                        Color.lerp(Colors.white, AmlTheme.pastels[4], 0.4)!,
                      ],
              ),
              boxShadow: [
                BoxShadow(
                  color: AmlTheme.violet.withValues(alpha: dark ? 0.28 : 0.14),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DockHeader(items: items, ink: ink),
                  const SizedBox(height: 8),
                  ..._dockRows(
                    trashMode
                        ? [
                            _DockAction(
                              icon: settingsPastelIcon(
                                Icons.restore_rounded,
                                'Restore',
                              ),
                              label: 'Restore',
                              onTap: onRestore ?? () {},
                            ),
                            _DockAction(
                              icon: settingsPastelIcon(
                                Icons.delete_forever_rounded,
                                'Trash',
                                iconColor: _kDeleteAccent,
                              ),
                              label: 'Delete forever',
                              onTap: onDelete ?? () {},
                            ),
                            _DockAction(
                              icon: settingsPastelIcon(
                                Icons.info_outline_rounded,
                                'Info',
                              ),
                              label: 'Info',
                              onTap: onInfo,
                            ),
                          ]
                        : [
                            if (onFavorite != null)
                              _DockAction(
                                icon: settingsPastelIcon(
                                  items.isNotEmpty &&
                                          items.every((item) => item.isFavorite)
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  'Love',
                                  iconColor: _kLovedAccent,
                                ),
                                label:
                                    items.isNotEmpty &&
                                        items.every((item) => item.isFavorite)
                                    ? 'Loved'
                                    : 'Love',
                                onTap: onFavorite!,
                              ),
                            _DockAction(
                              icon: settingsPastelIcon(
                                Icons.share_rounded,
                                'Share',
                              ),
                              label: 'Share',
                              onTap: onShare,
                            ),
                            _DockAction(
                              icon: const _OneDropPlate(),
                              label: 'One Drop',
                              onTap: onDrop,
                            ),
                            _DockAction(
                              icon: settingsPastelIcon(
                                Icons.delete_rounded,
                                'Trash',
                                iconColor: _kDeleteAccent,
                              ),
                              label: 'Delete',
                              onTap: onDelete ?? () {},
                            ),
                            if (messageMe)
                              _DockAction(
                                icon: const _MessageMePlate(),
                                label: 'MessageMe',
                                onTap: onMessageMe,
                              ),
                            _DockAction(
                              icon: settingsPastelIcon(
                                Icons.photo_album_rounded,
                                'Album',
                              ),
                              label: 'Album',
                              onTap: onAlbum,
                            ),
                            _DockAction(
                              icon: settingsPastelIcon(
                                Icons.lock_rounded,
                                'Vault',
                              ),
                              label: 'Vault',
                              onTap: onVault,
                            ),
                            _DockAction(
                              icon: settingsPastelIcon(
                                Icons.info_outline_rounded,
                                'Info',
                              ),
                              label: 'Info',
                              onTap: onInfo,
                            ),
                            if (canEdit)
                              _DockAction(
                                icon: settingsPastelIcon(
                                  Icons.tune_rounded,
                                  'Edit',
                                ),
                                label: 'Edit',
                                onTap: onEdit!,
                              ),
                          ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockHeader extends StatelessWidget {
  const _DockHeader({required this.items, required this.ink});

  final List<GalleryItem> items;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final shown = items.take(3).toList();
    return Row(
      children: [
        if (shown.isNotEmpty) ...[
          _PickedStack(items: shown),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            '${items.length} selected',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              letterSpacing: -0.3,
              color: ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _PickedStack extends StatelessWidget {
  const _PickedStack({required this.items});

  final List<GalleryItem> items;

  @override
  Widget build(BuildContext context) {
    const size = 28.0;
    const overlap = 14.0;
    return SizedBox(
      width: size + (items.length - 1) * overlap,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < items.length; i++)
            Positioned(
              left: i * overlap,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: Colors.white, width: 1.6),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: SizedBox(
                  width: size,
                  height: size,
                  child: MediaThumb(
                    item: items[i],
                    decodeWidth: ThumbCache.bucket(64),
                    showVideoBadge: false,
                    loadIfMissing: false,
                    radius: 8,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

const _kDockIcon = 46.0;
const _kDockCols = 4;

/// Coral trash — not the mint plate `'Delete'` hashes onto.
const _kDeleteAccent = Color(0xFFE35D6A);
const _kLovedAccent = Color(0xFFFF6B81);

List<Widget> _dockRows(List<Widget> tiles) {
  final rows = <Widget>[];
  for (var i = 0; i < tiles.length; i += _kDockCols) {
    if (i > 0) rows.add(const SizedBox(height: 4));
    rows.add(
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var j = 0; j < _kDockCols; j++)
            i + j < tiles.length
                ? tiles[i + j]
                : const Expanded(child: SizedBox.shrink()),
        ],
      ),
    );
  }
  return rows;
}

/// Share-style sky plate with a blue MessageMe bubble — not the full glass icon.
class _MessageMePlate extends StatelessWidget {
  const _MessageMePlate();

  @override
  Widget build(BuildContext context) {
    const soft = Color(0xFFE8F2FE);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(Colors.white, soft, 0.58)!,
            Color.lerp(soft, AmlTheme.sky, 0.22)!,
          ],
        ),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AmlTheme.sky.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: AmlTheme.sky.withValues(alpha: 0.18),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: const SizedBox(
        width: _kDockIcon,
        height: _kDockIcon,
        child: Center(child: MessageMeGlyph(size: 24, color: AmlTheme.sky)),
      ),
    );
  }
}

/// Sky pastel plate matching [settingsPastelIcon], so the droplet sits in the
/// same 46px slot as Share and MessageMe and the label lines up.
class _OneDropPlate extends StatelessWidget {
  const _OneDropPlate();

  @override
  Widget build(BuildContext context) {
    const soft = Color(0xFFE8F2FE);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(Colors.white, soft, 0.58)!,
            Color.lerp(soft, AmlTheme.sky, 0.22)!,
          ],
        ),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AmlTheme.sky.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: AmlTheme.sky.withValues(alpha: 0.18),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: const SizedBox(
        width: _kDockIcon,
        height: _kDockIcon,
        child: Center(child: OneDropGlyph(size: 24, color: AmlTheme.sky)),
      ),
    );
  }
}

class _DockAction extends StatelessWidget {
  const _DockAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: _kDockIcon,
                  height: _kDockIcon,
                  child: Center(child: icon),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.1,
                    fontWeight: FontWeight.w700,
                    color: AmlTheme.inkOf(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
