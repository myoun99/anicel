import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'os_file_modes.dart';

/// The file at [path] as one that may be read and taken away, but not
/// written — a program that shows it holds it so on Windows; elsewhere it is
/// read-only — until the answer is called: a write there fails before it
/// begins, and a delete does not.
void Function() notToBeWritten(String path) {
  if (!Platform.isWindows) {
    if (!setReadOnly(path, on: true)) {
      throw FileSystemException('its mode was not changed', path);
    }
    return () => setReadOnly(path, on: false);
  }
  final held = using(
    (arena) => _createFile(
      path.toNativeUtf16(allocator: arena),
      _read,
      _shareRead | _shareDelete,
      nullptr,
      _openExisting,
      0,
      nullptr,
    ),
  );
  if (held == nullptr || held.address == -1) {
    throw FileSystemException('the file was not held', path);
  }
  return () => _closeHandle(held);
}

const _read = 0x80000000;
const _shareRead = 1;
const _shareDelete = 4;
const _openExisting = 3;

typedef _CreateFile =
    Pointer<Void> Function(
      Pointer<Utf16>,
      int,
      int,
      Pointer<Void>,
      int,
      int,
      Pointer<Void>,
    );

final _CreateFile _createFile = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Pointer<Void> Function(
        Pointer<Utf16>,
        Uint32,
        Uint32,
        Pointer<Void>,
        Uint32,
        Uint32,
        Pointer<Void>,
      ),
      _CreateFile
    >('CreateFileW');

final int Function(Pointer<Void>) _closeHandle =
    DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('CloseHandle');
