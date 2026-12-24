import 'dart:io' show FileSystemException;
import 'dart:typed_data';

import '../../core/on_a_worker.dart';
import '../../native/app_file.dart';
import 'brush_drawing_binary_codec.dart';
import 'busy_file.dart';
import 'scratch_file.dart';
import 'session_scratch.dart';
import 'worker_file_reads.dart' show ReadBlock;

/// Where a cooled cel's bytes live while they wait for the save that
/// absorbs them: one file per cel in the run's 이사대기 room.
///
/// 🚨★★★**THE COLD TIER STOPPED BEING A RAM TIER.** A cel that cools is
/// unsaved work — the archive does not hold it yet — so it used to be
/// pinned in memory as a compressed blob, and a project big enough to
/// exceed the hot budget simply carried the overflow in RAM instead. That
/// is the ceiling this removes: cooled cels now weigh a path and a length.
///
/// ⛔**Not「a cache」.** These bytes are the only copy of that picture
/// outside the hot tier while the run lasts — losing one mid-session costs
/// the drawing, not time — which is why the cooling pass treats a refusal
/// as 「stay hot」 rather than a drop, and why the save retires each file
/// only once it has adopted that cel (`BrushFrameStore._dropCold`).
///
/// 🚨★★★**BUT THEY DO NOT SURVIVE THE RUN, AND THAT IS NOW DELIBERATE.**
/// This doc used to say the room was 「the one whose contents a crash
/// leaves standing」, on the way to a round that would offer them back. It
/// will not happen: a room holds only the cels that had COOLED — the hot
/// ones died with the process — so what it could return is an arbitrary
/// part of a picture. 유저 확정 2026-09-10: 「콜드셀만 복구하는건 굉장히
/// 어정쩡하다 … 그림이 전부 복구되는거라면 복구를 생각했겠는데」. The room
/// of an ended run goes at the next launch
/// ([SessionScratch.deleteFoldersOfRunsThatEnded]).
///
/// ⚠️So the thing that protects a long session's work is the AUTOSAVE
/// TICK writing the project file, not this store. That is the same answer
/// the recovery sidecars got when they were deleted in 2026-09-08.
///
/// ⚠️The name is DERIVED from the cel's archive entry name, and then made
/// NEW for every park ([newPath]): no two parks wear one name, so a file a
/// cel lets go can be removed off the UI thread ([ScratchFile.letGo])
/// without ever taking a later park's bytes. ↩️It was the entry name alone
/// (2026-09-07: 「nothing recorded, nothing to fall out of sync」, for a room
/// a crash would offer back — given up 09-10, below) — but every park's
/// path IS recorded, in its ref, and a cel that cooled, thawed and cooled
/// again wrote the same name twice (card
/// a-pasteboard-undo-runs-on-the-ui-thread).
///
/// ↩️**AND NOW IT IS THE PARK'S NUMBER ALONE** ([newPath], 2026-12-01, card
/// a-cel-with-a-long-key-will-not-park) — nothing of the cel's. 🔬A key is
/// as long as its ids, and ids grow: S5_BA's 「…-attach-mirror-default-
/// layer-67-attach-mirror-…」 rows name a cel in 248 characters, so its park
/// was 251 at the run's 285th, and the write's neighbour (`.part`) 256 —
/// past the 255 Windows allows one name. The room refused it (errno 123),
/// a refusal stands the whole pass down, and 129 of cut 352's 413 cels
/// stayed in RAM, 155 MB (Surface, no window). The name had nothing left
/// to say: the crash it spoke to went 09-10, and every park's path is in
/// its ref.
///
/// ⚠️The file mechanics are [ScratchFile]'s, shared with the volatile
/// room: what makes this store different is the ROOM and the type, not
/// how a byte reaches disk.
class ScratchCelFiles {
  const ScratchCelFiles._();

  /// A file no park has worn yet — a new one each call, whichever store
  /// asks: the run's count of parks names it. [workedOutAhead] marks the
  /// bytes a step works out ahead, which are no cel's until the move takes
  /// them: the room can tell them from a cel's own park.
  ///
  /// 🚨★★★The room is the RUN's, and a run holds a store per open project
  /// (I-7, 유저 2026-09-26) — plus a conte, an envelope and a timesheet ink
  /// store in each. ↩️Each store wore a prefix of its own (e1ee0713f) while
  /// the name was its cel's: two untitled projects share a project id and
  /// the ink stores' keys are constants, and one tab's cooling overwrote
  /// another's parked cel, and its drop deleted it — unsaved work, gone. One
  /// count for every store answers that by itself.
  ///
  /// ⚠️Asked on the isolate that owns the store: a worker counts from
  /// nothing, so its names would be that isolate's again. A worker that
  /// parks is handed its path (`remakeKeptCelInWorker`).
  static String newPath({bool workedOutAhead = false}) =>
      '${SessionScratch.stagedFolder()}/${_parks++}'
      '${workedOutAhead ? '-ahead' : ''}.cel';

  static int _parks = 0;

  /// The [length] bytes at [offset] of the file at [path], read here and
  /// the file let go of at once: a stretch of a saved file no project of
  /// this run holds open any more (`BrushFrameStore._heldReadBehind`).
  /// The file's refusal is thrown, and a file that ends short is one.
  static Uint8List stretchOf(String path, int offset, int length) {
    final read = _whole(ReadBlock.readHere(path, offset, length), path, length);
    try {
      return Uint8List.fromList(read.bytes);
    } finally {
      read.giveBack();
    }
  }

  static ReadBlock _whole(ReadBlock read, String path, int length) {
    if (read.length < length) {
      read.giveBack();
      throw FileSystemException('ends before its cel does', path);
    }
    return read;
  }

  /// The [length] bytes at [offset] of the file at [from] written alone at
  /// [to], a [newPath], on a worker — read through [held] where the file is
  /// held here (`OpenProjectFile.again`), closed once that is done; else
  /// opened there by its name, one held this moment by another tried as one
  /// is ([BusyFile.retried]): [to], or null where the room refused. The
  /// file's refusal is thrown.
  static Future<String?> bringOnAWorker(
    String from,
    int offset,
    int length, {
    required String to,
    AppFile? held,
  }) async {
    try {
      return await onAWorker(
        _bringing(from, offset, length, to, held?.address),
      );
    } finally {
      held?.closeSync();
    }
  }

  /// Made here, so the closure crosses with these alone
  /// (`onAWorkerReporting`'s 🚨).
  static String? Function() _bringing(
    String from,
    int offset,
    int length,
    String to,
    int? held,
  ) => () {
    final read = held == null
        ? BusyFile.retried(
            from,
            () => _whole(
              ReadBlock.readHere(from, offset, length),
              from,
              length,
            ),
          )
        : _whole(
            ReadBlock.readThrough(held, from, offset, length),
            from,
            length,
          );
    try {
      return ScratchFile.write(to, read.bytes);
    } finally {
      read.giveBack();
    }
  };

  /// Writes [bytes] to a [newPath] and answers it, or null when the room
  /// refused.
  ///
  /// 🚨A refusal is not an error to throw: the caller is the cooling pass,
  /// and a cel that cannot be parked has to STAY HOT rather than be
  /// dropped. Every other outcome here loses a drawing.
  static String? write(Uint8List bytes) => ScratchFile.write(newPath(), bytes);

  /// The blob at [path], or null when it will not read — a torn write, a
  /// file somebody removed under us.
  ///
  /// ⚠️This one earns its place by TYPING the bytes; there is no
  /// `remove` beside it because removing takes a path, and a path
  /// already says which room it came from. [ScratchFile.letGo] serves
  /// both tenants — a per-room name for the same verb is the shape that
  /// lets one of them quietly start meaning "and the other room too".
  static AnicelCelBlob? read(String path) {
    final bytes = ScratchFile.read(path);
    return bytes == null ? null : AnicelCelBlob(bytes);
  }

  /// [read], the file's refusal thrown ([ScratchFile.readOrRefused]).
  static AnicelCelBlob readOrRefused(String path) =>
      AnicelCelBlob(ScratchFile.readOrRefused(path));
}
