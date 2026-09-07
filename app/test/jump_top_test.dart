import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/jump_top.dart';

void main() {
  test('title jump fades in well under a second', () {
    expect(kJumpTopFade + kJumpTopFade, lessThan(const Duration(seconds: 1)));
  });

  test('already-at-top does not jump', () {
    expect(shouldJumpToTop(0), isFalse);
    expect(shouldJumpToTop(8), isFalse);
    expect(shouldJumpToTop(80), isTrue);
  });
}
