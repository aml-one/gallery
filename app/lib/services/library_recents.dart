import 'package:photo_manager/photo_manager.dart';

/// Picks the Recents / All camera-roll album from a MediaStore path list.
AssetPathEntity? pickRecentsAlbum(List<AssetPathEntity> paths) {
  for (final path in paths) {
    if (path.isAll) return path;
  }
  return paths.isEmpty ? null : paths.first;
}

/// `AssetPathEntity.getAssetListRange` clamps `end` to [assetCountAsync].
/// Honor/MagicOS reports `0` on the first MediaStore query after process
/// start, so that method never hits the cursor. Recents must page without
/// trusting the count (`getAssetListPaged` or `PhotoManager.getAssetListRange`).
bool recentsCountBlocksRange(int assetCount) => assetCount <= 0;

/// Honor/MagicOS often leaves MediaStore WIDTH/HEIGHT at 0 until a later
/// scan. photo_manager's default size filter (`WIDTH > 0 AND HEIGHT > 0`)
/// then hides every photo and Recents shows "Nothing here yet".
///
/// Xiaomi HyperOS fills size correctly. Ignoring size there pulls in
/// placeholders and 0×0 rows that fail to decode and hitch Recents.
bool recentsMustIgnoreAssetSize([String manufacturer = '']) {
  final maker = manufacturer.toLowerCase();
  return maker.contains('honor') || maker.contains('huawei');
}

/// Honor/MagicOS [MediaStore.Files] (`external`) often returns zero rows
/// even when [MediaStore.Images] and [MediaStore.Video] have photos.
/// Recents must query those tables directly, not photo_manager's Files
/// cursor.
bool recentsMustQueryImagesTable([String manufacturer = '']) {
  return recentsMustIgnoreAssetSize(manufacturer);
}

/// Xiaomi 0×0 MediaStore rows hitch Recents. Honor's zeros are real photos
/// whose size has not been filled in yet. An empty manufacturer is the
/// first cold-start query, before `Build.MANUFACTURER` returns — dropping
/// zeros then empties Honor Recents.
bool recentsKeepZeroSizeRow({
  required String manufacturer,
  required int width,
  required int height,
}) {
  if (width > 0 && height > 0) return true;
  if (manufacturer.isEmpty) return true;
  return recentsMustIgnoreAssetSize(manufacturer);
}
