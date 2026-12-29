import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// The file at [path] by the name [other] too, which it answers: a hard
/// link, which `dart:io` makes none of — nothing in either name says that
/// the two are one file.
String hardLinked(String path, String other) => using((arena) {
  final made = Platform.isWindows
      ? _createHardLink(
              other.toNativeUtf16(allocator: arena),
              path.toNativeUtf16(allocator: arena),
              nullptr,
            ) !=
            0
      : _link(
              path.toNativeUtf8(allocator: arena),
              other.toNativeUtf8(allocator: arena),
            ) ==
            0;
  if (!made) {
    throw FileSystemException('no hard link was made', other);
  }
  return other;
});

final int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>)
_createHardLink = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>),
      int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>)
    >('CreateHardLinkW');

final int Function(Pointer<Utf8>, Pointer<Utf8>) _link =
    DynamicLibrary.process()
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
          int Function(Pointer<Utf8>, Pointer<Utf8>)
        >('link');
