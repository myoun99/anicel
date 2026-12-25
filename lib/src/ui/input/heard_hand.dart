import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter/scheduler.dart' show SchedulerBinding;

/// Asks [ask] once all the hand has done by now has been heard: on the next
/// frame.
///
/// 🐛WHY (card a-sweep-begun-in-a-stall-opens-the-rows-menu, 검증/메인PC
/// 2026-12-25, three times on a Galaxy Tab): what a hand does while the app
/// stands still waits with the system, and a clock that ran out meanwhile
/// rings before any of it is heard. A sweep over five cells, there and gone
/// in a quarter of a second, was a hold as far as the clock could tell, and
/// opened the row's menu. A frame comes round only once the app has turned
/// to what waits, so by then the hand's moves, or its lift, have said what
/// the press was.
///
/// ★Every clock that says what a hand is doing asks here when it rings: a
/// press held on a menu's button and on a tooltip's, a key held down on a
/// shortcut, a drag resting on a brush group's tab. ⛔Not only where it rings
/// late: one that rings on time finds nothing waiting, and is answered a
/// frame later than it might have been. What asks may be gone by then, or
/// the press it asked of: [ask] looks first.
void onceTheHandIsHeard(VoidCallback ask) =>
    SchedulerBinding.instance.scheduleFrameCallback((_) => ask());
