import 'dart:ffi';
import 'dart:io' show Platform;

/// `user32`, opened once — null where there is none: every platform but
/// Windows. What the app asks Windows straight, where the engine has no
/// channel for it — a key's state (`windowsKeyIsDown`), a system parameter
/// (`windowsSystemParameter`) — is looked up in it.
///
/// user32 is there on every Windows the app runs on: no candidate list to
/// copy, no version to gate (I-57-Q3).
final DynamicLibrary? windowsUser32 = _openUser32();

DynamicLibrary? _openUser32() {
  if (!Platform.isWindows) {
    return null;
  }
  try {
    return DynamicLibrary.open('user32.dll');
  } on Object {
    return null;
  }
}
