import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'windows_user32.dart';

/// Tells every box of Windows' own that stands on another thread of this
/// process that it is cancelled — a file window, and what one asks in its
/// turn (a file written over). One held behind another is left till that
/// one is gone. Nothing where there is none: every platform but Windows.
///
/// ⛔Not one of this thread's, the window's own: the question of a lost
/// screen is asked there (`AskWithWindows`, windows/runner/lost_screen.cpp),
/// and is a person's to answer.
void cancelBoxesOfOtherThreads() => using((arena) {
  final calls = _calls;
  if (calls == null) {
    return;
  }
  final ofABox = '#32770'.toNativeUtf16(allocator: arena);
  final process = arena<Uint32>();
  final boxes = <WindowsBox>[];
  var box = 0;
  while ((box = calls.boxAfter(0, box, ofABox, nullptr)) != 0) {
    final thread = calls.threadOf(box, process);
    boxes.add((
      window: box,
      process: process.value,
      thread: thread,
      owner: calls.related(box, _gwOwner),
      hears: calls.isShown(box) != 0 && calls.isEnabled(box) != 0,
    ));
  }
  final cancelled = boxesToCancel(
    boxes,
    process: calls.thisProcess(),
    besideThread: calls.thisThread(),
  );
  for (final (:window, :isAsked) in cancelled) {
    calls.post(window, _wmCommand, _idCancel, 0);
    if (isAsked) {
      calls.post(window, _tdmClickButton, _idCancel, 0);
    }
  }
});

/// A box of Windows' own on the desktop, whoever's it is — and whether it
/// [hears]: up, and held behind no other.
typedef WindowsBox = ({
  int window,
  int process,
  int thread,
  int owner,
  bool hears,
});

/// Which of [boxes] [cancelBoxesOfOtherThreads] tells: those of [process]
/// that hear, but for [besideThread]'s — each with whether another box asks
/// it, as a file window does its questions.
///
/// 🚨The desktop's boxes are every program's.
@visibleForTesting
List<({int window, bool isAsked})> boxesToCancel(
  List<WindowsBox> boxes, {
  required int process,
  required int besideThread,
}) => [
  for (final box in boxes)
    if (box.process == process && box.thread != besideThread && box.hears)
      (
        window: box.window,
        isAsked: boxes.any((other) => other.window == box.owner),
      ),
];

/// `WM_COMMAND` · `IDCANCEL` (winuser.h): what a box's 취소 says to it.
const int _wmCommand = 0x0111;
const int _idCancel = 2;

/// `TDM_CLICK_BUTTON` (commctrl.h): what a task dialog is told it by, which
/// a question of a file window is — one hears neither [_wmCommand] nor
/// WM_CLOSE (🔬12-27, the question of a file written over).
///
/// ⛔Not to a file window: the same number is its `CDM_GETFOLDERPATH`
/// (commdlg.h), which writes where the last word points.
const int _tdmClickButton = 0x0400 + 102;

/// `GW_OWNER` (winuser.h).
const int _gwOwner = 4;

/// What is asked of Windows here, looked up once — null where there is no
/// `user32`.
final _calls = _lookedUp(windowsUser32);

({
  int Function(int parent, int after, Pointer<Utf16> ofClass, Pointer<Utf16>)
  boxAfter,
  int Function(int window, Pointer<Uint32> process) threadOf,
  int Function(int window, int how) related,
  int Function(int window) isShown,
  int Function(int window) isEnabled,
  int Function(int window, int message, int w, int l) post,
  int Function() thisThread,
  int Function() thisProcess,
})?
_lookedUp(DynamicLibrary? user32) {
  if (user32 == null) {
    return null;
  }
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  return (
    boxAfter: user32
        .lookupFunction<
          IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>),
          int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)
        >('FindWindowExW'),
    threadOf: user32
        .lookupFunction<
          Uint32 Function(IntPtr, Pointer<Uint32>),
          int Function(int, Pointer<Uint32>)
        >('GetWindowThreadProcessId'),
    related: user32
        .lookupFunction<
          IntPtr Function(IntPtr, Uint32),
          int Function(int, int)
        >('GetWindow'),
    isShown: user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
          'IsWindowVisible',
        ),
    isEnabled: user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
          'IsWindowEnabled',
        ),
    post: user32
        .lookupFunction<
          Int32 Function(IntPtr, Uint32, IntPtr, IntPtr),
          int Function(int, int, int, int)
        >('PostMessageW'),
    thisThread: kernel32
        .lookupFunction<Uint32 Function(), int Function()>(
          'GetCurrentThreadId',
        ),
    thisProcess: kernel32
        .lookupFunction<Uint32 Function(), int Function()>(
          'GetCurrentProcessId',
        ),
  );
}
