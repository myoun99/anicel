import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/on_a_worker.dart';
import 'worker_file_reads.dart' show ReadBlock;

/// Writing and reading one file in the app container's per-run room —
/// the mechanism, with no opinion about WHICH room or what the bytes mean.
///
/// 🚨★★★**THE ROOM IS THE DIFFERENCE, NOT THE MECHANISM.** The container's
/// run holds two kinds of tenant with opposite lifetimes — 이사대기, bytes
/// waiting to move into the project file, and 휘발성, bytes that mean
/// nothing once the run ends — and both need exactly this: create the
/// parent, write through a neighbour, rename into place, tolerate a
/// refusal. Written twice it would be one algorithm under two names, and
/// the second copy is where the two lifetimes start to drift.
///
/// ⛔**A refusal is not an exception to throw.** Every caller here is
/// parking bytes it must otherwise KEEP: a cel that cannot be written
/// stays hot, an undo payload that cannot be written stays in memory.
/// Throwing would turn "no room on disk" into "the drawing is gone".
class ScratchFile {
  const ScratchFile._();

  /// Writes [bytes] to [path] and answers it, or null when the write
  /// refused.
  ///
  /// ⚠️Through a neighbour and a rename: a kill mid-write would otherwise
  /// leave a SHORT file under the real name, and no reader can tell a
  /// short payload from a small one.
  ///
  /// ⚠️The PARENT of the file, not the room — a caller whose name carries
  /// its own folder has nowhere to land otherwise, and every write silently
  /// refuses. ↩️The cooled cels' names did till 2026-12-01
  /// (`cels/<name>.celz`, the cel's archive entry — `ScratchCelFiles`).
  ///
  /// ⚠️**AND THE NEIGHBOUR GOES WITH A REFUSAL.** The refusal path exists
  /// for the disk being full, and the write that fails is exactly the one
  /// that has already put bytes in `<path>.part` — leaving them there
  /// takes space on the volume that just said it had none. Worse, the
  /// caller RETRIES: the undo stack's stand-down is cleared by the next
  /// edit, and the volatile room hands out a fresh name each attempt, so
  /// one orphan per stroke accumulated for the rest of the run.
  static String? write(String path, Uint8List bytes) {
    final partPath = '$path.part';
    try {
      File(path).parent.createSync(recursive: true);
      final part = File(partPath)..writeAsBytesSync(bytes, flush: true);
      part.renameSync(path);
      debugWritten?.call(path);
      return path;
    } on Object {
      remove(partPath);
      return null;
    }
  }

  /// [write] on a worker ([onAWorker]): [path], or null where the room
  /// refused. 🚨THE ROAD A WRITE TO THE ROOM TAKES FROM THE UI THREAD — a
  /// park (`BrushFrameStore._storeCold`; `holdOnAhead` by
  /// [writeReadOnAWorker]), what an edit holds
  /// on (`BrushFrameStore._heldWrittenBehind`), an undo payload
  /// (`VolatileScratchFiles.write`). [path] is named on this isolate, where
  /// the room's names are counted. ⚠️Not where a kept cel's whole remake
  /// runs here (`remakeKeptCel`'s two places, a decision of 11-14 each),
  /// nor the tests' seed (`BrushFrameStore.restoreBaked`).
  ///
  /// 🔬Card an-edit-of-a-kept-cel-writes-its-room-copy-on-the-ui-thread
  /// (저장 2026-12-01, Surface, no window): a write here is a neighbour,
  /// a flush and a rename — p50 2.3–5.3 · p90 4.8–14.1 · the longest 16–155
  /// ms a cel of S5_BA's cut 352, run to run — and it fell on the UI thread
  /// wherever an edit landed or the undo stack spilled.
  static Future<String?> writeOnAWorker(String path, Uint8List bytes) =>
      onAWorker(_writing(path, bytes));

  /// [writeOnAWorker] of the bytes [read] holds, handed on as where they
  /// lie ([ReadBlock]) — a list would cross as a copy the collector frees:
  /// a kept cel's bytes held ahead of an edit
  /// (`BrushFrameStore.holdOnAhead`). [read] is the caller's to give back
  /// once this answers.
  static Future<String?> writeReadOnAWorker(String path, ReadBlock read) =>
      onAWorker(_writingRead(path, read));

  /// Told of each write THIS isolate makes ([write]) once its bytes stand
  /// under their name — what a pin reads to tell a park written on a worker
  /// from one written here, and lands an edit through while one is written.
  @visibleForTesting
  static void Function(String path)? debugWritten;

  /// [write], for [length] bytes that arrive a block at a time and are too
  /// many to hold — a carried movie the room keeps for an undo
  /// (`MediaStagingStore.keepLeftBehind`).
  ///
  /// ⚠️Null as well when [blocks] ended SHORT: a source that stops early
  /// ends its stream without an error, and a short file must never wear
  /// the real name.
  ///
  /// 🚨**THE HANDLE IS CLOSED — AND AWAITED — BEFORE THE NEIGHBOUR GOES.**
  /// This wrote through `openWrite` + `addStream` until 09-26. dart:io's
  /// file sink answers a failing source by asking its file to close
  /// WITHOUT waiting (`_FileStreamConsumer.addStream`), so [remove] ran
  /// while the handle could still be open — Windows will not delete an
  /// open file, [remove] is silent, and the `.part` stayed. CI's Windows
  /// shard caught it once (09-26); pinned to one core the old way left it
  /// 34 times in 300, this way 0 in 300.
  static Future<String?> writeStreamed(
    String path,
    Stream<List<int>> blocks, {
    required int length,
  }) async {
    final partPath = '$path.part';
    RandomAccessFile? part;
    try {
      File(path).parent.createSync(recursive: true);
      var arrived = 0;
      part = await File(partPath).open(mode: FileMode.write);
      await for (final block in blocks) {
        arrived += block.length;
        await part.writeFrom(block);
      }
      await part.close();
      part = null;
      if (arrived != length) {
        remove(partPath);
        return null;
      }
      File(partPath).renameSync(path);
      return path;
    } on Object {
      try {
        await part?.close();
      } on Object {
        // The write already failed; the neighbour goes below.
      }
      remove(partPath);
      return null;
    }
  }

  /// The bytes at [path], or null when it will not read — a torn write, a
  /// file somebody removed under us.
  static Uint8List? read(String path) {
    try {
      return readOrRefused(path);
    } on Object {
      return null;
    }
  }

  /// The bytes at [path], the file's refusal thrown where it will not read
  /// ([FileSystemException]): for a reader that tells a file held this
  /// moment from one gone (`BrushFrameStore.bakedSurfaceOrNone`).
  static Uint8List readOrRefused(String path) => File(path).readAsBytesSync();

  /// Whether a file stands at [path] — what a save asks of a park before
  /// it takes the park for a cel that is hot too
  /// (`BrushFrameStore.bakedSnapshotForSave`). False where it cannot be
  /// asked: the cel's own tiles are then what is written.
  static bool holds(String path) {
    try {
      return File(path).existsSync();
    } on Object {
      return false;
    }
  }

  /// Removes [path]. Silent: the room goes with the run anyway, so a
  /// leftover costs nothing but space until then.
  static void remove(String path) {
    try {
      final file = File(path);
      if (file.existsSync()) {
        file.deleteSync();
      }
    } on Object {
      // Locked by a sync client or an open handle; the room's own ending
      // takes it.
    }
  }

  /// Removes [path] off this thread, and returns at once — silent as
  /// [remove] is. For a file written ONCE, under a name no later write
  /// wears: a park a store or the undo stack named for itself
  /// (`ScratchCelFiles.write`, `VolatileScratchFiles.write`).
  ///
  /// 🗣️Card a-pasteboard-undo-runs-on-the-ui-thread: 🔬S5_BA (2026-10-23,
  /// `flutter test`): the first undo of a pasteboard turned off laid back
  /// 99 cels and removed each one's parked bytes with [remove] — 30–61 ms
  /// of its 33–67 on the UI thread, a file at a time.
  ///
  /// ⛔Never a name a later write can wear again — [remove] is for those
  /// (a conform's, an archive's, a write's own `.part`): this removal runs
  /// whenever the machine gets to it, and one that landed after the next
  /// write of that name would take the new bytes with it.
  static void letGo(String path) {
    final removal = File(path).delete().then<void>(
      (_) {},
      // Gone already, or held by a sync client; the room's own ending
      // takes what is left.
      onError: (Object _) {},
    );
    _lettingGo.add(removal);
    unawaited(removal.whenComplete(() => _lettingGo.remove(removal)));
  }

  /// Completes once every file [letGo] was handed so far is gone — what a
  /// look at the room waits for.
  static Future<void> get lettingGo => Future.wait([..._lettingGo]);

  /// How many files [letGo] has handed off that are not gone yet.
  @visibleForTesting
  static int get stillLettingGo => _lettingGo.length;

  /// Forgets every removal [letGo] handed off: a test file starts from
  /// what a file alone starts from (`startATestFile`).
  ///
  /// 🚨A REMOVAL HANDED OFF UNDER A TEST'S FAKE CLOCK NEVER COMPLETES
  /// (card bundled-files-run-the-gpu-device-out, 보드/인프라 2026-11-25):
  /// the delete runs, but its callbacks wait on that test's clock, which
  /// stops with it — and [lettingGo] waits for it after. ⚠️The delete
  /// itself is done: this forgets only the Futures a test's clock holds,
  /// and is no leak of the app's path (저장, 2026-11-25). 🔬Bundled, every
  /// test of undo_read_ahead_test (its setUp parks: [lettingGo] first) ran
  /// out its 90 s behind a file whose widget test let a file go; green
  /// alone.
  @visibleForTesting
  static void debugForgetWhatIsLettingGo() => _lettingGo.clear();

  static final Set<Future<void>> _lettingGo = {};
}

/// Writes [bytes] at [path] ([ScratchFile.write]).
///
/// ⚠️Made HERE, so the closure crosses with [path] and [bytes] alone
/// (`onAWorkerReporting`'s 🚨).
String? Function() _writing(String path, Uint8List bytes) =>
    () => ScratchFile.write(path, bytes);

/// Writes the bytes [read] holds at [path] ([ScratchFile.write]) — made here
/// for the reason [_writing] is.
String? Function() _writingRead(String path, ReadBlock read) =>
    () => ScratchFile.write(path, read.bytes);
