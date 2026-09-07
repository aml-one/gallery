import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/core/pond_snapshot.dart';

void main() {
  test('Honor and Huawei pond shaders flip the snapshot Y', () {
    expect(pondSamplerFlipsY('HONOR'), isTrue);
    expect(pondSamplerFlipsY('Honor'), isTrue);
    expect(pondSamplerFlipsY('HUAWEI'), isTrue);
  });

  test('Xiaomi and Windows keep the snapshot upright', () {
    expect(pondSamplerFlipsY('Xiaomi'), isFalse);
    expect(pondSamplerFlipsY(''), isFalse);
  });
}
