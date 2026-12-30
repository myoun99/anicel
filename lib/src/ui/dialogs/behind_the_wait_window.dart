import 'dart:async' show unawaited;
import 'dart:io' show FileSystemException;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';

import '../../services/command.dart' show PressedStep, WorkAhead;
import '../../services/persistence/folder_grant.dart'
    show FolderPicker, MaterializeCancelled, StorageNotGranted;
import '../../services/wait_window.dart'
    show StepBehind, StepUnderWay, reachesManyBlocks;
import '../text/app_strings.dart';
import 'app_confirm_dialog.dart' show showFileError;
import 'app_progress_dialog.dart';
import 'cloud_wait.dart';
import 'folder_pick_flow.dart' show showStorageGrantNotice;

/// A step taken behind the app's one wait window ([window]) — the way every
/// door that takes a heavy step runs it — when it lands on more than one of
/// [blocks]; at once when it lands on one.
///
/// 🗣️F-551 (유저 2026-11-04): 「연산 필요한거? 무거운거? 들은 왠만하면 다
/// 로딩창띄우도록. 색변환이나 색삭제나 그런거.」 — the copy, the paste, the
/// 확정 and every other heavy step. ⇒ The window goes with the step's second
/// half, no done line after it (bundle-red-paste-behind-the-wait-window-Q1):
/// a hand that takes it many times presses again right away.
///
/// 🗣️F-566 (유저 2026-11-05): 「대상이 여러블록일때만 띄우도록. 대상이 한
/// 블록이면 안띄움」 ([reachesManyBlocks]). A step taken at once is undone
/// and redone at once too: no window was up to stamp it with
/// (`StepWindows`). ↩️F-551-Q1 (「전부 늘 띄운다」) stood every press
/// behind it.
///
/// What the [press] works out ahead of its step runs first behind the
/// window, its progress the window's — the step's cels one at a time, the
/// screen its turn between two (🗣️F-615, 유저 2026-11-19: 「ui안멈추게
/// 뒤에서 돌게?하고 대상 프레임 수에 맞춰서 몇퍼센트인지 표시」). On one block
/// it runs with no window, the screen as it was till the step is taken —
/// at once, as anything comes first ([StepUnderWay]; 🗣️a-single-cel-
/// confirm-still-waits-for-the-gpu-in-its-step-Q1, 유저 2026-12-09:
/// 「상자는 착지가 다 될 때까지 그대로, 그다음 한 번에 닫힘」).
///
/// A step on one block with nothing to work out ahead is DONE when this
/// returns ([SynchronousFuture]): what a press does after its step
/// (`.then`) follows it at once, as it did before the step had a window to
/// stand behind (F-615 — every path that lands a session comes through here
/// and finishes what it was for); one with work ahead, once it is taken.
///
/// A step under way is taken before this one, whatever this one is: steps
/// land in the order they were pressed.
Future<void> takeBehindTheWaitWindow(
  BuildContext context,
  PressedStep press, {
  required AppWaitWindow window,
  required Iterable<Object> blocks,
}) {
  StepUnderWay.instance.settle();
  if (!reachesManyBlocks(blocks)) {
    if (press.ahead case final ahead?) {
      return StepUnderWay.instance.take(press.step, ahead);
    }
    press.step();
    return SynchronousFuture<void>(null);
  }
  return _standBehind(context, press.step, window: window, ahead: press.ahead);
}

/// A step that first works [ahead] off the UI thread, behind the app's wait
/// window whatever it lands on: what the window stands over is a wait, and
/// a wait that says nothing cannot be told from nothing (F-53: 「로딩창 안
/// 떠서 여는 중인지 아닌지 모르겠어」) — nor kept out of reach of a hand
/// that would edit what the step is about to land on.
Future<void> workAheadBehindTheWaitWindow(
  BuildContext context,
  VoidCallback step, {
  required AppWaitWindow window,
  required WorkAhead ahead,
}) => _standBehind(context, step, window: window, ahead: ahead);

/// D3: the app's ONE wait-for-this window, exactly as save wears it.
/// The step is synchronous, but runWithAppProgress paints the
/// window before starting the task; the trailing endOfFrame holds
/// the modal barrier over the SECOND half of the step — the
/// canvas host's adoption pass and the first recomposite land on
/// the next frame, and no input may slip between the halves (an
/// edit there would commit a stroke at the wrong canvas size).
///
/// [ahead] runs first, behind the same window — what the step can work
/// out off the UI thread, its progress the window's.
Future<void> _standBehind(
  BuildContext context,
  VoidCallback step, {
  required AppWaitWindow window,
  WorkAhead? ahead,
}) => window.standBehind<void>(context, (report) async {
  await ahead?.call(report);
  step();
  await WidgetsBinding.instance.endOfFrame;
});

/// What [bring] brings in — files picked, opened or dropped, read and
/// made into what they hold — behind the app's one wait window, the import
/// window's ([AppWaitWindow.importing]), whatever they are and however few:
/// a wait that says nothing cannot be told from nothing (F-53), and a file
/// brought in is one (H82 🗣️유저 2026-11-24: 「뭐든 임포트면 통일해서
/// 뜨게」). ⛔Not [takeBehindTheWaitWindow]'s 「one block takes it at once」
/// (F-566): that is an edit step's law, of the blocks it lands on.
Future<T> bringBehindTheWaitWindow<T>(
  BuildContext context,
  Future<T> Function() bring,
) => AppWaitWindow.importing().standBehind<T>(context, (_) => bring());

/// The ONE window every open stands behind, up from the first frame, for
/// a .anicel, a .tvpp and a .clip alike — and for what a disk is asked
/// before that ([askedBehindTheWaitWindow]).
///
/// 🚨IT USED TO COVER ONLY THE WAIT FOR A PROVIDER'S BYTES and stay silent
/// for a local pick, on the premise that an open is instant. A 74MB
/// project on a cloud drive is not, and the person could not tell an open
/// from nothing (유저 2026-09-13: 「로딩창 안 떠서 여는 중인지 아닌지
/// 모르겠어」). F-53 had already said what a wait window does — it goes
/// up at once — and this is that law with its one exception removed. The
/// status line still says whose work a cloud wait is ([CloudWait]); once
/// the bytes are here the rest is the app's own.
///
/// The answers every open can end in are given HERE: the user stopped
/// waiting (nothing was applied, the door closes without a word), the app
/// has no grant for the file (said with the way to give it), or the file
/// could not be read (access, not format — the same file opens once it is
/// readable: a cloud placeholder mid-download, a provider signed out).
/// Null is any of those; anything else wraps [task]'s own answer, so a task
/// whose answer is itself null is not mistaken for a cancel.
Future<({T value})?> openBehindTheWaitWindow<T>(
  BuildContext context,
  Future<T> Function(CloudWait wait, void Function(double) report) task,
) async {
  final wait = CloudWait();
  try {
    final value = await runWithAppProgress<T>(
      context: context,
      title: AppText.strings.fileOpenTitle,
      titleIcon: Icons.folder_open_outlined,
      runningLabel: AppText.strings.openProgressRunning,
      windowKey: const ValueKey<String>('open-progress-dialog'),
      runningStatus: wait.status,
      onCancel: wait.cancel,
      task: (report) => task(wait, report),
    );
    return (value: value);
  } on MaterializeCancelled {
    return null;
  } on StorageNotGranted {
    if (context.mounted) {
      unawaited(showStorageGrantNotice(context));
    }
    return null;
  } on FileSystemException {
    if (context.mounted) {
      showFileError(context, AppText.strings.imFileUnreadable);
    }
    return null;
  } finally {
    wait.dispose();
  }
}

/// What a disk says before anything opens — whether what was handed over is
/// a folder, what a folder holds, whether a remembered project is still
/// there — waited for behind [openBehindTheWaitWindow]'s window: on another
/// machine it may be long in coming (`asked_of_the_disk.dart`). Null where
/// the person stopped waiting.
Future<({T value})?> askedBehindTheWaitWindow<T>(
  BuildContext context,
  Future<T> answer,
) => openBehindTheWaitWindow(
  context,
  (wait, _) => FolderPicker.outlast(
    answer,
    onWaiting: wait.report,
    isCancelled: wait.isCancelled,
  ),
);

/// A move of the canvas's walls — its size, or how far its pasteboard
/// reaches past it ([workAheadBehindTheWaitWindow]). Each cuts every
/// picture past the new wall, so each takes as long as the pictures do.
///
/// 🗣️F-432 (유저 2026-10-21): 「이런 시간 걸리는 로직은 규칙으로서 공용
/// 로딩창 표시해야함」 — the pasteboard's size and its use joined the
/// canvas size here, under their own [title].
Future<void> resizeBehindTheWaitWindow(
  BuildContext context,
  VoidCallback resize, {
  required String title,
  required WorkAhead ahead,
}) => workAheadBehindTheWaitWindow(
  context,
  resize,
  window: AppWaitWindow(
    title: title,
    titleIcon: Icons.aspect_ratio,
    runningLabel: AppText.strings.resizeProgressRunning,
    windowKey: const ValueKey<String>('resize-progress-dialog'),
  ),
  ahead: ahead,
);

/// An undo or a redo taken behind the window its step's first run stood
/// behind ([StepBehind]), while what it works out ahead runs.
///
/// 🗣️a-resize-redo-moves-every-cel-on-the-ui-thread-Q1 (유저 2026-10-22:
/// 「다시 하기도 대기 창 뒤에서 옮긴다」) · F-551-Q1 (유저 2026-11-04) —
/// every undo and redo of a step that stood behind one (F-566: a step that
/// landed on one block stood behind none).
Future<void> stepBehindTheWaitWindow(
  BuildContext context,
  StepBehind behind,
  VoidCallback step,
) async {
  // A step under way lands first: the undo is of what was pressed before it.
  StepUnderWay.instance.settle();
  // Only the app draws a window; one it did not make has nothing to show.
  if (behind.window case final AppWaitWindow window) {
    await _standBehind(context, step, window: window, ahead: behind.ahead);
    return;
  }
  step();
}
