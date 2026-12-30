import 'dart:async';

import 'package:flutter/services.dart' show KeyEvent;

/// The sound output let go once the app is left alone for [after], and
/// opened again at the first touch.
///
/// 🗣️an-open-anicel-keeps-the-mac-awake-Q1 (유저 2026-12-29): 「5분 동안
/// 쓰지 않으면 놓고, 다시 만지면 연다」 · 「다시 만지면 소리장치 열고
/// 재생시작하면됨」. Every open project keeps the output open for its first
/// play (`OpenProjects._admit`), and an open output keeps the machine from
/// sleeping, sounding or not: a Mac with the app left open stood awake for
/// two hours and a half.
///
/// The touch that comes back opens the output off the UI thread, and a run
/// pressed meanwhile waits for it as for any output on its way
/// (`AudioDeviceTransport.soundIsComing`).
final class OutputAtRest {
  OutputAtRest({
    required this.inUse,
    required this.letGo,
    required this.openAgain,
  }) {
    _looks = Timer.periodic(look, (_) => _look());
  }

  /// Whether something sounds, is about to, or a hand is down: that is no
  /// rest, however long nothing is heard.
  final bool Function() inUse;

  /// Asked at every look of a rest: an output opened with nobody at the app
  /// — a file handed to it — is let go as well.
  final void Function() letGo;
  final void Function() openAgain;

  static const Duration after = Duration(minutes: 5);

  /// ⛔No timer wound back at every touch: [heard] runs at each sample of a
  /// pen. The rest is counted in looks, so it begins up to one of them late.
  static const Duration look = Duration(seconds: 30);

  late final Timer _looks;
  bool _touched = true;
  int _still = 0;

  bool get isResting => _still * look.inSeconds >= after.inSeconds;

  void heard() {
    _touched = true;
    if (isResting) {
      _still = 0;
      openAgain();
    }
  }

  /// ⛔Never handles it: the key goes on to whoever it is for.
  bool heardKey(KeyEvent event) {
    heard();
    return false;
  }

  void _look() {
    if (_touched || inUse()) {
      _touched = false;
      _still = 0;
      return;
    }
    _still += 1;
    if (isResting) {
      letGo();
    }
  }

  void dispose() => _looks.cancel();
}
