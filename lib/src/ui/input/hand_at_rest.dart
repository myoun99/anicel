import 'dart:async';

import 'package:flutter/services.dart' show KeyEvent;

/// What the app has to say with nobody asking, said once the hand rests:
/// [rest] with no contact down and nothing heard of it — a press, a pen or a
/// mouse moving in the air, a wheel, a key.
///
/// 🚨Card the-autosave-box-swallows-a-stroke (관제 2026-12-25): the autosave
/// clock holds a tick while the pen is down and lets it go at the lift
/// (`AutosaveClock`) — between two strokes, with the next one on its way.
/// The window asking a never-saved project for its first file came up there,
/// and the stroke drawn on it closed it and was laid nowhere. 🔬검증/서피스,
/// that day: every one of the strokes missing, pen and mouse, was the first
/// after that window. ↩️It is a pill on the canvas now (`NeverSavedPill`,
/// -Q1), and what the clock could not save is said in a window still.
///
/// ⛔Not for the answer to a press: whoever pressed waits for it.
final class HandAtRest {
  HandAtRest({required this.anyDown});

  /// Whether a contact is down now (`ContactCensus.anyDown`).
  final bool Function() anyDown;

  /// How long the hand is still before it rests. ⚠️Measured by nobody: past
  /// what lies between one stroke and the next, a pen on its way there being
  /// heard in the air as well.
  static const Duration rest = Duration(seconds: 2);

  final List<void Function()> _waiting = [];

  /// The rest under way — none while nothing waits to be said.
  Timer? _resting;

  /// [what] said once the hand rests.
  void say(void Function() what) {
    _waiting.add(what);
    _resting ??= Timer(rest, _rested);
  }

  /// The hand did something: the rest begins again.
  void heard() {
    if (_resting case final resting?) {
      resting.cancel();
      _resting = Timer(rest, _rested);
    }
  }

  /// A key down, repeated or up. ⛔Never handles it: the key goes on to
  /// whoever it is for.
  bool heardKey(KeyEvent event) {
    heard();
    return false;
  }

  void _rested() {
    if (anyDown()) {
      // Held where it stands, saying nothing.
      _resting = Timer(rest, _rested);
      return;
    }
    _resting = null;
    final said = [..._waiting];
    _waiting.clear();
    for (final what in said) {
      what();
    }
  }

  void dispose() {
    _resting?.cancel();
    _resting = null;
    _waiting.clear();
  }
}
