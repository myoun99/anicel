import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/windows_boxes.dart';
import 'package:anicel/src/native/windows_file_window.dart';

/// [cancelBoxesOfOtherThreads], against windows of a box's own class that a
/// worker's thread holds: what each is told. They stand off the screen and
/// take the foreground from nobody.
///
/// 🔬What a box makes of it was watched on real ones, 12-27: a file window
/// goes at `WM_COMMAND`, and the question it asks of a file written over at
/// `TDM_CLICK_BUTTON` alone.
void main() {
  const command = 0x0111;
  const clickButton = 0x0400 + 102;

  /// What a worker's boxes were told while [tell] ran: the window, and
  /// behind it — or owned by nobody — the question it asks.
  Future<({List<int> window, List<int> question})> toldMeanwhile({
    required bool asking,
    bool shown = true,
    void Function() tell = cancelBoxesOfOtherThreads,
  }) async {
    final from = ReceivePort();
    final said = from.asBroadcastStream();
    await Isolate.spawn(_standing, (
      to: from.sendPort,
      asking: asking,
      shown: shown,
    ), onError: from.sendPort);
    expect(await said.first, 'they stand');
    tell();
    final told = await said.first as ({List<int> window, List<int> question});
    from.close();
    return told;
  }

  test('🚨of all the boxes on the desktop, only those of this very program, '
      'and none of the thread that asks', () {
    WindowsBox box(
      int window, {
      int process = 7,
      int thread = 70,
      int owner = 0,
      bool hears = true,
    }) => (
      window: window,
      process: process,
      thread: thread,
      owner: owner,
      hears: hears,
    );
    expect(
      boxesToCancel(
        [
          box(1),
          box(2, process: 8),
          box(3, thread: 71),
          box(4, hears: false),
          box(5, owner: 4),
          // Its owner is a window of the app's, which is no box.
          box(6, owner: 99),
        ],
        process: 7,
        besideThread: 71,
      ),
      [
        (window: 1, isAsked: false),
        (window: 5, isAsked: true),
        (window: 6, isAsked: false),
      ],
    );
  });

  if (!Platform.isWindows) {
    return;
  }

  test('🎯file windows are put down by telling the box of each', () async {
    final told = WindowsFileWindow.standing(
      () => toldMeanwhile(asking: false, tell: () {}),
    );
    await WindowsFileWindow.putDown();
    expect((await told).window, isNotEmpty);
  });

  test('🎯a file window is told it is cancelled — and in no word that means '
      'another thing to it', () async {
    final told = await toldMeanwhile(asking: false);
    expect(told.window, [command]);
  });

  test('🚨a question it asks is told in the words a question hears, and the '
      'window behind it nothing till that is gone', () async {
    final told = await toldMeanwhile(asking: true);
    expect(told.question, [command, clickButton]);
    expect(told.window, isEmpty);
  });

  test('one not up yet is told nothing', () async {
    final told = await toldMeanwhile(asking: false, shown: false);
    expect(told.window, isEmpty);
  });

  test('⛔nor is one of this very thread, which asks a person of a lost '
      'screen', () {
    final box = _Box(owner: 0, shown: true);
    addTearDown(box.gone);
    cancelBoxesOfOtherThreads();
    expect(box.told(), isEmpty);
  });
}

/// A worker's thread with a box on it — and, [asking], the one it asks — for
/// a quarter of a second after it says they stand: then what each was told.
void _standing(({SendPort to, bool asking, bool shown}) ask) {
  final window = _Box(owner: 0, shown: ask.shown);
  final question = ask.asking ? _Box(owner: window.handle, shown: true) : null;
  if (question != null) {
    window.hold();
  }
  ask.to.send('they stand');
  _sleep(250);
  final told = (window: window.told(), question: question?.told() ?? const []);
  question?.gone();
  window.gone();
  ask.to.send(told);
}

final DynamicLibrary _user32 = DynamicLibrary.open('user32.dll');

final _sleep = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<Void Function(Uint32), void Function(int)>('Sleep');

/// A window of a box's class (`#32770`) on this thread.
final class _Box {
  _Box({required int owner, required bool shown})
    : handle = using((arena) {
        return _create(
          // WS_EX_NOACTIVATE · WS_EX_TOOLWINDOW
          0x08000080,
          '#32770'.toNativeUtf16(allocator: arena),
          nullptr,
          // WS_POPUP, and WS_VISIBLE
          shown ? 0x90000000 : 0x80000000,
          -32000,
          -32000,
          9,
          9,
          owner,
          0,
          0,
          nullptr,
        );
      }) {
    // ⛔Not by `expect`: a worker is in no test.
    if (handle == 0) {
      throw StateError('⛔premise: the box stands');
    }
  }

  final int handle;

  static final _create = _user32
      .lookupFunction<
        IntPtr Function(
          Uint32,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
          Int32,
          Int32,
          Int32,
          Int32,
          IntPtr,
          IntPtr,
          IntPtr,
          Pointer<Void>,
        ),
        int Function(
          int,
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
          Pointer<Void>,
        )
      >('CreateWindowExW');
  static final _peek = _user32
      .lookupFunction<
        Int32 Function(Pointer<Uint8>, IntPtr, Uint32, Uint32, Uint32),
        int Function(Pointer<Uint8>, int, int, int, int)
      >('PeekMessageW');
  static final _enable = _user32
      .lookupFunction<
        Int32 Function(IntPtr, Int32),
        int Function(int, int)
      >('EnableWindow');
  static final _destroy = _user32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'DestroyWindow',
      );

  /// Held, as a window is behind the one it asks.
  void hold() => _enable(handle, 0);

  /// The commands and the box's own messages waiting for it, in the order
  /// they came: each that cancels (`IDCANCEL`), by its number.
  List<int> told() => using((arena) {
    // MSG: 48 bytes, the message at 8 and its first word at 16.
    final message = arena<Uint8>(48);
    final told = <int>[];
    for (final (from, to) in [(0x0111, 0x0111), (0x0400, 0x04FF)]) {
      while (_peek(message, handle, from, to, 1) != 0) {
        final number = (message + 8).cast<Uint32>().value;
        if ((message + 16).cast<Uint64>().value case final said && != 2) {
          throw StateError('$number says $said, and not IDCANCEL');
        }
        told.add(number);
      }
    }
    return told;
  });

  void gone() => _destroy(handle);
}
