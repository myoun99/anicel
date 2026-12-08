import 'package:anicel/src/core/stroke_by_the_span.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🔬WHAT THE APP DID THROUGH THE NEWEST STROKE, BY THE SPAN
/// ([StrokeByTheSpan]; card the-first-stroke-on-a-cel-just-moved-to-stalls-
/// a-fifth-of-a-second, 검증/서피스 2026-12-01 21:38): a line that stood at
/// a quarter till its pen lifted, eight strokes of eight, only while the
/// debug window was shut — read after the fact, by which row is empty in
/// the spans it stood.
void main() {
  const span = StrokeByTheSpan.spanMicros;
  const pressedAt = 7000000;
  var now = pressedAt;

  setUp(() {
    now = pressedAt;
    StrokeByTheSpan.debugMicros = () => now;
    StrokeByTheSpan.forget();
  });
  tearDown(() {
    StrokeByTheSpan.debugMicros = null;
    StrokeByTheSpan.forget();
  });

  String rowOf(StrokeDid what) => StrokeByTheSpan.lines().singleWhere(
    (line) => line.startsWith(' ${what.row.padRight(7)}'),
  );

  /// The rows of who emptied the overlay: the last two.
  List<String> emptiedRows() {
    final lines = StrokeByTheSpan.lines();
    return lines.sublist(lines.length - 2);
  }

  test('every row is there with no stroke pressed, none counted and no '
      'lift — and what happens before a press is no stroke\'s', () {
    StrokeByTheSpan.did(StrokeDid.points);
    StrokeByTheSpan.lifted();

    final lines = StrokeByTheSpan.lines();
    expect(lines.first, 'STROKE  by 50 ms  lift —');
    expect(lines, hasLength(1 + StrokeDid.values.length + 2));
    expect(emptiedRows(), [' emptied by —', '']);
    for (final what in StrokeDid.values) {
      expect(
        rowOf(what),
        ' ${what.row.padRight(7)}${'.' * StrokeByTheSpan.spans}',
        reason: what.name,
      );
    }
  });

  test('each is counted in the span it fell in from the press: the first '
      'holds the press\'s own and all short of a span after, the last '
      'ends where the spans do', () {
    StrokeByTheSpan.pressed();
    StrokeByTheSpan.did(StrokeDid.points);
    now = pressedAt + span - 1;
    StrokeByTheSpan.did(StrokeDid.points);
    now = pressedAt + span;
    StrokeByTheSpan.did(StrokeDid.points);
    now = pressedAt + span * StrokeByTheSpan.spans - 1;
    StrokeByTheSpan.did(StrokeDid.steps, 3);
    now = pressedAt + span * StrokeByTheSpan.spans;
    StrokeByTheSpan.did(StrokeDid.steps);

    expect(StrokeByTheSpan.counted(StrokeDid.points).take(3), [2, 1, 0]);
    expect(
      StrokeByTheSpan.counted(StrokeDid.steps),
      [...List.filled(StrokeByTheSpan.spans - 1, 0), 3],
      reason: 'past the last span, of no span',
    );
    expect(
      StrokeByTheSpan.counted(StrokeDid.queued),
      everyElement(0),
      reason: 'a row counts its own',
    );
  });

  // 🔬F-642 (검증/서피스 2026-12-04): a rectangle held went from the screen
  // at its press +1.26–1.33 s, and its lift came past 2 s.
  test('what comes 1.33 s after the press is counted, and so is what comes '
      'at 2.3 s', () {
    StrokeByTheSpan.pressed();
    now = pressedAt + 1330000;
    StrokeByTheSpan.did(StrokeDid.cleared);
    now = pressedAt + 2300000;
    StrokeByTheSpan.did(StrokeDid.up);

    expect(StrokeByTheSpan.counted(StrokeDid.cleared)[1330000 ~/ span], 1);
    expect(StrokeByTheSpan.counted(StrokeDid.up)[2300000 ~/ span], 1);
  });

  test('what happened at a time told after is counted where that time '
      'fell — and not at all where it was before the press', () {
    StrokeByTheSpan.pressed();
    now = pressedAt + span * 9;
    StrokeByTheSpan.didAt(StrokeDid.rasters, pressedAt + span * 4 + 10);
    StrokeByTheSpan.didAt(StrokeDid.rasters, pressedAt);
    StrokeByTheSpan.didAt(StrokeDid.rasters, pressedAt - 1);

    expect(
      StrokeByTheSpan.counted(StrokeDid.rasters).take(6),
      [1, 0, 0, 0, 1, 0],
    );
  });

  test('a row writes a character a span: none, the count to nine, and '
      'more than nine', () {
    StrokeByTheSpan.pressed();
    StrokeByTheSpan.did(StrokeDid.asked, 9);
    now = pressedAt + span * 2;
    StrokeByTheSpan.did(StrokeDid.asked, 10);
    now = pressedAt + span * 3;
    StrokeByTheSpan.did(StrokeDid.asked);

    expect(
      rowOf(StrokeDid.asked),
      ' asked  9.+1${'.' * (StrokeByTheSpan.spans - 4)}',
    );
  });

  test('the lift is written by how long after the press it came, and a '
      'press after it counts anew: nothing of the stroke before, no lift', () {
    StrokeByTheSpan.pressed();
    StrokeByTheSpan.did(StrokeDid.up);
    now = pressedAt + 603999;
    StrokeByTheSpan.lifted();
    expect(StrokeByTheSpan.lines().first, 'STROKE  by 50 ms  lift 603 ms');

    now = pressedAt + 4000000;
    StrokeByTheSpan.pressed();
    expect(StrokeByTheSpan.lines().first, 'STROKE  by 50 ms  lift —');
    expect(StrokeByTheSpan.counted(StrokeDid.up), everyElement(0));
    StrokeByTheSpan.did(StrokeDid.up);
    expect(StrokeByTheSpan.counted(StrokeDid.up).first, 1);
  });

  // 🔬F-642 (검증/서피스 2026-12-04 09:3x): a held rectangle went from the
  // screen as its overlay emptied, and the rows said when alone.
  test('the overlay emptied is counted, and the first time since the press '
      'is written with how long after it came and who emptied it — none '
      'before a press, none after a press anew', () {
    _emptiedBy();
    expect(emptiedRows(), [' emptied by —', '']);

    StrokeByTheSpan.pressed();
    now = pressedAt + span * 23 + 1234;
    _emptiedBy();
    now = pressedAt + span * 40;
    StrokeByTheSpan.emptied();

    expect(StrokeByTheSpan.counted(StrokeDid.cleared)[23], 1);
    expect(StrokeByTheSpan.counted(StrokeDid.cleared)[40], 1);
    expect(
      emptiedRows().first,
      startsWith(' emptied by +1151 ms  _emptiedBy < '),
    );

    StrokeByTheSpan.pressed();
    expect(emptiedRows(), [' emptied by —', '']);
  });

  // The debug window's column holds a row whole on the Galaxy Tab
  // (the_debug_window_fits_the_galaxy_tab_test.dart): the line of who
  // emptied it runs no wider, and names its calls whole.
  // 🔬F-642 (검증/서피스 12-04 14:2x): one row said 「reset < resetOverlay」
  // and the call that asked for it went on past it.
  test('the rows of who emptied the overlay are no wider than a row, its '
      'calls named whole, the nearest first — those past the first row on '
      'the second', () {
    StrokeByTheSpan.pressed();
    now = pressedAt + span * 30;
    _emptiedThroughACallWithAVeryLongName();

    final [first, second] = emptiedRows();
    final row = rowOf(StrokeDid.cleared);
    for (final line in [first, second]) {
      expect(line.length, lessThanOrEqualTo(row.length), reason: line);
    }
    expect(first, ' emptied by +1500 ms  _aCallerWhoseNameIsLongToo');
    expect(second, startsWith('   < _emptiedThroughACallWithAVeryLongName'));
    final named = [
      ...first.substring(' emptied by +1500 ms  '.length).split(' < '),
      ...second.substring('   < '.length).split(' < '),
    ];
    expect(
      named,
      everyElement(isNot(contains('.'))),
      reason: 'members by their names alone',
    );
  });

  test('a nearest call named past what the row holds is named still — '
      'a row names one at least', () {
    StrokeByTheSpan.pressed();
    _aNearestCallerWhoseNameRunsPastWhatTheRowHolds();

    final [first, second] = emptiedRows();
    expect(
      first,
      ' emptied by +0 ms  _aNearestCallerWhoseNameRunsPastWhatTheRowHolds',
    );
    expect(second, startsWith('   < '));
  });
}

/// Empties the overlay as [_toldBy] tells it, a call down.
void _emptiedBy() => _toldBy();

/// What tells the span the overlay emptied (the overlay's own, in the app).
void _toldBy() => StrokeByTheSpan.emptied();

/// [_aCallerWhoseNameIsLongToo], a call down from a name as long.
void _emptiedThroughACallWithAVeryLongName() => _aCallerWhoseNameIsLongToo();

/// Empties the overlay as [_toldBy] tells it.
void _aCallerWhoseNameIsLongToo() => _toldBy();

/// Empties the overlay as [_toldBy] tells it, under a name past a row.
void _aNearestCallerWhoseNameRunsPastWhatTheRowHolds() => _toldBy();
