import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:anicel/src/core/inflate_into.dart';
import 'package:flutter_test/flutter_test.dart';

/// A zlib stream inflated into where its bytes go, a piece at a time
/// ([inflateInto]).
void main() {
  // Past the codec's own piece (64 KiB), so several come.
  final bytes = Uint8List.fromList([
    for (var i = 0; i < 200000; i += 1) (i * 37 + i ~/ 251) & 0xff,
  ]);
  final deflated = Uint8List.fromList(zlib.encode(bytes));

  test('it is there whole, however many pieces it comes in', () {
    final into = Uint8List(bytes.length);
    expect(inflateInto(deflated, into), bytes.length);
    expect(into, bytes);
  });

  test('what lies past the room is counted and not written, what it does '
      'not reach left as it was', () {
    final short = Uint8List(150000);
    expect(inflateInto(deflated, short), bytes.length);
    expect(short, bytes.sublist(0, short.length));

    final long = Uint8List(bytes.length + 3)..fillRange(0, bytes.length + 3, 7);
    expect(inflateInto(deflated, long), bytes.length);
    expect(long.sublist(0, bytes.length), bytes);
    expect(long.sublist(bytes.length), [7, 7, 7]);
  });

  test('bytes that are no zlib stream throw a format exception', () {
    expect(
      () => inflateInto(Uint8List.fromList([1, 2, 3, 4]), Uint8List(8)),
      throwsFormatException,
    );
  });
}
