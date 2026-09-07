import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/services/library_recents.dart';
import 'package:photo_manager/photo_manager.dart';

void main() {
  test('prefers the synthetic All album even when it is not first', () {
    final camera = AssetPathEntity(id: 'cam', name: 'Camera');
    final all = AssetPathEntity(id: 'all', name: 'Recent', isAll: true);
    expect(pickRecentsAlbum([camera, all]), same(all));
  });

  test('falls back to the first folder when All is missing', () {
    final camera = AssetPathEntity(id: 'cam', name: 'Camera');
    final download = AssetPathEntity(id: 'dl', name: 'Download');
    expect(pickRecentsAlbum([camera, download]), same(camera));
  });

  test('empty path list is not a Recents album', () {
    expect(pickRecentsAlbum(const []), isNull);
  });

  test('a zero MediaStore count must not clamp Recents paging', () {
    expect(recentsCountBlocksRange(0), isTrue);
    expect(recentsCountBlocksRange(1), isFalse);
  });

  test('Honor Recents must ignore MediaStore WIDTH/HEIGHT zeros', () {
    expect(recentsMustIgnoreAssetSize('HONOR'), isTrue);
    expect(recentsMustIgnoreAssetSize('Huawei'), isTrue);
  });

  test('Honor Recents must query Images and Video tables, not Files', () {
    expect(recentsMustQueryImagesTable('HONOR'), isTrue);
    expect(recentsMustQueryImagesTable('Huawei'), isTrue);
    expect(recentsMustQueryImagesTable('Xiaomi'), isFalse);
  });

  test('Xiaomi Recents keeps the size filter so 0×0 rows stay out', () {
    expect(recentsMustIgnoreAssetSize('Xiaomi'), isFalse);
    expect(recentsMustIgnoreAssetSize(''), isFalse);
  });

  test('Honor keeps 0×0 rows; Xiaomi drops them', () {
    expect(
      recentsKeepZeroSizeRow(manufacturer: 'HONOR', width: 0, height: 0),
      isTrue,
    );
    expect(
      recentsKeepZeroSizeRow(manufacturer: 'Xiaomi', width: 0, height: 0),
      isFalse,
    );
    expect(
      recentsKeepZeroSizeRow(manufacturer: 'Xiaomi', width: 4000, height: 3000),
      isTrue,
    );
  });

  test('cold start keeps 0×0 Recents rows before manufacturer is known', () {
    expect(
      recentsKeepZeroSizeRow(manufacturer: '', width: 0, height: 0),
      isTrue,
    );
  });
}
