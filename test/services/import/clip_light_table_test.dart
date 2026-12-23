import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/import/clip_container.dart';
import 'package:anicel/src/services/import/clip_light_table.dart';

import 'clip_test_builder.dart';

/// A light table's record read for what was put up on it — against records
/// built in the shape the files hold ([lightTableInfoBytes]).
void main() {
  const a = '0f1e2d3c4b-4b5a-6978-8796-a5b4c3d2e1';
  const b = '1111222233-3333-4444-5555-6666777788';
  const c = 'AAAABBBBCC-CCCC-DDDD-EEEE-FFFF000011';

  test('the records built here are as long as the files\' own', () {
    expect(lightTableInfoBytes(const []), hasLength(15));
    expect(
      lightTableInfoBytes([(layer: a, itself: true, file: '')]),
      hasLength(393),
    );
  });

  test('🎯the layers put up are named, and the cel standing on its own '
      'table is none of them', () {
    expect(clipLayersOnLightTable(lightTableInfoBytes(const [])), isEmpty);
    expect(
      clipLayersOnLightTable(
        lightTableInfoBytes([(layer: a, itself: true, file: '')]),
      ),
      isEmpty,
      reason: 'a table only switched on',
    );
    expect(
      clipLayersOnLightTable(
        lightTableInfoBytes([
          (layer: a, itself: false, file: ''),
          (layer: b, itself: true, file: ''),
          (layer: c, itself: false, file: r'C:\下絵\1.png'),
        ]),
      ),
      {
        '0f1e2d3c4b4b5a69788796a5b4c3d2e1',
        'aaaabbbbccccccddddeeeeffff000011',
      },
    );
  });

  test('a path of more letters than a byte counts is stepped over', () {
    expect(
      clipLayersOnLightTable(
        lightTableInfoBytes([
          (layer: a, itself: false, file: 'x' * 300),
          (layer: b, itself: false, file: ''),
        ]),
      ),
      hasLength(2),
    );
  });

  test('🚨a record cut anywhere is refused as a file that cannot be read, '
      'and so is one whose lengths run past it', () {
    final whole = lightTableInfoBytes([(layer: a, itself: false, file: '')]);
    for (var length = 0; length < whole.length; length += 1) {
      expect(
        () => clipLayersOnLightTable(Uint8List.sublistView(whole, 0, length)),
        throwsA(isA<ClipFormatException>()),
        reason: '$length bytes of it',
      );
    }
    for (final first in [0x7f, 0xff]) {
      expect(
        () => clipLayersOnLightTable(
          Uint8List.fromList([1, 1, 8, first, ...List.filled(7, 0xff), 1, 2]),
        ),
        throwsA(isA<ClipFormatException>()),
        reason: 'a name of as many bytes as eight can count, from $first',
      );
    }
    expect(
      () => clipLayersOnLightTable(
        Uint8List.fromList([
          ...lightTableInfoBytes(const []).sublist(0, 14),
          1,
          1,
          0x06,
          0,
        ]),
      ),
      throwsA(isA<ClipFormatException>()),
      reason: 'an item that is no record',
    );
  });
}
