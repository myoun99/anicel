import 'dart:async';

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../../core/screens_turn.dart';

/// Asks [ask] once all the hand has done by now has been heard: on a frame
/// asked for after another is over, and on Windows once none of it waits.
///
/// 🐛WHY (card a-sweep-begun-in-a-stall-opens-the-rows-menu, 검증/메인PC
/// 2026-12-25, three times on a Galaxy Tab): what a hand does while the app
/// stands still waits with the system, and a clock that ran out meanwhile
/// rings before any of it is heard. A sweep over five cells, there and gone
/// in a quarter of a second, was a hold as far as the clock could tell, and
/// opened the row's menu.
///
/// ↩️On the next frame, till 2026-12-26. That one may have been on its way
/// since before the app stood still, as a press asks for it: it runs first
/// of all, ahead of the hand (검증/메인PC's trace of the same tablet — the
/// frame, and the pen's thirty moves 1.7 ms after it, thirteen sweeps of
/// thirteen a menu). What waits is read as that frame ends, and what the
/// system holds back for the screen's beat comes ahead of the frame of that
/// beat. ⚠️So the second is asked for as the first is over: asked for with
/// it, and the first a slow one, the second too is on its way ahead of the
/// hand.
///
/// 🚨AND ON WINDOWS A FRAME LETS NOTHING IN ([aScreensTurnToWithdraw]): the
/// app's own next task goes ahead of the hand, so what asks frame after
/// frame, each a slow one, keeps its own answer waiting. 🗣️유저 2026-12-30
/// (card a-key-let-go-under-load-repeats-for-ever): 「활성레이어솔로가 계속
/// 껏다켜지는게 멈추지않는 버그 … 아무런 조작이안되」 — read as it went on, Q
/// was up and one thread full. So where any of the hand's waits, [ask] gives
/// it a turn with a length, and another till no key and no button is left
/// waiting ([aKeyOrButtonWaits] — why not till nothing is).
///
/// ★Every clock that says what a hand is doing asks here when it rings: a
/// press held on a menu's button and on a tooltip's, a key held down on a
/// shortcut, a drag resting on a brush group's tab. ⛔Not only where it rings
/// late: one that rings on time finds nothing waiting, and is answered two
/// frames later than it might have been. What asks may be gone by then, or
/// the press it asked of: [ask] looks first.
void onceTheHandIsHeard(VoidCallback ask) {
  final frames = SchedulerBinding.instance;
  frames
    ..addPostFrameCallback(
      (_) => frames.scheduleFrameCallback(
        (_) => inputWaits() ? _afterTheInput(ask) : ask(),
      ),
    )
    ..ensureVisualUpdate();
}

void _afterTheInput(VoidCallback ask) {
  unawaited(
    aScreensTurnToWithdraw().turn.then(
      (_) => aKeyOrButtonWaits() ? _afterTheInput(ask) : ask(),
    ),
  );
}
