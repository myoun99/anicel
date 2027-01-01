import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'temp_dir.dart';
import 'what_the_analyzer_built.dart';

/// Card the-scan-that-resolves-the-lib-is-every-gates-floor.
void main() {
  late Directory folder;
  late File file;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-analyzer-built');
    file = File('${folder.path}/under/models');
  });
  tearDown(() => deleteTempQuietly(folder));

  Uint8List of(int length, [int value = 7]) =>
      Uint8List(length)..fillRange(0, length, value);

  WhatTheAnalyzerBuilt open({int most = 1000}) =>
      WhatTheAnalyzerBuilt(file, most: most);

  test('what one run built, the next is handed', () {
    open()
      ..putGet('a', of(3))
      ..putGet('b.한글', of(0))
      ..keep();
    final next = open();
    expect(next.get('a'), of(3));
    expect(next.get('b.한글'), isEmpty);
    expect(next.get('c'), isNull);
  });

  test('what a run did not ask for stays while there is room, and goes first '
      'where there is none', () {
    open()
      ..putGet('old', of(300))
      ..putGet('used', of(300))
      ..keep();
    (open()..get('used')).keep();
    expect(open().get('old'), isNotNull, reason: 'there was room');

    (open(most: 700)
          ..get('used')
          ..putGet('new', of(300)))
        .keep();
    final next = open();
    expect(
      [for (final key in ['old', 'used', 'new']) next.get(key) != null],
      [false, true, true],
    );
    expect(file.lengthSync(), lessThanOrEqualTo(700));
  });

  test('a file cut short, or no such file at all, holds nothing', () {
    open()
      ..putGet('a', of(3))
      ..putGet('b', of(300))
      ..keep();
    file.writeAsBytesSync(file.readAsBytesSync().sublist(0, 100));
    expect([open().get('a'), open().get('b')], [null, null]);

    file.writeAsStringSync('something else');
    expect(open().get('a'), isNull);
  });
}
