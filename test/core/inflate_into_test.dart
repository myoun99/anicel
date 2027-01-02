import 'dart:io' show zlib;
import 'dart:math' as math;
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
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    expect(() => inflateInto(bytes, Uint8List(8)), throwsFormatException);
    expect(
      () => InflatedRun(bytes).next(Uint8List(8)),
      throwsFormatException,
    );
  });

  group('asked for a length at a time ([InflatedRun])', () {
    /// [deflated], asked for [step] bytes at a time until [length] of them
    /// have come.
    List<int> asked(Uint8List deflated, {required int step, int? length}) {
      final run = InflatedRun(deflated);
      final into = Uint8List(step);
      final out = <int>[];
      while (out.length < (length ?? bytes.length)) {
        run.next(into);
        out.addAll(into);
      }
      return out;
    }

    test('it is the same, whatever the length', () {
      for (final step in [1000, 4001, bytes.length]) {
        final out = asked(deflated, step: step);
        expect(out.sublist(0, bytes.length), bytes, reason: '$step');
        expect(out.skip(bytes.length), everyElement(0));
      }
    });

    test('so is one too long to go in at once', () {
      final random = math.Random(7);
      final noise = Uint8List.fromList([
        for (var i = 0; i < 300000; i += 1) random.nextInt(256),
      ]);
      final packed = Uint8List.fromList(zlib.encode(noise));
      expect(packed.length, greaterThan(200000), reason: '⛔premise');
      expect(
        asked(packed, step: 7000, length: noise.length).sublist(0, 300000),
        noise,
      );
    });

    test('what it has no bytes for is zero', () {
      final run = InflatedRun(Uint8List.fromList(zlib.encode([5, 6])));
      final into = Uint8List.fromList([9, 9, 9, 9]);
      run.next(into);
      expect(into, [5, 6, 0, 0]);
      run.next(into..fillRange(0, 4, 9));
      expect(into, [0, 0, 0, 0]);
    });
  });
}
