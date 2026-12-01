import 'dart:typed_data';

import 'package:anicel/src/services/import/picture_print.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a .tvpp bake asks of two drawings a layer names alike
/// ([PicturePrinter]): the same print for the same rows where they lie, and
/// another for any byte or place that differs.
void main() {
  PicturePrint printOf(Map<int, List<int>> rows) {
    final printer = PicturePrinter();
    rows.forEach((y, bytes) => printer.add(y, Uint8List.fromList(bytes)));
    return printer.print;
  }

  final row = [for (var i = 0; i < 4 * 13; i += 1) (i * 37) & 0xff];

  test('the same rows where they lie print the same', () {
    expect(printOf({3: row, 9: row}), printOf({3: [...row], 9: [...row]}));
    expect(printOf({}), printOf({}));
  });

  test('a byte, a place or a row more prints another', () {
    final base = printOf({3: row, 9: row});
    for (var at = 0; at < row.length; at += 1) {
      final changed = [...row]..[at] ^= 1;
      expect(printOf({3: row, 9: changed}), isNot(base), reason: 'byte $at');
    }
    expect(printOf({3: row, 10: row}), isNot(base), reason: 'another row');
    expect(printOf({3: row}), isNot(base), reason: 'a row fewer');
    expect(printOf({3: row, 9: row, 12: row}), isNot(base));
    expect(printOf({3: row, 9: [...row, 0, 0, 0, 0]}), isNot(base));
  });
}
