import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// The file at [path] by the short name (8.3) the disk gives it too — null
/// where it gives none: off Windows, on a volume that makes none, or for a
/// name short already.
String? shortNamed(String path) => !Platform.isWindows
    ? null
    : using((arena) {
        const room = 1024;
        final said = arena<Uint16>(room).cast<Utf16>();
        final length = _shortPathName(
          path.replaceAll('/', r'\').toNativeUtf16(allocator: arena),
          said,
          room,
        );
        final name = length == 0 || length >= room
            ? null
            : said.toDartString(length: length);
        String last(String path) => path.split(RegExp(r'[\\/]')).last;
        return name == null || last(name) == last(path) ? null : name;
      });

final int Function(Pointer<Utf16>, Pointer<Utf16>, int) _shortPathName =
    DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Uint32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32),
          int Function(Pointer<Utf16>, Pointer<Utf16>, int)
        >('GetShortPathNameW');
