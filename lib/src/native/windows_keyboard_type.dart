import 'dart:ffi';

import 'windows_user32.dart';

/// The keyboard Windows says is plugged in — `GetKeyboardType(0)`: 4 a
/// 101/102-key board, 7 Japanese, 8 Korean (Microsoft's list) — or null
/// wherever it cannot be asked: every platform but Windows.
///
/// Asked of `user32` straight, as a key's state is (`windowsKeyIsDown`):
/// the engine has no channel for it.
int? windowsKeyboardType() => _getKeyboardType?.call(0);

/// `GetKeyboardType`, looked up once — null where there is no `user32`.
final int Function(int)? _getKeyboardType = windowsUser32
    ?.lookupFunction<Int32 Function(Int32), int Function(int)>(
      'GetKeyboardType',
    );

/// The layout Windows types with — the high word of `GetKeyboardLayout(0)`'s
/// handle: 0x0409 the US layout, whatever language it is chosen under; an
/// IME's reads 0xE0xx, a variant's 0xFxxx (Microsoft's documentation of
/// `HKL`) — or null wherever it cannot be asked.
int? windowsKeyboardLayout() => switch (_getKeyboardLayout?.call(0)) {
  null => null,
  final handle => (handle >> 16) & 0xFFFF,
};

/// `GetKeyboardLayout`, looked up once — null where there is no `user32`.
final int Function(int)? _getKeyboardLayout = windowsUser32
    ?.lookupFunction<IntPtr Function(Uint32), int Function(int)>(
      'GetKeyboardLayout',
    );
