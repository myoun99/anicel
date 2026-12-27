import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/on_a_worker.dart';
import '../../native/app_file.dart';
import 'same_file.dart';

/// The project file, held OPEN for as long as the session reads from it.
///
/// 🚨★★★**WHY: DELETING THE PROJECT FILE USED TO DELETE THE WORK.** After a
/// save, a clean cel drops its RAM and keeps only `{path, offset, length}`
/// — the `.anicel` is the cold tier. So the user's own output file is also
/// the app's backing store, and moving it to the desktop mid-session left
/// the session with nothing to read. 유저 2026-08-31: 「이 문제 발생시
/// 해결법이 없기때문」, and it had already cost 94 drawings.
///
/// Holding the file open is what turns that from a loss into a refusal.
/// **Measured on Windows** (2026-09-07, all four with a read handle open):
///
/// | | |
/// |---|---|
/// | delete the file | **blocked** (`PathAccessException`) |
/// | move/rename it | **blocked** |
/// | our own incremental append | **works** |
/// | our own whole-file rewrite in place | **works** |
///
/// ⇒ Windows gives the guarantee as 「you cannot take it away」. POSIX gives
/// it as 「`unlink` only removes the name; the bytes live while a descriptor
/// does」 — the session survives either way, but on POSIX **closing the app
/// is then the moment the file really goes**, which is why losing the file
/// has to be caught before shutdown rather than at it.
///
/// 🚨★★★**AND THE FOURTH MEASUREMENT IS WHY THIS CLASS HAS A `release`.**
/// A full save and a compaction do not write in place — they build a temp
/// file and `rename` it onto the project path, and **renaming ONTO a file
/// this process holds open is blocked too**. Left alone, a session-long
/// handle would break every full save on Windows, and it would look exactly
/// like the foreign lock `replaceWithRetry` already retries for. So the one
/// funnel that replaces the project file lets go of ours first.
///
/// ⚠️Letting go is cheap and needs no bookkeeping: the next read opens it
/// again. There is nothing to restore.
class OpenProjectFile {
  OpenProjectFile._();

  /// One per process, holding a file per open project.
  ///
  /// ↩️It held ONE file, 「because one project is open at a time」, and
  /// reading any other file let the first go. With a project per tab (I-7,
  /// 유저 2026-09-26) that rule stripped the protection off every tab but
  /// the one that read last — its `.anicel` became deletable while its clean
  /// cels still pointed into it, which is the 94-drawings loss this class
  /// exists to refuse. So it holds every file some project reads from, and
  /// each is let go by name.
  static final OpenProjectFile instance = OpenProjectFile._();

  /// The held descriptors, by the path each was first held under.
  final Map<String, AppFile> _handles = {};

  /// How many times a read had to open the file.
  ///
  /// 🚨★★★**BECAUSE 「IT STILL WORKS」 CANNOT SEE THIS CLASS.** Opening per
  /// read and holding one open return the same bytes; what separates them is
  /// how many times the file was opened, and nothing else in the app can
  /// tell. A test that only checked the bytes would pass with the whole
  /// thing deleted.
  static int debugOpens = 0;

  /// How many times a held file was held once more ([again]).
  static int debugHeldAgain = 0;

  /// [length] bytes of [path] from [offset], through a handle kept for next
  /// time.
  ///
  /// ⚠️Sequential by nature — the callers are the sessions' cel stores on
  /// one isolate. A second reader needs a handle of its own, not a share of
  /// this one: a worker that reads a kept cel off this thread opens one for
  /// that read (`WorkerFileReads`).
  ///
  /// 🚨★★★**A FAILED READ DROPS THE HANDLE AND TRIES ONCE MORE, BECAUSE
  /// OTHERWISE THIS CLASS TURNS A BAD MOMENT INTO A BAD SESSION.** Opening
  /// per read had one property worth keeping: a read that failed failed
  /// alone, and the next one opened again and worked. A handle held for the
  /// session has no such luck — a network share that blinks, a cloud
  /// provider that evicts and rehydrates, a volume that remounts, all leave
  /// a descriptor that answers nothing, and every cel after it would fail
  /// against a file that is sitting there readable.
  ///
  /// ⛔Once, not a loop. If the file is genuinely gone the second open
  /// throws, and that throw is the answer the save path already handles (a
  /// cel whose only copy went with its file is SKIPPED and counted). A
  /// retry loop would turn that into a hang.
  Uint8List readAt(String path, int offset, int length) {
    try {
      return _readThrough(_handleFor(path), offset, length);
    } on Object {
      releaseFor(path);
      return _readThrough(_handleFor(path), offset, length);
    }
  }

  static Uint8List _readThrough(
    AppFile handle,
    int offset,
    int length,
  ) => handle.readAtSync(offset, length);

  /// [path]'s file as it is held, held once more for a worker to read
  /// through while this one goes on reading ([AppFile.readAtSync]) — the
  /// asker's to close. Null where none is held.
  ///
  /// 🚨BY THE FILE, NOT BY ITS NAME (저장 2026-12-25, card
  /// the-app-halts-for-two-seconds-just-after-the-pen-is-down): outside
  /// Windows a sync client may have put another file under the name, and
  /// what a worker opened by it would be read as this one's, wrong and with
  /// no refusal.
  AppFile? again(String path) {
    try {
      debugHeldAgain += 1;
      return _handles[_heldAs(path)]?.again();
    } on FileSystemException {
      // A held file that answers nothing any more: [readAt]'s to mend.
      return null;
    }
  }

  /// The key [path] is held under, whatever spelling it arrives in.
  String? _heldAs(String path) {
    for (final held in _handles.keys) {
      if (namesTheSameFile(held, path)) {
        return held;
      }
    }
    return null;
  }

  AppFile _handleFor(String path) {
    final held = _heldAs(path);
    if (held != null) {
      return _handles[held]!;
    }
    debugOpens += 1;
    final opened = AppFile.openSync(path);
    _handles[path] = opened;
    return opened;
  }

  /// Lets go if — and only if — [path] is being held.
  ///
  /// ⛔The path test is the point. A blanket release from whoever is about
  /// to write SOMETHING would drop the project file for a sidecar write,
  /// and the protection would be off during exactly the window a save
  /// takes — and, with a project per tab, off for every OTHER tab's file.
  void releaseFor(String path) {
    _beingOpened.removeWhere((opening) => namesTheSameFile(opening, path));
    final held = _heldAs(path);
    if (held != null) {
      _close(_handles.remove(held)!);
    }
  }

  /// Takes the handle on [path] NOW rather than at the first read.
  ///
  /// 🚨★★★**THE PROTECTION WAS OFF EXACTLY WHEN IT WAS NEEDED.** The handle
  /// opened at the first cel read and closed for every full save's rename,
  /// and nothing took it back — so from a save until the next cold read the
  /// file was not held at all: Windows let it be deleted or moved, and POSIX
  /// let its bytes go with the name (F-72 follow-up, 2026-09-11). The
  /// session holds the file its refs point into from the moment they do: a
  /// project open, and every save that adopts refs.
  ///
  /// ⚠️This thread waits for the disk to open it, where it is not held
  /// already: an open and a save take theirs by [holdApart].
  ///
  /// ⚠️Silent when there is nothing to hold — the reads that need the file
  /// will say so themselves.
  void hold(String path) {
    try {
      _handleFor(path);
    } on FileSystemException {
      // Nothing at [path] to hold.
    }
  }

  /// [hold], with this thread waiting for no disk: a worker opens it — how a
  /// save takes the file it has just written, and an open the one it is
  /// about to read.
  ///
  /// 🚨card a-save-asks-the-drive-on-the-screens-thread-as-it-begins (유저
  /// 2026-12-24's halts, two of the seven): a cloud drive's app holds every
  /// read of a file it is taking up, 3–5 s at a time, and a save opened and
  /// read its file on the thread that draws.
  ///
  /// ⚠️Let go of before the worker answers ([releaseFor]), it is not held:
  /// what let go was about to have it replaced, and a handle that came
  /// after would stand in its way. Opened by a read meanwhile, that one
  /// stays.
  ///
  /// Answers whether it took hold — not where it was held already, nor
  /// where nothing is to be held.
  Future<bool> holdApart(String path) async {
    if (_heldAs(path) != null) {
      return false;
    }
    _beingOpened.add(path);
    final given = await onAWorker(_openedApart(path));
    final wanted = _beingOpened.remove(path);
    if (given == null) {
      return false; // Nothing at [path] to hold.
    }
    final opened = AppFile.handedOver(given);
    if (!wanted || _heldAs(path) != null) {
      _close(opened);
      return false;
    }
    debugOpens += 1;
    _handles[path] = opened;
    return true;
  }

  /// What a worker is opening for [holdApart] and nobody has let go of.
  final Set<String> _beingOpened = {};

  static AppFileElsewhere? Function() _openedApart(String path) => () {
    try {
      return AppFile.openSync(path).handOver();
    } on FileSystemException {
      return null;
    }
  };

  /// Whether [path] is held and has lost its NAME — deleted or moved by
  /// someone else while our descriptor still reads it. POSIX only: Windows
  /// refuses both while we hold the file (the table above).
  bool heldNameVanished(String path) {
    final held = _heldAs(path);
    return held != null && !File(held).existsSync();
  }

  /// Copies the held file's bytes, through OUR descriptor, to
  /// [destination]; answers it, or null when [path] is not held or the
  /// copy failed.
  ///
  /// 🚨★★★**ONCE THE NAME IS GONE, THE DESCRIPTOR IS THE ONLY WAY LEFT TO
  /// THOSE BYTES** (POSIX: `unlink` removes the name, the bytes live while a
  /// descriptor does) — and the save cannot use it: its writer runs in
  /// another isolate and opens files by path. So the bytes are given a path
  /// again, in this run's room (유저 결정 2026-09-11 「복사 방향대로 가자」).
  ///
  /// ⚠️Synchronous and chunked, on purpose. [readAt] shares this descriptor
  /// and is synchronous, and an async read left pending on it would make
  /// every cel read meanwhile throw. A megabyte at a time keeps the copy's
  /// memory flat whatever the project weighs.
  String? copyOut(String path, String destination) {
    final held = _heldAs(path);
    if (held == null) {
      return null;
    }
    final open = _handles[held]!;
    final part = '$destination.part';
    AppFile? out;
    try {
      File(destination).parent.createSync(recursive: true);
      out = AppFile.openSync(part, mode: FileMode.write);
      var at = 0;
      while (true) {
        final read = open.readAtSync(at, 1 << 20);
        if (read.isEmpty) {
          break;
        }
        out.writeFromSync(read);
        at += read.length;
      }
      out.closeSync();
      out = null;
      File(part).renameSync(destination);
      return destination;
    } on Object {
      try {
        out?.closeSync();
      } on Object {
        // Already gone.
      }
      try {
        File(part).deleteSync();
      } on Object {
        // Nothing was written.
      }
      return null;
    }
  }

  /// Holds [actual]'s bytes under the name [reported] — the state a POSIX
  /// delete or move leaves behind: the name gone, our descriptor still
  /// reading.
  ///
  /// 🧪A seam because Windows cannot produce that state while we hold the
  /// file (it refuses to delete or move it — the table above), so a test
  /// moves the file itself and then hands the session the descriptor the
  /// move would have left it.
  @visibleForTesting
  void debugHoldAs(String actual, String reported) {
    releaseFor(reported);
    debugOpens += 1;
    _handles[reported] = AppFile.openSync(actual);
  }

  static void _close(AppFile open) {
    try {
      open.closeSync();
    } on Object {
      // A handle that cannot be closed is already gone; holding the
      // reference would only keep the file undeletable for no one.
    }
  }

  /// Lets go of every file — a test's cleanup, so it can delete its folder.
  /// ⛔No product caller: a blanket release is the shape that took every
  /// other open project's protection away (see [instance]).
  @visibleForTesting
  void releaseAll() {
    for (final open in _handles.values) {
      _close(open);
    }
    _handles.clear();
  }

  /// Whether [path] is being held right now (diagnostics/tests).
  bool isHolding(String path) => _heldAs(path) != null;

  /// Every file being held (diagnostics/tests).
  Iterable<String> get heldPaths => _handles.keys;

  static void debugResetForTests() {
    instance.releaseAll();
    debugOpens = 0;
    debugHeldAgain = 0;
  }

  /// Closes [path]'s held descriptor while KEEPING it as the held one — the
  /// state a share that dropped leaves behind.
  ///
  /// 🧪The seam exists because nothing else can produce that state on
  /// demand, and without it the retry in [readAt] is code no test can
  /// reach: deleting the file does not do it (Windows refuses while we
  /// hold it, POSIX keeps our descriptor working), and neither does a
  /// rename.
  @visibleForTesting
  static void debugBreakHeldHandle(String path) {
    final held = instance._heldAs(path);
    if (held != null) {
      instance._handles[held]!.closeSync();
    }
  }
}
