import 'dart:math' as math;

import '../models/canvas_point.dart';
import 'input/pen_readings.dart';
import 'stroke_corners.dart';

/// Clip Studio's 손떨림 보정 (手ブレ補正): the line runs a little behind the
/// pen and closes the same share of the distance left in the same time —
/// so it keeps going while the pen rests, and jitter quicker than the lag
/// never reaches it.
///
/// 🗣️Straight for the pen, not along the way it came (유저 2026-10-20,
/// F-418-Q4 「곧장 커서로 간다 — 꺾임을 가로지른다」): a corner the pen
/// turned is cut across, as Clip Studio cuts it.
///
/// 🗣️The pen lifts and the line goes to where it lifted (F-418-Q2 「클튜는
/// 100으로 하면 선을 떼면 바로 뗀 자리까지 선이 감」) — [finish].
///
/// The readings come behind the pen with the line, by the same share: a
/// line a lag behind carries what the pen read a lag ago, so a pen that
/// presses harder thickens the line where the line is, not ahead of it
/// (F-418, the plan put to the user with Q1–Q3).
///
/// ↩️It was a pull string (P7, 2026-07-11, mine): a rope of fixed screen
/// pixels the pen dragged the brush on, which never moved while the pen was
/// within a rope of it, and a line that ended where the brush stood (H45).
///
/// A brush that keeps its corners (角をとがらせる, [StrokeCorners]) takes the
/// way through each corner the pen turned that the line has yet to reach,
/// and closes the same share of that way — with none, the way is straight
/// for the pen, as above.
///
/// 🗣️What steadies the line and need not hold it back steadies it only
/// across the way the pen goes (F-512-Q4, 유저 2026-10-31: 「4ms를
/// 최대한 줄일수있다면 줄이고싶음. 첨언하자면 클튜는 0으로해도 보정이
/// 들어가있음」) — [acrossOnly]. A wobble shows across a line; along it, it
/// only moves the dabs along.
///
/// Times are the PEN's: a sample's [follow] carries the event's time, and
/// a frame's [lookAtFrame] is counted from the first frame after the last
/// sample — the two clocks are never compared.
///
/// Each move answers the way the line went: every corner it went through,
/// and then where it got to.
class StrokeStabilizer {
  StrokeStabilizer({
    required this.lagAt,
    required PenPoint start,
    required Duration at,
    bool keepsCorners = false,
    this.acrossOnly = Duration.zero,
  }) : _brush = start,
       _pen = start,
       _brushAt = at,
       _sampleAt = at,
       _corners = keepsCorners ? (StrokeCorners()..add(start)) : null;

  /// How far behind the pen the line runs while the pen moves at a speed
  /// (normalised, as the pen's readings carry it) — the time it takes to
  /// close all but 1/e of the distance left. Clip Studio's 速度による手ブレ
  /// 補正 bends it by the speed; without it, it is one time.
  final Duration Function(double speed) lagAt;

  /// How much of [lagAt] steadies the line only across the way the pen goes:
  /// along it, the line runs that much less behind.
  final Duration acrossOnly;

  /// How long the way the pen goes is told over: a sample's own step says
  /// more of its wobble than of its way.
  ///
  /// ⚠️Mine: long enough for a line's wobble not to turn it (5 samples at
  /// 240 Hz, about 6° at 300 px/s), short enough to follow a line's curve.
  static const Duration _wayToldOver = Duration(milliseconds: 20);

  /// Canvas px/s from which the way the pen goes is sure; slower, [acrossOnly]
  /// goes as far as the pen does, and all round at a stand.
  ///
  /// ⚠️Mine: under it what [acrossOnly] holds back is under a pixel, and a
  /// wobble of a pixel's fifth turns the way.
  static const double _waySureFrom = 300;

  /// How fast [acrossOnly] gives way as the pen turns off its way: what goes
  /// along it is the square of the cosine between the way and the pen's step,
  /// to this power — 89% of it 10° off, 32% at 30°, next to none from 60°.
  ///
  /// 🚨A WAY TOLD OVER TIME IS OLD IN A TURN (F-536, 유저 2026-11-01: 「꺾이는
  /// 부분에서 곡선이 아니라 선이 휘어짐. 보정을 끄면 괜찮은데 보정키고
  /// 0에서 심하고, 6에서 괜찮아짐」). A quick turn is done within
  /// [_wayToldOver], so the line was taken along where the pen had been going
  /// and swung back. 🔬A U-turn of 6–15 px at 1500–5000 px/s, 240 Hz, turned
  /// 191–232° through two changes of side at 0 and 1, where a line steadied
  /// all round turns 180°; with this, 179–184° and none. On a straight line
  /// with a wobble of 0.4 px it stays within 0.1 ms of the pen from 1200 px/s,
  /// 0.5 ms at 300, where all round is 2.3 ms.
  ///
  /// ⚠️Mine: 2 left a change of side at 1500 px/s, 8 did no better.
  static const int _turnGives = 4;

  /// Closer than this, in canvas pixels, the line is where the pen is.
  static const double _settlesWithin = 0.01;

  PenPoint _brush;
  PenPoint _pen;

  /// The pen's corners, for a brush that keeps them — and those the line
  /// has yet to go through, in order.
  final StrokeCorners? _corners;
  final List<PenPoint> _ahead = [];

  /// The pen time the brush stands at — as a frame took it on, until a
  /// sample says the pen did not rest ([_goOnFromTheSamples]).
  Duration _brushAt;

  /// The way the pen goes, in canvas px/s ([_wayToldOver]).
  double _wayX = 0;
  double _wayY = 0;

  /// How much of [acrossOnly] the pen's latest step left going along the way
  /// ([_turnGives]).
  double _keptToTheWay = 0;

  /// The pen time of the latest sample, and the frame that first looked
  /// after it — or null while no frame has.
  Duration _sampleAt;
  Duration? _firstFrameAfterSample;

  /// Where the line has got to, and what it reads there.
  PenPoint get brush => _brush;

  /// The pen time the line stands at: the latest sample's, or as far past
  /// it as the frames took the line on since ([lookAtFrame]).
  Duration get brushAt => _brushAt;

  /// The line has reached the pen and nothing moves it until the pen does.
  bool get settled => _brush == _pen;

  /// The pen at [pen], reading [readings], at its time [at]; the brush
  /// closes on it for the time since it last moved.
  List<PenPoint> follow(
    CanvasPoint pen,
    PenReadings readings, {
    required Duration at,
  }) {
    _goOnFromTheSamples(at);
    _noteTheWay(pen, at);
    _pen = (position: pen, readings: readings);
    _goThrough(_corners?.add(_pen) ?? const []);
    _sampleAt = at;
    _firstFrameAfterSample = null;
    return [..._closeTo(at), _brush];
  }

  /// A frame at [frameAt] on the frame clock: the brush keeps closing on
  /// the pen while it rests. Answers nothing when this frame moved it
  /// nowhere — the first frame after a sample only marks where the pen's
  /// time stands on the frame clock.
  List<PenPoint> lookAtFrame(Duration frameAt) {
    if (settled) {
      return const [];
    }
    final firstFrame = _firstFrameAfterSample;
    if (firstFrame == null) {
      _firstFrameAfterSample = frameAt;
      return const [];
    }
    final before = _brush;
    final through = _closeTo(_sampleAt + (frameAt - firstFrame));
    return _brush == before ? const [] : [...through, _brush];
  }

  /// The pen lifted: the line goes straight to where it was, reading what
  /// it read there — through the corners it had yet to reach. Answers
  /// nothing when the line was already there.
  List<PenPoint> finish() {
    _goThrough(_corners?.end() ?? const []);
    if (settled) {
      return const [];
    }
    final way = [..._ahead, _pen];
    _ahead.clear();
    _brush = _pen;
    return way;
  }

  /// The line will go through [corners] — those it has not already cut
  /// past: a corner known only once the pen is on past it can be behind a
  /// line that runs close behind the pen.
  void _goThrough(List<StrokeCorner> corners) {
    for (final (at: _, :point) in corners) {
      if (_brush.position.distanceTo(_pen.position) >
          point.position.distanceTo(_pen.position)) {
        _ahead.add(point);
      }
    }
  }

  /// 🚨A FRAME CANNOT TELL A PEN AT REST FROM POINTS STILL ON THEIR WAY
  /// (H56: every point the OS saw goes into the line, each at its own time,
  /// whatever the frames are doing). A frame takes the line on as if the
  /// pen rested since its latest sample, but the points it went through may
  /// be behind a busy thread yet. A sample from before the time the frames
  /// took the line to says the pen never rested there: the line goes on
  /// from where the frames left it, by the sample's own time since the one
  /// before — or it stood still for every point of the wait and then cut
  /// straight across them.
  ///
  /// 🔬Surface Pro 11, a 1 kHz circle (2026-11-19, the D hunt 관제 set): a
  /// frame 8 ms ahead of a batch of 11 points left 8 of them out of the
  /// line, and with the UI's thread stopped 200 ms the whole stop came out
  /// as one straight chord (3 circles in 40 on master).
  void _goOnFromTheSamples(Duration at) {
    if (at < _brushAt) {
      _brushAt = _sampleAt;
    }
  }

  /// The pen came to [pen] at [at]: what it says of the way it goes, and how
  /// well it kept to it.
  void _noteTheWay(CanvasPoint pen, Duration at) {
    final elapsed = (at - _sampleAt).inMicroseconds;
    if (elapsed <= 0) {
      return;
    }
    final seconds = elapsed / Duration.microsecondsPerSecond;
    final stepX = (pen.x - _pen.position.x) / seconds;
    final stepY = (pen.y - _pen.position.y) / seconds;
    _keptToTheWay = _keptBy(stepX, stepY);
    final share = 1 - math.exp(-elapsed / _wayToldOver.inMicroseconds);
    _wayX += (stepX - _wayX) * share;
    _wayY += (stepY - _wayY) * share;
  }

  /// What a step of [stepX], [stepY] leaves of the way so far ([_turnGives]):
  /// nothing, turned back on it.
  double _keptBy(double stepX, double stepY) {
    final along = stepX * _wayX + stepY * _wayY;
    if (along <= 0) {
      return 0;
    }
    final lengths =
        (stepX * stepX + stepY * stepY) * (_wayX * _wayX + _wayY * _wayY);
    return math.pow(along * along / lengths, _turnGives).toDouble();
  }

  /// Brings the line along the way the pen goes by what [elapsed] closes of
  /// [acrossOnly]: of a [lag] all [acrossOnly], level with the pen. What is
  /// left of the way is across it, for [_closeTo] to close.
  void _goAlong(Duration elapsed, Duration lag) {
    final speed = math.sqrt(_wayX * _wayX + _wayY * _wayY);
    final dx = _pen.position.x - _brush.position.x;
    final dy = _pen.position.y - _brush.position.y;
    final left = math.sqrt(dx * dx + dy * dy);
    if (speed == 0 || left == 0) {
      return;
    }
    final micros = elapsed.inMicroseconds;
    final behind = math.exp(
      micros / lag.inMicroseconds -
          micros / (lag - acrossOnly).inMicroseconds,
    );
    final go =
        (dx * _wayX + dy * _wayY) /
        speed *
        (1 - behind) *
        _keptToTheWay *
        math.min(1.0, speed / _waySureFrom);
    _brush = (
      position: CanvasPoint(
        x: _brush.position.x + _wayX / speed * go,
        y: _brush.position.y + _wayY / speed * go,
      ),
      readings: readingsBetween(_brush.readings, _pen.readings, go.abs() / left),
    );
  }

  /// Closes the share of the way left that the time to [at] closes;
  /// answers the corners the line went through on it.
  List<PenPoint> _closeTo(Duration at) {
    final elapsed = at - _brushAt;
    if (elapsed <= Duration.zero) {
      return const [];
    }
    _brushAt = at;
    final lag = lagAt(_pen.readings.speed);
    final share =
        1 - math.exp(-elapsed.inMicroseconds / lag.inMicroseconds);
    if (_ahead.isEmpty) {
      _goAlong(elapsed, lag);
      _moveTo(_brush, _pen, share);
      return const [];
    }
    var go = share * _wayLeft();
    final through = <PenPoint>[];
    var from = _brush;
    while (_ahead.isNotEmpty &&
        from.position.distanceTo(_ahead.first.position) <= go) {
      go -= from.position.distanceTo(_ahead.first.position);
      from = _ahead.removeAt(0);
      through.add(from);
    }
    final to = _ahead.isEmpty ? _pen : _ahead.first;
    final leg = from.position.distanceTo(to.position);
    _moveTo(from, to, leg == 0 ? 1.0 : math.min(1.0, go / leg));
    return through;
  }

  /// The length of the way from the brush through the corners ahead to the
  /// pen.
  double _wayLeft() {
    var way = 0.0;
    var from = _brush.position;
    for (final point in [..._ahead, _pen]) {
      way += from.distanceTo(point.position);
      from = point.position;
    }
    return way;
  }

  /// The brush [share] of the way from [from] to [to] — on the pen, once
  /// it is that close to it with nothing left to go through.
  void _moveTo(PenPoint from, PenPoint to, double share) {
    final position = CanvasPoint.lerp(from.position, to.position, share);
    _brush =
        _ahead.isEmpty && position.distanceTo(_pen.position) < _settlesWithin
        ? _pen
        : (
            position: position,
            readings: readingsBetween(from.readings, to.readings, share),
          );
  }
}
