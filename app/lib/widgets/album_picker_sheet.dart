import 'package:aml_ui/aml_ui.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import '../models/media_item.dart';
import '../services/album_store.dart';
import 'media_thumb.dart';

const kAlbumPickerNew = '__new_album__';

Future<String?> showAlbumPickerSheet(
  BuildContext context, {
  required List<UserAlbum> albums,
  required List<GalleryItem> library,
  required List<GalleryItem> selected,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (context) => AlbumPickerSheet(
      albums: albums,
      library: library,
      selected: selected,
    ),
  );
}

class AlbumPickerSheet extends StatelessWidget {
  const AlbumPickerSheet({
    super.key,
    required this.albums,
    required this.library,
    required this.selected,
  });

  final List<UserAlbum> albums;
  final List<GalleryItem> library;
  final List<GalleryItem> selected;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.62;
    final ink = AmlTheme.inkOf(context);
    final muted = AmlTheme.mutedOf(context);
    final count = selected.length;
    final countLabel = count == 1 ? '1 selected' : '$count selected';
    return Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox(
        height: height,
        child: Material(
          color: Colors.transparent,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: Stack(
              children: [
                const Positioned.fill(child: SettingsAmbientBackground()),
                ColoredBox(
                  color: kSettingsPageBackground.withValues(alpha: 0.78),
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 42,
                        height: 5,
                        decoration: BoxDecoration(
                          color: AmlTheme.strokeOf(context),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
                        child: Row(
                          children: [
                            _SelectedStack(covers: selected.take(3).toList()),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Add to album',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 26,
                                      height: 1.05,
                                      letterSpacing: -0.6,
                                      color: ink,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    countLabel,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: GridView.builder(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            0,
                            16,
                            16 + MediaQuery.paddingOf(context).bottom,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.86,
                          ),
                          itemCount: albums.length + 1,
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return const _NewAlbumCard();
                            }
                            final album = albums[index - 1];
                            final coverId =
                                album.coverId ?? album.memberIds.firstOrNull;
                            final cover = library.firstWhereOrNull(
                              (item) => item.id == coverId,
                            );
                            return _AlbumCard(
                              album: album,
                              cover: cover,
                            );
                          },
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
    );
  }
}

class _SelectedStack extends StatelessWidget {
  const _SelectedStack({required this.covers});

  final List<GalleryItem> covers;

  @override
  Widget build(BuildContext context) {
    if (covers.isEmpty) {
      return settingsPastelIcon(
        Icons.photo_album_rounded,
        'Album',
        iconColor: AmlTheme.violet,
      );
    }
    return SizedBox(
      width: 72,
      height: 72,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < covers.length; i++)
            Positioned(
              left: i * 8,
              top: i * 4,
              child: Transform.rotate(
                angle: (i - 1) * 0.08,
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AmlTheme.violet.withValues(alpha: 0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: MediaThumb(
                        item: covers[i],
                        decodeWidth: 112,
                        hero: true,
                        showVideoBadge: false,
                        radius: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NewAlbumCard extends StatelessWidget {
  const _NewAlbumCard();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      elevation: 4,
      shadowColor: AmlTheme.mint.withValues(alpha: 0.28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.pop(context, kAlbumPickerNew),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: AmlTheme.mint.withValues(alpha: 0.45),
              width: 1.4,
            ),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(Colors.white, AmlTheme.mint, 0.18)!,
                Color.lerp(Colors.white, AmlTheme.violet, 0.16)!,
                Color.lerp(Colors.white, AmlTheme.sky, 0.22)!,
              ],
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.92),
                  boxShadow: [
                    BoxShadow(
                      color: AmlTheme.mint.withValues(alpha: 0.28),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const SizedBox(
                  width: 56,
                  height: 56,
                  child: Icon(
                    Icons.add_rounded,
                    size: 30,
                    color: AmlTheme.mint,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'New album',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  letterSpacing: -0.2,
                  color: AmlTheme.inkOf(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Give it a name',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: AmlTheme.mutedOf(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({required this.album, this.cover});

  final UserAlbum album;
  final GalleryItem? cover;

  @override
  Widget build(BuildContext context) {
    final count = album.memberIds.length;
    final subtitle = count == 1 ? '1 item' : '$count items';
    return Material(
      color: AmlTheme.panelOf(context),
      elevation: 4,
      shadowColor: AmlTheme.violet.withValues(alpha: 0.22),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: AmlTheme.strokeOf(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.pop(context, album.id),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (cover != null)
              MediaThumb(
                item: cover!,
                decodeWidth: 360,
                hero: true,
                vignette: true,
                showVideoBadge: false,
                radius: 24,
              )
            else
              ColoredBox(
                color: Color.lerp(AmlTheme.violet, Colors.white, 0.82)!,
                child: Center(
                  child: settingsPastelIcon(
                    Icons.photo_album_rounded,
                    album.name,
                    iconColor: AmlTheme.violet,
                  ),
                ),
              ),
            Positioned(
              left: 12,
              right: 10,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    album.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      letterSpacing: -0.2,
                      color: cover == null
                          ? AmlTheme.inkOf(context)
                          : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cover == null
                          ? AmlTheme.mutedOf(context)
                          : const Color(0xE6FFFFFF),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
