import 'dart:math' as math;

import '../models/brush_correction.dart';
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
/// 🗣️ONE TIME CLOSES IT, EVERY WAY THE PEN GOES (유저 2026-12-14, card
/// a-stabilizer-at-zero-kinks-the-stroke-Q1 = A: 「끔과 0은 결과 달라.
/// 클튜기준 0도 보정 들어간상태라서. … 선 지연은 보정 로직을 효율적으로
/// 한다거나 그렇게 하면서 개선하면 좋은거지 이번처럼 대가가 있으면 안되.
/// 스트로크의 성능을 개선하는 방향도 있는거고. 아무튼 근본적인 해결
/// 원하니까 a로」): a line's lag is cut by a quicker stroke or a leaner
/// steadying, ⛔never by a trick the line pays for in its shape.
/// ↩️2026-10-31 → 12-14 (F-512-Q4 「4ms를 최대한 줄일수있다면
/// 줄이고싶음」, mine): what steadied the line and need not hold it back
/// steadied it only across the way the pen went — along it, level with the
/// pen. 🔬At Clip Studio's 0 the two times were one, so along the way the
/// line went to the pen at once, whatever the time: it slid along the way
/// the pen had been going (told over 20 ms) and came across after, a step
/// or a hook where the way turned and where a mouse's points came together
/// (유저 12-14 「켜고 값0이면 이렇게 선이 튕기는 부분이 발생해」 — and
/// F-536, 11-01, the same, eased in a turn). One time all round, the line
/// runs 2.3 ms further behind a 240 Hz pen at 0 than it did.
///
/// Times are the PEN's: a sample's [follow] carries the event's time, and
/// a look's [lookAgain] is counted from the first look after the last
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

  /// The line [correction] steadies from [start], the pen's press at [at] —
  /// none, for a brush that steadies nothing (F-418).
  static StrokeStabilizer? of(
    BrushCorrection correction, {
    required PenPoint start,
    required Duration at,
  }) => correction.steadies
      ? StrokeStabilizer(
          lagAt: correction.lagAt,
          start: start,
          at: at,
          keepsCorners: correction.sharpenCorners,
        )
      : null;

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

  /// The pen time of the latest sample, and when it was first looked after
  /// it, on the lookers' clock — or null while none has.
  Duration _sampleAt;
  Duration? _firstLookAfterSample;

  /// Where the line has got to, and what it reads there.
  PenPoint get brush => _brush;

  /// The pen time the line stands at: the latest sample's, or as far past
  /// it as the looks took the line on since ([lookAgain]).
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
    _pen = (position: pen, readings: readings);
    _goThrough(_corners?.add(_pen) ?? const []);
    _sampleAt = at;
    _firstLookAfterSample = null;
    return [..._closeTo(at), _brush];
  }

  /// A look at the line at [at] on the lookers' clock — a frame's of the
  /// app's, or a beat's of the screen: the brush keeps closing on the pen
  /// while it rests. Answers nothing when this look moved it nowhere — the
  /// first after a sample only marks where the pen's time stands on the
  /// lookers' clock.
  List<PenPoint> lookAgain(Duration at) {
    if (settled) {
      return const [];
    }
    final firstLook = _firstLookAfterSample;
    if (firstLook == null) {
      _firstLookAfterSample = at;
      return const [];
    }
    final before = _brush;
    final through = _closeTo(_sampleAt + (at - firstLook));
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
