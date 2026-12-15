import 'dart:collection' show LinkedHashSet;
import 'dart:developer' show Timeline;
import 'dart:io' show File, FileMode, FileSystemException;
import 'dart:ui' show FramePhase, FrameTiming, PlatformDispatcher;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../../core/build_stamp.dart';
import '../../services/persistence/app_support_path.dart';
import 'measurement_mode.dart';

/// Where a playing run stands as the app draws a frame
/// ([PlayheadTrace.follow]): whether it plays, the frame its playhead is on
/// — the run's, and the cut's own the timeline's head is drawn at —,
/// whether that frame's picture is there, and the frames it dropped.
typedef PlayheadNow = ({
  bool playing,
  int? head,
  int cutFrame,
  bool whole,
  int dropped,
});

/// The frame a screen was handed to show: its cut, its number, and whether
/// what the screen lays is that frame's picture or an earlier one standing
/// in for it till it is there ([PlayheadTrace.screenPainted]).
typedef ScreenHanded = ({String cut, int frame, bool shows});

/// 🔬THE PLAYHEAD BESIDE THE PICTURE, FRAME BY FRAME, ON ONE CLOCK: written
/// to [path] while the debug window is up and a run plays — nothing is
/// gathered and nothing written while it is down
/// ([MeasurementMode.debugWindow]).
///
/// 🔬Card the-playhead-cell-draws-a-frame-or-two-behind-the-camera-view-in-
/// playback (검증/서피스 12-15 20:59, a 24-frame loop at 67.73%): the head
/// on 1 and 2 over the picture of 24 — and over some 90 laps the drop count
/// never rose (검증/서피스 12-15). Three ways a picture stands late go
/// uncounted, read off the code (타임라인/콘티 12-15): a step that wraps
/// counts nothing (`PlayheadWayCount.went`), a picture that lands as the
/// head leaves its frame counts as shown, and a picture is on the screen
/// only once the GPU has put it up on its screen's texture
/// (`ScreenTexture.present`). These lines tell the three apart.
/// 🗣️관제 12-15: on master, behind the debug window's gate — ⛔no switch
/// or define of its own, and no build of its own to measure with.
///
/// Every time is `Timeline.now`'s, the clock Flutter stamps its own frame
/// timings on (the performance counter on Windows). The lines, tab apart:
///
///  * `F` a frame drawn while the run plays: its number, when it was drawn,
///    the head's frame (the run's, the cut's), whether the head's frame's
///    picture is there, the drop count, and each frame screen painted in it
///    ([screenPainted]) as `box:cut:frame:shows:asked:up` — the frame it
///    was handed, whether what it lays is that frame's picture (1) or an
///    earlier one standing in (0), the number of the screen frame it asked
///    for, and of the one up on its texture, which is what the screen
///    shows. ↩️The frame shown was heard from the whole film's stack alone
///    (`_WholeFilmFrames`), and a cut played alone on the editing canvas
///    never told it: a column of `-` the length of a 55-second run
///    (검증/서피스 12-16). Every way a run's picture reaches the screen
///    paints a frame screen, so the screen tells it.
///  * `T` that frame's own timings: vsync, build start and end, raster
///    start and end.
///  * `W` a step of the playhead ([stepped]): from, to, whether it wrapped,
///    the frames gone over, whether the frame it left had its picture, and
///    the drop count after.
///  * `L` a picture landed ([landed]): its cut and the cut's frame.
abstract final class PlayheadTrace {
  static const String fileName = 'playhead-trace.tsv';

  /// Where the lines are written — test-redirected like every container
  /// path. Begun afresh by each run of the app.
  static String path() =>
      testRedirectedAppSupportPath(fileName, sandbox: 'diagnostics');

  static bool _installed = false;
  static PlayheadNow Function()? _now;
  static final StringBuffer _lines = StringBuffer();
  static final List<String> _screens = [];
  static bool _begun = false;

  /// The frames an `F` line was written for, whose timings are to come.
  static final LinkedHashSet<int> _drawn = LinkedHashSet<int>();
  static const int _drawnKept = 600;

  /// Hears the app's frames and their timings, once a process. Call from
  /// `main()` before `runApp`.
  static void install() {
    if (_installed) {
      return;
    }
    _installed = true;
    SchedulerBinding.instance.addTimingsCallback(_timed);
    SchedulerBinding.instance.addPersistentFrameCallback((_) => _drew());
    MeasurementMode.debugWindow.addListener(_onSwitch);
  }

  /// Reads where the playing run stands from [now] — the session's, until
  /// it lets go ([unfollow]).
  static void follow(PlayheadNow Function() now) => _now = now;

  static void unfollow(PlayheadNow Function() now) {
    if (_now == now) {
      _now = null;
    }
  }

  static bool get _gathering =>
      MeasurementMode.debugWindow.value && (_now?.call().playing ?? false);

  /// A frame screen [box] painted in the frame being drawn: the frame it
  /// was [handed] — null for one no run hands frames —, the number of its
  /// frame [asked] for last, and of the one [up] on its texture — null
  /// for a screen that has none yet.
  static void screenPainted(
    Object box, {
    required ScreenHanded? handed,
    required int? asked,
    required int? up,
  }) {
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    final (cut, frame, shows) = switch (handed) {
      (:final cut, :final frame, :final shows) => (cut, '$frame', _bit(shows)),
      null => ('-', '-', '-'),
    };
    _screens.add(
      [
        identityHashCode(box),
        cut,
        frame,
        shows,
        asked ?? '-',
        up ?? '-',
      ].join(':'),
    );
  }

  /// The playhead went [from] a frame [to] another over [passed] frames,
  /// the frame it left [leftShown] or not, the run's drop count [dropped]
  /// after.
  static void stepped({
    required int from,
    required int to,
    required int passed,
    required bool leftShown,
    required int dropped,
  }) {
    if (!_gathering) {
      return;
    }
    _line('W', [
      Timeline.now,
      from,
      to,
      _bit(to < from),
      passed,
      _bit(leftShown),
      dropped,
    ]);
  }

  /// A picture of [cut]'s [frame] landed.
  static void landed({required String cut, required int frame}) {
    if (_gathering) {
      _line('L', [Timeline.now, cut, frame]);
    }
  }

  /// Test seam: the number of the frame under way, where the test binding
  /// says none.
  @visibleForTesting
  static int Function()? debugFrameNumberOverride;

  static int _frameNumber() =>
      debugFrameNumberOverride?.call() ??
      PlatformDispatcher.instance.frameData.frameNumber;

  /// A frame drawn: its `F` line, where the run plays. By its draw the
  /// frame's number is its own (`FilmFrames.changed`).
  static void _drew() {
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    final now = _now?.call();
    if (now != null && now.playing) {
      final number = _frameNumber();
      _drawn.add(number);
      while (_drawn.length > _drawnKept) {
        _drawn.remove(_drawn.first);
      }
      _line('F', [
        number,
        Timeline.now,
        now.head ?? '-',
        now.cutFrame,
        _bit(now.whole),
        now.dropped,
        _screens.join(','),
      ]);
    }
    _screens.clear();
  }

  /// The timings of the frames an `F` line was written for, and the lines
  /// so far written out — a release build hands timings over a few times a
  /// second.
  static void _timed(List<FrameTiming> timings) {
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    for (final timing in timings) {
      if (_drawn.remove(timing.frameNumber)) {
        _line('T', [
          timing.frameNumber,
          for (final phase in _phases) timing.timestampInMicroseconds(phase),
        ]);
      }
    }
    _write();
  }

  static const List<FramePhase> _phases = [
    FramePhase.vsyncStart,
    FramePhase.buildStart,
    FramePhase.buildFinish,
    FramePhase.rasterStart,
    FramePhase.rasterFinish,
  ];

  static void _onSwitch() {
    if (!MeasurementMode.debugWindow.value) {
      _write();
      _forget();
    }
  }

  static void _line(String kind, List<Object> fields) =>
      _lines.writeln([kind, ...fields].join('\t'));

  static int _bit(bool yes) => yes ? 1 : 0;

  static const String _head =
      '# playhead trace — Timeline.now microseconds\n'
      '# F number drawn head cutFrame whole dropped '
      'box:cut:frame:shows:asked:up,…\n'
      '# T number vsync buildStart buildFinish rasterStart rasterFinish\n'
      '# W at from to wrapped passed leftShown dropped\n'
      '# L at cut frame\n';

  /// What was gathered, written out — the file begun afresh by the first
  /// write of the app's run. ⚠️A measurement that cannot write is dropped
  /// and takes nothing down with it.
  static void _write() {
    if (_lines.isEmpty) {
      return;
    }
    try {
      final file = File(path());
      if (!_begun) {
        file.parent.createSync(recursive: true);
        file.writeAsStringSync('$_head# build $buildStamp\n');
        _begun = true;
      }
      file.writeAsStringSync(_lines.toString(), mode: FileMode.append);
    } on FileSystemException {
      // Dropped with the lines below.
    }
    _lines.clear();
  }

  static void _forget() {
    _lines.clear();
    _screens.clear();
    _drawn.clear();
  }

  /// What is gathered and not written yet.
  @visibleForTesting
  static String get debugGathered => _lines.toString();

  /// The frame screens painted since the frame drawn last,
  /// `box:cut:frame:shows:asked:up`.
  @visibleForTesting
  static List<String> get debugScreensPainted => List.unmodifiable(_screens);

  /// Test hygiene: nothing gathered, and the next write begins the file.
  @visibleForTesting
  static void debugReset() {
    _forget();
    _begun = false;
  }
}
