import 'package:shared_preferences/shared_preferences.dart';

import '../core/device_channel.dart';
import '../models/media_item.dart';

/// Loved photos in Gallery. Local overrides win so toggling never waits on
/// Honor's Allow / [MediaStore.createFavoriteRequest] dialog.
class FavoriteStore {
  FavoriteStore._();

  static const _lovedKey = 'gallery.favorite_loved';
  static const _unlovedKey = 'gallery.favorite_unloved';

  static final Set<String> _loved = {};
  static final Set<String> _unloved = {};
  static bool _ready = false;

  static Future<void> ensure() async {
    if (_ready) return;
    final prefs = await SharedPreferences.getInstance();
    _loved
      ..clear()
      ..addAll(prefs.getStringList(_lovedKey) ?? const []);
    _unloved
      ..clear()
      ..addAll(prefs.getStringList(_unlovedKey) ?? const []);
    _ready = true;
  }

  static bool isLoved(GalleryItem item) {
    return resolve(
      id: item.id,
      osFavorite: item.isFavorite,
      loved: _loved,
      unloved: _unloved,
    );
  }

  static bool resolve({
    required String id,
    required bool osFavorite,
    required Set<String> loved,
    required Set<String> unloved,
  }) {
    if (unloved.contains(id)) return false;
    if (loved.contains(id)) return true;
    return osFavorite;
  }

  static GalleryItem apply(GalleryItem item) {
    final loved = isLoved(item);
    if (loved == item.isFavorite) return item;
    return item.copyWith(isFavorite: loved);
  }

  static List<GalleryItem> applyAll(List<GalleryItem> items) {
    return [for (final item in items) apply(item)];
  }

  static Future<void> set(GalleryItem item, {required bool loved}) {
    return setMany([item], loved: loved);
  }

  static Future<void> setMany(
    List<GalleryItem> items, {
    required bool loved,
  }) async {
    if (items.isEmpty) return;
    await ensure();
    for (final item in items) {
      if (loved) {
        _loved.add(item.id);
        _unloved.remove(item.id);
      } else {
        _unloved.add(item.id);
        _loved.remove(item.id);
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_lovedKey, _loved.toList());
    await prefs.setStringList(_unlovedKey, _unloved.toList());
    await DeviceChannel.setFavoriteUris(
      [
        for (final item in items) item.contentUri ?? item.id,
      ],
      videos: [for (final item in items) item.isVideo],
      favorite: loved,
    );
  }
}
