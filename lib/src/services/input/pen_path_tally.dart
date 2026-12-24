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
///
/// 🗣️F-611 again (유저 2026-12-13, build 1109: 「첫 스트로크 직선 아직도
/// 안고쳐져있네」): the arc that fills the hole was in that build, and no
/// line from the phone said whether a stroke took it. A finger whose landing
/// is laid says what came of it ([noteArc]): `arc=filled/4.2px let=7/33ms` —
/// laid along an arc bent that far off its chord in canvas pixels, seven
/// samples let go over 33 ms — or `straight` (a corner, or a lift right past
/// it), or `lift` (within it, laid as reported). Any other says none. And how
/// it opened: `straight=39px press=in/28px` — straight that far from the
/// press, and the press that far inside the turn the hand went on in, or
/// `out` of it.
/// The same build's stroke came in with no hole (`1st=4ms/6pt`) and its
/// start still showed straight — so the line also says how long the points
/// the OS handed in ran straight from the press ([straightRun]): `run=…`.
/// A long run says the phone gave a straight start; a short one under a
/// straight start says the app laid it so.
class PenPathTally {
  /// The stretch after the press the `open` wait is taken over — longer
  /// than the user's 「약 0.1초」, so a wait that ends past it still counts.
  static const Duration opening = Duration(milliseconds: 150);

  /// How far off its chord a point may lie and still be on a straight
  /// run ([straightRun]) — under the half point a circle of 60 pt bends
  /// a chord of 20 pt by.
  static const double straightWithin = 0.5;

  Duration? _pressed;
  Offset? _pressedWhere;
  Duration? _last;
  int _points = 0;
  Duration? _firstMove;
  double? _firstStep;
  Duration _openingWait = Duration.zero;
  Duration _longestWait = Duration.zero;
  String? _arc;
  final List<({Duration at, Offset where})> _opened = [];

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
    _arc = null;
    _opened
      ..clear()
      ..add((at: at, where: where));
  }

  /// What came of the arc the landing of the contact counted since its
  /// [press] is laid along, as the line [said] puts it after `arc=`.
  void noteArc(String said) {
    if (_pressed != null) {
      _arc = said;
    }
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
    if (at - pressed <= opening) {
      _opened.add((at: at, where: where));
      if (wait > _openingWait) {
        _openingWait = wait;
      }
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
        ' max=${_ms(_longestWait)}'
        ' run=${_run(straightRun(_opened))}'
        '${_arc == null ? '' : ' arc=$_arc'}';
    _pressed = null;
    _pressedWhere = null;
    _last = null;
    return line;
  }

  /// The longest run of [points] from the first that lies straight: the
  /// last point such that every one before it lies within [straightWithin]
  /// of the chord from the first to it — how long after the first, and how
  /// far from it. Null for fewer than two points.
  static ({Duration took, double reach})? straightRun(
    List<({Duration at, Offset where})> points,
  ) {
    if (points.length < 2) {
      return null;
    }
    final from = points.first;
    var end = 1;
    for (var last = 2; last < points.length; last += 1) {
      final to = points[last].where;
      final straight = points
          .sublist(1, last)
          .every(
            (point) =>
                _offTheChord(point.where, from.where, to) <= straightWithin,
          );
      if (straight) {
        end = last;
      }
    }
    final reached = points[end];
    return (
      took: reached.at - from.at,
      reach: (reached.where - from.where).distance,
    );
  }

  /// How far [point] lies from the segment [a]–[b].
  static double _offTheChord(Offset point, Offset a, Offset b) {
    final chord = b - a;
    final length2 = chord.distanceSquared;
    if (length2 == 0) {
      return (point - a).distance;
    }
    final along = (((point - a).dx * chord.dx + (point - a).dy * chord.dy) /
            length2)
        .clamp(0.0, 1.0);
    return (point - (a + chord * along)).distance;
  }

  static String _run(({Duration took, double reach})? run) =>
      run == null ? '-' : '${_ms(run.took)}/${run.reach.round()}pt';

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
