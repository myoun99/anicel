import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/affected_tests.dart';

/// 관제 2027-01-02: 「Impeller 꼬리표의 열 파일은 `--few` 로 덜지 말고, 닿으면
/// 언제나 관문이 묻게」.
void main() {
  test('🚨a file of the Impeller tester near a change is asked however many '
      'tests import what changed, and no other is', () {
    const read = {
      'test/shown_test.dart': '$impellerTagMarker\nlibrary;\n',
      'test/plain_test.dart': 'void main() {}',
      'test/gpu_test.dart': '$gpuTagMarker\nlibrary;\n',
    };
    final asked = [...read.keys, 'test/taken_away_test.dart'];
    expect(neverSpared(asked, (path) => read[path]), [
      'test/shown_test.dart',
    ]);
  });

  test('and the run that leaves the hubs out asks them so', () {
    final tool = File('tool/affected_tests.dart').readAsStringSync();
    expect(tool, matches(RegExp(r'if \(spared != null\)\s+\.\.\.neverSpared\(')));
  });
}
