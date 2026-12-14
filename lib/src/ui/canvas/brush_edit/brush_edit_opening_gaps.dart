part of '../interactive_brush_edit_canvas_view.dart';

/// THE GAPS of an opening that fills them
/// ([_BrushEditOpening.fillsItsGapsOf]) — where the next leaves from and
/// which way, the samples it holds, and what came of those laid — as their
/// own object.
///
/// 🚨A collaborator carved out of [_BrushEditOpening] (2026-12-13): the
/// runs (F-611 again) took that class past the six hundred lines the
/// clean-code ratchet holds, and they are one job the opening asks three
/// things of — whether a gap still waits, the curve it is laid along, and
/// to go on past it. It paints nothing: the opening lays the curve.
class _OpeningGaps {
  /// Where the next gap leaves from: the press, then each point the device
  /// measured past a gap ([_held]).
  _WaitingSample? _from;

  /// The way the line leaves [_from] — the way the gap before it arrived
  /// there; null at the press, which has no way of its own ([gapCurve]).
  StrokeWay? _leaving;

  /// The samples held since [_from], the oldest first, while the device
  /// may not have measured them: the first move — the hole UIKit leaves
  /// after a press —, and then any run it drew straight ([runsStraight]).
  /// The last is the point it measured, the ones before it the run's.
  ///
  /// 🗣️F-611 again (유저 2026-12-13, build 1109): the arc filled the first
  /// gap alone (12-03), and the runs past it opened every stroke straight.
  final List<_WaitingSample> _held = [];

  /// How many gaps the opening laid along a curve, how many of them were a
  /// run of the device's, the longest run, and the most any bent off its
  /// chord — the `arc` the `path` line says.
  ({int laid, int runs, Duration longest, double bend}) _laid = _none;

  static const _none = (laid: 0, runs: 0, longest: Duration.zero, bend: 0.0);

  /// The most samples a run is held for: twice the four or five 🔬build 1109
  /// drew between two points it measured, so a hand's line that runs
  /// straight is not held through the opening's whole patience.
  static const int _longestRun = 10;

  /// Where the next gap leaves from, while there is one.
  _WaitingSample? get from => _from;

  /// A contact begins with no gap, and nothing laid.
  void startContact() {
    drop();
    _laid = _none;
  }

  /// The first gap leaves from the [press].
  void leaveFrom(_WaitingSample press) => _from = press;

  /// Drops what is held, unpainted — the stroke's teardown.
  void drop() {
    _from = null;
    _leaving = null;
    _held.clear();
  }

  /// Holds [sample] as what may be a gap's.
  void hold(_WaitingSample sample) => _held.add(sample);

  /// Lets go of [sample], which ended the wait rather than joined it.
  void letGo(_WaitingSample sample) => _held.remove(sample);

  /// Whether the gap held still waits: for the move after its first sample,
  /// the way the hand went on, or while it runs straight ([runsStraight]) —
  /// toward a point the device has not handed yet.
  bool get awaits {
    final count = _held.length;
    return count == 1 ||
        count > 1 &&
            count <= _longestRun &&
            runsStraight(
              _from!.position,
              [for (final sample in _held.take(count - 1)) sample.position],
              _held.last.position,
            );
  }

  /// The curve the gap held is laid along ([gapCurve]), the point the device
  /// measured at its end, and the run it stands for — null where it is laid
  /// as the device reported it: nothing held, a lift before the way on is
  /// known, no curve there, or, past the first gap ([atThePress]), a step
  /// the device measured.
  _GapLaying? laying({required CanvasPoint? next, required bool atThePress}) {
    final from = _from;
    if (from == null || _held.isEmpty || next == null) {
      return null;
    }
    final end = _held.last;
    final run = _held.sublist(0, _held.length - 1);
    if (run.isEmpty && !atThePress) {
      return null;
    }
    final curve = gapCurve(
      from: from.position,
      to: end.position,
      next: next,
      leaving: _leaving,
      before: run.isEmpty ? null : run.last.position,
    );
    return curve == null ? null : (curve: curve, end: end, run: run);
  }

  /// What the `path` line says of the gaps' curves where a paint decides
  /// one (F-611 again, 12-13: whether a phone's stroke took them, said by
  /// the phone): how many were laid along a curve, how many of those were a
  /// run of the device's and the longest run, and the most one bent off its
  /// chord — or, of the first gap ([atThePress]), why it went straight.
  /// Null with nothing held.
  String? note(
    _GapLaying? laid, {
    required CanvasPoint? next,
    required bool atThePress,
  }) {
    final from = _from;
    if (from == null || _held.isEmpty) {
      return null;
    }
    if (laid != null) {
      _tally(laid, from: from);
    }
    final (laid: count, :runs, :longest, :bend) = _laid;
    if (count > 0) {
      return 'filled/${bend.toStringAsFixed(1)}px gaps=$count '
          'runs=$runs/${longest.inMilliseconds}ms';
    }
    if (atThePress) {
      return next != null ? 'straight' : 'lift';
    }
    return null;
  }

  void _tally(_GapLaying laid, {required _WaitingSample from}) {
    final bend = laidBezier(laid.curve.arc)
        .map(
          (point) => point.distanceToSegment(from.position, laid.end.position),
        )
        .fold(0.0, math.max);
    final span = laid.end.at - from.at;
    final before = _laid;
    _laid = (
      laid: before.laid + 1,
      runs: before.runs + (laid.run.isEmpty ? 0 : 1),
      longest: laid.run.isEmpty || span <= before.longest
          ? before.longest
          : span,
      bend: math.max(before.bend, bend),
    );
  }

  /// The next gap leaves from the end of the one just painted, the way the
  /// line arrived there.
  void pass(_GapLaying? laid) {
    final count = _held.length;
    if (count == 0) {
      return;
    }
    final end = _held.last;
    final before = count > 1 ? _held[count - 2] : _from!;
    _leaving = laid?.curve.arriving ?? _wayOf(before.position, end.position);
    _from = end;
    _held.clear();
  }

  static StrokeWay? _wayOf(CanvasPoint from, CanvasPoint to) {
    final length = from.distanceTo(to);
    return length == 0
        ? null
        : (x: (to.x - from.x) / length, y: (to.y - from.y) / length);
  }
}

/// The curve a gap the opening held is laid along, the sample the device
/// measured at its end, and the run of samples the curve stands for.
typedef _GapLaying = ({
  GapCurve curve,
  _WaitingSample end,
  List<_WaitingSample> run,
});
