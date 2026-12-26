import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'project_scratch_folder.dart';

/// A file that gives nothing till it is told to ([give]): what a slow disk
/// is made of where a test needs a read that waits. A pipe, whose other end
/// this process holds itself — a test starts no other.
///
/// ⚠️An isolate that stands for the read can never tell it. So the OS ends
/// the wait by itself once [patience] is over, with no Dart in it: on
/// Windows a thread of its own closes the other end, and the read fails;
/// elsewhere `alarm` ends the process, and the run says the test never did.
abstract interface class SlowFile {
  /// Let go of when the test is over.
  factory SlowFile() => Platform.isWindows ? _SlowPipe() : _SlowFifo();

  static const Duration patience = Duration(seconds: 15);

  String get path;

  /// Gives who reads it now 「late」.
  void give();

  void close();
}

final class _SlowPipe implements SlowFile {
  _SlowPipe() {
    final name = path.toNativeUtf16();
    _end = _createNamedPipe(name, _outbound, 0, 1, 64, 64, 0, nullptr);
    malloc.free(name);
    if (_end == _invalidHandle) {
      throw FileSystemException('no pipe was made', path);
    }
    final timer = malloc<IntPtr>();
    // What the timer calls takes one word, as CloseHandle does.
    _createTimerQueueTimer(
      timer,
      0,
      _kernel32.lookup<Void>('CloseHandle'),
      _end,
      SlowFile.patience.inMilliseconds,
      0,
      _executeOnlyOnce,
    );
    _timer = timer.value;
    malloc.free(timer);
  }

  static const int _outbound = 2;
  static const int _invalidHandle = -1;
  static const int _executeOnlyOnce = 8;

  @override
  final String path =
      '\\\\.\\pipe\\anicel-slow-$pid-${DateTime.now().microsecondsSinceEpoch}';
  late final int _end;
  late final int _timer;

  @override
  void give() {
    final late = 'late'.toNativeUtf8();
    final wrote = malloc<Uint32>();
    _writeFile(_end, late, 4, wrote, nullptr);
    malloc
      ..free(wrote)
      ..free(late);
  }

  @override
  void close() {
    // Answers once the timer calls nothing any more.
    _deleteTimerQueueTimer(0, _timer, _invalidHandle);
    _closeHandle(_end);
  }

  static final _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final _createNamedPipe = _kernel32
      .lookupFunction<
        IntPtr Function(
          Pointer<Utf16>,
          Uint32,
          Uint32,
          Uint32,
          Uint32,
          Uint32,
          Uint32,
          Pointer<Void>,
        ),
        int Function(
          Pointer<Utf16>,
          int,
          int,
          int,
          int,
          int,
          int,
          Pointer<Void>,
        )
      >('CreateNamedPipeW');

  static final _createTimerQueueTimer = _kernel32
      .lookupFunction<
        Int32 Function(
          Pointer<IntPtr>,
          IntPtr,
          Pointer<Void>,
          IntPtr,
          Uint32,
          Uint32,
          Uint32,
        ),
        int Function(Pointer<IntPtr>, int, Pointer<Void>, int, int, int, int)
      >('CreateTimerQueueTimer');

  static final _deleteTimerQueueTimer = _kernel32
      .lookupFunction<
        Int32 Function(IntPtr, IntPtr, IntPtr),
        int Function(int, int, int)
      >('DeleteTimerQueueTimer');

  static final _writeFile = _kernel32
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Utf8>,
          Uint32,
          Pointer<Uint32>,
          Pointer<Void>,
        ),
        int Function(int, Pointer<Utf8>, int, Pointer<Uint32>, Pointer<Void>)
      >('WriteFile');

  static final _closeHandle = _kernel32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
}

final class _SlowFifo implements SlowFile {
  _SlowFifo() {
    final room = Directory.systemTemp.createTempSync('anicel-slow-');
    deleteAfterSessionEnds(room);
    path = '${room.path}/pipe';
    final name = path.toNativeUtf8();
    _makeFifo(name, _ownersToReadAndWrite);
    // For both, so opening it waits for no reader, nor a reader's for this.
    _end = _open(name, _toReadAndWrite);
    malloc.free(name);
    if (_end < 0) {
      throw FileSystemException('no pipe was made', path);
    }
    _alarm(SlowFile.patience.inSeconds);
  }

  static const int _ownersToReadAndWrite = 0x180;
  static const int _toReadAndWrite = 2;

  @override
  late final String path;
  late final int _end;

  @override
  void give() {
    final late = 'late'.toNativeUtf8();
    _write(_end, late, 4);
    malloc.free(late);
  }

  @override
  void close() {
    _alarm(0);
    _close(_end);
  }

  static final _libc = DynamicLibrary.process();

  static final _makeFifo = _libc
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Uint32),
        int Function(Pointer<Utf8>, int)
      >('mkfifo');

  static final _open = _libc
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Int32),
        int Function(Pointer<Utf8>, int)
      >('open');

  static final _write = _libc
      .lookupFunction<
        IntPtr Function(Int32, Pointer<Utf8>, Size),
        int Function(int, Pointer<Utf8>, int)
      >('write');

  static final _close = _libc
      .lookupFunction<Int32 Function(Int32), int Function(int)>('close');

  static final _alarm = _libc
      .lookupFunction<Uint32 Function(Uint32), int Function(int)>('alarm');
}
