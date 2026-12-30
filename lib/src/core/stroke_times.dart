import 'dart:developer' show Timeline;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'the_newest_kept.dart';

/// Where the pictures handed to the compositor land, on the clock of
/// [StrokeTimes]: a beat of the screen the app's window is on and how far
/// apart they are, and one of the beats the compositor begins its frames on.
typedef ScreenBeats = ({
  int screen,
  double screenEvery,
  int composed,
  double composedEvery,
});

/// 🔬HOW LATE A HAND'S OWN STROKES ARE SEEN, AND WHERE THE TIME GOES: of each
/// picture of a stroke the screen showed, when its driver stamped the newest
/// of the pointer's points in it, when the app heard that point, when the
/// step it is in began, when the GPU was through with the step and the
/// compositor had it — it was up —, and when it was seen on the screen: told
/// in milliseconds from one to the next, by the stroke and by the run
/// ([told]).
///
/// 🗣️유저 2026-12-26 (card a-real-pens-line-trails-more-than-a-mouses):
/// 「마우스는 굉장히 빠른데 필압있어서 그런지 펜은 꽤 느리거든」. The ruler this
/// app was measured with posts a mouse's messages; a real pen's strokes are
/// the hand's alone, so the app counts them as they are drawn.
///
/// ⚠️WHAT COMES BEFORE THE DRIVER'S STAMP IS IN NO NUMBER HERE — what the
/// tablet and its driver take to say where the pen is — nor the screen's own
/// time to light what it was sent.
///
/// ⚠️WHEN IT WAS SEEN IS RECKONED, not read: the compositor begins a frame at
/// its first beat once the picture is up, has it on the desktop [composes]
/// after, and the screen shows the desktop at its next beat. 🔬Held against the
/// glass (main PC, 2026-12-26, 30 strokes on a busy machine, a 59 Hz screen
/// beside a 144 Hz one): the same picture at 902 of 987 beats, and from the
/// step to the screen 13.7 ms where the glass had 14.0.
///
/// Only a step seen beneath the window is told of (`BeneathTheWindow`): one
/// in the app's frames goes on through Flutter's, which say nothing of it
/// here, and is counted alone.
abstract final class StrokeTimes {
  /// How long the compositor takes over a frame, from the beat it begins at
  /// till it is in the desktop — what fits the glass best ([StrokeTimes]).
  static const int composes = 3000;

  /// How many strokes are told at a time, the newest.
  static const int strokesTold = 30;

  /// How long the beats read last are gone by: a screen's rate is told by its
  /// mode, and the compositor's drifts from it by less than a tenth of a
  /// millisecond in this.
  static const int _beatsHold = 500000;

  /// What says the screen's beats — null while nothing is counted
  /// ([watch]).
  static ScreenBeats? Function()? _asksBeats;
  static ({ScreenBeats? beats, int at})? _beatsRead;

  /// Counts from here on, the screen's beats told by [beats].
  static void watch(ScreenBeats? Function() beats) {
    _asksBeats = beats;
    _beatsRead = null;
  }

  /// The clock the points are stamped by, in microseconds — a test's own
  /// where it says one.
  @visibleForTesting
  static int Function()? debugMicros;

  static int get now => debugMicros?.call() ?? Timeline.now;

  static final _strokes = TheNewest<_Stroke>(strokesTold);

  /// How many strokes went untold for want of room ([strokesTold]).
  static int _strokesPast = 0;

  /// The run's, by what drew them.
  static final Map<String, _Sum> _run = {};

  /// The newest point taken that has laid nothing yet, and the points the
  /// step to come is laid by: when the first of them was stamped, and the
  /// newest.
  static ({int driver, int heard})? _taken;
  static ({int first, int driver, int heard})? _laid;

  /// The step that went out last, till a screen takes it up ([goesUp]).
  static _Out? _out;

  /// The step that waits for its frame's steps to run apart ([waits]), and
  /// the one that went in with them, till a screen takes it up ([goesUp]).
  static _Out? _waiting;
  static _Out? _in;

  /// A stroke of a brush [size] across was pressed by [by], a kind of
  /// pointer, at a point stamped [at] ([sampled]).
  static void pressed({
    required String by,
    required double size,
    required Duration at,
    bool byReport = false,
  }) {
    if (_asksBeats == null) {
      return;
    }
    if (_strokes.length == strokesTold) {
      _strokesPast += 1;
      _addToTheRun(_strokes.first);
    }
    _strokes.add(_Stroke(by: by, size: size, pressed: DateTime.now()));
    _laid = null;
    _out = null;
    sampled(at, byReport: byReport);
  }

  /// The stroke took a point its driver stamped [at] — or the app itself, as
  /// it heard the report of the pen's tablet the point is of ([byReport]).
  static void sampled(Duration at, {bool byReport = false}) {
    if (_asksBeats == null) {
      return;
    }
    _taken = (driver: at.inMicroseconds, heard: now);
    if (_strokes.lastOrNull case final stroke?) {
      stroke.points += 1;
      stroke.byReports += byReport ? 1 : 0;
    }
  }

  /// Dabs were queued for the stroke's next step: by the newest point taken,
  /// or — a line steadied going on while the pen rests — by none.
  static void queued() {
    if (_taken case (:final driver, :final heard)) {
      _laid = (first: _laid?.first ?? driver, driver: driver, heard: heard);
      _taken = null;
    }
  }

  /// The stroke's next step went out, of what was queued by now.
  static void stepped() {
    final stroke = _strokes.lastOrNull;
    final laid = _laid;
    if (stroke == null || laid == null) {
      return;
    }
    _laid = null;
    if (_out != null) {
      stroke.elsewhere += 1;
    }
    stroke.steps += 1;
    _out = (
      stroke: stroke,
      step: (
        first: laid.first,
        driver: laid.driver,
        heard: laid.heard,
        begun: now,
      ),
    );
  }

  /// The step that went out last shows once its frame's steps have run apart
  /// — a lens blur's, a plug-in's —, and is in no frame till then: with those
  /// that wait already.
  ///
  /// ↩️The next frame asked for beneath the window was taken for its, whatever
  /// it was asked for: under a camera lens blur a stroke was told as seen
  /// 20 ms behind the pen where the glass had 39, and 23 where it had 56
  /// (검증/서피스 2026-12-31, card a-stroke-under-a-lens-blur-lags-the-pen).
  static void waits() {
    if (_out case final out?) {
      _out = null;
      _waiting = _with(_waiting, out);
    }
  }

  /// The steps that waited are run for now: what is to be told of them, null
  /// where none waited.
  static StepsApart? runApart() {
    final waited = _waiting;
    _waiting = null;
    return waited == null ? null : StepsApart._(waited);
  }

  /// [newer] in the place of [older], which no picture shows alone.
  static _Out _with(_Out? older, _Out newer) {
    if (older == null) {
      return newer;
    }
    older.stroke.unseen += 1;
    return !identical(older.stroke, newer.stroke)
        ? newer
        : (
            stroke: newer.stroke,
            step: _from(older.step, newer.step),
          );
  }

  /// A frame to be seen beneath the window was asked for: the step that went
  /// out last is in it — or, of those that ran apart ([waits]), the one that
  /// went in. Told when the GPU is through with it, the times of
  /// the step are whole — null where no step waits for a frame.
  static void Function(int micros)? goesUp() {
    final out = _in ?? _out;
    if (out == null) {
      return null;
    }
    if (_in == null) {
      _out = null;
    }
    _in = null;
    return (micros) {
      final beats = _beats();
      if (beats != null) {
        out.stroke._up(out.step, micros, beats);
      }
    };
  }

  static ScreenBeats? _beats() {
    final read = _beatsRead;
    if (read != null && now - read.at < _beatsHold) {
      return read.beats;
    }
    final beats = _asksBeats?.call();
    _beatsRead = (beats: beats, at: now);
    return beats;
  }

  /// What the strokes since it was asked last came to, a line each, under
  /// what the run has by then, a line for each kind of pointer — nothing
  /// where no stroke was drawn since.
  static List<String> told() {
    if (_strokes.isEmpty) {
      return const [];
    }
    final strokes = [..._strokes];
    final past = _strokesPast;
    _strokes.clear();
    _strokesPast = 0;
    strokes.forEach(_addToTheRun);
    return [
      'ms, the mean and what 95 of 100 are within: the driver\'s stamp → '
          'heard → its step begun → up → seen = in all',
      for (final MapEntry(key: by, value: sum) in _run.entries)
        'the run by $by: ${sum.said}',
      if (past > 0) '$past strokes before these',
      for (final stroke in strokes) stroke.said,
    ];
  }

  static void _addToTheRun(_Stroke stroke) {
    stroke._settle();
    (_run[stroke.by] ??= _Sum()).add(stroke._sum);
  }

  /// As before the first stroke, and nothing counted.
  @visibleForTesting
  static void debugForget() {
    _asksBeats = null;
    _beatsRead = null;
    _strokes.clear();
    _strokesPast = 0;
    _run.clear();
    _taken = null;
    _laid = null;
    _out = null;
    _waiting = null;
    _in = null;
  }
}

/// Steps of a stroke run apart ([StrokeTimes.runApart]).
class StepsApart {
  StepsApart._(this._steps);

  final _Out _steps;
  bool _told = false;

  /// They went into the picture shown: the next frame beneath the window is
  /// theirs. Told once, as [oweAgain] is.
  void wentIn() {
    if (_told) {
      return;
    }
    _told = true;
    if (StrokeTimes._in case final before?) {
      // No frame beneath the window took it up.
      before.stroke.elsewhere += 1;
    }
    StrokeTimes._in = _steps;
  }

  /// They did not: they wait with what waits by now.
  void oweAgain() {
    if (_told) {
      return;
    }
    _told = true;
    final waiting = StrokeTimes._waiting;
    StrokeTimes._waiting = waiting == null
        ? _steps
        : StrokeTimes._with(_steps, waiting);
  }
}

/// A step, by the pointer's points in it: when the first of them was stamped,
/// when the newest was and the app took it, and when the step began.
typedef _Step = ({int first, int driver, int heard, int begun});

/// [newer], counted from [older]'s first point on.
_Step _from(_Step older, _Step newer) => (
  first: math.min(older.first, newer.first),
  driver: newer.driver,
  heard: newer.heard,
  begun: newer.begun,
);

/// A step of a stroke's gone out.
typedef _Out = ({_Stroke stroke, _Step step});

/// A picture of a stroke the screen shows.
typedef _Seen = ({_Step step, int up, int seen});

class _Stroke {
  _Stroke({required String by, required this.size, required this.pressed})
    : _by = by;

  final String _by;
  final double size;
  final DateTime pressed;

  /// The points it took, and those of them its tablet's own reports laid.
  int points = 0;
  int byReports = 0;

  /// What drew it, and whether its points were its tablet's own reports': as
  /// they were, ⛔not as a switch has them be — ↩️it had, and a stroke none
  /// of whose points was one was told as theirs (유저's forty strokes of
  /// 2026-12-26). Apart from the driver's, for their times are not its.
  String get by => switch (byReports) {
    0 => _by,
    _ when byReports == points => '$_by by its reports',
    _ => '$_by by its reports in part',
  };

  /// Its steps, those of them another took the place of before the screen
  /// showed them, and those in no frame beneath the window.
  int steps = 0;
  int unseen = 0;
  int elsewhere = 0;

  final _Sum _sum = _Sum();

  /// The picture the screen shows next or shows now: another up before its
  /// beat takes its place.
  _Seen? _next;

  /// The last picture seen before that one, and how far apart the screen's
  /// beats are.
  _Seen? _shown;
  double _every = 0;

  void _up(_Step step, int up, ScreenBeats beats) {
    final frame = _beatFrom(up, beats.composed, beats.composedEvery);
    final seen = _beatFrom(
      frame + StrokeTimes.composes,
      beats.screen,
      beats.screenEvery,
    );
    final before = _next;
    var shows = step;
    if (before != null && seen - before.seen < beats.screenEvery / 2) {
      unseen += 1;
      shows = _from(before.step, step);
    } else {
      _settle();
    }
    _every = beats.screenEvery;
    _next = (step: shows, up: up, seen: seen);
  }

  /// How many beats went by with [shown] still on the screen, till [next] was
  /// seen, though the first point in that had had as long as [shown] took.
  int _stood(_Seen shown, _Seen next) {
    final due = next.step.first + (shown.seen - shown.step.driver);
    var stood = 0;
    for (var at = next.seen - _every;
        at > shown.seen + _every / 2 && at >= due;
        at -= _every) {
      stood += 1;
    }
    return stood;
  }

  /// The first beat at or past [at], of beats [every] apart that [beat] is
  /// one of.
  static int _beatFrom(int at, int beat, double every) =>
      (beat + ((at - beat) / every).ceil() * every).round();

  /// The picture that stood to be seen was.
  void _settle() {
    if (_next case final next?) {
      if (_shown case final shown?) {
        _sum.stood += _stood(shown, next);
      }
      _sum.take(next);
      _shown = next;
      _next = null;
    }
  }

  String get said {
    String two(int number) => '$number'.padLeft(2, '0');
    final at =
        '${two(pressed.hour)}:${two(pressed.minute)}:${two(pressed.second)}';
    final part = byReports > 0 && byReports < points
        ? ' ($byReports of $points)'
        : '';
    return '$at $by$part, ${size.toStringAsFixed(1)} px, $steps steps '
        '($unseen unseen, $elsewhere not beneath): ${_sum.said}';
  }
}

/// Pictures seen, summed: how long each of the four ways took, and all of
/// them.
class _Sum {
  /// How many pictures were seen, and how many beats a line stood at though
  /// it had somewhere to go ([_Stroke._stood]).
  int seen = 0;
  int stood = 0;

  /// The ways one behind another, and the whole: their microseconds summed,
  /// and how many took each millisecond, those past the last in it.
  static const int _ways = 5;
  static const int _most = 200;
  final List<int> _micros = List.filled(_ways, 0);
  final List<List<int>> _by = [
    for (var way = 0; way < _ways; way += 1) List.filled(_most, 0),
  ];

  void take(_Seen picture) {
    final (:step, :up, :seen) = picture;
    this.seen += 1;
    final took = [
      step.heard - step.driver,
      step.begun - step.heard,
      up - step.begun,
      seen - up,
      seen - step.driver,
    ];
    for (final (way, micros) in took.indexed) {
      _micros[way] += micros;
      _by[way][(micros ~/ 1000).clamp(0, _most - 1)] += 1;
    }
  }

  void add(_Sum other) {
    seen += other.seen;
    stood += other.stood;
    for (var way = 0; way < _ways; way += 1) {
      _micros[way] += other._micros[way];
      for (var ms = 0; ms < _most; ms += 1) {
        _by[way][ms] += other._by[way][ms];
      }
    }
  }

  /// The mean of [way], and the whole milliseconds 95 of 100 are within.
  String _saidOf(int way) {
    var past = 0;
    var within = 0;
    while (past * 100 < seen * 95) {
      past += _by[way][within];
      within += 1;
    }
    return '${(_micros[way] / seen / 1000).toStringAsFixed(1)}/$within';
  }

  String get said {
    if (seen == 0) {
      return 'no picture of its own was seen';
    }
    final ways = [for (var way = 0; way < _ways; way += 1) _saidOf(way)];
    return '$seen pictures, stood $stood beats: '
        '${ways.take(_ways - 1).join(' → ')} = ${ways.last}';
  }
}
