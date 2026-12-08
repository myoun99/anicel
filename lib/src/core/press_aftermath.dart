import 'package:flutter/foundation.dart' show visibleForTesting;

import 'call_chain.dart';
import 'stroke_by_the_span.dart';

/// What [PressAftermath] hears after a press: a session announcement, the
/// drag preview written, or a tile shown from before.
enum PressHeard {
  /// The session announced a change (`EditorSessionManager.notifyListeners`).
  changed('changed'),

  /// The session announced a stand that moved nothing else
  /// (`EditorSessionManager.notifyStood`).
  stood('stood'),

  /// The drag preview was written (`EditorSessionManager.dragPreview`): a
  /// drag's step, as the rows it moves show it — no announcement carries
  /// it.
  previewed('preview'),

  /// The drag preview was emptied: the rows show what the project holds.
  previewGone('no preview'),

  /// A timeline grid row was shown a tile of the look it had before
  /// (`TimelineGridTileStore.tileFor`, its stale arm).
  stale('stale'),

  /// A timeline grid row was shown other spans' tiles standing in
  /// (`TimelineGridTileStore.tileFor`'s stand-in arm, or `standInFor`).
  standIn('stand-in');

  const PressHeard(this.word);

  /// What its row says it was.
  final String word;
}

/// 🔬WHAT CAME AFTER THE NEWEST PRESS, BY WHOM: from any press the window
/// hears (`HomePage`'s global pointer route), the first [kept] of what
/// [PressHeard] names within [withinMicros] — how long after the press,
/// and the calls it came down, nearest first. The debug window writes
/// them.
///
/// 🔬H121 · F-642 (검증/서피스 2026-12-04 16:3x, a Surface Pro 11, a profile
/// build of 880c9c149, S5_BA): a block's edge dragged and held showed its
/// row's picture from the press again for one frame at the press +1254–
/// 1294 ms, fourteen of fourteen — not after its first step, not after a
/// hover — and a rectangle held on the canvas went at the press +1260–1286
/// ms the same rest; neither in a widget test, nor in a small file. Its
/// grip still pressed in that frame and the next the step before, the drag
/// went on: something of the app's around the press +1.15 s draws the row
/// again and takes the shape back. These name what.
///
/// 🚨COUNTED ALWAYS, as the stroke's spans are ([StrokeByTheSpan]): an
/// instrument counting only while the window is up hid what it was set to
/// find (12-01). What a hearing costs past the [kept]: the clock read; and
/// one of the [kept], the stack taken — named only as the window writes it.
abstract final class PressAftermath {
  /// How many hearings are kept after a press: what a held drag's press,
  /// steps, release and what came between them call.
  static const int kept = 8;

  /// How long after a press a hearing is kept: past the shape held still
  /// (F-642 — its press +1.26 s) and the drag's release.
  static const int withinMicros = 3000000;

  /// The clock the press is counted by — a test's own where it says one.
  @visibleForTesting
  static int Function()? debugMicros;

  static int _micros() =>
      debugMicros?.call() ?? DateTime.now().microsecondsSinceEpoch;

  /// When the newest press came — none till one did.
  static int? _pressedAt;

  /// What was heard since.
  static final List<_Heard> _heard = [];

  /// The calls a hearing names past its own: the doors it came through —
  /// an announcement, a notifier's value set and the listener that heard
  /// it, a tile asked for — and a closure, which names nothing.
  static const Set<String> _doors = {
    'heard',
    'notifyListeners',
    'notifyChanged',
    'notifyStood',
    'value=',
    '_heardThePreview',
    'tileFor',
    'standInFor',
    '_shownStandingIn',
    '<anonymous closure>',
  };

  /// A press came now: heard anew from here.
  static void pressed() {
    _pressedAt = _micros();
    _heard.clear();
  }

  /// [what] came now — kept, with who it came from, while it is one of the
  /// first [kept] within [withinMicros] of the press.
  static void heard(PressHeard what) {
    final at = _pressedAt;
    if (at == null || _heard.length >= kept) {
      return;
    }
    final after = _micros() - at;
    if (after > withinMicros) {
      return;
    }
    _heard.add((after: after, what: what, trace: StackTrace.current));
  }

  /// The rows as the debug window writes them: the head, then a row for
  /// each of the [kept] — what was heard and by whom, or empty — whatever
  /// was heard.
  static List<String> lines() => [
    'PRESS  after it, ms  by',
    for (var row = 0; row < kept; row += 1)
      switch (_heard.elementAtOrNull(row)) {
        final heard? => _rowOf(heard),
        null => row == 0 ? ' —' : '',
      },
  ];

  static String _rowOf(_Heard heard) => callChainRows(
    ' +${heard.after ~/ 1000} ${heard.what.word}  ',
    callChainOf(heard.trace).where((name) => !_doors.contains(name)),
    width: StrokeByTheSpan.rowWidth,
    rows: 1,
  ).first;

  /// No press heard yet.
  static void forget() {
    _pressedAt = null;
    _heard.clear();
  }
}

/// One hearing: how long after the press, what, and the stack it came down.
typedef _Heard = ({int after, PressHeard what, StackTrace trace});
