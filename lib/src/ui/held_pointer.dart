import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/gestures.dart' show Offset, PointerEvent;

import '../native/app_stands.dart';

/// A pointer held down and the system's cursor, WHETHER THEY GO TOGETHER:
/// one that stood while the other went is written — evidence only
/// (`StandWatch`).
///
/// Card the-brush-cursor-stands-at-a-strokes-first-point (유저 2026-12-25,
/// 관제's words of it: the line follows the pen, and the cursor alone stays
/// about a second where the stroke began). The user draws with the
/// pen-shaped cursor, which is the system's (`drawingSystemCursor`): the app
/// hands its picture over and the system moves it, so no frame of the app's
/// says where it stood. And the other way round, the cursor going on while
/// the app hears nothing of the press, is a line that stops short under the
/// hand — a silence no event tells of till it is over.
class HeldPointer {
  HeldPointer(PointerEvent press, this._write)
    : pointer = press.pointer,
      _kind = press.kind.name,
      _pressed = _now() {
    said(press);
  }

  /// How long one stands before it is written: what the card closes at.
  static const Duration longStand = Duration(milliseconds: 100);

  /// How far the other goes meanwhile, in its own pixels: a hand at rest
  /// trembles by less.
  // ⏳My number, not measured.
  static const double farAway = 20;

  static final Stopwatch _clock = Stopwatch()..start();

  /// The clock a stand is timed by — a test's own where it says one. ⛔Not
  /// the events' own stamps: a thread that comes back to a second of them
  /// hears them all at once, the cursor long at the last.
  @visibleForTesting
  static Duration Function()? debugNow;

  static Duration _now() => (debugNow ?? () => _clock.elapsed)();

  final int pointer;
  final String _kind;
  final Duration _pressed;
  final void Function(String line) _write;

  final _Side _held = _Side();
  final _Side _cursor = _Side();
  Offset _at = Offset.zero;

  /// The pointer's down, or a move of it.
  void said(PointerEvent event) {
    _at = event.position;
    looked();
  }

  /// Where the two are now: at each word of the pointer's, and between them.
  void looked() {
    final cursor = AppStands.cursor();
    if (cursor == null) {
      return;
    }
    final (there, now) = (
      Offset(cursor.x.toDouble(), cursor.y.toDouble()),
      _now(),
    );
    final cursorStood = _cursor.isAt(there, _at, now);
    final heldStood = _held.isAt(_at, there, now);
    if (cursorStood != null || heldStood != null) {
      // One that comes after the other is no stand of the other's.
      _cursor.startAt(there, _at, now);
      _held.startAt(_at, there, now);
    }
    _tell('cursor', cursorStood, _kind, cursor.flags);
    _tell(_kind, heldStood, 'cursor', cursor.flags);
  }

  /// The pointer is up, or gone.
  void lifted() {
    final flags = AppStands.cursor()?.flags ?? 0;
    _tell('cursor', _cursor.stood, _kind, flags);
    _tell(_kind, _held.stood, 'cursor', flags);
  }

  void _tell(String who, _Stand? stand, String other, int flags) {
    if (stand == null) {
      return;
    }
    final from = (stand.from - _pressed).inMilliseconds;
    _write(
      '$who stood ${stand.time.inMilliseconds} ms from $from ms after the '
      'press while the $other went ${stand.went.round()} px, '
      'cursor flags $flags',
    );
  }
}

typedef _Stand = ({Duration from, Duration time, double went});

/// One of the two: where it is and since when, and how far the other went
/// meanwhile.
class _Side {
  Offset? _place;
  Duration _from = Duration.zero;
  Offset _other = Offset.zero;
  Offset _otherLast = Offset.zero;
  Duration _otherMoved = Duration.zero;
  double _went = 0;

  /// It is at [place] and the other at [other], [now]. Answers the stand it
  /// goes on from — null where it stands still, or had not stood.
  _Stand? isAt(Offset place, Offset other, Duration now) {
    if (place != _place) {
      final over = stood;
      startAt(place, other, now);
      return over;
    }
    if (other != _otherLast) {
      _otherLast = other;
      _otherMoved = now;
      _went = math.max(_went, (other - _other).distance);
    }
    return null;
  }

  /// It stands at [place] from [now] on, the other at [other].
  void startAt(Offset place, Offset other, Duration now) {
    _place = place;
    _from = _otherMoved = now;
    _other = _otherLast = other;
    _went = 0;
  }

  /// How it has stood till the other last moved — null where that is no
  /// stand.
  _Stand? get stood {
    final time = _otherMoved - _from;
    return time >= HeldPointer.longStand && _went >= HeldPointer.farAway
        ? (from: _from, time: time, went: _went)
        : null;
  }
}
