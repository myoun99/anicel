import 'package:flutter/gestures.dart';

import '../../native/os_input_trace.dart' show OsHanded;
import 'frame_stats.dart' show FrameStats;
import 'pointer_clock.dart';

/// 🔬HOW LONG THE NEWEST STROKE'S MESSAGES WAITED TO BE HEARD, on every
/// platform by one law: from the OS's stamp of the newest point in each till
/// the app heard it — and, where a runner says when the OS handed it the
/// message, how much of that was the OS's and how much went by inside the
/// app, before anything of the app's own was begun.
///
/// 🗣️유저 2026-12-26 (card every-platforms-pen-is-read-as-near-to-the-tablet-
/// as-it-lets-us): 「펜을 바로 읽는거, 전플랫폼 대응가능인건가? 그부분 어떻지?
/// 통일도 중요하니까」. 관제 the same day: 기록을 먼저. On iOS alone Flutter's
/// engine keeps a pointer's message back where another came in the same beat
/// of the screen (its SmoothPointerDataDispatcher — by its own word up to 8 ms
/// on an iPad Pro), and whether a Pencil's line is kept so, nothing said.
///
/// Heard while the inspector is shown, of whatever pointer came down last:
/// what a line's own points are, the copy has beside it
/// ([InputInspector.strokeLines]).
abstract final class StrokeWaits {
  /// The most messages of a stroke kept, its first: ten seconds of a 240 Hz
  /// pen's — the strip puts them in order as often as it is drawn.
  static const int _most = 2400;

  static int? _pointer;

  /// The newest stroke's messages: when the OS stamped each, and how long
  /// after the app heard it — microseconds, on the OS's clock.
  static final List<({int stamp, int waited})> _heard = [];

  /// The OS's word of each message it said, by its stamp: a word and the
  /// event it is of come in either order.
  static final Map<int, OsHanded> _handed = {};

  /// The app hears [event]: a message of the stroke's, from its press to its
  /// lift, and nothing else.
  static void heard(PointerEvent event) {
    final stamp = event.timeStamp.inMicroseconds;
    if (event is PointerDownEvent) {
      _pointer = event.pointer;
      _heard.clear();
      _handed.removeWhere((at, _) => at < stamp);
    } else if (event.pointer != _pointer ||
        (event is! PointerMoveEvent && event is! PointerUpEvent)) {
      return;
    }
    if (PointerClock.waited(stamp) case final waited?
        when _heard.length < _most) {
      _heard.add((stamp: stamp, waited: waited));
    }
  }

  /// The OS's word of a touch, a move or a lift it handed the app.
  static void handed(OsHanded word) {
    if (_handed.length < _most) {
      _handed[word.stamp] = word;
    }
  }

  /// The newest stroke's waits as the strip says them, each the middle one
  /// and what 95 of 100 are within, in milliseconds: all of it — then the
  /// OS's part and the app's, of the messages it said and of how many; and
  /// how many of those it handed over within a frame, and in how many a frame
  /// was to be seen a beat sooner, where it tells.
  static String said() {
    final parts = [
      for (final (:stamp, :waited) in _heard)
        if (_handed[stamp] case final handed?)
          (os: handed.waited, app: waited - handed.waited, said: handed),
    ];
    return 'heard=${_of([for (final one in _heard) one.waited])}'
        ' os=${_of([for (final part in parts) part.os])}'
        ' app=${_of([for (final part in parts) part.app])}'
        ' of ${parts.length}/${_heard.length}'
        ' within=${_told([for (final part in parts) part.said.within])}'
        ' sooner=${_told([for (final part in parts) part.said.sooner])}';
  }

  /// How many of [told] say so; '-' where none says.
  static String _told(List<bool?> told) => told.every((one) => one == null)
      ? '-'
      : '${told.where((one) => one ?? false).length}';

  static String _of(List<int> micros) {
    if (micros.isEmpty) {
      return '-';
    }
    final sorted = [...micros]..sort();
    String at(double part) =>
        FrameStats.percentileMillis(sorted, part).toStringAsFixed(1);
    return '${at(0.50)}/${at(0.95)}';
  }

  /// No stroke heard yet.
  static void forget() {
    _pointer = null;
    _heard.clear();
    _handed.clear();
  }
}
