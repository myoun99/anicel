import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/leading_zeros.dart';

/// 🗣️I-206 (유저 2026-12-09): 「0001이면 1로 만드는식. 0010은 10이됨. 즉
/// 실제 숫자 앞의 0만 제거」.
void main() {
  test('the zeros before a number go, and the number keeps its last digit',
      () {
    for (final (name, stripped) in [
      ('0001', '1'),
      ('0010', '10'),
      ('10', '10'),
      ('100', '100'),
      ('0', '0'),
      ('000', '0'),
      ('A001', 'A1'),
      ('A001_02', 'A1_2'),
      ('03a', '3a'),
      ('a', 'a'),
      ('', ''),
    ]) {
      expect(withoutLeadingZeros(name), stripped, reason: name);
    }
  });
}
