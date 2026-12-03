import 'dart:convert';

import 'package:anicel/src/core/run_count.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/movie_cel.dart';
import 'package:anicel/src/services/editing/run_id_mint.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-drawing-is-three-objects-on-the-dart-heap (유저 2026-12-03, -Q1
/// 「B+C 한 라운드」): a drawing the app makes is named by a number of the
/// run's count — no string, no object — and a drawing named after another's
/// is spelled, with the number in its spelling marked.
void main() {
  const row = LayerId('a-row');

  test('🎯a drawing made is a number of the run, each one past the last',
      () {
    final first = mintFrameId(row);
    final second = mintFrameId(row);

    expect(first.value, isA<int>());
    expect(second.value as int, greaterThan(first.value as int));
  });

  test('a number read from a file moves the run past it: no drawing made '
      'after it can be it', () {
    final far = countedSoFar() + 1000;
    final read = FrameId.fromJson({'value': far});

    expect(read.value, far);
    expect(mintFrameId(row).value as int, greaterThan(far));
  });

  test('its JSON is the number or the spelling under one key, both ways', () {
    final counted = mintFrameId(row);
    const spelled = FrameId('a-drawing');

    for (final id in [counted, spelled]) {
      final json = jsonDecode(jsonEncode(id.toJson())) as Map<String, dynamic>;
      expect(FrameId.fromJson(json), id);
    }
    expect(counted.toJson(), {'value': counted.value});
    expect(spelled.toJson(), {'value': 'a-drawing'});
  });

  test('its spelling spells it back, and a number is never a drawing spelled '
      'with its digits', () {
    final counted = mintFrameId(row);
    final digits = FrameId('${counted.value}');

    expect(FrameId.ofSpelling(counted.spelling), counted);
    expect(FrameId.ofSpelling(digits.spelling), digits);
    expect(counted.spelling, isNot(digits.spelling));
    expect(counted, isNot(digits));
  });

  test('a movie cel of a counted drawing reads its drawing back', () {
    final held = mintFrameId(row);
    final cel = movieCelFrameId(held, 12);

    expect(movieCelOf(cel), (held: held, elapsed: 12));
    expect(movieCelOf(held), isNull, reason: 'a drawing is no movie cel');
  });

  test('a mirror of a counted drawing is not the mirror of one spelled with '
      'its digits', () {
    final base = mintFrameId(row);

    expect(
      attachedMirrorCelId(row, base),
      isNot(attachedMirrorCelId(row, FrameId('${base.value}'))),
    );
    expect(attachedMirrorCelId(row, base), attachedMirrorCelId(row, base));
  });

  test('a conte block\'s handwriting id is spelled, never a number: its memo '
      'is a plain string no read counts past', () {
    final ink = mintConteInkId();

    expect(int.tryParse(ink), isNull);
    expect(ink, isNot(mintConteInkId()));
  });
}
