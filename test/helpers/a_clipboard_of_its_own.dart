import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// 🚨This test process's OWN Windows clipboard: the process is stood in a
/// window station nobody looks at, and a clipboard is a station's — so a
/// test puts pictures on a real one and the person at this machine keeps
/// what they copied. Nothing of the process may have asked the clipboard
/// before.
///
/// The station is this logon's one unnamed one (only an administrator names
/// one), so two runs at once would share it: one stands in it at a time,
/// till it lets go ([letTheClipboardGo]).
void standInAClipboardOfItsOwn() {
  if (_waitFor(_turn, 60 * 1000) != 0) {
    throw StateError('another run kept the test clipboard for a minute');
  }
  final station = _createWindowStation(nullptr, 0, _allAccess, nullptr);
  if (station == nullptr || _setProcessWindowStation(station) == 0) {
    throw StateError('no window station of its own');
  }
}

/// Lets another run stand in the test clipboard.
void letTheClipboardGo() => _releaseSemaphore(_turn, 1, nullptr);

/// Puts what [formats] say on the clipboard, as one copy.
void copyToTheClipboard(Map<int, Uint8List> formats) {
  if (_openClipboard(nullptr) == 0) {
    throw StateError('the clipboard did not open');
  }
  try {
    _emptyClipboard();
    formats.forEach((format, bytes) {
      final held = _globalAlloc(_moveable, bytes.length);
      _globalLock(held).asTypedList(bytes.length).setAll(0, bytes);
      _globalUnlock(held);
      if (_setClipboardData(format, held) == nullptr) {
        throw StateError('the clipboard did not take format $format');
      }
    });
  } finally {
    _closeClipboard();
  }
}

/// Whether this thread has the clipboard open still — which no other
/// program's window could open then. It closes it.
bool theClipboardWasLeftOpen() => _closeClipboard() != 0;

/// Whether something stands on the clipboard as [format].
bool clipboardHas(int format) => _isFormatAvailable(format) != 0;

/// What stands on the clipboard as [format].
Uint8List clipboardBytesOf(int format) {
  if (_openClipboard(nullptr) == 0) {
    throw StateError('the clipboard did not open');
  }
  try {
    final held = _getClipboardData(format);
    final at = _globalLock(held);
    try {
      return Uint8List.fromList(at.asTypedList(_globalSize(held)));
    } finally {
      _globalUnlock(held);
    }
  } finally {
    _closeClipboard();
  }
}

/// The number Windows hands out for the format named [name].
int clipboardFormatNamed(String name) =>
    using((arena) => _registerFormat(name.toNativeUtf16(allocator: arena)));

final Pointer<Void> _turn = using(
  (arena) => _createSemaphore(
    nullptr,
    1,
    1,
    'Anicel.TestClipboard'.toNativeUtf16(allocator: arena),
  ),
);

const int _allAccess = 0x37F;
const int _moveable = 2;

final DynamicLibrary _user32 = DynamicLibrary.open('user32.dll');
final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

final _createWindowStation = _user32
    .lookupFunction<
      Pointer<Void> Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Void>),
      Pointer<Void> Function(Pointer<Utf16>, int, int, Pointer<Void>)
    >('CreateWindowStationW');
final _setProcessWindowStation = _user32
    .lookupFunction<
      Int32 Function(Pointer<Void>),
      int Function(Pointer<Void>)
    >('SetProcessWindowStation');
final _openClipboard = _user32
    .lookupFunction<
      Int32 Function(Pointer<Void>),
      int Function(Pointer<Void>)
    >('OpenClipboard');
final _emptyClipboard = _user32.lookupFunction<Int32 Function(), int Function()>(
  'EmptyClipboard',
);
final _closeClipboard = _user32.lookupFunction<Int32 Function(), int Function()>(
  'CloseClipboard',
);
final _setClipboardData = _user32
    .lookupFunction<
      Pointer<Void> Function(Uint32, Pointer<Void>),
      Pointer<Void> Function(int, Pointer<Void>)
    >('SetClipboardData');
final _isFormatAvailable = _user32
    .lookupFunction<Int32 Function(Uint32), int Function(int)>(
      'IsClipboardFormatAvailable',
    );
final _getClipboardData = _user32
    .lookupFunction<
      Pointer<Void> Function(Uint32),
      Pointer<Void> Function(int)
    >('GetClipboardData');
final _globalSize = _kernel32
    .lookupFunction<
      Size Function(Pointer<Void>),
      int Function(Pointer<Void>)
    >('GlobalSize');
final _registerFormat = _user32
    .lookupFunction<
      Uint32 Function(Pointer<Utf16>),
      int Function(Pointer<Utf16>)
    >('RegisterClipboardFormatW');
final _createSemaphore = _kernel32
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Int32, Int32, Pointer<Utf16>),
      Pointer<Void> Function(Pointer<Void>, int, int, Pointer<Utf16>)
    >('CreateSemaphoreW');
final _waitFor = _kernel32
    .lookupFunction<
      Uint32 Function(Pointer<Void>, Uint32),
      int Function(Pointer<Void>, int)
    >('WaitForSingleObject');
final _releaseSemaphore = _kernel32
    .lookupFunction<
      Int32 Function(Pointer<Void>, Int32, Pointer<Int32>),
      int Function(Pointer<Void>, int, Pointer<Int32>)
    >('ReleaseSemaphore');
final _globalAlloc = _kernel32
    .lookupFunction<
      Pointer<Void> Function(Uint32, Size),
      Pointer<Void> Function(int, int)
    >('GlobalAlloc');
final _globalLock = _kernel32
    .lookupFunction<
      Pointer<Uint8> Function(Pointer<Void>),
      Pointer<Uint8> Function(Pointer<Void>)
    >('GlobalLock');
final _globalUnlock = _kernel32
    .lookupFunction<
      Int32 Function(Pointer<Void>),
      int Function(Pointer<Void>)
    >('GlobalUnlock');
