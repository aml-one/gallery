import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/services/share_service.dart';

void main() {
  test('MessageMe album share only above 5 items', () {
    expect(messageMeUsesAlbumShare(0), isFalse);
    expect(messageMeUsesAlbumShare(1), isFalse);
    expect(messageMeUsesAlbumShare(5), isFalse);
    expect(messageMeUsesAlbumShare(6), isTrue);
    expect(messageMeUsesAlbumShare(12), isTrue);
  });
}
