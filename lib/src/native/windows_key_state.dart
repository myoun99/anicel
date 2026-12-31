import 'dart:ffi';

import 'windows_user32.dart';

/// Whether Windows says the key [virtualKey] is down: `GetKeyState`, the
/// state as of the last message this thread read — the record the engine
/// itself syncs its own to before every key event. False wherever it cannot
/// be asked: every platform but Windows.
///
/// Asked of `user32` straight, as the screen reader is
/// (`windowsScreenReaderRunning`): the engine has no channel for it. The
/// app's Dart runs on the window's own thread (the engine merges the two),
/// so this thread is the one whose messages Windows counted.
bool windowsKeyIsDown(int virtualKey) {
  final ask = _getKeyState;
  return ask != null && ask(virtualKey) < 0;
}

/// `VK_SHIFT` · `VK_CONTROL` · `VK_MENU` (Alt) · `VK_LWIN` · `VK_RWIN`
/// (winuser.h) — either side of the key, for the first three.
const int vkShift = 0x10;
const int vkControl = 0x11;
const int vkMenu = 0x12;
const int vkLeftWindows = 0x5B;
const int vkRightWindows = 0x5C;

/// `GetKeyState`, looked up once — null where there is no `user32`. A key
/// that is down sets the high bit of the SHORT it answers.
final int Function(int)? _getKeyState = windowsUser32
    ?.lookupFunction<Int16 Function(Int32), int Function(int)>('GetKeyState');

/// Whether the key [virtualKey] is down AT THIS MOMENT:
/// `GetAsyncKeyState`, the keyboard's own state and not the messages this
/// thread has read ([windowsKeyIsDown]) — so a release this thread has not
/// come to, or was never handed, is told here all the same. False wherever
/// it cannot be asked: every platform but Windows.
bool windowsKeyIsDownNow(int virtualKey) {
  final ask = _getAsyncKeyState;
  return ask != null && ask(virtualKey) < 0;
}

final int Function(int)? _getAsyncKeyState = windowsUser32
    ?.lookupFunction<Int16 Function(Int32), int Function(int)>(
      'GetAsyncKeyState',
    );

/// Every virtual key that the key of [scanCode] presses under the keyboard
/// in use — none where it cannot be asked. More than one for a key that is
/// two: the numpad's 7 is Home with Num Lock off.
Set<int> windowsVirtualKeysOf(int scanCode) {
  final map = _mapVirtualKey;
  if (map == null) {
    return const {};
  }
  final pressed = map(scanCode, _scanCodeToKey);
  return {
    if (pressed != 0) pressed,
    for (var key = 1; key < 0xFF; key += 1)
      if (map(key, _keyToScanCode) == scanCode) key,
  };
}

/// `MAPVK_VSC_TO_VK_EX` · `MAPVK_VK_TO_VSC_EX` (winuser.h): the two ways,
/// an extended key's scan code led by 0xE0 — as Flutter writes it.
const int _scanCodeToKey = 3;
const int _keyToScanCode = 4;

final int Function(int, int)? _mapVirtualKey = windowsUser32
    ?.lookupFunction<
      Uint32 Function(Uint32, Uint32),
      int Function(int, int)
    >('MapVirtualKeyW');
