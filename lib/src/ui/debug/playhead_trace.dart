import 'dart:collection' show LinkedHashSet;
import 'dart:developer' show Timeline;
import 'dart:io' show File, FileMode, FileSystemException;
import 'dart:ui' show FramePhase, FrameTiming, PlatformDispatcher;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../../core/build_stamp.dart';
import '../../native/app_file.dart';
import '../../services/persistence/app_support_path.dart';
import 'measurement_mode.dart';

/// Where the playhead stands as the app draws a frame
/// ([PlayheadTrace.follow]): whether a run plays, whether a hand drags it,
/// the frame it is on — the run's, and the cut's own the timeline's head is
/// drawn at —, whether the run's frame's picture is there, and the frames it
/// dropped.
typedef PlayheadNow = ({
  bool playing,
  bool dragged,
  int? head,
  int cutFrame,
  bool whole,
  int dropped,
});

/// The frame a screen was handed to show: its cut, its number, and whether
/// what the screen lays is that frame's picture or an earlier one standing
/// in for it till it is there ([PlayheadTrace.screenPainted]).
typedef ScreenHanded = ({String cut, int frame, bool shows});

/// What a screen's frame took on its way up, in microseconds — the shape
/// of the screen's own record of it (`ScreenUp`): its draw, its finish —
/// and what that went to where the engine said: in turn on the engine's
/// thread, the GPU and the work before it, this isolate hearing so, the
/// canvas's other pictures —, and its show.
typedef UpTook = ({
  int draw,
  int finish,
  int show,
  ({int queued, int polled, int heard, int together})? went,
});

/// 🔬THE PLAYHEAD BESIDE THE PICTURE, FRAME BY FRAME, ON ONE CLOCK: written
/// to [path] while the debug window is up and a run plays or a hand drags
/// the playhead along a ruler — nothing is gathered and nothing written
/// while it is down ([MeasurementMode.debugWindow]).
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
///  * `F` a frame drawn while the playhead goes: its number, when it was
///    drawn, the head's frame (the run's, the cut's), whether the run's frame's
///    picture is there, the drop count, and each frame screen painted in it
///    ([screenPainted]) as `screen:cut:frame:shows:asked:up` — the screen,
///    the frame it was handed, whether what it lays is that frame's
///    picture (1) or an earlier one standing in (0), the number of the
///    screen frame it asked for, and of the one up on its texture, which is
///    what the screen shows. ↩️The frame shown was heard from the whole
///    film's stack alone (`_WholeFilmFrames`), and a cut played alone on
///    the editing canvas never told it: a column of `-` the length of a
///    55-second run (검증/서피스 12-16). Every way a run's picture reaches
///    the screen paints a frame screen, so the screen tells it.
///  * `T` that frame's own timings: vsync, build start and end, raster
///    start and end.
///  * `W` a step of the playhead ([stepped]): from, to, whether it wrapped,
///    the frames gone over, whether the frame it left had its picture, and
///    the drop count after.
///  * `H` a hand's move along a ruler ([dragged]): the cut's frame, asked
///    for (0) and stood on (1) — apart where the playhead waits for that
///    frame's picture. ⚠️Card a-jumped-to-frame-reaches-the-canvas-90-ms-
///    after-the-hand: from the 0 to the `T` of the first `F` showing the
///    frame is what the hand waits, stage by stage.
///  * `L` a picture landed ([landed]): its cut and the cut's frame.
///  * `U` a screen's frame put up ([screenWentUp]): the screen, the number
///    it was asked by, whether it went up in the paint that asked for it,
///    and what it took ([UpTook]) — draw, finish, show, and the finish's
///    queued, polled, heard and together. 🗣️관제 12-16: the up an `F` line
///    reads is this isolate's own word, a paint or two behind the GPU's
///    finish — the GPU's share (queued + polled) told from that word's
///    (heard + together + show) before the lag is read.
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

  static bool get _gathering => windowUp && _goes(_now?.call());

  /// Whether the playhead goes: a run plays, or a hand drags it.
  static bool _goes(PlayheadNow? now) =>
      now != null && (now.playing || now.dragged);

  /// Whether the debug window is up — all the trace gathers anything for,
  /// a screen's paint ([screenPainted]) as much as a run: what a paint asks
  /// before it gathers what to tell.
  static bool get windowUp => MeasurementMode.debugWindow.value;

  /// A frame painted on [screen] in the frame being drawn — null for a
  /// screen with no texture yet: the frame it was [handed] — null for one
  /// no run hands frames —, the number of the screen's frame [asked] for
  /// last, and of the one [up] on it.
  static void screenPainted(
    Object? screen, {
    required ScreenHanded? handed,
    required int? asked,
    required int? up,
  }) {
    if (!windowUp) {
      debugTurnedAway += 1;
      return;
    }
    final (cut, frame, shows) = switch (handed) {
      (:final cut, :final frame, :final shows) => (cut, '$frame', _bit(shows)),
      null => ('-', '-', '-'),
    };
    _screens.add(
      [
        if (screen == null) '-' else identityHashCode(screen),
        cut,
        frame,
        shows,
        asked ?? '-',
        up ?? '-',
      ].join(':'),
    );
  }

  /// [screen]'s frame asked for by [asked] went up — in the paint that
  /// asked for it where [inItsPaint] — having taken [took].
  static void screenWentUp(
    Object screen, {
    required int asked,
    required bool inItsPaint,
    required UpTook took,
  }) {
    if (!_gathering) {
      return;
    }
    final went = took.went;
    _line('U', [
      Timeline.now,
      identityHashCode(screen),
      asked,
      _bit(inItsPaint),
      took.draw,
      took.finish,
      took.show,
      went?.queued ?? '-',
      went?.polled ?? '-',
      went?.heard ?? '-',
      went?.together ?? '-',
    ]);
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

  /// A hand dragging the playhead asks for the cut's [frame], or — [stood] —
  /// has it stood there.
  static void dragged(int frame, {required bool stood}) {
    if (_gathering) {
      _line('H', [Timeline.now, frame, _bit(stood)]);
    }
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

  /// A frame drawn: its `F` line, where the playhead goes. By its draw the
  /// frame's number is its own (`FilmFrames.changed`).
  static void _drew() {
    if (!windowUp) {
      return;
    }
    final now = _now?.call();
    if (now != null && _goes(now)) {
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
    if (!windowUp) {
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
    if (!windowUp) {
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
      'screen:cut:frame:shows:asked:up,…\n'
      '# T number vsync buildStart buildFinish rasterStart rasterFinish\n'
      '# W at from to wrapped passed leftShown dropped\n'
      '# H at cutFrame stood\n'
      '# L at cut frame\n'
      '# U at screen asked inItsPaint draw finish show '
      'queued polled heard together\n';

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
        AppFile.writeAsStringSync(
          file.path,
          '$_head# build $buildStamp\n',
        );
        _begun = true;
      }
      AppFile.writeAsStringSync(
        file.path,
        _lines.toString(),
        mode: FileMode.append,
      );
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
  /// `screen:cut:frame:shows:asked:up`.
  @visibleForTesting
  static List<String> get debugScreensPainted => List.unmodifiable(_screens);

  /// The paints [screenPainted] turned away with the window down — each
  /// gathered what it told for nothing, as a paint that asks [windowUp]
  /// first never does. 🔬검증/메인PC 12-16: with the paint's question gone
  /// nothing told, the trace turning the paint away itself.
  @visibleForTesting
  static int debugTurnedAway = 0;

  /// Test hygiene: nothing gathered, and the next write begins the file.
  @visibleForTesting
  static void debugReset() {
    _forget();
    _begun = false;
    debugTurnedAway = 0;
  }
}
