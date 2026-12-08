import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';

/// What Windows says of [action] — one of `SystemParametersInfo`'s gets
/// that answer a 32-bit value (winuser.h `SPI_GET…`): null where it cannot
/// be asked, every platform but Windows, or where the call failed.
///
/// Asked of `user32` straight: the engine has no channel for these, and
/// user32 is there on every Windows the app runs on — so it answers while
/// the app's binding is still being made, too.
int? windowsSystemParameter(int action) {
  final ask = _systemParametersInfo;
  if (ask == null) {
    return null;
  }
  final value = calloc<Uint32>();
  try {
    return ask(action, 0, value.cast(), 0) == 0 ? null : value.value;
  } finally {
    calloc.free(value);
  }
}

/// `SystemParametersInfoW`, looked up once — null where there is no
/// `user32`.
final int Function(int, int, Pointer<Void>, int)? _systemParametersInfo =
    _lookUpSystemParametersInfo();

int Function(int, int, Pointer<Void>, int)? _lookUpSystemParametersInfo() {
  if (!Platform.isWindows) {
    return null;
  }
  try {
    return DynamicLibrary.open('user32.dll').lookupFunction<
      Int32 Function(Uint32, Uint32, Pointer<Void>, Uint32),
      int Function(int, int, Pointer<Void>, int)
    >('SystemParametersInfoW');
  } on Object {
    return null;
  }
}
