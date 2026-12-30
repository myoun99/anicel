import 'dart:async' show Timer;
import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart' show SchedulerBinding;

/// ⛔FOR MEASURING ALONE, NEVER TO LAND: every step of a stroke as a row of
/// times on the OS's own clock, printed once the hand has been gone a second
/// and a half (Android: `adb logcat -s flutter`), to be laid beside what the
/// compositor says of its frames (`dumpsys SurfaceFlinger --latency`).
///
/// ```
/// SR z <zero>                                        of all that follows
/// SR s <stroke,points,by,size ...>                   the strokes
/// SR t <stroke,stamp,heard ...>                      every point they took
/// SR p <stroke,first,stamp,heard,begun,up,beneath ...>    every step
/// SR f <build start,build end,raster start,raster end ...>  the app's frames
/// SR e <strokes>                                     told to the end
/// ```
///
/// Microseconds of the monotonic clock, each less the zero.
abstract final class StrokeRows {
  static int get now => Timeline.now;

  static int _stroke = 0;
  static int _zero = 0;
  static bool _watching = false;
  static Timer? _tells;

  static final List<({int stroke, String by, double size})> _strokes = [];
  static final List<int> _points = [];
  static final List<List<int>> _steps = [];
  static final List<int> _frames = [];

  static ({int stamp, int heard})? _taken;
  static ({int first, int stamp, int heard})? _laid;

  static void pressed(String by, double size) {
    if (!_watching) {
      _watching = true;
      SchedulerBinding.instance.addTimingsCallback(_drawn);
    }
    _tells?.cancel();
    _tells = null;
    if (_strokes.isEmpty) {
      _zero = now;
      _frames.clear();
    }
    _stroke += 1;
    _strokes.add((stroke: _stroke, by: by, size: size));
    _taken = null;
    _laid = null;
  }

  static void sampled(Duration at) {
    final heard = now;
    _taken = (stamp: at.inMicroseconds, heard: heard);
    _points
      ..add(_stroke)
      ..add(at.inMicroseconds - _zero)
      ..add(heard - _zero);
  }

  static void queued() {
    if (_taken case (:final stamp, :final heard)) {
      _laid = (first: _laid?.first ?? stamp, stamp: stamp, heard: heard);
      _taken = null;
    }
  }

  /// A step goes out: what is told once its picture is up — null where the
  /// step holds no point of the pen's.
  static void Function({required bool beneath})? stepped() {
    final laid = _laid;
    if (laid == null) {
      return null;
    }
    _laid = null;
    final row = [
      _stroke,
      laid.first - _zero,
      laid.stamp - _zero,
      laid.heard - _zero,
      now - _zero,
      -1,
      0,
    ];
    _steps.add(row);
    final zero = _zero;
    return ({required beneath}) {
      row[5] = now - zero;
      row[6] = beneath ? 1 : 0;
    };
  }

  static void lifted() {
    _tells?.cancel();
    _tells = Timer(const Duration(milliseconds: 1500), _tell);
  }

  static void _drawn(List<FrameTiming> frames) {
    for (final frame in frames) {
      final build = frame.timestampInMicroseconds(FramePhase.buildStart);
      if (build < _zero - 20000) {
        continue;
      }
      _frames
        ..add(build - _zero)
        ..add(frame.timestampInMicroseconds(FramePhase.buildFinish) - _zero)
        ..add(frame.timestampInMicroseconds(FramePhase.rasterStart) - _zero)
        ..add(frame.timestampInMicroseconds(FramePhase.rasterFinish) - _zero);
    }
  }

  static void _tell() {
    _tells = null;
    _say('SR z $_zero', const []);
    _say('SR s', [
      for (final (:stroke, :by, :size) in _strokes)
        '$stroke,${_points.indexed.where((at) => at.$1 % 3 == 0 && at.$2 == stroke).length},$by,$size',
    ]);
    _say('SR t', _grouped(_points, 3));
    _say('SR p', [for (final step in _steps) step.join(',')]);
    _say('SR f', _grouped(_frames, 4));
    _say('SR e ${_strokes.length}', const []);
    _strokes.clear();
    _points.clear();
    _steps.clear();
    _frames.clear();
  }

  static List<String> _grouped(List<int> of, int by) => [
    for (var at = 0; at + by <= of.length; at += by)
      of.sublist(at, at + by).join(','),
  ];

  /// In lines no longer than the log keeps whole.
  static void _say(String head, List<String> of) {
    var line = StringBuffer(head);
    for (final each in of) {
      if (line.length + each.length > 900) {
        // ignore: avoid_print
        print(line);
        line = StringBuffer(head);
      }
      line.write(' $each');
    }
    // ignore: avoid_print
    print(line);
  }
}
