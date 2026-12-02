import 'dart:ui' show Offset;

/// How a contact's points came in, each at its own time (`PenPath`): how
/// many, how long after the press the first move's came, and the longest
/// wait between two — in the stroke's opening and in all of it. The input
/// inspector's `path` line ([said]).
///
/// 🗣️F-611 (유저 2026-11-18, iPhone build 1093, a finger on a new
/// project's first cel): 「처음구간이 직선으로 이어짐 … 몇번을 그어도
/// 똑같음」. The line the app lays from the points it is handed is round
/// (the whole app under a test, 0.998), so what the phone hands it in the
/// opening is the question, and only the phone can answer it: a wait of
/// about 100 ms in [opening] says the points of that stretch never came in
/// apart — the OS kept them, or they came merged and no datum took them —,
/// one of a frame's length that they came and the line was laid straight
/// from them.
///
/// 🗣️F-611 (12-03, build 1105): the opening wait came back a frame long
/// (`1st=21ms open=21ms max=21ms`, every later wait ~4 ms) — the points
/// came, and the first step's chord is the straight. How FAR that first
/// step reaches says why the OS gave none before it: about the same reach
/// stroke after stroke says it holds a touch's first moves until the
/// finger leaves a ring (⚠️unverified), a short one that the hand rested.
/// `1st=21ms/9pt` — logical pixels, an iPhone's points.
class PenPathTally {
  /// The stretch after the press the `open` wait is taken over — longer
  /// than the user's 「약 0.1초」, so a wait that ends past it still counts.
  static const Duration opening = Duration(milliseconds: 150);

  Duration? _pressed;
  Offset? _pressedWhere;
  Duration? _last;
  int _points = 0;
  Duration? _firstMove;
  double? _firstStep;
  Duration _openingWait = Duration.zero;
  Duration _longestWait = Duration.zero;

  /// A contact's first point, at [at] and [where]: the count starts afresh.
  void press(Duration at, Offset where) {
    _pressed = at;
    _pressedWhere = where;
    _last = at;
    _points = 1;
    _firstMove = null;
    _firstStep = null;
    _openingWait = Duration.zero;
    _longestWait = Duration.zero;
  }

  /// The contact's next point, at [at] and [where] — nothing before its
  /// [press].
  void take(Duration at, Offset where) {
    final pressed = _pressed;
    final pressedWhere = _pressedWhere;
    final last = _last;
    if (pressed == null || pressedWhere == null || last == null) {
      return;
    }
    final wait = at - last;
    _points += 1;
    _last = at;
    if (_firstMove == null) {
      _firstMove = wait;
      _firstStep = (where - pressedWhere).distance;
    }
    if (wait > _longestWait) {
      _longestWait = wait;
    }
    if (at - pressed <= opening && wait > _openingWait) {
      _openingWait = wait;
    }
  }

  /// The `path` line of the contact counted since its [press] — and the
  /// count let go of; null when no point came.
  String? said() {
    if (_pressed == null) {
      return null;
    }
    final line =
        'path pts=$_points'
        ' 1st=${_ms(_firstMove)}${_pt(_firstStep)}'
        ' open=${_ms(_openingWait)}'
        ' max=${_ms(_longestWait)}';
    _pressed = null;
    _pressedWhere = null;
    _last = null;
    return line;
  }

  static String _pt(double? step) =>
      step == null ? '' : '/${step.round()}pt';

  static String _ms(Duration? wait) {
    if (wait == null) {
      return '-';
    }
    final ms = wait.inMicroseconds / Duration.microsecondsPerMillisecond;
    return '${ms.round()}ms';
  }
}
