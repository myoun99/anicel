part of '../interactive_brush_edit_canvas_view.dart';

/// A FINGER'S LANDING — the samples that came in while it settled on the
/// glass, the first one past them, and where it went on to from there — as
/// its own object ([_BrushEditOpening.landsOf] says whose).
///
/// 🗣️F-611, the third time (유저 2026-12-23, build 1114: 「획 첫부분 직선
/// 아직도있음. 언제고치려나 이건」 · 「좀 제대로 해주면안되나 근본/구조적으로」).
/// 🔬The centre lines of the user's own strokes, measured off their photos to
/// a tenth of a pixel (the card, 12-23):
///
/// * from 40 ms after the press every sample is the hand's: the way it goes
///   turns evenly, each step within 3° of it. The phone gives each on a whole
///   pixel, so they could be read back off the picture;
/// * before some 33 ms they are not. Build 1105 gave none for 21 and 29 ms;
///   1109 three slow ones askew, then 74 px dead level; 1114 went 10 px down,
///   turned back on itself by 143° and ran 28 px straight. The step from 29 to
///   33 ms is still 6 to 20° off the hand's turning, the one after it 1 to 7.
///
/// So the landing is one thing with one law: the press stays where it was
/// put, the samples within [_lasts] of it say nothing of the way, and the
/// line goes from the press to the first past them along one arc
/// ([openingArc]) — and past that every sample is taken as it is.
///
/// ↩️Two laws stood here for parts of it: the hole after the press (12-03),
/// and runs of samples that stood straight, held through the opening's first
/// 100 ms (12-13). The second took the hand's own samples for runs — 8 to 10
/// of each stroke's let go —, held the line up to 25 ms behind the finger
/// again and again, and left the landing's turn as a corner of the hand's.
class _Landing {
  /// A finger lands at [_press].
  _Landing(this._press);

  /// How long after its press a finger's samples are its landing's.
  ///
  /// The eighth sample of the phone's 240 a second is the first past it: 33 ms
  /// on, its stamp a few microseconds either side. 🔬Laid from the samples
  /// read back (the card): the longest straight stretch of 1109's opening
  /// goes from 79 px to 53 at 20 ms, 41 at 25 and 39 at 33, and 1114's
  /// sharpest bend from 93° to 19, 19 and 9.
  ///
  /// 🗣️F-611-Q3 (유저 2026-12-23): 「한두장 늦게보여도되. 가장 중요한건
  /// 근본적으로 첫부분직선 없애는것」 — the price is the line's first stretch
  /// that much later, once: the press is on screen as it lands, and the line
  /// with the move after the landing's end.
  ///
  /// ⛔Told by the time, and not by how far or how sharply it goes: a finger
  /// is pushed 10 to 15 px as it settles, the length of a careful stroke's
  /// start — and past this time a turn is always the hand's.
  static const Duration _lasts = Duration(milliseconds: 32);

  final _WaitingSample _press;
  final Set<_WaitingSample> _within = {};
  _WaitingSample? _past;

  /// Where the finger went from there: the first says the way on, and those
  /// till [_told] what the `path` line says of the opening ([said]).
  final List<CanvasPoint> _on = [];

  /// Three landings after the press: far enough round for the hand's turn.
  static final Duration _told = _lasts * 3;

  /// Whether [sample] waits for the landing to be laid: one of its own, or
  /// the first past it — which waits for the one after, the way on.
  bool holds(_WaitingSample sample) {
    if (_past != null) {
      if (_on.isEmpty || sample.at - _press.at < _told) {
        _on.add(sample.position);
      }
      return false;
    }
    if (sample.at - _press.at < _lasts) {
      _within.add(sample);
    } else {
      _past = sample;
    }
    return true;
  }

  /// How the landing is laid, once the finger is past it — null before, and
  /// so for a tap or a flick that lifts within it: as the device reported it.
  _LaidLanding? get laid {
    final past = _past;
    return past == null
        ? null
        : (
            press: _press,
            within: _within,
            past: past,
            arc: _on.isEmpty
                ? null
                : openingArc(
                    press: _press.position,
                    past: past.position,
                    next: _on.first,
                  ),
          );
  }

  /// What the `path` line says, at the lift, came of the landing: how far its
  /// arc bent off its chord in canvas pixels, or `straight` with none — a
  /// corner, or a lift right past it —, then how many samples it let go and
  /// how long it was; `lift` for one the finger left within. Null for one that
  /// never moved.
  ///
  /// And how the stroke opened: how far it went straight from the press, and
  /// how far the press lies in the hand's turn or out of it ([insideTheTurn]).
  /// 🔬What is left of F-611 (a sweep of circles, 12-23): a press outside the
  /// turn of a fast stroke stands on the way the hand went, and every smooth
  /// line from there is straight to within 2 px — only moving the press would
  /// bend it. A long `straight` with `out` is that one, and any other is not.
  String? get said {
    final landing = laid;
    if (landing == null) {
      return _within.isEmpty ? null : 'lift';
    }
    final (:press, :within, :past, :arc) = landing;
    final laidAlong = arc == null ? [past.position] : laidBezier(arc);
    final bend = laidAlong
        .map((point) => point.distanceToSegment(press.position, past.position))
        .fold(0.0, math.max);
    final straight = PenPathTally.straightRun([
      for (final point in [press.position, ...laidAlong, ..._on])
        (at: Duration.zero, where: Offset(point.x, point.y)),
    ])!;
    final inside = insideTheTurn(press.position, [past.position, ..._on]);
    final came = arc == null
        ? 'straight'
        : 'filled/${bend.toStringAsFixed(1)}px';
    final side = inside == null
        ? ''
        : ' press=${inside < 0 ? 'out' : 'in'}/${inside.abs().round()}px';
    return '$came let=${within.length}/'
        '${((past.at - press.at).inMicroseconds / 1000).round()}ms '
        'straight=${straight.reach.round()}px$side';
  }
}

/// A landing as it is laid: from its [press] to the first sample [past] it
/// along [arc] — straight where there is none —, the samples [within] it let
/// go.
typedef _LaidLanding = ({
  _WaitingSample press,
  Set<_WaitingSample> within,
  _WaitingSample past,
  List<CanvasPoint>? arc,
});
