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
/// line goes from the press along one arc ([openingArc]) to where the hand's
/// way is known ([_carries]) — and past that every sample is taken as it is.
///
/// 🗣️The fourth time (유저 2026-12-28: 「안고쳐졋어. 제대로 근본적으로
/// 구조적으로 고치고있는거맞나?」). 🔬The phone tells a finger with some 3
/// points of PLAY along each axis of its screen: an axis that turns back
/// stands still until the finger has gone the play's width, and then goes on
/// with it. The arc ended at the first sample past the landing, and in most
/// of the day's strokes that lay in the middle of such a stand: the arc came
/// in along the stood axis, and left a flat and a corner of up to 57°.
///
/// 🗣️★THE OPENING ALONE (F-611-Q4, 유저 2026-12-28: 「획은 추천대로
/// 첫머리만」). The play flattens a circle's four sides too, and those are left
/// as the phone tells them: where the hand went while an axis stood shows only
/// in what comes after, so setting them right holds the line 17 ms behind the
/// finger all the way.
///
/// ↩️Two laws stood here for parts of it: the hole after the press (12-03),
/// and runs of samples that stood straight, held through the opening's first
/// 100 ms (12-13). The second took the hand's own samples for runs — 8 to 10
/// of each stroke's let go —, held the line up to 25 ms behind the finger
/// again and again, and left the landing's turn as a corner of the hand's.
class _Landing {
  /// A finger lands at [_press].
  _Landing(this._press) {
    _corners.add(_pointOf(_press));
  }

  static PenPoint _pointOf(_WaitingSample sample) =>
      (position: sample.position, readings: sample.readings);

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

  /// How far past the landing its arc is carried on: four of the phone's
  /// samples, their stamps a few microseconds either side — and as long
  /// after as an axis of the screen stands still ([_stands]), to [_atMost].
  ///
  /// 🔬Nine of the user's strokes of 2026-12-28 (the card): the sharpest
  /// bend of the opening goes from 34° in the middle and 57 at the worst to
  /// 14 and 19. Twice as far on takes 3° more off, for as long again.
  ///
  /// ★And never less than a landing's length ([_lasts]) after the phone FIRST
  /// SPOKE ([_news]): a finger that sets off slowly is told late, and the first
  /// samples of it catch up with the hand. 🔬The user's own, told at 62 ms on
  /// an iPhone and at 38 on an iPad (the card, 2026-12-28): counted from the
  /// landing's end alone the arc ended among those, and their bends went from
  /// 31° and 28 to 22 and 33; with this to 18 and 17.
  static const Duration _carries = Duration(milliseconds: 16);

  /// The longest the arc is carried on, thirteen samples: a hand that goes
  /// level stands still along the other axis for good.
  ///
  /// ↩️Ten till 2026-12-31. 🔬The user's own four of that day, on the phone:
  /// at the top of the second an axis stood till the twelfth, the arc ended
  /// two samples short of it, and the line went level into a corner of 28°.
  /// At thirteen that opening's sharpest bend is 11°; the other three, and
  /// the two of 2026-12-28, end where they did.
  static const Duration _atMost = Duration(milliseconds: 54);

  /// How near counts as the same place, in the view's logical pixels: a third
  /// of one is the phone's own.
  static const double _same = 0.1;

  final _WaitingSample _press;
  final Set<_WaitingSample> _within = {};

  /// The first sample past the landing and those after it — till the arc's
  /// end is known, and then till [_told], what the `path` line says of the
  /// opening ([said]).
  final List<_WaitingSample> _past = [];

  /// How long after the phone first spoke ([_news]) its samples catch up with
  /// the hand: some 25 to 55 px in three of them, and then one that stands or
  /// goes back. None of them says where the hand turned, and none is an end for
  /// the arc.
  ///
  /// 🔬The user's own nineteen of 2026-12-31 on the phone (the card,
  /// 🗣️「괜찮은 획이 있고 가끔 직선인 획이 있어」): six of them opened
  /// straight, the step back read as a corner of the hand's, and the arc
  /// ended at the first sample there was, 46 to 96 ms from the press — their
  /// sharpest bends 50 to 141°. Read past this, five of the six go to 1 to 17°;
  /// the sixth, which goes 40 px one way and comes back the other, from 141 to
  /// 110.
  ///
  /// Three samples would do it for those. Of the thirty-seven drawn after them
  /// two more came round only from the seventh on — a finger rolling as it
  /// lands goes 14 px up and then down. That sixth alone would be 57 with
  /// four. ⚠️A corner the hand itself makes as early as that, on a stroke told
  /// late, is cut across.
  ///
  /// ↩️Till then the late word held the arc's end alone (12-28), and an arc
  /// that would turn more than 50° either side of its chord ([_turnsSharply])
  /// went back to the landing's end: there it was that sample again.
  static const Duration _catchesUp = Duration(milliseconds: 28);

  /// Which of [_past] is the first past that.
  int? _caughtUp;

  /// The corners of the line from the press through [_past], as the hand made
  /// them: from [_caughtUp] on.
  final StrokeCorners _corners = StrokeCorners();

  /// Which of [_past] the arc is carried on to, while the one after it — the
  /// way on — is still to come.
  int? _carriedTo;

  /// Which of [_past] the arc ends at, once that is known.
  int? _end;

  /// Which of [_past] tells the way on from there: the one after it — or,
  /// where a corner ended the arc, the first of those that waited to stand
  /// [_tells] from it.
  int? _onward;

  /// How far a sample must stand from another to tell a way, in the view's
  /// logical pixels: the phone gives each on a whole pixel, and one a third
  /// off tells one of eight.
  static const double _tells = 2;

  /// How far a finger goes, at the most, before a phone tells of it and in
  /// the samples that catch up — in the view's logical pixels. 🔬7 to 55 of
  /// the phone's own in eighty-six strokes, and the same whether a stroke is
  /// 2 mm across or 20 (the card, 2026-12-31).
  static const double _hidden = 20;

  /// The widest turn a stretch no longer than [_hidden] is taken to have gone
  /// round: past it the hand comes back the way it came.
  ///
  /// 🗣️F-611-Q5 (유저 2026-12-31): 「둥글게 잇기」 — of a stroke a
  /// few millimetres across that stretch is the whole of the first turn, and
  /// whether the hand went round it or made a corner there, nothing tells.
  /// ↩️It was taken for a corner, and small circles opened with one of 84° in
  /// the middle of fourteen; round, 41. ⚠️The price said on the card: a small
  /// ㄱ opens round too.
  ///
  /// ⛔Not of a longer one: there the corner is seen.
  static const double _widest = 120 * math.pi / 180;

  /// Three landings after the press: far enough round for the hand's turn.
  static final Duration _told = _lasts * 3;

  /// Whether [sample] waits for the landing to be laid: one of its own, or
  /// one past it while the arc's end is not known.
  bool holds(_WaitingSample sample) {
    final since = sample.at - _press.at;
    if (since < _lasts) {
      _within.add(sample);
      return true;
    }
    final open = _end == null;
    if (open || since < _told) {
      _past.add(sample);
    }
    if (open) {
      _end = _endKnown();
      if (_end case final end?) {
        _onward = _onwardFrom(end);
      }
    }
    return _end == null;
  }

  int _onwardFrom(int end) {
    final here = _past[end].seen;
    final far = _past.indexWhere(
      (sample) => (sample.seen - here).distance >= _tells,
      end + 1,
    );
    return far < 0 ? _past.length - 1 : far;
  }

  /// Which of [_past] the arc ends at, now that its last came — null while
  /// that is to be seen.
  int? _endKnown() {
    final last = _past.last;
    if (_carriedTo case final carriedTo?) {
      return _turnsSharply(_past[carriedTo], last) ? _caughtUp : carriedTo;
    }
    if (last.at - _news.at < _catchesUp) {
      return null;
    }
    final caughtUp = _caughtUp ??= _past.length - 1;
    if (_corners.add(_pointOf(last)).isNotEmpty) {
      return caughtUp;
    }
    final carried = last.at - _past.first.at;
    if (carried < _carries ||
        last.at - _news.at < _lasts ||
        carried < _atMost && _axisStands) {
      return null;
    }
    _carriedTo = _past.length - 1;
    return null;
  }

  /// Whether an arc from the press to [end] would turn by a corner's turn
  /// either side of its chord, going on to [next]: a turn the hand made while
  /// it was carried on, that no point 8 px past it tells yet. The arc then
  /// ends as at a corner read.
  bool _turnsSharply(_WaitingSample end, _WaitingSample next) =>
      StrokeCorners.turnsSharply(_press.position, end.position, next.position);

  /// The first the phone told of the finger once it was down.
  _WaitingSample get _news => _within.firstOrNull ?? _past.first;

  /// Whether an axis of the screen stands still: the phone tells it where it
  /// last was ([_Landing]).
  bool get _axisStands {
    final gone = _past.last.seen - _past[_past.length - 2].seen;
    return gone.dx.abs() < _same || gone.dy.abs() < _same;
  }

  /// How the landing is laid, once the finger is past it — null before, and
  /// so for a tap or a flick that lifts within it: as the device reported it.
  /// A finger that lifts before the arc's end is known ends it where the
  /// landing ends, or where the phone had caught up with it.
  _LaidLanding? get laid {
    if (_past.isEmpty) {
      return null;
    }
    final end = _end ?? _caughtUp ?? 0;
    final past = _past[end];
    final on = _past.elementAtOrNull(_onward ?? end + 1);
    final hidden = (past.seen - _press.seen).distance <= _hidden;
    return (
      press: _press,
      within: {..._within, ..._past.take(end)},
      past: past,
      arc: on == null
          ? null
          : openingArc(
              press: _press.position,
              past: past.position,
              next: on.position,
              widest: hidden ? _widest : StrokeCorners.sharpest,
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
    final on = [
      for (final sample in _past.skip(_past.indexOf(past) + 1)) sample.position,
    ];
    final laidAlong = arc == null ? [past.position] : laidBezier(arc);
    final bend = laidAlong
        .map((point) => point.distanceToSegment(press.position, past.position))
        .fold(0.0, math.max);
    final straight = PenPathTally.straightRun([
      for (final point in [press.position, ...laidAlong, ...on])
        (at: Duration.zero, where: Offset(point.x, point.y)),
    ])!;
    final inside = insideTheTurn(press.position, [past.position, ...on]);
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

/// A landing as it is laid: from its [press] to [past], the sample its arc
/// ends at, along [arc] — straight where there is none —, the samples
/// [within] it let go.
typedef _LaidLanding = ({
  _WaitingSample press,
  Set<_WaitingSample> within,
  _WaitingSample past,
  List<CanvasPoint>? arc,
});
