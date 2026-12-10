import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/press_aftermath.dart';

/// H121 · F-642 (검증/서피스 2026-12-04): what came after a press, how long
/// after it and by whom ([PressAftermath]).
void main() {
  var now = 0;
  setUp(() {
    now = 0;
    PressAftermath.debugMicros = () => now;
    PressAftermath.forget();
  });
  tearDown(() {
    PressAftermath.debugMicros = null;
    PressAftermath.forget();
  });

  test('before a press nothing is kept: the head, a dash, and its rows '
      'reserved empty', () {
    PressAftermath.heard(PressHeard.changed);
    expect(PressAftermath.lines(), [
      'PRESS  after it, ms  by',
      ' —',
      for (var row = 1; row < PressAftermath.kept; row += 1) '',
    ]);
  });

  test('a hearing says how long after the press it came, what it was, and '
      'the call it came from — past its own doors', () {
    now = 4000000;
    PressAftermath.pressed();
    now = 4000000 + 1152000;
    _theSeatLanding();
    final rows = PressAftermath.lines();
    expect(rows, hasLength(PressAftermath.kept + 1));
    expect(rows[1], startsWith(' +1152 changed  _theSeatLanding'));
    expect(rows[2], '');
  });

  test('a notifier\'s change is named by who set it — past the setter and '
      'the listener that heard it', () {
    final channel = ValueNotifier<int>(0);
    channel.addListener(_heardThePreview);
    PressAftermath.pressed();
    _theDragStep(channel);
    expect(PressAftermath.lines()[1], startsWith(' +0 preview  _theDragStep'));
  });

  test('each kind says its own word', () {
    PressAftermath.pressed();
    for (final what in PressHeard.values) {
      PressAftermath.heard(what);
    }
    expect(PressAftermath.lines().skip(1).take(PressHeard.values.length), [
      for (final what in PressHeard.values)
        startsWith(' +0 ${what.word}  '),
    ]);
  });

  test('only the first ${PressAftermath.kept} are kept, none past the '
      'window, and a press hears anew', () {
    PressAftermath.pressed();
    for (var heard = 0; heard < PressAftermath.kept + 2; heard += 1) {
      now += 1000;
      PressAftermath.heard(PressHeard.stood);
    }
    final rows = PressAftermath.lines();
    expect(rows.last, startsWith(' +${PressAftermath.kept} stood'));

    now = 100000000;
    PressAftermath.pressed();
    now += PressAftermath.withinMicros + 1;
    PressAftermath.heard(PressHeard.stale);
    expect(PressAftermath.lines()[1], ' —', reason: 'past the window');

    now = 200000000;
    PressAftermath.pressed();
    now += PressAftermath.withinMicros;
    PressAftermath.heard(PressHeard.previewGone);
    expect(PressAftermath.lines()[1], startsWith(' +3000 no preview'));
  });
}

void _theSeatLanding() => PressAftermath.heard(PressHeard.changed);

/// As the session's own listener on its drag preview is named.
void _heardThePreview() => PressAftermath.heard(PressHeard.previewed);

void _theDragStep(ValueNotifier<int> channel) => channel.value += 1;
