import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../core/build_stamp.dart';
import '../core/stroke_times.dart';
import '../native/app_gpu_engine.dart' show appGpuEngineOpen;
import '../native/app_stands.dart';
import '../native/qa_display_timing.dart';
import '../native/qa_pen_points.dart';
import '../services/diagnostics/kept_log.dart';
import 'held_pointer.dart';

/// What an engine drew and has not sent ([StandWatch.leftOpen]).
typedef LeftOpen = ({Duration stood, String Function() says});

/// 🚨WHERE THE APP STANDS UNDER A HAND, WHAT IT WAS DOING IS WRITTEN DOWN
/// ([standLog], [longJobLog]) — evidence only: nothing is asked and nothing
/// stopped.
///
/// Card the-app-halts-for-two-seconds-just-after-the-pen-is-down
/// (2026-12-24): the user's app stood for some two seconds just after the
/// pen came down, the brush's cursor with it, and rounds of strokes on a
/// copy did not say why. While a hand is on the app this isolate says every
/// [every] that it had a turn ([AppStands.beat]); a beat that does not come,
/// or a job of the engine's that takes as long, is a stand, and the engine
/// looks at every thread of the app meanwhile (native/stands).
///
/// ⚠️AND A PEN THAT SAYS NOTHING WHILE IT IS DOWN looks the same to the hand:
/// the line stands, the cursor with it, and every thread of the app has its
/// turns. So a silence of [silence] under a pen held down is written as
/// well, the two told apart. And a frame that took [longFrame] from its beat
/// till it was drawn, by the engine's word of it — the thread that draws the
/// screen has no beat of its own here — or was asked for that long and not
/// begun, which the engine has no word of. And the system's cursor and a pen
/// or a mouse held down, where one stood while the other went
/// ([HeldPointer]) — and the screen itself, where the compositor said of no
/// beat of it for as long: a cursor whose place went on is not seen to go
/// there. And the engine, where what it drew stood unsent for as long: the
/// picture stands, and every thread has its turns ([leftOpen]).
///
/// And how late the pen itself is heard, by its driver's stamps
/// ([penHeardLog], card the-line-stands-within-ten-ms-of-the-pen): a line is
/// as far behind the hand before anything of the app's is begun, and no
/// stroke a test posts waits as a hand's does (points.rs `Book::heard`).
/// And how late its strokes were seen, from that stamp to the screen
/// ([strokeTimesLog], [StrokeTimes]).
///
/// ONLY IN A BUILD NOBODY STAMPED, ON WINDOWS ([install]): one made on this
/// machine, for the hands that found it. A release build carries it asleep
/// — what the user was told as they let it in (유저 2026-12-24, -Q1 「넣는다」).
/// What it writes stays on this machine, and names no file, no folder and no
/// project.
abstract final class StandWatch {
  static const Duration every = Duration(milliseconds: 50);

  /// How long after the last word of a pointer the hand is taken for gone.
  static const Duration rest = Duration(seconds: 2);

  /// How long a pen held down says nothing before it is written: a pen's
  /// reports come every few milliseconds, a hand at rest trembling still.
  // ⏳My number, not measured.
  static const Duration silence = Duration(seconds: 1);

  /// How long a frame takes, or is waited for, before it is written: what
  /// native/stands calls a stand (its `LONG`).
  static const Duration longFrame = Duration(milliseconds: 200);

  static Timer? _beats;

  /// The turns since a pointer last said something.
  static int _quiet = 0;

  /// When the pen held down last said something, as its event says — null
  /// while none is down.
  static Duration? _penSaid;

  /// The turns a frame asked for has been waited for, and the beat of the
  /// one begun last.
  static int _waited = 0;
  static Duration _begun = Duration.zero;

  /// What tells the screen's beats: the engine's own word of the
  /// compositor's, or a test's.
  @visibleForTesting
  static DisplayTiming? Function() display = _ownDisplay;
  static DisplayTiming? _ownDisplay() => QaDisplayTiming.instance;

  /// How old the screen's last beat was as it was looked at last — zero
  /// while they come.
  static Duration _screenStood = Duration.zero;

  /// What the app's engine drew and has not sent to the GPU, by its own word
  /// or a test's: how long the first of it has stood, and the lines it says
  /// of itself — none where no engine is open.
  ///
  /// 🚨Card the-playhead-stands-still-in-a-fast-scrub-and-takes-the-ruler-no-
  /// more (2026-12-26): the whole canvas stood a hundred seconds with every
  /// thread idle, and nothing written said why (🗣️관제: 「열린 묶음이 N 초 넘게
  /// 안 떠나면 기록에 한 줄」).
  @visibleForTesting
  static LeftOpen? Function() leftOpen = _ownLeftOpen;
  static LeftOpen? _ownLeftOpen() {
    final engine = appGpuEngineOpen.value;
    return engine == null || engine.isClosed
        ? null
        : (stood: engine.leftOpen, says: () => engine.unfinishedSubmits);
  }

  /// Whether what stands open is written down already.
  static bool _openWritten = false;

  /// How many of a pen's messages were heard how late, this run: the reader's
  /// own counts, or a test's.
  @visibleForTesting
  static List<int> Function() penHeard = _ownPenHeard;
  static List<int> _ownPenHeard() => QaPenPoints.late;

  /// How many of them there are to be for the counts to be written again.
  static int _heardToWrite = _heardFirst;

  /// A few seconds of a stroke's.
  // ⏳My number, not measured.
  static const int _heardFirst = 1000;

  /// The pen or the mouse held down — null while none is.
  static HeldPointer? _held;

  /// Watches from here on, for the app's lifetime: `main`, once. [build] is
  /// what a release's build stamps ([buildNumber]).
  static void install({@visibleForTesting String build = buildNumber}) {
    if (build.isEmpty && Platform.isWindows) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(heard);
      SchedulerBinding.instance.addTimingsCallback(drawn);
      StrokeTimes.watch(_beatsOfTheScreen);
    }
  }

  /// The screen's beats, for a stroke's pictures to be told when they were
  /// seen — the fastest screen's where the window lies on two.
  static ScreenBeats? _beatsOfTheScreen() {
    final grid = display()?.vblankGrid();
    return grid == null
        ? null
        : (
            screen: grid.vblankMicros,
            screenEvery: grid.periodMicros,
            composed: grid.composedVblankMicros,
            composedEvery: grid.composedEveryMicros,
          );
  }

  /// The engine's word of frames it drew, a second after at most.
  static void drawn(List<FrameTiming> frames) {
    if (_beats == null) {
      return;
    }
    final long = [
      for (final frame in frames)
        if (frame.totalSpan >= longFrame)
          'done ${_wallTimeOf(frame)} '
              'begun after ${frame.vsyncOverhead.inMilliseconds} ms '
              'build ${frame.buildDuration.inMilliseconds} ms '
              'raster ${frame.rasterDuration.inMilliseconds} ms '
              'of ${frame.totalSpan.inMilliseconds} ms',
    ];
    if (long.isNotEmpty) {
      _write('a frame took long', long);
    }
  }

  /// A word of a pointer's: a hand is on the app.
  static void heard(PointerEvent event) {
    _quiet = 0;
    if (event.kind == PointerDeviceKind.stylus) {
      final said = _penSaid;
      final quiet = said == null ? Duration.zero : event.timeStamp - said;
      if (quiet >= silence) {
        _write('a pen held down said nothing', [
          'for ${quiet.inMilliseconds} ms',
        ]);
      }
      _penSaid = event.down ? event.timeStamp : null;
    }
    _heardOfTheHeld(event);
    if (_beats == null) {
      _beats = Timer.periodic(every, _turn);
      _beat(more: true);
    }
  }

  /// A finger moves no cursor.
  static void _heardOfTheHeld(PointerEvent event) {
    if (event is PointerDownEvent && event.kind != PointerDeviceKind.touch) {
      _held?.lifted();
      final before = event.kind == PointerDeviceKind.stylus ? penHeard() : null;
      _held = HeldPointer(
        event,
        (line) => _write('a held pointer and the cursor parted', [
          if (before != null) _heardSince(before),
          line,
        ]),
      );
    } else if (event.pointer == _held?.pointer) {
      if (event is PointerUpEvent || event is PointerCancelEvent) {
        _held?.lifted();
        _held = null;
      } else {
        _held?.said(event);
      }
    }
  }

  static String _wallTimeOf(FrameTiming frame) =>
      DateTime.fromMicrosecondsSinceEpoch(
        frame.timestampInMicroseconds(FramePhase.rasterFinishWallTime),
      ).toIso8601String();

  static void _turn(Timer beats) {
    _held?.looked();
    _lookAtTheFrame();
    _lookAtTheScreen();
    _lookAtTheEngine();
    _quiet += 1;
    final more = every * _quiet < rest;
    if (!more) {
      beats.cancel();
      _beats = null;
      _tellHowThePenWasHeard();
      _tellHowLateTheStrokesWere();
    }
    _beat(more: more);
  }

  /// Whether the frame asked for has begun since the last turn.
  static void _lookAtTheFrame() {
    final binding = SchedulerBinding.instance;
    final begun = binding.currentSystemFrameTimeStamp;
    if (binding.hasScheduledFrame && begun == _begun) {
      _waited += 1;
      return;
    }
    final waited = every * _waited;
    if (waited >= longFrame) {
      _write('a frame asked for was not begun', [
        'for ${waited.inMilliseconds} ms',
      ]);
    }
    _begun = begun;
    _waited = 0;
  }

  /// Whether the screen's beats come, by the compositor's word.
  static void _lookAtTheScreen() {
    final timing = display();
    final beat = timing?.vblankGrid()?.composedVblankMicros;
    if (timing == null || beat == null) {
      return;
    }
    final age = Duration(microseconds: timing.nowMicros - beat);
    if (age >= HeldPointer.longStand) {
      _screenStood = age;
    } else if (_screenStood > Duration.zero) {
      _write('the screen had no beat', [
        'for ${_screenStood.inMilliseconds} ms',
      ]);
      _screenStood = Duration.zero;
    }
  }

  /// Whether the engine keeps back what was drawn — written while it does,
  /// once: who sees it may end the app.
  static void _lookAtTheEngine() {
    final open = leftOpen();
    final stands = open != null && open.stood >= longFrame;
    if (stands && !_openWritten) {
      _write('the engine kept what was drawn', [
        'for ${open.stood.inMilliseconds} ms',
        ...const LineSplitter().convert(open.says()),
      ]);
    }
    _openWritten = stands;
  }

  /// Writes how late the pen was heard this run, the hand gone: again once
  /// there are twice as many counted, so that a day's strokes are a handful
  /// of blocks and the newest has the most of them.
  static void _tellHowThePenWasHeard() {
    final counts = penHeard();
    final all = counts.fold(0, (sum, count) => sum + count);
    if (all < _heardToWrite) {
      return;
    }
    _heardToWrite = all * 2;
    penHeardLog.writeBehind('how late the pen was heard', [
      '$all messages',
      for (final (index, count) in counts.indexed) _heardAt(index, count),
    ]);
  }

  /// Writes how late the strokes drawn since the last time were seen, the
  /// hand gone.
  static void _tellHowLateTheStrokesWere() {
    final lines = StrokeTimes.told();
    if (lines.isNotEmpty) {
      strokeTimesLog.writeBehind('how late the strokes were seen', [
        ...lines,
        if (QaPenPoints.reportsSaid() case final said?)
          "by the tablet's own reports: $said",
        if (QaPenPoints.cursorAlong) 'the cursor goes along with the pen',
      ]);
    }
  }

  /// How late the pen was heard since [before], its press: whether the app
  /// had the pen's word while the two were apart, or Windows had not handed
  /// it over.
  static String _heardSince(List<int> before) {
    final said = [
      for (final (index, count) in penHeard().indexed)
        if (count > before[index]) _heardAt(index, count - before[index]),
    ];
    return 'the pen was heard: ${said.isEmpty ? 'not once' : said.join(', ')}';
  }

  static String _heardAt(int index, int count) =>
      index < QaPenPoints.lateWithin.length
      ? 'within ${QaPenPoints.lateWithin[index]} ms $count'
      : 'later $count';

  static void _beat({required bool more}) {
    final told = AppStands.beat(more: more);
    if (told != null) {
      final lines = const LineSplitter().convert(told);
      (lines.any((line) => line.startsWith('app ')) ? standLog : longJobLog)
          .writeBehind('a thread stood', lines);
    }
  }

  static void _write(String title, List<String> lines) =>
      standLog.writeBehind(title, lines);

  /// As before the first word of a pointer's: a test's end.
  @visibleForTesting
  static void debugForget() {
    _beats?.cancel();
    _beats = null;
    _quiet = 0;
    _penSaid = null;
    _waited = 0;
    _begun = Duration.zero;
    _held = null;
    display = _ownDisplay;
    _screenStood = Duration.zero;
    leftOpen = _ownLeftOpen;
    _openWritten = false;
    penHeard = _ownPenHeard;
    _heardToWrite = _heardFirst;
  }
}
