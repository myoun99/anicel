// The engine's Rust library carries the files (rust/native/files), and its
// names are found in that code asset — no library opened, no path named.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'gpu_engine_asset.dart';

// ⛔None of these a leaf: a leaf's caller cannot be stopped for the
// collector either, which is what they are for.
@Native<Pointer<Void> Function(Pointer<Uint8>, Size, Int32, Pointer<Int64>)>(
  symbol: 'qa_file_open',
)
external Pointer<Void> _open(
  Pointer<Uint8> path,
  int length,
  int mode,
  Pointer<Int64> refused,
);

@Native<Int64 Function(Pointer<Void>, Pointer<Uint8>, Size)>(
  symbol: 'qa_file_read',
)
external int _read(Pointer<Void> file, Pointer<Uint8> into, int length);

@Native<Int64 Function(Pointer<Void>, Uint64, Pointer<Uint8>, Size)>(
  symbol: 'qa_file_read_at',
)
external int _readAt(
  Pointer<Void> file,
  int at,
  Pointer<Uint8> into,
  int length,
);

@Native<Pointer<Void> Function(Pointer<Void>, Pointer<Int64>)>(
  symbol: 'qa_file_again',
)
external Pointer<Void> _again(Pointer<Void> file, Pointer<Int64> refused);

@Native<Int64 Function(Pointer<Void>, Pointer<Uint8>, Size)>(
  symbol: 'qa_file_write',
)
external int _write(Pointer<Void> file, Pointer<Uint8> from, int length);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'qa_file_place')
external int _place(Pointer<Void> file);

@Native<Int64 Function(Pointer<Void>, Uint64)>(symbol: 'qa_file_goes_to')
external int _goesTo(Pointer<Void> file, int at);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'qa_file_length')
external int _length(Pointer<Void> file);

@Native<Int64 Function(Pointer<Void>, Uint64)>(symbol: 'qa_file_cut')
external int _cut(Pointer<Void> file, int length);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'qa_file_flush')
external int _flush(Pointer<Void> file);

@Native<Void Function(Pointer<Void>)>(symbol: 'qa_file_close')
external void _close(Pointer<Void> file);

@Native<Size Function(Int32, Pointer<Uint8>, Size)>(symbol: 'qa_file_says')
external int _says(int code, Pointer<Uint8> into, int room);

/// A file one isolate holds, as another is told of it
/// ([AppFile.forAWorker]).
typedef AppFileElsewhere = ({int address, String path});

/// A file read and written with no other isolate made to wait for it.
///
/// 🚨★★★**WHAT A WORKER WAITS FOR, THE APP WAITED FOR** (card
/// the-app-halts-for-two-seconds-just-after-the-pen-is-down, 유저 2026-12-24
/// 「펜다운하고 0.1초쯤 시점에서? 앱이 자주 멈칫해서 2초뒤쯤 돌아오는데」).
/// The app's isolates share one heap, and the collector begins only once
/// every one of them can be stopped. `dart:io`'s `readIntoSync` and
/// `writeFromSync` hold the list they are handed for as long as the OS
/// takes (`Dart_TypedDataAcquireData`), and an isolate holding one cannot
/// be: a worker that read a file off a cloud drive for five seconds held
/// the isolate the app is drawn on for five, the brush's cursor with it.
/// 🔬Dart alone, a worker's read that waited 2,012 ms: the other isolate
/// stood 1,950 ms at the longest by `readIntoSync`, 2 by `readSync`, 4 by
/// `readInto` awaited.
///
/// Every read and write of a file's bytes goes through here, whichever
/// isolate asks
/// (`test/architecture/a_file_is_read_apart_from_the_collector_test.dart`):
/// what they are read into and written from here is no memory of Dart's.
/// ⛔Not `readSync` of `dart:io`'s, which holds nothing either: it answers a
/// list the collector is told the size of and alone can free
/// (`ReadBlock` has what that cost).
///
/// As `dart:io` has it otherwise: its names, its modes, its places, what it
/// throws. ⛔Yet no `RandomAccessFile`: that one's awaited verbs wait on
/// threads of `dart:io`'s, and these would stand the isolate that asks. A
/// read to be awaited, and a lock, are `dart:io`'s to ask.
final class AppFile implements Finalizable {
  AppFile._(this.path, this._file) {
    _forgotten.attach(this, _file, detach: this);
  }

  /// The file at [path], opened as `File.openSync` opens it.
  factory AppFile.openSync(String path, {FileMode mode = FileMode.read}) {
    assert(() {
      // A test that refuses this isolate a file refuses it this one as well.
      IOOverrides.current?.createFile(path);
      return true;
    }());
    assert(_waitedForHere(path));
    return using((arena) {
      final bytes = utf8.encode(path);
      final named = arena<Uint8>(math.max(bytes.length, 1))
        ..asTypedList(bytes.length).setAll(0, bytes);
      return AppFile._heldFor(
        path,
        (refused) =>
            _open(named, bytes.length, _modes.indexOf(mode), refused),
      );
    });
  }

  factory AppFile._heldFor(
    String path,
    Pointer<Void> Function(Pointer<Int64> refused) asked,
  ) => using((arena) {
    final refused = arena<Int64>();
    final file = asked(refused);
    return file == nullptr
        ? _refuse(refused.value, 'Cannot open file', path)
        : AppFile._(path, file);
  });

  /// Test seam: hears the path of each file this isolate waits for the disk
  /// to open or to read — none a worker does.
  @visibleForTesting
  static void Function(String path)? debugWaitsHere;

  static bool _waitedForHere(String path) {
    debugWaitsHere?.call(path);
    return true;
  }

  /// The bytes of the file at [path], whole.
  static Uint8List readAsBytesSync(String path) =>
      _whole(path, FileMode.read, (file) {
        final length = file.lengthSync();
        final read = file.readSync(length);
        // A file the OS writes as it is read — Linux's of a device — says it
        // has none.
        if (read.length < length || length == 0) {
          final rest = BytesBuilder()..add(read);
          for (var more = file.readSync(_room); more.isNotEmpty;) {
            rest.add(more);
            more = file.readSync(_room);
          }
          return rest.takeBytes();
        }
        return read;
      });

  static String readAsStringSync(String path) {
    final bytes = readAsBytesSync(path);
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw FileSystemException('Not UTF-8', path);
    }
  }

  static List<String> readAsLinesSync(String path) =>
      const LineSplitter().convert(readAsStringSync(path));

  /// Writes [bytes] as the file at [path], or behind what it has where
  /// [mode] is an append's — put on the disk before it answers where
  /// [flush].
  static void writeAsBytesSync(
    String path,
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) => _whole(path, mode, (file) {
    file.writeFromSync(bytes);
    if (flush) {
      file.flushSync();
    }
  });

  static void writeAsStringSync(
    String path,
    String text, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) => writeAsBytesSync(path, utf8.encode(text), mode: mode, flush: flush);

  static T _whole<T>(String path, FileMode mode, T Function(AppFile) asked) {
    final file = AppFile.openSync(path, mode: mode);
    try {
      return asked(file);
    } finally {
      file.closeSync();
    }
  }

  static const _modes = [
    FileMode.read,
    FileMode.write,
    FileMode.append,
    FileMode.writeOnly,
    FileMode.writeOnlyAppend,
  ];

  /// How much of a list is read or written at once: its bytes pass through
  /// a block of no heap's, and it is this large. A list read as large or
  /// larger is that block itself ([_listed]).
  ///
  /// 🔬200 MB a MiB at a time, by turns, twelve rounds on the main PC while
  /// others tested (2026-12-25), the median: read 172 ms (`dart:io` 192, by
  /// 64 KiB 202, by 1 MiB 383); written and flushed 1,582 ms (`dart:io`
  /// 1,432, by 64 KiB 1,666, by 1 MiB 1,690).
  static const _room = 256 * 1024;

  /// Closes a file let go of open, as `dart:io` does.
  static final _forgotten = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(_close),
  );

  final String path;

  /// Null once closed.
  Pointer<Void> _file;

  Pointer<Void> get _held => _file == nullptr
      ? throw FileSystemException('File closed', path)
      : _file;

  int _answered(int answer, String asked) =>
      answer < 0 ? _refuse(answer, '$asked failed', path) : answer;

  /// Reads up to [length] bytes into the block at [into], from the file's
  /// place on: how many — fewer only where the file ends first.
  int readIntoBlockSync(Pointer<Uint8> into, int length) {
    assert(_waitedForHere(path));
    return _answered(_read(_held, into, length), 'readInto');
  }

  /// The very file this is, held once more — whatever has its name by now —
  /// and to be closed for itself: asks nothing of the disk.
  ///
  /// ⚠️The two share one place. One read while the other is too is read by
  /// [readAtSync] and [readAtThrough] alone.
  AppFile again() =>
      AppFile._heldFor(path, (refused) => _again(_held, refused));

  /// Itself as a worker is told of it, to read it through
  /// ([readAtThrough]): open till the worker is done, by whoever holds it
  /// here.
  AppFileElsewhere get forAWorker => (address: _held.address, path: path);

  /// Given up open, for another isolate to hold as its own
  /// ([AppFile.handedOver]). What a worker opened so that this isolate waits
  /// for no disk to.
  AppFileElsewhere handOver() {
    final given = forAWorker;
    _forgotten.detach(this);
    _file = nullptr;
    return given;
  }

  /// The file another isolate opened and gave up ([handOver]), this one's to
  /// close from here on.
  factory AppFile.handedOver(AppFileElsewhere given) =>
      AppFile._(given.path, Pointer.fromAddress(given.address));

  /// [readIntoBlockSync] from [offset] on, of the file another isolate
  /// holds.
  static int readAtThrough(
    AppFileElsewhere held,
    int offset,
    Pointer<Uint8> into,
    int length,
  ) {
    assert(_waitedForHere(held.path));
    final at = Pointer<Void>.fromAddress(held.address);
    final answer = _readAt(at, offset, into, length);
    return answer < 0 ? _refuse(answer, 'readInto failed', held.path) : answer;
  }

  /// Up to [count] bytes from [offset] on, wherever its place is — which is
  /// not to be asked after.
  Uint8List readAtSync(int offset, int count) => _listed(
    count,
    (into, at, length) =>
        readAtThrough(forAWorker, offset + at, into, length),
  );

  int readIntoSync(List<int> buffer, [int start = 0, int? end]) => _intoList(
    buffer,
    start,
    RangeError.checkValidRange(start, end, buffer.length),
    (room, _, length) => readIntoBlockSync(room, length),
  );

  static int _intoList(
    List<int> buffer,
    int start,
    int end,
    int Function(Pointer<Uint8> room, int at, int length) reads,
  ) => _byTheRoom(start, end, (room, at, length) {
    final read = reads(room, at, length);
    buffer.setRange(at, at + read, room.asTypedList(read));
    return read;
  });

  void writeFromSync(List<int> buffer, [int start = 0, int? end]) {
    final upTo = RangeError.checkValidRange(start, end, buffer.length);
    _byTheRoom(start, upTo, (room, at, length) {
      room.asTypedList(length).setRange(0, length, buffer, at);
      return _answered(_write(_held, room, length), 'writeFrom');
    });
  }

  /// Has [asked] go from [start] to [end] a [_room] at a time, for as long
  /// as each goes all the way: how far they went.
  static int _byTheRoom(
    int start,
    int end,
    int Function(Pointer<Uint8> room, int at, int length) asked,
  ) {
    if (start == end) {
      return 0;
    }
    final room = malloc<Uint8>(math.min(end - start, _room));
    try {
      var at = start;
      while (at < end) {
        final length = math.min(end - at, _room);
        final went = asked(room, at, length);
        at += went;
        if (went < length) {
          break;
        }
      }
      return at - start;
    } finally {
      malloc.free(room);
    }
  }

  Uint8List readSync(int count) =>
      _listed(count, (into, _, length) => readIntoBlockSync(into, length));

  /// The up to [count] bytes [reads] reads, as a list of their own.
  ///
  /// 🔬Read into the very block the list then is, from [_room] on: 440 KiB,
  /// a cel's, 448 times, the median of four (main PC, 2026-12-25) 251 ms
  /// (`dart:io` 307, through the room 449 — and a whole save of a heavy
  /// project took half as long again). Of 4 KiB, 20,000 times: 213, 212 and
  /// 141.
  static Uint8List _listed(
    int count,
    int Function(Pointer<Uint8> into, int at, int length) reads,
  ) {
    if (count < _room) {
      final list = Uint8List(count);
      return _upTo(_intoList(list, 0, count, reads), list);
    }
    final block = malloc<Uint8>(count);
    final int read;
    try {
      read = reads(block, 0, count);
    } on Object {
      malloc.free(block);
      rethrow;
    }
    return _upTo(read, block.asTypedList(count, finalizer: malloc.nativeFree));
  }

  static Uint8List _upTo(int read, Uint8List list) =>
      read == list.length ? list : Uint8List.sublistView(list, 0, read);

  int positionSync() => _answered(_place(_held), 'position');

  void setPositionSync(int position) =>
      _answered(_goesTo(_held, position), 'setPosition');

  int lengthSync() => _answered(_length(_held), 'length');

  /// The file cut to [length] bytes, or filled out to them, its place that
  /// end after.
  void truncateSync(int length) => _answered(_cut(_held, length), 'truncate');

  void flushSync() => _answered(_flush(_held), 'flush');

  void closeSync() {
    final file = _held;
    _forgotten.detach(this);
    _file = nullptr;
    _close(file);
  }

  @override
  String toString() => "AppFile: '$path'";

  /// Throws the OS's refusal [answer] of what was asked of [path], as
  /// `dart:io` throws it: of the kind its number is.
  static Never _refuse(int answer, String message, String path) {
    final code = -1 - answer;
    final said = using((arena) {
      const room = 512;
      final words = arena<Uint8>(room);
      return utf8.decode(
        words.asTypedList(_says(code, words, room)),
        allowMalformed: true,
      );
    });
    final error = OSError(said, code);
    final (access, there, missing) = Platform.isWindows
        ? _windowsKinds
        : _posixKinds;
    if (access.contains(code)) {
      throw PathAccessException(path, error, message);
    }
    if (there.contains(code)) {
      throw PathExistsException(path, error, message);
    }
    if (missing.contains(code)) {
      throw PathNotFoundException(path, error, message);
    }
    throw FileSystemException(message, path, error);
  }

  /// The numbers `dart:io` tells a path refused, one there already and one
  /// not there by (`FileSystemException._fromOSError`).
  static const _windowsKinds = (
    {5, 16, 19, 24, 32, 33, 65, 108},
    {80, 183},
    {2, 3, 15, 18, 53, 67, 123, 161, 206},
  );
  static const _posixKinds = ({1, 13}, {17}, {2});
}
