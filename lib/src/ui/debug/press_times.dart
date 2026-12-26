import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/foundation.dart' show VoidCallback, visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../../core/the_newest_kept.dart';
import '../../native/os_input_trace.dart' show OsHanded;
import 'pointer_clock.dart';
import 'press_trace.dart';

/// 🔬WHEN EACH PRESS ON A CONTROL WENT WHERE, the newest [kept] of a pen's
/// beside the newest [kept] of a finger's: how long after the OS stamped its
/// touch the app heard it, the same of its lift, how long what it did took,
/// and how long after that a frame, and a picture of the canvas, came up.
///
/// 🗣️F-748 (유저 2026-12-25): the canvas's zoom buttons pressed in quick
/// succession answer late on the iPad alone, and there to the Pencil alone
/// — 「손글씨끄고 연타해도 똑같았어. 다만 손으로 터치했을땐 반응이
/// 빠르게됫어」. No machine this is written on is an iPad, and a press has
/// five places to be late in: ten presses of each hand say which.
///
/// Heard while the inspector is shown ([watch]), from the control that held
/// the press (`PressClaim`, through [PressTrace]) — and from the OS's own
/// word of what it handed the app, where a runner says one ([handed]).
abstract final class PressTimes {
  /// How many presses of each hand are kept: what the user is asked for.
  static const int kept = 10;

  static final List<_Press> _pens = [];
  static final List<_Press> _fingers = [];

  /// The OS's words not yet matched or let go of: a word and the event it
  /// is of come in either order.
  static final List<OsHanded> _handed = [];

  static VoidCallback? _changed;

  /// Hears presses while [on], telling [changed] of each that said more.
  static void watch({required bool on, required VoidCallback changed}) {
    if (on == (_changed != null)) {
      return;
    }
    PressTrace.sink = on ? _said : null;
    PressTrace.pictureSink = on ? _pictureWentUp : null;
    _changed = on ? changed : null;
    final frames = SchedulerBinding.instance;
    on ? frames.addTimingsCallback(drawn) : frames.removeTimingsCallback(drawn);
  }

  /// The presses of [kind]'s hand — none is kept of a mouse's.
  static List<_Press>? _of(PointerDeviceKind kind) => switch (kind) {
    PointerDeviceKind.stylus || PointerDeviceKind.invertedStylus => _pens,
    PointerDeviceKind.touch => _fingers,
    _ => null,
  };

  static _Press? _pressOf(PointerEvent event) => _of(event.kind)?.reversed
      .where((press) => press.pointer == event.pointer)
      .firstOrNull;

  static void _said(PressWord word, PointerEvent event) {
    final stamp = event.timeStamp.inMicroseconds;
    if (word == PressWord.took) {
      if (_of(event.kind) case final presses?) {
        keepTheNewest(presses, _Press(event.pointer, stamp), kept);
      }
    }
    final press = _pressOf(event);
    if (press == null) {
      return;
    }
    switch (word) {
      case PressWord.took:
        press.downWaited = PointerClock.waited(stamp);
      case PressWord.lifted:
        press
          ..upAt = stamp
          ..upWaited = PointerClock.waited(stamp)
          ..dealt = PointerClock.microsCounted - press.dealtBefore;
      case PressWord.acted:
        final waited = PointerClock.waited(stamp);
        final heard = press.upAt == null ? press.downWaited : press.upWaited;
        press
          ..acted = waited == null || heard == null ? null : waited - heard
          ..actedAt = _wallNow();
    }
    _changed?.call();
  }

  /// A move of the press [event] is of, on its way to be dealt with.
  static void moved(PointerMoveEvent event) {
    _pressOf(event)?.moves += 1;
  }

  /// The OS's word of a touch or a lift it handed the app.
  static void handed(OsHanded word) {
    keepTheNewest(_handed, word, 8 * kept);
    _changed?.call();
  }

  /// The first picture put up after a press did what it does.
  static void _pictureWentUp() {
    for (final press in [..._pens, ..._fingers]) {
      if (press.actedAt case final actedAt?) {
        press.picture ??= _wallNow() - actedAt;
      }
    }
    _changed?.call();
  }

  /// The engine's word of frames it drew: the first begun after a press did
  /// what it does is the one that showed it.
  static void drawn(List<FrameTiming> frames) {
    var said = false;
    for (final press in [..._pens, ..._fingers]) {
      final actedAt = press.actedAt;
      if (actedAt == null || press.shown != null) {
        continue;
      }
      for (final frame in frames) {
        final up = frame.timestampInMicroseconds(
          FramePhase.rasterFinishWallTime,
        );
        final began =
            up -
            frame.timestampInMicroseconds(FramePhase.rasterFinish) +
            frame.timestampInMicroseconds(FramePhase.buildStart);
        if (began >= actedAt) {
          press.shown = up - actedAt;
          said = true;
          break;
        }
      }
    }
    if (said) {
      _changed?.call();
    }
  }

  /// The clock frames are told by the wall of — a test's own where it says
  /// one.
  @visibleForTesting
  static int Function()? debugWall;

  static int _wallNow() =>
      debugWall?.call() ?? DateTime.now().microsecondsSinceEpoch;

  /// How wide each cell of a row of [rows] is laid, beside the others: the
  /// press's number, and six of each hand's.
  static const List<int> widths = [24, ..._handWidths, ..._handWidths];
  static const List<int> _handWidths = [55, 55, 24, 35, 40, 54];

  /// The rows the inspector lays, a cell for each of [widths], in
  /// milliseconds — the head, one for each of the [kept], the oldest first,
  /// and the middle one of each column — whatever was pressed.
  ///
  /// * `pen` or `finger`, `up` — from the OS's stamp of the touch, of the
  ///   lift, till the control heard it: as `3+12` where the OS said when it
  ///   handed it to the app, 3 till then and 12 on;
  /// * `act` — what the control did, or `-`: it did nothing;
  /// * `frame` — from there till the frame that showed it was up;
  /// * `canvas` — from there till a picture of the engine's was: a frame
  ///   after shows it;
  /// * `moves` — the moves between, and the milliseconds every pointer's
  ///   packets took to be dealt with meanwhile.
  static List<List<String>> rows() {
    final hands = [_pens, _fingers];
    final middles = [for (final hand in hands) ..._middleOf(hand)];
    return [
      const [
        'ms',
        ...['pen', 'up', 'act', 'frame', 'canvas', 'moves'],
        ...['finger', 'up', 'act', 'frame', 'canvas', 'moves'],
      ],
      for (var nth = 0; nth < kept; nth += 1)
        [
          '${nth + 1}',
          for (final hand in hands) ..._cellsOf(hand.elementAtOrNull(nth)),
        ],
      ['mid', ...middles],
    ];
  }

  static List<String> _cellsOf(_Press? press) => press == null
      ? List.filled(_handWidths.length, '-')
      : [
          _wait(handedAfter(press.downAt), press.downWaited),
          _wait(handedAfter(press.upAt), press.upWaited),
          _ms(press.acted),
          _ms(press.shown),
          _ms(press.picture),
          '${press.moves}/${_ms(press.dealt)}',
        ];

  static List<String> _middleOf(List<_Press> hand) {
    String middle(int? Function(_Press press) of) {
      final said = [for (final press in hand) ?of(press)]..sort();
      return _ms(said.isEmpty ? null : said[said.length ~/ 2]);
    }

    return [
      middle((press) => press.downWaited),

      middle((press) => press.upWaited),
      middle((press) => press.acted),
      middle((press) => press.shown),
      middle((press) => press.picture),
      middle((press) => press.dealt),
    ];
  }

  /// How long after [stamp] the OS handed the app what it stamped so.
  @visibleForTesting
  static int? handedAfter(int? stamp) => stamp == null
      ? null
      : _handed.reversed
            .where((word) => word.stamp == stamp)
            .firstOrNull
            ?.waited;

  static String _wait(int? handed, int? heard) =>
      handed == null || heard == null
      ? _ms(heard)
      : '${_ms(handed)}+${_ms(heard - handed)}';

  /// As many as the cell is wide: 999 is that or more.
  static String _ms(int? micros) =>
      micros == null ? '-' : '${(micros / 1000).round().clamp(-99, 999)}';

  /// No press heard yet.
  static void forget() {
    _pens.clear();
    _fingers.clear();
    _handed.clear();
  }
}

/// One press on a control: when the OS stamped its touch and its lift, on
/// the OS's clock, and what each step after took — microseconds, null while
/// it has not come.
class _Press {
  _Press(this.pointer, this.downAt);

  final int pointer;
  final int downAt;
  int? downWaited;
  int? upAt;
  int? upWaited;

  /// What the control did took so long, and it was done [actedAt], by the
  /// wall.
  int? acted;
  int? actedAt;

  /// How long after that the frame that showed it was up, and the first
  /// picture of the engine's.
  int? shown;
  int? picture;

  int moves = 0;

  /// What every pointer's packets had taken when it came down
  /// ([PointerClock.microsCounted]), and took till its lift.
  final int dealtBefore = PointerClock.microsCounted;
  int? dealt;
}
