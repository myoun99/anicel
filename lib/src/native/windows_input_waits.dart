import 'dart:ffi';

import 'windows_user32.dart';

/// Whether a press, a key or a pen's move waits in this thread's queue for
/// Windows to hand it over — `GetQueueStatus` of every kind of input — or
/// false wherever it cannot be asked: every platform but Windows.
///
/// Asked of `user32` straight, as a key's state is (`windowsKeyIsDown`).
/// The app's Dart runs on the thread of its window, so this is the window's
/// own queue.
bool windowsInputWaits() => _holds(_anyInput);

/// [windowsInputWaits] of a key or a mouse's button alone — what is said
/// once, and not the moves a hand makes without end.
bool windowsKeyOrButtonWaits() => _holds(_keyOrButton);

bool _holds(int kinds) =>
    ((_getQueueStatus?.call(kinds) ?? 0) >> 16) & kinds != 0;

/// `QS_INPUT`: the keys, the mouse's moves and buttons, raw input, touch
/// and pointers. The high word of the answer is what the queue HOLDS of
/// them, the low word what came since it was last asked.
const int _anyInput = 0x0001 | 0x0002 | 0x0004 | 0x0400 | 0x0800 | 0x1000;

/// `QS_KEY` and `QS_MOUSEBUTTON`, of [_anyInput].
const int _keyOrButton = 0x0001 | 0x0004;

/// `GetQueueStatus`, looked up once — null where there is no `user32`.
final int Function(int)? _getQueueStatus = windowsUser32
    ?.lookupFunction<Uint32 Function(Uint32), int Function(int)>(
      'GetQueueStatus',
    );
