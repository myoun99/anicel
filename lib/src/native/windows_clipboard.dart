import 'dart:ffi';
import 'dart:io' show sleep;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'windows_user32.dart';

/// Windows' number for what is on the clipboard now
/// (`GetClipboardSequenceNumber`) — another one after every copy, whichever
/// program made it. Zero where it cannot be asked.
int windowsClipboardChange() => _clipboard?.change() ?? 0;

/// Whether a picture stands on the Windows clipboard, asked without opening
/// it: the programs that copy one put a `PNG` beside the system's own
/// bitmap, or the bitmap alone (a screen capture), and Windows answers for
/// the bitmap in whichever of its forms it was put.
bool windowsClipboardHasPicture() {
  final clipboard = _clipboard;
  return clipboard != null &&
      (clipboard.has(clipboard.png) != 0 || clipboard.has(_cfDib) != 0);
}

/// Whether text stands on the Windows clipboard, asked without opening it.
bool windowsClipboardHasWords() => _clipboard?.has(_cfUnicodeText) == 1;

/// The picture on the Windows clipboard, as it was put there: a PNG file's
/// bytes, or a packed DIB's (`CF_DIB` — its header, its colours, its
/// pixels). Null where there is none, or where another program held the
/// clipboard all the while it was asked for ([_openTries]).
///
/// ⚠️It stops the thread it runs on — the program that copied may make the
/// picture only now that it is asked for (a delayed rendering) — so it is a
/// worker's to run (`OsClipboard`). The clipboard is opened for the thread
/// that asks, so nothing in here may go to another and come back.
({Uint8List bytes, bool png})? readWindowsClipboardPicture() {
  final clipboard = _clipboard;
  if (clipboard == null || !clipboard.opened()) {
    return null;
  }
  try {
    if (clipboard.bytesOf(clipboard.png) case final png?) {
      return (bytes: png, png: true);
    }
    if (clipboard.bytesOf(_cfDib) case final dib?) {
      return (bytes: dib, png: false);
    }
    return null;
  } finally {
    clipboard.close();
  }
}

/// Puts one copy on the Windows clipboard: [png], a PNG file, and [dib], the
/// bitmap for the programs that take none — and answers the clipboard's
/// number for it ([windowsClipboardChange]). Null where it would not open
/// ([_openTries]) or would not take them.
///
/// A worker's to run, as [readWindowsClipboardPicture] is.
int? putPictureOnWindowsClipboard({
  required Uint8List png,
  required Uint8List dib,
}) {
  final clipboard = _clipboard;
  if (clipboard == null || !clipboard.opened()) {
    return null;
  }
  try {
    clipboard.empty();
    if (!clipboard.put(clipboard.png, png) || !clipboard.put(_cfDib, dib)) {
      return null;
    }
  } finally {
    clipboard.close();
  }
  return clipboard.change();
}

/// `CF_DIB` and `CF_UNICODETEXT` (winuser.h).
const int _cfDib = 8;
const int _cfUnicodeText = 13;

/// How often the clipboard is asked for while another program has it open,
/// and how long between two — half a second in all: a program keeps it for
/// as long as it takes to put or take one thing.
const int _openTries = 20;
const Duration _betweenTries = Duration(milliseconds: 25);

/// Looked up once — null where there is no `user32`.
final _WindowsClipboard? _clipboard = switch (windowsUser32) {
  final user32? => _WindowsClipboard(
    user32,
    DynamicLibrary.open('kernel32.dll'),
  ),
  null => null,
};

/// The clipboard's calls, and those of the heap what it holds is in.
final class _WindowsClipboard {
  _WindowsClipboard(DynamicLibrary user32, DynamicLibrary kernel32)
    : change = user32.lookupFunction<Uint32 Function(), int Function()>(
        'GetClipboardSequenceNumber',
      ),
      has = user32.lookupFunction<Int32 Function(Uint32), int Function(int)>(
        'IsClipboardFormatAvailable',
      ),
      png = _numberOfPng(user32),
      _open = user32
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('OpenClipboard'),
      close = user32.lookupFunction<Int32 Function(), int Function()>(
        'CloseClipboard',
      ),
      empty = user32.lookupFunction<Int32 Function(), int Function()>(
        'EmptyClipboard',
      ),
      _setData = user32
          .lookupFunction<
            Pointer<Void> Function(Uint32, Pointer<Void>),
            Pointer<Void> Function(int, Pointer<Void>)
          >('SetClipboardData'),
      _allocate = kernel32
          .lookupFunction<
            Pointer<Void> Function(Uint32, Size),
            Pointer<Void> Function(int, int)
          >('GlobalAlloc'),
      _free = kernel32
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>)
          >('GlobalFree'),
      _dataOf = user32
          .lookupFunction<
            Pointer<Void> Function(Uint32),
            Pointer<Void> Function(int)
          >('GetClipboardData'),
      _lock = kernel32
          .lookupFunction<
            Pointer<Uint8> Function(Pointer<Void>),
            Pointer<Uint8> Function(Pointer<Void>)
          >('GlobalLock'),
      _unlock = kernel32
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('GlobalUnlock'),
      _sizeOf = kernel32
          .lookupFunction<
            Size Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('GlobalSize');

  final int Function() change;

  /// Whether a format is there, or one Windows makes it of — zero: no.
  final int Function(int format) has;

  /// The format browsers, painting programs and Office put a PNG file
  /// under — a name, so Windows hands out its number.
  final int png;

  final int Function(Pointer<Void> window) _open;
  final int Function() close;
  final int Function() empty;
  final Pointer<Void> Function(int format, Pointer<Void> held) _setData;
  final Pointer<Void> Function(int how, int bytes) _allocate;
  final Pointer<Void> Function(Pointer<Void> held) _free;
  final Pointer<Void> Function(int format) _dataOf;
  final Pointer<Uint8> Function(Pointer<Void> held) _lock;
  final int Function(Pointer<Void> held) _unlock;
  final int Function(Pointer<Void> held) _sizeOf;

  static int _numberOfPng(DynamicLibrary user32) {
    final register = user32
        .lookupFunction<
          Uint32 Function(Pointer<Utf16>),
          int Function(Pointer<Utf16>)
        >('RegisterClipboardFormatW');
    final name = 'PNG'.toNativeUtf16();
    try {
      return register(name);
    } finally {
      malloc.free(name);
    }
  }

  /// Whether it opened for this thread, asked again while another program
  /// has it open.
  bool opened() {
    for (var tried = 0; tried < _openTries; tried += 1) {
      if (_open(nullptr) != 0) {
        return true;
      }
      sleep(_betweenTries);
    }
    return false;
  }

  /// Puts [bytes] on the open clipboard as [format]; whether it took them.
  /// What it took is its own to free.
  bool put(int format, Uint8List bytes) {
    final held = _allocate(_moveable, bytes.length);
    final at = held == nullptr ? nullptr : _lock(held);
    if (at == nullptr) {
      return false;
    }
    at.asTypedList(bytes.length).setAll(0, bytes);
    _unlock(held);
    final took = _setData(format, held) != nullptr;
    if (!took) {
      _free(held);
    }
    return took;
  }

  /// `GMEM_MOVEABLE` (winbase.h): the memory a clipboard takes.
  static const int _moveable = 2;

  /// What stands on the open clipboard as [format], copied out — the memory
  /// is the clipboard's.
  Uint8List? bytesOf(int format) {
    if (has(format) == 0) {
      return null;
    }
    final held = _dataOf(format);
    final at = held == nullptr ? nullptr : _lock(held);
    if (at == nullptr) {
      return null;
    }
    try {
      return Uint8List.fromList(at.asTypedList(_sizeOf(held)));
    } finally {
      _unlock(held);
    }
  }
}
