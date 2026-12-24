import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../core/build_stamp.dart';
import '../native/app_stands.dart';
import '../services/diagnostics/kept_log.dart';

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
/// well, the two told apart. And a frame that took [longFrame] on either of
/// its threads, by the engine's word of it: the thread that draws the screen
/// has no beat of its own here.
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

  /// How long a frame's build or raster is before it is written: what
  /// native/stands calls a stand (its `LONG`).
  static const Duration longFrame = Duration(milliseconds: 200);

  static Timer? _beats;

  /// The turns since a pointer last said something.
  static int _quiet = 0;

  /// When the pen held down last said something, as its event says — null
  /// while none is down.
  static Duration? _penSaid;

  /// Watches from here on, for the app's lifetime: `main`, once. [build] is
  /// what a release's build stamps ([buildNumber]).
  static void install({@visibleForTesting String build = buildNumber}) {
    if (build.isEmpty && Platform.isWindows) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(heard);
      SchedulerBinding.instance.addTimingsCallback(drawn);
    }
  }

  /// The engine's word of frames it drew, a second after at most.
  static void drawn(List<FrameTiming> frames) {
    if (_beats == null) {
      return;
    }
    final long = [
      for (final frame in frames)
        if (frame.buildDuration >= longFrame ||
            frame.rasterDuration >= longFrame)
          'done ${_wallTimeOf(frame)} '
              'build ${frame.buildDuration.inMilliseconds} ms '
              'raster ${frame.rasterDuration.inMilliseconds} ms',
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
    if (_beats == null) {
      _beats = Timer.periodic(every, _turn);
      _beat(more: true);
    }
  }

  static String _wallTimeOf(FrameTiming frame) =>
      DateTime.fromMicrosecondsSinceEpoch(
        frame.timestampInMicroseconds(FramePhase.rasterFinishWallTime),
      ).toIso8601String();

  static void _turn(Timer beats) {
    _quiet += 1;
    final more = every * _quiet < rest;
    if (!more) {
      beats.cancel();
      _beats = null;
    }
    _beat(more: more);
  }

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
  }
}
