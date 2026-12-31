import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/on_a_worker.dart';
import '../../core/path_names.dart' show folderOfPath, pathInFolder;
import '../../core/progress_share.dart';
import '../../core/read_each_once.dart';
import '../../core/run_count.dart';
import '../../core/screens_turn.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_owners.dart';
import '../../models/media_asset.dart' show MediaCarry;
import '../../models/project.dart';
import '../../native/app_file.dart';
import '../brush_frame_store.dart';
import '../editing/links_without_cuts.dart' show CelRekey;
import '../media/media_byte_source.dart';
import '../media/project_font_sources.dart';
import '../media/project_media_sources.dart'
    show ProjectConforms, mediaEntryNamesFor;
import 'brush_drawing_binary_codec.dart';
import 'busy_file.dart';
import 'cel_layers_as_rows.dart';
import 'cel_names_in_file.dart';
import 'compress_in_worker.dart';
import 'conforms_in_the_file.dart';
import 'direction_rows_linked_on_open.dart';
import 'anicel_incremental_writer.dart';
import 'open_project_file.dart';
import 'same_file.dart';
import 'save_failure.dart' show SaveNotSwappedIn;
import 'save_stretch.dart';
import 'scratch_file.dart';
import 'session_scratch.dart';
import 'worker_file_reads.dart';
import '../media/media_moves.dart';
import 'anicel_project_archive.dart';

/// A loaded .anicel: the project with media paths already RESOLVED (relative
/// manifest entries that exist next to the file win over the stored
/// absolute paths — the Drive-portability rule) plus every baked cel as a
/// FILE REF into the .anicel itself (R22-C): opening costs a central-
/// directory walk plus one tiny header read per cel — no pixel bytes
/// load until a cel is first shown.
class AnicelOpenResult {
  AnicelOpenResult({
    required this.project,
    required this.cels,
    this.mediaEntryNames = const {},
    this.fontEntryNames = const {},
    this.session = AnicelOpenedSessionFields.none,
    this.mediaMoved = const {},
    this.celsMoved = const [],
    CelNamesInFile? celNames,
    this.carriesNamedAnew = false,
    this.savedByANewerAnicel = false,
    this.mayHoldEmptiedRows = false,
  }) : celNames = celNames ?? CelNamesInFile.none;

  /// Whether the open gave a carry a name of its own
  /// ([AnicelProjectDocument.carriesNamedAnew]) — the session opens unsaved,
  /// so its next save carries those bytes (F-550-Q2).
  final bool carriesNamedAnew;

  /// Whether a newer Anicel wrote the file
  /// ([AnicelProjectDocument.savedByANewerAnicel]) — the session opens it
  /// with no place to save back to, so the file is not written over.
  final bool savedByANewerAnicel;

  /// Whether rows a delete emptied are looked for in it
  /// ([AnicelProjectDocument.mayHoldEmptiedRows]).
  final bool mayHoldEmptiedRows;

  /// The files the open found where the project's folder took them — old
  /// path to new — which [project]'s references already follow. What the
  /// project does not hold follows them from here: the photos in the sheets'
  /// ink, which [cels] keep (I-97, `SheetPhotoEdits.followOpened`).
  final Map<String, String> mediaMoved;

  /// What the file carried beside the project — its fingerprints already
  /// remapped to wherever the references actually resolved.
  final AnicelOpenedSessionFields session;

  final Project project;
  final Map<BrushFrameKey, AnicelCelFileRef> cels;

  /// What the file calls [cels]' pictures.
  final CelNamesInFile celNames;

  /// The cels [project] keeps at another address than the file does — a
  /// direction row's, linked as the file opened
  /// ([projectWithItsDirectionRowsLinked]). [cels] names them as the file
  /// does, and the session moves them once they are in its store: only a
  /// move the store makes is one the next save writes.
  final List<CelRekey> celsMoved;

  /// Pool path → the archive entry holding that asset's bytes, for the
  /// media that travels INSIDE the project — each one the file HOLDS, by its
  /// directory, as [fontEntryNames] is.
  ///
  /// ↩️What the document said it held, and a name whose entry was gone went
  /// on being held: the pool stood its file there, and every save after was
  /// refused, under any name (card
  /// a-lost-kept-copy-is-read-from-an-original-that-has-changed). Told here,
  /// it is a file missing — read off its original while that is still the
  /// file it was, found again by the relink hunt, and saved without.
  ///
  /// Names, not offsets. An offset belongs to one layout and a compaction
  /// rewrites the file, so anything holding one across a save would read a
  /// window of whatever moved into those bytes — a project that opens fine
  /// and plays the wrong sound. A name survives that, and the layout is
  /// already parsed whenever the bytes are actually wanted.
  final Map<String, String> mediaEntryNames;

  /// Every font entry the file holds ([anicelFontEntryPrefix]), as its
  /// directory says.
  final Set<String> fontEntryNames;
}

/// Hears one cel a save went without, and why its picture would not read
/// ([AnicelFileService.save]'s `onLeftOut`).
typedef CelLeftOut = void Function(CelUnreadableNow miss);

/// The park of a cel the save took hot, for the save to write
/// ([BrushFrameStore.parkedForSave]) — or null, and the save presses it.
typedef _ParkOf = Future<AnicelCelFileRef?> Function(BrushFrameKey key);

/// One dirty cel's save payload, resolved on the UI isolate to a
/// sendable form (hot surfaces are native-backed and cannot cross).
class _CelWork {
  /// A cel in RAM, [hot] pressed.
  _CelWork({
    required this.key,
    required this.named,
    required TransferableTypedData this.hot,
    required this.notAsSaved,
  }) : ref = null,
       keptIn = null,
       unread = null;

  /// A cel in RAM whose bytes would not read, for the writer to go without
  /// ([AnicelFileService.save]'s `onLeftOut`): [unread] says why.
  _CelWork.unread(this.key, this.named, CelUnreadableNow this.unread)
    : hot = null,
      ref = null,
      keptIn = null,
      notAsSaved = false;

  /// The cel's bytes read where [ref] lies: [keptIn], a park in the run's
  /// room or a stretch of a saved file.
  _CelWork.reading(
    this.key,
    this.named,
    AnicelCelFileRef this.ref, {
    required CelKeptIn this.keptIn,
    required this.notAsSaved,
  }) : hot = null,
       unread = null;

  final BrushFrameKey key;

  /// The key the file names it by ([CelNamesInFile]) — its label there.
  final BrushFrameKey named;
  late final String name = anicelCelEntryName(named);

  /// A cel still in RAM: its blob, serialised and pressed on a worker and
  /// handed over as one flat buffer that crosses into the isolate without
  /// being written out again — the park road's own ([pressedBlobOnAWorker]).
  ///
  /// 🚨PRESSED, NOT ITS STREAM: the save holds every edited cel's work till
  /// its isolate takes them, and the stream was as large as the cel's
  /// tiles — 🔬2.0–2.3 GiB more over a save of 220 edited cels (card
  /// incremental-save-holds-every-dirty-cel-at-once, 2026-11-21).
  ///
  /// 🚨F-304 (유저 2026-10-06): 「무거운 상태에서 저장버튼누르면 화면이
  /// 멈추고」. ↩️It was an [AnicelCelEntry] — a defensive copy of every
  /// tile — and the isolate's message copied all of it again. 🧪Measured
  /// on 40 whole-canvas cels: the two copies were the whole freeze, 773ms
  /// and 1,211ms of the 2,005ms the UI isolate could not answer (benchmark
  /// `a_heavy_save_holds_the_screen_benchmark_test`).
  ///
  /// Whether its picture shows anything is in the blob's head
  /// ([AnicelCelBlob.showsSomething]), asked of the surface on the way.
  final TransferableTypedData? hot;

  /// 🪦A `coldBlob` rode here while the cold tier was RAM. Cooled cels are
  /// files in the run's 이사대기 room now, so they arrive as a ref like
  /// any other file-backed cel — one road instead of two, and no blob
  /// resident while the save runs.
  final AnicelCelFileRef? ref;

  /// Which kind of file [ref] names; null for a cel in RAM.
  final CelKeptIn? keptIn;

  /// Whether its store tells of its picture that it is not what was saved
  /// (`BrushFrameStore.isNotAsSaved`).
  final bool notAsSaved;

  /// Why the bytes of a cel in RAM would not read; null where they did.
  final CelUnreadableNow? unread;

  /// The blob to write, resolved INSIDE the save isolate: hot comes
  /// pressed, cold passes through, a file ref reads back — and a stale key label
  /// (rekeyed cel) re-splices the header without touching pixels.
  ///
  /// 🚨★★★**NULL WHEN THE FILE A REF POINTS INTO IS GONE.**
  ///
  /// 유저 2026-08-30, on an iPad: open a project, delete the file in the
  /// Files app, draw a stroke, press Save — `PathNotFoundException:
  /// Cannot open file`. 「파일 확인해서 없으면 이런게아니라 새로
  /// 저장시키도록 하는게 좋을거같은데」.
  ///
  /// A successful save turns every cel into a file ref and drops its cold
  /// blob as「redundant with the file」, so once that file is deleted the
  /// untouched cels have their bytes in exactly one place that no longer
  /// exists. Opening it threw, and the throw came out of a background
  /// isolate as a raw exception with a path in it.
  ///
  /// ⛔It answers null rather than throwing, and NOT because the loss is
  /// acceptable — the caller counts these and the save reports them, so a
  /// person is told which work could not be carried forward instead of
  /// finding out later. What is not acceptable is refusing to save at all:
  /// everything still in RAM would go too, and the file the user is trying
  /// to write is the only place it could land.
  ///
  /// 🚨★★★**GONE IS NOT BUSY** (F-72, 2026-09-11). A file that is THERE but
  /// refuses a read right now — a cloud provider in the middle of a sync, a
  /// scanner, the Files app's "content unavailable" — was answered like a
  /// deleted one: the cel was left out, and a full save then renamed the
  /// short archive over the ONLY copy of it. It is retried the way the
  /// rename is, and still refused it stops the save: the old file stands
  /// with the cel in it, and the session still holds everything drawn since.
  ///
  /// 🚨A PARK REFUSED IS SAID OF ITS CEL ([CelUnreadableNow]), for the save
  /// to go without it where the person says so ([AnicelFileService.save]'s
  /// `onLeftOut`). ⛔Not a stretch of the project file: that file is the one
  /// the save would write over, and leaving the cel out would write over the
  /// one place it is. Bytes there that are no cel's are said so
  /// ([CelReadMiss.torn]), and go as they lie ([taken]).
  _CelBytes? resolveBlob() {
    if (unread case final miss?) {
      throw miss;
    }
    if (hot case final pressed?) {
      return _bytesOf(
        AnicelCelBlob(pressed.materialize().asUint8List()).named(named),
      );
    }
    final path = ref!.filePath;
    try {
      final blob = BusyFile.retried(path, () => AnicelCelBlob(_asItLies()));
      return _bytesOf(
        blob.named(named),
        saved: ref!.holdsWhatWasSaved(blob.bytes) ? null : ref!.crc32,
      );
    } on FormatException {
      throw CelUnreadableNow(key, why: CelReadMiss.torn, keptIn: keptIn!);
    } on FileSystemException {
      if (!BusyFile.stands(path)) {
        return null;
      }
      if (keptIn == CelKeptIn.runsRoom) {
        throw CelUnreadableNow(
          key,
          why: CelReadMiss.busy,
          keptIn: CelKeptIn.runsRoom,
        );
      }
      rethrow;
    }
  }

  /// [blob] as the save writes it, told not to be what was saved
  /// ([_CelBytes.crc32]) where the count of what was — [saved] — says so, or
  /// its store does ([notAsSaved]) of a picture whose bytes were made since:
  /// drawn on, parked, or a copy's. That one wears a count its bytes do not
  /// have, as it would had they lain there and changed.
  ///
  /// ↩️Those were counted as they were written, and the file said they were
  /// as saved (card a-copy-of-a-drawing-whose-data-changed-is-told-nowhere,
  /// 2026-12-27).
  _CelBytes _bytesOf(AnicelCelBlob blob, {int? saved}) => (
    bytes: blob.bytes,
    head: blob.head,
    crc32:
        saved ?? (notAsSaved ? anicelCrc32(blob.bytes) ^ 0xFFFFFFFF : null),
  );

  /// What lies where [ref] says, whatever it is.
  Uint8List _asItLies() {
    final raf = AppFile.openSync(ref!.filePath);
    try {
      raf.setPositionSync(ref!.dataOffset);
      return raf.readSync(ref!.length);
    } finally {
      raf.closeSync();
    }
  }

  /// What a save writes of this cel ([resolveBlob]), and the miss it goes
  /// on past — thrown, unless it [goesWithout] what would not read.
  ///
  /// 🚨★★★**ONE TORN IN THE PROJECT FILE IS WRITTEN AS IT LIES**, its head
  /// what its ref kept of it from when it read: nothing of it is lost, and
  /// its cel follows it to its new place as every other does. ⛔Not left
  /// out as a park is: its ref names a place in the very file the save
  /// writes, where another cel's bytes may lie once it has — shown, then,
  /// as this one's picture. ↩️One of them stopped every whole write of its
  /// project with a raw [FormatException], the rest unsaved with it (관제
  /// 2026-12-25: 「까닭이 무엇이든 한 그림 때문에 나머지 전부를 못 저장하는
  /// 일은 없어야 한다」).
  ({_CelBytes? cel, CelUnreadableNow? miss}) taken({
    required bool goesWithout,
  }) {
    try {
      return (cel: resolveBlob(), miss: null);
    } on CelUnreadableNow catch (miss) {
      if (!goesWithout) {
        rethrow;
      }
      if (miss.why != CelReadMiss.torn || keptIn != CelKeptIn.projectFile) {
        return (cel: null, miss: miss);
      }
      final bytes = BusyFile.retried(ref!.filePath, _asItLies);
      return (
        cel: (bytes: bytes, head: ref!.head, crc32: ref!.crc32),
        miss: miss,
      );
    }
  }
}

/// A cel's bytes as a save writes them, and what its ref keeps of their
/// head — with the [crc32] of what was saved where they are not that
/// ([AnicelEntryTells]), null where they are.
typedef _CelBytes = ({Uint8List bytes, AnicelCelSummary head, int? crc32});

/// The cels one save takes as it writes them, and what comes of the ones
/// that would not read — an append's and a whole write's alike.
final class _CelsTaken {
  _CelsTaken({required this.goesWithout});

  final bool goesWithout;

  /// The ones it went on past, to be told of.
  final leftOut = <CelUnreadableNow>[];

  /// What the directory says of those that are not what was saved, and of
  /// whatever else is written unread.
  final AnicelEntryTells tells = {};

  /// [_CelWork.taken], its miss kept.
  ({_CelBytes? cel, CelUnreadableNow? miss}) take(_CelWork work) {
    final (:cel, :miss) = work.taken(goesWithout: goesWithout);
    if (miss != null) {
      leftOut.add(miss);
    }
    if (cel != null && (miss != null || cel.crc32 != null)) {
      tells[work.name] = (
        summary: AnicelCelBlob.summaryOf(cel.head),
        crc32: cel.crc32,
      );
    }
    return (cel: cel, miss: miss);
  }

  /// [lastSave]'s picture of the cel of [work], one gone without, to be
  /// written in its place — null where it holds none.
  Uint8List? asLastHeld(_CelWork work, _LastSave lastSave) {
    final held = lastSave.pictureOf(work);
    if (held != null) {
      tells[work.name] = held.tells;
    }
    return held?.bytes;
  }
}

/// Where a save takes each cel it writes from: the three homes its snapshot
/// holds, asked one way by an append and a whole write alike.
final class _CelSources {
  _CelSources({
    required this.hot,
    required this.cold,
    required this.fileRefs,
    required this.notAsSaved,
    required this.names,
    required this.goesWithout,
    this.parkOf,
  });

  final Map<BrushFrameKey, BitmapSurface> hot;
  final Map<BrushFrameKey, AnicelCelFileRef> cold;
  final Map<BrushFrameKey, AnicelCelFileRef> fileRefs;

  /// Those whose picture is not what was saved ([_CelWork.notAsSaved]).
  final Set<BrushFrameKey> notAsSaved;

  /// What the file it writes calls them.
  final CelNamesInFile names;

  /// Whether the save goes on without a cel that would not read — `save`'s
  /// `onLeftOut` — rather than stopping at it.
  final bool goesWithout;

  /// The park of a cel taken hot — see `save`'s.
  final _ParkOf? parkOf;

  /// Whether the file at each path asked of is gone: asked once a path,
  /// here on the UI isolate.
  final Map<String, bool> _gone = {};

  /// Whether [key] is written from RAM: it is there, and no stretch of a
  /// saved file that stands holds it.
  ///
  /// 🚨★★★**A CEL WITH A REF IS WRITTEN FROM ITS REF, HOT OR NOT, SAVED OR
  /// MOVED.** Its ref holds the very picture it shows — an edit lets the
  /// ref go with the picture it replaces ([BrushFrameStore
  /// .storeBakedSurface]) — so the file is the cheapest source, and a file
  /// that will not read is said of the FILE. ↩️Only a clean cel was read so;
  /// one moved to another row was pressed from RAM, where it may be a shell
  /// whose bytes wait in that very file: the file held for a moment was
  /// said of the CEL, and the save made without it wrote over the one place
  /// its picture was (저장 12-24, card a-cel-pasted-into-another-project-
  /// loses-its-picture-once-its-source-closes).
  ///
  /// 🚨BUT RAM IS NOT ONLY A SHORT CUT. When the file behind the ref is
  /// GONE — descriptor and all, the one loss
  /// [AnicelFileService._rescueAVanishedProjectFile] cannot undo — the same
  /// bytes are still in RAM (a clean promotion keeps its surface beside its
  /// ref until cooling drops it for free), and taking the ref anyway
  /// reported the picture lost while it sat in memory (F-72 follow-up,
  /// 2026-09-11).
  bool fromRam(BrushFrameKey key) =>
      hot.containsKey(key) &&
      switch (fileRefs[key]) {
        final ref? =>
          _gone[ref.filePath] ??= !File(ref.filePath).existsSync(),
        null => true,
      };

  /// [key]'s current content as a [_CelWork], or null for a removed cel
  /// (its entry name must vanish from the archive).
  ///
  /// ↩️A cel in RAM was serialised here, the whole cel in one stretch: its
  /// tiles read back, written into the stream and the stream copied for the
  /// save's isolate — 🧪30–43 ms a whole-canvas cel (315 tiles, 20.6 MB;
  /// the heavy save benchmark under `flutter test`, Surface Pro 11,
  /// 2026-11-13: read back 10–18 ms, the stream 12–23, its copy 6–11). A
  /// worker is handed its tiles now a batch at a time, and presses them as
  /// they come ([pressedBlobOnAWorker]); the screen has its turns between
  /// the batches, and what stays here is the read (card
  /// `a-save-serialises-each-hot-cel-on-the-ui-isolate`, the CPU census —
  /// 관제 2026-11-13).
  Future<_CelWork?> workFor(BrushFrameKey key) async {
    final named = names.of(key);
    if (fromRam(key)) {
      if (await parkOf?.call(key) case final parked?) {
        return _CelWork.reading(
          key,
          named,
          parked,
          keptIn: CelKeptIn.runsRoom,
          notAsSaved: notAsSaved.contains(key),
        );
      }
      try {
        return _CelWork(
          key: key,
          named: named,
          hot: await pressedBlobOnAWorker(key, hot[key]!),
          notAsSaved: notAsSaved.contains(key),
        );
      } on CelUnreadableNow catch (unread) {
        // Said of the cel this save is writing: the bytes a tile of it
        // waits in can be another's, the one it was pasted of.
        final miss = unread.askedAs(key);
        if (!goesWithout) {
          throw miss;
        }
        return _CelWork.unread(key, named, miss);
      }
    }
    // 🚨★★★**A PARKED CEL IS A REF, NOT A BLOB — and that is the whole
    // point of the round that parked it.** Cooled cels used to arrive here
    // as `AnicelCelBlob`s held in RAM, so a save of a project big enough to
    // have cooled anything had every one of those blobs resident at once,
    // on top of whatever the save itself needed. They are files in the
    // run's 이사대기 room now, and the isolate streams them exactly the way
    // it already streams a cel out of the saved archive: same
    // path/offset/length, different file. Dirty yet file-backed = a
    // rekeyed cel: pixels unchanged, label stale — the isolate re-splices
    // the header. Each where [CelKeptIn.of] says it is kept.
    final kept = CelKeptIn.of(key, parks: cold, stretches: fileRefs);
    return kept == null
        ? null
        : _CelWork.reading(
            key,
            named,
            kept.ref,
            keptIn: kept.keptIn,
            notAsSaved: notAsSaved.contains(key),
          );
  }
}

/// What the file a project was last saved in held of a cel — asked by a
/// whole write, in its isolate, of the cels it goes without.
///
/// 🚨**A FILE THAT STANDS AND WILL NOT READ IS NOT ONE THAT HOLDS NOTHING.**
/// Its refusal goes on, and the save stops with it as it stops for any cel
/// it cannot stream out of that file: taken for 「no such entry」, the new
/// file had no picture where the window had said the old one stays (저장
/// 12-24). None where the file is gone, holds nothing of the cel, or is no
/// archive.
final class _LastSave {
  _LastSave(this._path, this._keysAsSaved);

  /// Null before the first save, which has no file behind it.
  final String? _path;

  /// The key each cel moved since was saved by (`KeysAsSaved`).
  final Map<BrushFrameKey, BrushFrameKey> _keysAsSaved;

  late final AnicelZipLayout? _layout = _read(readAnicelZipLayoutFile);

  /// What it calls the pictures it holds, as it says itself: the session's
  /// cels may have been read from another file since ([CelsFile]).
  late final CelNamesInFile _names =
      _read((path) {
        final raf = AppFile.openSync(path);
        try {
          return AnicelFileService._documentIn(
            raf,
            AnicelFileService._projectEntryOf(_layout!),
          ).celNames;
        } finally {
          raf.closeSync();
        }
      }) ??
      CelNamesInFile.none;

  /// Its bytes as they lie, torn or not, and what the directory [tells] of
  /// them ([AnicelEntryTells]). None where it tells nothing and their head
  /// does not read either: an open reads such a head, and refuses the whole
  /// project for it.
  ///
  /// Labelled [_CelWork.named], where the file called it otherwise: as it
  /// lies but for that, torn or not.
  ({Uint8List bytes, ({Uint8List summary, int? crc32}) tells})? pictureOf(
    _CelWork work,
  ) {
    final entry = _layout?.entryNamed(anicelCelEntryName(_nameOf(work)));
    return entry == null
        ? null
        : _read((path) {
            final raf = AppFile.openSync(path);
            try {
              raf.setPositionSync(entry.dataOffset);
              final bytes = raf.readSync(entry.length);
              final summary = entry.summary ?? AnicelCelBlob(bytes).summary;
              if (callsAsItIsNamed(work)) {
                return (
                  bytes: bytes,
                  tells: (summary: summary, crc32: entry.crc32),
                );
              }
              final labelled = AnicelCelBlob(bytes).named(work.named).bytes;
              return (
                bytes: labelled,
                tells: (
                  summary: summary,
                  crc32: anicelCrc32(bytes) == entry.crc32
                      ? null
                      : anicelCrc32(labelled) ^ 0xFFFFFFFF,
                ),
              );
            } finally {
              raf.closeSync();
            }
          });
  }

  BrushFrameKey _nameOf(_CelWork work) =>
      _layout == null
      ? work.named
      : _names.of(_keysAsSaved[work.key] ?? work.key);

  /// Whether the file calls [work]'s cel what the save does.
  bool callsAsItIsNamed(_CelWork work) => _nameOf(work) == work.named;

  T? _read<T>(T Function(String path) read) {
    final path = _path;
    if (path == null) {
      return null;
    }
    try {
      return BusyFile.retried(path, () => read(path));
    } on FileSystemException {
      if (BusyFile.stands(path)) {
        rethrow;
      }
      return null;
    } on FormatException {
      return null;
    }
  }
}

/// ONE KIND OF THING A PROJECT CARRIES BESIDE ITS CELS, as a save sees it:
/// the media of its pool, the conforms of its sound, the fonts registered
/// with it.
///
/// [prefix] is what its entries are named under; [held], every entry name
/// the project may hold of this kind — what the sweep keeps
/// (`AnicelFileService._namesToDrop`); [sources], where the bytes of the
/// ones that can be read here are — what a save writes. For media and for
/// conforms the two name the same entries; for fonts [held] can name more
/// (`ProjectFontsToStore`).
///
/// [rewrittenAtAnotherLength]: whether an entry already in the file under
/// a name is written again when the source has another length — true for
/// what is DERIVED and can be rebuilt under the same name (a conform),
/// false for what is written once and never edited (media, fonts).
///
/// [stretch]: what the save's window says while one of these is written
/// (F-494).
typedef _CarriedKind = ({
  String prefix,
  Set<String> held,
  Map<String, MediaByteSource> sources,
  bool rewrittenAtAnotherLength,
  SaveStretch stretch,
});

/// An entry a writer streams, and the stretch it is written in
/// ([_CarriedKind.stretch]).
typedef _Streamed = ({AnicelStreamedEntry entry, SaveStretch stretch});

/// The cels a writer wrote — the refs to adopt — and the ones it went
/// without, each with why it would not read (`save`'s `onLeftOut`); and
/// where the file it wrote holds each conform ([ConformsInTheFile]).
typedef _Written = ({
  Map<BrushFrameKey, AnicelCelFileRef> refs,
  List<CelUnreadableNow> leftOut,
  Map<String, MediaArchiveBytes> conforms,
});

/// What an append that landed hands back: its cels, and the spans of the
/// file it wrote ([AnicelWrittenSpans]).
typedef _Appended = ({_Written cels, AnicelWrittenSpans wrote});

/// The clean refs an append must find where they say, as they cross to the
/// save's isolate: each cel's entry name, where its bytes start and how
/// long they are — column by column.
///
/// 🔬F-534 (11-30): as a list of (name, offset, length) records, 277,125 of
/// them took 939 ms of the screen's isolate to send — each record an object
/// the send copies. A name is a string, which crosses as it is, and the
/// numbers cross as one block each.
typedef CleanRefs = ({
  List<String> names,
  Int64List dataOffsets,
  Int64List lengths,
});

/// The refs an append leaves where they are — every clean cel's, each named
/// as the file it goes [into] calls it and the writer will ask its entry
/// (`_celsNoCleanRefClaims`) — or null where a clean cel reads another file
/// than that: no append is sound then. Scalars only, resolved here: what
/// crosses to the writer cannot be the refs' map, whose hot sibling is
/// native-backed.
///
/// 🔬Walked a stretch at a time, the screen's turn between
/// ([aStretchAtATime]): at 1500 cuts it is 187,673 refs, each asked its
/// file and named — 0.30–0.57 s that stood the screen still in ONE
/// stretch with the snapshot before it, 0.63–0.67 s an unchanged save
/// (F-534, 11-30). ⚠️Only the snapshot is walked — copies taken with the
/// parks' hold before the first await — so a turn lets nothing in that
/// it reads.
Future<CleanRefs?> cleanRefsLeftInPlace(
  Map<BrushFrameKey, AnicelCelFileRef> fileRefs, {
  required Set<BrushFrameKey> dirty,
  required CelsFile into,
  Duration stretch = const Duration(milliseconds: 8),
}) async {
  final names = <String>[];
  final dataOffsets = <int>[];
  final lengths = <int>[];
  var allHere = true;
  Iterable<void> walked() sync* {
    for (final MapEntry(:key, value: ref) in fileRefs.entries) {
      if (!dirty.contains(key)) {
        if (!namesTheSameFile(ref.filePath, into.path)) {
          allHere = false;
          return;
        }
        names.add(anicelCelEntryName(into.names.of(key)));
        dataOffsets.add(ref.dataOffset);
        lengths.add(ref.length);
      }
      yield null;
    }
  }

  await aStretchAtATime(walked(), stretch: stretch);
  return allHere
      ? (
          names: names,
          dataOffsets: Int64List.fromList(dataOffsets),
          lengths: Int64List.fromList(lengths),
        )
      : null;
}

/// Counts a save's entries as they land, inside the writing isolate, and
/// pushes the running fraction back out through [port].
///
/// 🔑 How anything gets out at all: `Isolate.run` hands back a value and
/// nothing else — there is no port to listen on. But the closure it sends
/// across may CAPTURE one, and a [SendPort] is sendable, so the caller
/// makes the [ReceivePort] and the isolate simply talks into the sendPort
/// it was closed over. That is the whole trick, and it is why this needed
/// no change to the writer.
///
/// The unit is one ENTRY, except that a streaming entry advances by the
/// fraction of ITSELF that has been read. One imported track can outweigh
/// every cel in the project; counted flat, the bar would run to nearly
/// full and then sit still through the only part that takes time, which
/// reads as a hang rather than as progress.
///
/// It also says WHAT is being written — the [SaveStretch] — whenever that
/// changes, as the second kind of message on the port (F-494).
class _SaveProgress {
  _SaveProgress(this._port, this._total);

  final SendPort? _port;
  final int _total;
  int _done = 0;
  double _sent = -1;
  SaveStretch? _saying;

  /// The save is in [stretch] now. Told once each time it changes, and
  /// never throttled as the fraction is: the line it moves changes a word
  /// at a time.
  void stretch(SaveStretch stretch) {
    if (stretch == _saying) {
      return;
    }
    _saying = stretch;
    _port?.send(stretch);
  }

  /// An entry is finished.
  void step() {
    _done += 1;
    _emit(_done / _total);
  }

  /// [fraction] of the entry currently streaming has been read.
  void within(double fraction) =>
      _emit(pieceShare(fraction, index: _done, count: _total));

  /// Said outright at the end rather than inferred. Zero-length assets are
  /// never read from, rounding leaves crumbs, and a bar that stops at 99%
  /// on a finished save is the exact doubt this whole window answers.
  void finish() {
    // Nothing to say if the last entry already landed on it. Saying it
    // twice is harmless on the wire and wrong as a signal: "the bar
    // arrives at the end once" is the property that catches an end
    // announced early, and it cannot be asserted if the normal path
    // announces it twice.
    if (_sent >= 1) {
      return;
    }
    _sent = -1;
    _emit(1);
  }

  void _emit(double value) {
    final port = _port;
    if (port == null) {
      return;
    }
    final clamped = value.clamp(0.0, 1.0);
    // 256KB chunks across a large asset would otherwise put thousands of
    // messages on the port to move the label by less than one digit.
    if (clamped - _sent < 0.005 && clamped < 1) {
      return;
    }
    _sent = clamped;
    port.send(clamped);
  }
}

/// The cels a save takes from RAM, made ready on this isolate before its
/// writer starts ([SaveStretch.pressing]), counted on the save's one bar
/// ahead of the writer's entries ([writer]).
///
/// 🗣️F-680 (유저 2026-12-09): 「셀같은거 뭔가 큰 변경? 있고 저장하면
/// 준비중이 오래걸리는데 이 항목 뭔지? 투명하게해서 퍼센테이지
/// 표시가능한가?」. A cel made ready is one unit, as the writer counts each
/// entry ([_SaveProgress]) — what the save DOES, not a guess at where the
/// time goes. The writer's entries are counted as far as they are known
/// here: a stream the writer finds it has to carry only lengthens its own
/// part.
final class _CelsMadeReady {
  _CelsMadeReady({
    required int cels,
    required int writerEntries,
    void Function(double)? onProgress,
    void Function(SaveStretch stretch)? onStretch,
  }) : _cels = cels,
       _share = doneShare(cels, cels + writerEntries),
       _onProgress = onProgress,
       _onStretch = onStretch;

  final int _cels;
  final double _share;
  final void Function(double)? _onProgress;
  final void Function(SaveStretch stretch)? _onStretch;
  int _done = 0;

  /// The cels are about to be made ready: their stretch is named, when
  /// there are any.
  void begin() {
    if (_cels > 0) {
      _onStretch?.call(SaveStretch.pressing);
    }
  }

  /// [work], counted once it is ready when it is a cel [fromRam].
  Future<W> counted<W>(Future<W> work, {required bool fromRam}) async {
    final ready = await work;
    if (fromRam) {
      _done += 1;
      _onProgress?.call(
        runShare(doneShare(_done, _cels), from: 0, to: _share),
      );
    }
    return ready;
  }

  /// The writer's fraction, told on the bar after the cels' share.
  void Function(double)? get writer => switch (_onProgress) {
    final told? => (fraction) => told(runShare(fraction, from: _share, to: 1)),
    null => null,
  };
}

/// [streamed]'s entry with its reads reported to [progress], and its own
/// [step] taken when the last byte is handed over — each pass in the
/// stretch [passes] names for it: the writer reads it end to end once per
/// pass ([anicelAppendStreamPasses], [anicelArchiveStreamPasses]).
AnicelStreamedEntry _progressed(
  _Streamed streamed,
  _SaveProgress progress, {
  required List<SaveStretch> passes,
}) {
  final (:entry, stretch: _) = streamed;
  final length = entry.length;
  var pass = 0;
  return AnicelStreamedEntry(
    name: entry.name,
    length: length,
    readInto: (buffer, position, size) {
      progress
        ..stretch(passes[math.min(pass, passes.length - 1)])
        ..within(doneShare(position, length));
      final read = entry.readInto(buffer, position, size);
      if (position + read >= length) {
        progress.step();
        pass += 1;
      }
      return read;
    },
  );
}

/// What an append's passes over [streamed] are: the checksum first, then
/// the copy in its own kind's stretch ([anicelAppendStreamPasses]).
List<SaveStretch> _appendPasses(_Streamed streamed) => [
  SaveStretch.checking,
  streamed.stretch,
];

/// A writing isolate asking the session to move its cel refs off bytes it
/// is about to write over, and waiting on [reply] until they have
/// ([AnicelReaders.move]).
class _MoveRefs {
  const _MoveRefs(this.moved, this.reply);

  /// Old data offset → where those bytes are now.
  final Map<int, AnicelRelocation> moved;
  final SendPort reply;
}

/// The writing isolate's half of [_MoveRefs]: asks, and completes once the
/// session has answered.
Future<void> _askToMoveRefs(
  SendPort session,
  Map<int, AnicelRelocation> moved,
) async {
  if (moved.isEmpty) {
    return;
  }
  final answer = ReceivePort();
  session.send(_MoveRefs(moved, answer.sendPort));
  await answer.first;
}

/// Moves the session's cel refs off bytes a writer is about to write over:
/// done once nothing reads them where they lay.
typedef _MovesRefs = Future<void> Function(Map<int, AnicelRelocation> moved);

/// The session's half of [_MoveRefs]: answered once [move] is done — or
/// throws. The writer's seat is another's till then ([whileAWorkerWaits]):
/// what the refs wait for may be a cel's read, whose worker takes one.
Future<void> _answered(_MoveRefs asked, _MovesRefs? move) async {
  try {
    await whileAWorkerWaits(() async => move?.call(asked.moved));
  } finally {
    asked.reply.send(null);
  }
}

/// Runs [write] with a port for it to report progress on — how far, and
/// in which stretch ([onStretch]) — and, given [onMoveRefs], to ask the
/// session to move its refs on — and closes that port afterwards. With
/// none of them there is no port and no cost.
///
/// ⚠️[onMoveRefs] is answered even when it throws: the isolate waits on
/// the answer, and a save that never hears back never finishes.
Future<R> _reportingProgress<R>(
  void Function(double)? onProgress,
  Future<R> Function(SendPort? port) write, {
  void Function(SaveStretch stretch)? onStretch,
  _MovesRefs? onMoveRefs,
}) async {
  if (onProgress == null && onStretch == null && onMoveRefs == null) {
    return write(null);
  }
  final receive = ReceivePort();
  receive.listen((message) {
    if (message is double) {
      onProgress?.call(message);
    } else if (message is SaveStretch) {
      onStretch?.call(message);
    } else if (message is _MoveRefs) {
      unawaited(_answered(message, onMoveRefs));
    }
  });
  try {
    return await write(receive.sendPort);
  } finally {
    receive.close();
  }
}

/// Saves/loads .anicel project files (P3 / R22-C).
///
/// Two save paths:
///  - INCREMENTAL (the normal autosave/manual-save path): only cels
///    edited since the last save append to the existing file, shadowing
///    their old entries by stable name. Each save pushes what it wrote down
///    over the directory and manifest it superseded and cuts the tail, in
///    place ([compactAnicelInPlace]); the cels' superseded bytes stay as
///    garbage until garbage passes [_compactionGarbageRatio] — and then
///    the same save pushes the whole file's live bytes down over it.
///  - FULL (first save, save-as, or a tail that does not parse): the
///    archive rebuilds whole into a temp sibling then renames over the
///    target — atomic, and what heals a file a crash left torn.
///    🪦It was also the compaction until 2026-09-23 (유저,
///    deleting-save-compacts-Q1: 「전체 다시쓰기는 압축 정리에서
///    사라지고(첫 저장·Save As·복구에만 남음)」).
///
/// After every successful save the store adopts file refs for the
/// written cels, so their RAM copies can drop for free — the saved .anicel
/// IS the disk tier (no scratch/temp files, user rule).
class AnicelFileService {
  const AnicelFileService();

  /// Test hook: told after each cel in RAM a save made ready, once the
  /// screen has had its turn ([_celWorksTwoUnderWay]) — what lets a pin see
  /// that the event loop really ran between two cels.
  @visibleForTesting
  static void Function()? debugAfterScreenTurn;

  /// The main store and its aux stores, their snapshots, and those
  /// snapshots merged.
  ///
  /// ⛔THE AUX STORES RIDE THE SAME ARCHIVE (the conte sheet ink, R5):
  /// their keys live in their own namespace, so the snapshots merge
  /// without collision and each store adopts back exactly its own refs.
  /// The per-store snapshots come back too, because
  /// adopting back is per store — the merge is for writing, the list is
  /// for handing each store its own.
  static ({
    List<BrushFrameStore> stores,
    List<
      ({
        Map<BrushFrameKey, BitmapSurface> hot,
        Map<BrushFrameKey, AnicelCelFileRef> cold,
        Map<BrushFrameKey, AnicelCelFileRef> fileRefs,
        Set<BrushFrameKey> notAsSaved,
        Map<BrushFrameKey, BrushFrameKey> keysAsSaved,
        Map<BrushFrameKey, int> dirtyTicks,
      })
    >
    snapshots,
    ({
      Map<BrushFrameKey, BitmapSurface> hot,
      Map<BrushFrameKey, AnicelCelFileRef> cold,
      Map<BrushFrameKey, AnicelCelFileRef> fileRefs,
      Set<BrushFrameKey> notAsSaved,
      Map<BrushFrameKey, BrushFrameKey> keysAsSaved,
    })
    baked,
  })
  _bakedAcrossStores(
    BrushFrameStore brushFrameStore,
    List<BrushFrameStore> auxCelStores,
  ) {
    final stores = [brushFrameStore, ...auxCelStores];
    final snapshots = [
      for (final store in stores) store.bakedSnapshotForSave(),
    ];
    // Each kind's union, copied only where two stores hold some: the one
    // store that holds them IS the union. 🔬The copy was the 187,673 refs
    // of a save at 1500 cuts made twice (F-534, 11-30). Both are only read.
    Map<BrushFrameKey, V> union<V>(Iterable<Map<BrushFrameKey, V>> kinds) {
      final holding = [
        for (final kind in kinds)
          if (kind.isNotEmpty) kind,
      ];
      return holding.length == 1
          ? holding.single
          : {for (final kind in holding) ...kind};
    }

    return (
      stores: stores,
      snapshots: snapshots,
      baked: (
        hot: union([for (final s in snapshots) s.hot]),
        cold: union([for (final s in snapshots) s.cold]),
        fileRefs: union([for (final s in snapshots) s.fileRefs]),
        notAsSaved: {for (final s in snapshots) ...s.notAsSaved},
        keysAsSaved: union([for (final s in snapshots) s.keysAsSaved]),
      ),
    );
  }

  /// The save compacts — in place, [compactAnicelInPlace] — when
  /// shadowed/removed garbage exceeds this fraction of the file.
  static const double _compactionGarbageRatio = 0.5;

  /// Writes the project, answering the cels it could NOT write, each with
  /// the file it was lost with.
  ///
  /// 🚨An empty map is the normal answer and the only one anybody expected
  /// until 2026-08-30. A non-empty one means the file some cels' bytes
  /// lived in was deleted while the project was open (유저, on an iPad:
  /// delete it in the Files app, draw, press Save). Those cels are gone —
  /// what this returns is WHICH, so the app can say so instead of the
  /// person finding out later.
  Future<Map<BrushFrameKey, CelKeptIn>> save({
    required Project project,
    required BrushFrameStore brushFrameStore,
    List<BrushFrameStore> auxCelStores = const [],
    required String filePath,
    Map<MediaCarry, MediaByteSource> mediaToStore = const {},

    /// Pool path → the conform to carry alongside it, taken AS IT SITS
    /// (framed stays framed). Whatever is absent here has its conform
    /// entry REMOVED — that is the settings-change sweep.
    ProjectConforms conforms = const ProjectConforms.none(),

    /// The fonts the project carries: the entry names it may hold, and the
    /// bytes of the ones that can be read here ([ProjectFontsToStore]). A
    /// font entry under a name that is not held leaves with this save.
    ProjectFontsToStore fonts = const ProjectFontsToStore.none(),

    /// What the document carries beside the project — the media grants and
    /// fingerprints, already reduced to JSON by the session. See
    /// [AnicelSessionFields].
    AnicelSessionFields sessionFields = AnicelSessionFields.none,

    /// Called on the UI isolate with 0..1 as the write proceeds. Null costs
    /// nothing — no port is opened and the writer reports into no one.
    void Function(double)? onProgress,

    /// Called on the UI isolate as the write moves from one [SaveStretch]
    /// to the next — what the save is writing, for its window to say.
    void Function(SaveStretch stretch)? onStretch,

    /// Hears the spans of [filePath] the save wrote, when it wrote the file
    /// in place ([AnicelWrittenSpans]) — never for a file written whole,
    /// whose every byte is new.
    void Function(AnicelWrittenSpans wrote)? onWrote,

    /// Entries something reads by OFFSET right now
    /// (`ProjectFile.heldArchiveEntries`): a save that packs the file in
    /// place leaves them where they are ([compactAnicelInPlace]'s
    /// `staying`). That they stay in the directory at all is [mediaToStore]'s
    /// — the caller stores what its readers hold.
    Set<String> heldEntries = const {},

    /// The conforms the session reads out of the project file — each follows
    /// its bytes as the cels' refs do.
    ConformsInTheFile? conformsInUse,

    /// False writes a COPY: the stores do not adopt refs into [filePath]
    /// and nothing about the session's idea of "where the project lives"
    /// may change. The Save As staging writer is the consumer — its file
    /// is about to be MOVED by a document picker, and refs adopted into a
    /// path that is about to stop existing are every cel dying at once.
    bool adoptRefs = true,

    /// 🚨★★★**TRUE FOR A SAVE AS, ALWAYS.**
    ///
    /// 유저 2026-08-31: 「다른이름저장은 항상 무조건 풀저장으로 작동하는게
    /// 좋을거같음 … 다른이름저장은 기본적으로 첫 저장이나 마찬가지니까.
    /// 기존 파일에 저장 덮어씌우기를 하더라도 고장난 프로젝트를 고치기위해
    /// 풀저장 시키는게 맞다고 생각됨」.
    ///
    /// A Save As onto a NEW name already rewrote — the file is not there to
    /// append to. The hole was Save As ONTO AN EXISTING copy of the same
    /// project: with every cel dirty the soundness test below passes, so
    /// the write APPENDED and the old copy's entries stayed underneath as
    /// dead bytes. The file opened correctly and carried a second project's
    /// worth of garbage, which is the opposite of what「고치기 위해」means.
    ///
    /// ⛔It does NOT rescue cels whose bytes are already gone. A clean cel
    /// lives as a ref into the file it was last written to — the store
    /// drops the cold blob on adoption — so ANY write, whole or appended,
    /// has to read it back from there. Rewriting reads MORE, not less.
    bool rewriteWhole = false,

    /// 🎯A CALLER WITH A FILE COORDINATOR SWAPS FOR ITSELF. When set, a
    /// save that turns out WHOLE is not renamed onto [filePath]: the
    /// finished archive is left beside it (`<filePath>.tmp-…`), the refs
    /// adopted point INTO it, and this is told where — the caller then
    /// replaces through the coordinator and repoints. An append is
    /// unaffected: it wrote into [filePath] and there is nothing to swap.
    ///
    /// Why a callback and not a return: the swap is synchronous below for a
    /// reason ([replaceWithRetry] — the refs carry the OLD layout until the
    /// caller adopts), and a coordinated replace is a channel call that
    /// cannot be. So the caller takes the swap, and with it the shape the
    /// staging road already had: adopt the temp, replace, repoint.
    void Function(String tempPath)? onFullWriteLeftAt,

    /// Hears each cel this save went without, once it has landed: its
    /// picture would not read, and the person said to save past those.
    /// Null, and the save stops at the first ([CelUnreadableNow]), nothing
    /// of [filePath] touched.
    ///
    /// 🗣️a-cel-pasted-into-another-project-loses-its-picture-once-its-
    /// source-closes-Q1 (유저 2026-12-23): 「창으로 묻는다(내보내기와 같은
    /// 창)」 — the rest is saved, and one left out stays unsaved, for the
    /// next save to try. What the file last held of it stays in it: an
    /// append leaves its entry where it lies, a whole write takes it from
    /// [lastSavedIn].
    ///
    /// 🚨The save finds them itself, in the one run. ↩️It was handed the
    /// cels to leave out, stopped at the next that would not read and was
    /// made again with that one too: 40 of them were 41 whole saves, and
    /// the clock made them every tick (저장 12-24, 22.6 s).
    CelLeftOut? onLeftOut,

    /// The file this project was last saved in, or null before the first
    /// save — read for the cels left out alone ([onLeftOut]).
    String? lastSavedIn,

    /// Waited for just before a whole write is renamed onto [filePath]: the
    /// readers holding that file open let go of it
    /// (`ProjectFile.readersLetGoOf`) — Windows refuses a rename onto a file
    /// anything in this process holds open. The session's own cel handle is
    /// [replaceWithRetry]'s to let go; the media readers are the session's.
    Future<void> Function()? beforeReplacing,
  }) async {
    // A cel of this very file drawn on, or pasted elsewhere out of a
    // project closed since, may have its bytes on their way out of it still:
    // what this writes over is a stretch no ref names.
    //
    // 🚨THE ONE GATE THERE IS FOR THOSE (저장 2026-12-25): the push-down's
    // first round writes what this save wrote into the holes of the file,
    // and asks nobody before it — the holes are the old copies of cels
    // drawn on before the snapshot below. ⛔So nothing is awaited between
    // the last answer here and that snapshot. A cel drawn on after it is
    // whole in the file as this save finds it: its stretch is left where it
    // lies, or moved, and [moveRefs] waits for it then.
    var comingOut = BrushFrameStore.comingOutOf(filePath);
    while (comingOut != null) {
      await comingOut;
      comingOut = BrushFrameStore.comingOutOf(filePath);
    }
    // Aux stores (the conte sheet ink, R5) ride the same archive: their
    // keys live in their own namespace, so the snapshots merge without
    // collision and each store adopts back exactly its own refs.
    // A project file whose name vanished while we held it is copied out
    // before anything reads it — see [_rescueAVanishedProjectFile].
    _rescueAVanishedProjectFile([
      brushFrameStore,
      ...auxCelStores,
    ]);
    final was = brushFrameStore.namesInFile;
    final saveSnapshot = _bakedAcrossStores(brushFrameStore, auxCelStores);
    final stores = saveSnapshot.stores;
    final snapshots = saveSnapshot.snapshots;
    final baked = saveSnapshot.baked;
    final dirtySets = [for (final store in stores) store.dirtyCelKeysSinceSave];
    // What the pictures are called in the file from this save on.
    late final CelNamesInFile names;
    final saveDirectory = folderOfPath(filePath);
    // Made once, for both roads: what leaves the file and what is written
    // into it are asked of the same list.
    final carried = _carriedKinds(
      mediaToStore: mediaToStore,
      conforms: conforms,
      fonts: fonts,
    );
    bool inThisFile(BrushFrameKey key) => switch (baked.fileRefs[key]) {
      final ref? => namesTheSameFile(ref.filePath, filePath),
      null => false,
    };

    /// [adopted] taken by each store — and the dirt of what this save
    /// [left] unwritten kept: a picture no owner showed is written by the
    /// save after the one that brings its owner back, one that would not
    /// read by the first it reads for.
    void adoptEach(
      Map<BrushFrameKey, AnicelCelFileRef> adopted, {
      required Set<BrushFrameKey> left,
    }) {
      if (!adoptRefs) {
        return;
      }
      // Where the bytes lie: beside [filePath] till a caller that swaps for
      // itself has moved them ([BrushFrameStore.repointFileRefs]).
      final into = (
        path: adopted.values.firstOrNull?.filePath ?? filePath,
        names: names,
      );
      for (var index = 0; index < stores.length; index += 1) {
        final snapshot = snapshots[index];
        final dirtyTicks = left.isEmpty
            ? snapshot.dirtyTicks
            : {
                for (final MapEntry(:key, :value)
                    in snapshot.dirtyTicks.entries)
                  if (!left.contains(key)) key: value,
              };
        // Asked of what the save wrote, key by key — 🔬not a set of every
        // key the store holds, made again each save: 277,125 of them for
        // one drawn cel at 1500 cuts (F-534, 11-30).
        bool owns(BrushFrameKey key) =>
            snapshot.hot.containsKey(key) ||
            snapshot.cold.containsKey(key) ||
            snapshot.fileRefs.containsKey(key) ||
            dirtySets[index].contains(key);
        stores[index].unsavedRefsFollow(baked.fileRefs, adopted);
        stores[index].adoptSavedFile({
          for (final entry in adopted.entries)
            if (owns(entry.key)) entry.key: entry.value,
        }, dirtyTicksAtSnapshot: dirtyTicks, into: into);
      }
    }

    /// A cel the save could not carry lets go of its ref — see
    /// [BrushFrameStore.forgetCelsLostWithTheirFile] for where it would
    /// still have pointed. Only a full save can lose one: an append runs
    /// only when every clean cel is already in the file it appends to.
    void forgetEach(Iterable<BrushFrameKey> lostKeys) {
      if (!adoptRefs) {
        return;
      }
      for (var index = 0; index < stores.length; index += 1) {
        stores[index].forgetCelsLostWithTheirFile([
          for (final key in lostKeys)
            if (snapshots[index].fileRefs.containsKey(key)) key,
        ]);
      }
    }

    /// How every save ends, whichever way it wrote: the lost refs go, the
    /// file the refs now point into is HELD ([OpenProjectFile.holdApart] — a
    /// full save's rename had to let go of it), and an archive waiting to go
    /// that nothing reads any more is retired ([retireWhenUnread]).
    Future<Map<BrushFrameKey, CelKeptIn>> settle(
      Map<BrushFrameKey, CelKeptIn> lostKeys,
    ) async {
      forgetEach(lostKeys.keys);
      if (adoptRefs) {
        await OpenProjectFile.instance.holdApart(filePath);
      }
      _retireUnread();
      return lostKeys;
    }

    final everyKey = [baked.hot.keys, baked.cold.keys, baked.fileRefs.keys];
    bool holds(BrushFrameKey key) =>
        baked.hot.containsKey(key) ||
        baked.cold.containsKey(key) ||
        baked.fileRefs.containsKey(key);

    /// 🚨★★★**WHAT THE SAVE COULD NOT CARRY FORWARD.**
    ///
    /// Every cel that got written comes back with a ref. So the ones that
    /// did NOT are exactly the ones whose only copy was in a file that has
    /// since been deleted — see [_CelWork.resolveBlob]. The answer was
    /// already here; nothing new has to be plumbed out of the isolate.
    ///
    /// 🚨An APPEND writes only what changed. Every clean cel stays where it
    /// already is — verified in this very file before a byte went down —
    /// and comes back with no new ref because it needs none: only the cels
    /// it [wrote] can be lost. Counted as「not carried forward」, they told
    /// the person on every save after the first that N pictures were lost
    /// while the file held them all (F-72, iPad + Drive, 2026-09-11: two
    /// pictures, one drawn on —「1장 저장 못 했다」).
    ///
    /// ⛔Named and returned rather than logged, because the person needs to
    /// be told. A save that quietly wrote fewer cels than it was given is
    /// the shape this repo refuses for media, and a cel is the picture.
    ///
    /// 🔬Walked over what was written, not over every key less the clean
    /// ones: that was two sets of 277,125 keys made for one drawn cel at
    /// 1500 cuts (F-534, 11-30).
    ///
    /// ⚠️What the save [left] unwritten on purpose — a picture no owner
    /// shows, kept where its bytes are, one that would not read — is not
    /// lost.
    /// The file [key] was read from: its ref, where it has one, else its
    /// park in the room ([_CelSources.workFor]); RAM loses nothing. ⚠️No cel
    /// with a ref is read from a park: an edit lets the ref go with the
    /// picture it replaces ([BrushFrameStore.storeBakedSurface]).
    CelKeptIn lostWith(BrushFrameKey key) =>
        CelKeptIn.of(
          key,
          parks: baked.cold,
          stretches: baked.fileRefs,
        )?.keptIn ??
        CelKeptIn.runsRoom;

    Map<BrushFrameKey, CelKeptIn> lost(
      Map<BrushFrameKey, AnicelCelFileRef> adopted, {
      Iterable<BrushFrameKey>? wrote,
      required Set<BrushFrameKey> left,
    }) => {
      for (final key in wrote ?? everyKey.expand((keys) => keys))
        if (holds(key) && !adopted.containsKey(key) && !left.contains(key))
          key: lostWith(key),
    };

    /// Every ref into [filePath], in every store, follows its bytes before
    /// the push-down can write over them ([compactAnicelInPlace]).
    ///
    /// ⚠️Whatever [adoptRefs] says: that decides whether the session takes
    /// THIS save's file as its own, and these refs already point into it —
    /// one left behind reads whatever lands on its old bytes.
    ///
    /// 🚨And what is on its way out by where it lay is out first: an edit
    /// that landed while this save ran left no ref to move. Asked once — one
    /// that lands from here on reads where its ref was moved to.
    Future<void> moveRefs(Map<int, AnicelRelocation> moved) async {
      for (final store in stores) {
        store.relocateFileRefs(
          (path) => namesTheSameFile(path, filePath),
          moved,
        );
      }
      conformsInUse?.relocate(
        (path) => namesTheSameFile(path, filePath),
        moved,
      );
      await BrushFrameStore.comingOutOf(filePath);
    }

    // The parks this save reads stay in the room till it has read them —
    // a cel changed while it runs lets its park go
    // ([BrushFrameStore.holdParksForSave]). Taken before the first await,
    // so nothing lands between the snapshot and the hold.
    final letGoOfParks = [
      for (var index = 0; index < stores.length; index += 1)
        stores[index].holdParksForSave(snapshots[index].cold.values),
    ];
    var parksLetGo = false;

    /// A cel this save took hot, and the parking behind presses too, is
    /// pressed once: the save writes its park
    /// ([BrushFrameStore.parkedForSave]).
    Future<AnicelCelFileRef?> parkOf(BrushFrameKey key) async {
      for (var index = 0; index < stores.length; index += 1) {
        if (!snapshots[index].hot.containsKey(key)) {
          continue;
        }
        final parked = await stores[index].parkedForSave(
          key,
          dirtyTicksAtSnapshot: snapshots[index].dirtyTicks,
        );
        if (parked == null) {
          return null;
        }
        // One a save that threw had stopped waiting for.
        if (parksLetGo) {
          parked.letGo();
          return null;
        }
        letGoOfParks.add(parked.letGo);
        return parked.ref;
      }
      return null;
    }

    /// How a save that landed ends, whichever way it wrote: [written]
    /// adopted, what it went without told ([onLeftOut]), the rest [settle]d.
    /// [left], what it left unwritten on purpose; [wrote], what it could
    /// have lost ([lost]).
    ///
    /// ⛔Nothing waited for before [adoptEach]: the refs still name the file
    /// as it was before the swap ([_saveFull]).
    Future<Map<BrushFrameKey, CelKeptIn>> landed(
      _Written written, {
      required Set<BrushFrameKey> left,
      Iterable<BrushFrameKey>? wrote,
    }) async {
      final (:refs, :leftOut, :conforms) = written;
      // One written as it lies is adopted with the rest ([_CelWork.taken]).
      final without = {...left, for (final miss in leftOut) miss.cel}
        ..removeAll(refs.keys);
      adoptEach(refs, left: without);
      if (adoptRefs) {
        conformsInUse?.adoptSavedFile(conforms);
      }
      for (final miss in leftOut) {
        onLeftOut?.call(miss);
      }
      return settle(lost(refs, wrote: wrote, left: without));
    }

    try {
      // 🚨Asked once the snapshot is taken, and of the project the save was
      // handed: a cel moved while they are given their names is in neither.
      // ↩️Asked before it, a cel moved meanwhile was written by its new name
      // beside a document that still called it by its old, and was clean.
      final (names: inFile, :renamed) = await CelLayersAsRows.namesToSave(
        project,
        was: was,
      );
      names = inFile;
      // A picture its file called otherwise till now — its layer moved among
      // its cel's — is written under its new name like any changed one, its
      // bytes as they are.
      final dirty = <BrushFrameKey>{
        for (final set in dirtySets) ...set,
        ...renamed,
      };
      final unowned = _unsavedCelsNoOwnerShows(project, dirty);
      // Of the unsaved cels no owner shows, those whose bytes are not in
      // this file: no save of it writes them, whichever way it writes.
      final notHere = {
        for (final key in unowned)
          if (!inThisFile(key)) key,
      };
      // Incremental soundness: the target must already exist and every cel
      // we would NOT write must already be IN that exact file (a fresh
      // ref). First saves, save-as and test-seeded stores (cold blobs with
      // no refs) all fail this and take the full path.
      //
      // 🔬Asked of the snapshot's own maps, key by key — not of a set of
      // every key and a set of the refs here, made again each save: 277,125
      // keys each for one drawn cel at 1500 cuts (F-534, 11-30).
      //
      // The cels in RAM are asked here; the refs, the many, by the walk that
      // also lists them for the writer to verify ([cleanRefsLeftInPlace]).
      final mayAppend =
          !rewriteWhole &&
          File(filePath).existsSync() &&
          [baked.hot.keys, baked.cold.keys].every(
            (keys) =>
                keys.every((key) => dirty.contains(key) || inThisFile(key)),
          );
      final sources = _CelSources(
        hot: baked.hot,
        cold: baked.cold,
        fileRefs: baked.fileRefs,
        notAsSaved: baked.notAsSaved,
        names: names,
        goesWithout: onLeftOut != null,
        parkOf: parkOf,
      );
      // ⛔The project itself never crosses to a writer's isolate — its
      // pieces do, each cut as its JSON, made here first where it was not
      // ([AnicelProjectPieces.madeHere]).
      final pieces = await AnicelProjectPieces.of(project).madeHere();
      final clean = mayAppend
          ? await cleanRefsLeftInPlace(
              baked.fileRefs,
              dirty: dirty,
              into: (path: filePath, names: names),
            )
          : null;
      // What the whole write is told: the bar from its start, or — after an
      // append that turned out unsound — the rest of it, after the cels that
      // append made ready.
      var toldWhole = onProgress;
      if (clean != null) {
        final left = {
          ...notHere,
          ..._sharingWhatStays(
            unowned.difference(notHere),
            fileRefs: baked.fileRefs,
            clean: clean,
          ),
        };
        final written = left.isEmpty ? dirty : dirty.difference(left);
        // The append's entries: its manifest, each cel, its push-down.
        final ready = _CelsMadeReady(
          cels: written.where(sources.fromRam).length,
          writerEntries: 1 + written.length + 1,
          onProgress: onProgress,
          onStretch: onStretch,
        );
        final appended = await _saveIncremental(
          pieces: pieces,
          projectIdValue: project.id.value,
          sources: sources,
          cleanRefsToVerify: clean,
          dirty: written,
          filePath: filePath,
          lastSave: _LastSave(filePath, baked.keysAsSaved),
          saveDirectory: saveDirectory,
          mediaToStore: mediaToStore,
          carried: carried,
          sessionFields: sessionFields,
          onProgress: ready.writer,
          ready: ready,
          onStretch: onStretch,
          heldEntries: heldEntries,
          onMoveRefs: moveRefs,
        );
        if (appended != null) {
          onWrote?.call(appended.wrote);
          return await landed(appended.cels, left: left, wrote: written);
        }
        // A torn tail, refs the file does not back, or somebody else's
        // archive → the whole write below.
        toldWhole = ready.writer;
      }

      final written = await _saveFull(
        pieces: pieces,
        sources: sources,
        left: notHere,
        lastSave: _LastSave(lastSavedIn, baked.keysAsSaved),
        filePath: filePath,
        saveDirectory: saveDirectory,
        mediaToStore: mediaToStore,
        carried: carried,
        sessionFields: sessionFields,
        onProgress: toldWhole,
        onStretch: onStretch,
        onFullWriteLeftAt: onFullWriteLeftAt,
        beforeReplacing: beforeReplacing,
      );
      final notCarried = await landed(written, left: notHere);
      if (onFullWriteLeftAt == null) {
        await sweepStaleSaveTemps(filePath);
      }
      return notCarried;
    } finally {
      parksLetGo = true;
      for (final letGo in letGoOfParks) {
        letGo();
      }
    }
  }

  /// The cels drawn or copied since the last save — [dirty] — that no owner
  /// in [project] shows any more ([CelOwners]).
  ///
  /// 🗣️keep-every-save-light-and-every-file-small-Q1 (유저 2026-12-03,
  /// 「열 때 걷고, 세션 중 저장도 안 쓴다」): a save writes no picture no
  /// owner shows, but for one whose bytes are in that file alone — those
  /// stay where they lie, so an undo or a redo after the save still has
  /// them (`save`'s `notHere`, [_sharingWhatStays]). 🔬Every one had been
  /// written: one duplicate, a delete and two undos at 352 cuts wrote 478
  /// cels, 175 MB, that the file then kept for good. ↩️R5 (07-29) said
  /// 「saving never prunes」; the same answer narrowed it to this.
  ///
  /// ⚠️The unsaved alone: a picture a save has written is in the file, and
  /// every save carries it — an append where it lies, a whole write as a
  /// copy — till an open lets it go. 🔬Asked of every cel in RAM too, a
  /// Save As left out one the session had read from the file it left; its
  /// ref named that file, and every save after it wrote the file whole
  /// (저장 2026-12-03, from a mutant of the append's ask).
  static Set<BrushFrameKey> _unsavedCelsNoOwnerShows(
    Project project,
    Set<BrushFrameKey> dirty,
  ) {
    final owners = CelOwners(project);
    return {
      for (final key in dirty)
        if (!owners.stillHold(key)) key,
    };
  }

  /// Of [unowned] — unsaved cels no owner shows, each with a ref into the
  /// file an append writes — those whose very bytes a clean ref holds: a
  /// copy, which keeps its source's bytes till it is drawn on
  /// (`BrushFrameStore.copyCel`). The append keeps those bytes where they
  /// lie for the clean one, and a push-down that moves them moves every
  /// ref at them, so the copy needs no entry of its own.
  ///
  /// ⚠️One whose bytes no clean ref holds is written: this save takes their
  /// entry out of the directory — written anew, or no longer claimed — and
  /// the next round may write over them, where an undo would read them.
  static Set<BrushFrameKey> _sharingWhatStays(
    Set<BrushFrameKey> unowned, {
    required Map<BrushFrameKey, AnicelCelFileRef> fileRefs,
    required CleanRefs clean,
  }) {
    if (unowned.isEmpty) {
      return const {};
    }
    final stays = clean.dataOffsets.toSet();
    return {
      for (final key in unowned)
        if (stays.contains(fileRefs[key]!.dataOffset)) key,
    };
  }

  /// Splits the dirty set into the cels that still have content and the
  /// entry names of the ones that no longer do — each taken from RAM
  /// counted as it is made ready ([ready]).
  ///
  /// ⛔Not _saveFull's loop: that one walks ALL keys, and a clean
  /// file-backed key there becomes a stream-through work rather than a
  /// removal.
  static Future<({List<_CelWork> works, List<String> removedNames})>
  _dirtyCelWork(
    Set<BrushFrameKey> dirty,
    _CelSources sources,
    _CelsMadeReady ready,
  ) async {
    final keys = [...dirty];
    final works = <_CelWork>[];
    final removedNames = <String>[];
    ready.begin();
    final resolved = await _celWorksTwoUnderWay(
      keys,
      (key) => ready.counted(
        sources.workFor(key),
        fromRam: sources.fromRam(key),
      ),
    );
    for (final (index, key) in keys.indexed) {
      final work = resolved[index];
      if (work == null) {
        removedNames.add(anicelCelEntryName(sources.names.of(key)));
      } else {
        works.add(work);
      }
    }
    return (works: works, removedNames: removedNames);
  }

  /// [resolve] of each of [keys], answered in their order — the next begun
  /// before the one before it is done, never more than two under way.
  ///
  /// A cel in RAM is read here and serialised on a worker
  /// ([_CelSources.workFor]); taken one at a time, the worker stood idle while
  /// this isolate read and this isolate waited while the worker wrote
  /// (🧪Surface Pro 11, profile, 2026-11-13: 33–38 ms a whole-canvas cel,
  /// half of it waiting). ⚠️Two, not all: a cel under way holds its copy and
  /// its stream on its worker, 40 MB for a whole-canvas cel.
  ///
  /// 🚨A cel in RAM is a stretch of the save's work on the UI isolate (the
  /// cuts not made yet are the other — [AnicelProjectPieces.madeHere]) —
  /// its tiles are the engine's, which only this isolate reads — so after
  /// each one the screen gets its turn (a frame, the save window's spinner
  /// its next step) before the next is taken (F-304: 「멈추는게 아니라 뭔가
  /// 하고있다라는걸 제대로 표시하기위해」). ⚠️Taken HERE, in their order: two
  /// under way end together, and a turn each took for itself was one turn.
  static Future<List<W>> _celWorksTwoUnderWay<W extends _CelWork?>(
    Iterable<BrushFrameKey> keys,
    Future<W> Function(BrushFrameKey key) resolve,
  ) async {
    final done = <W>[];
    final underWay = <Future<W>>[];
    Future<void> take(Future<W> next) async {
      final work = await next;
      done.add(work);
      if (work?.hot != null) {
        await theScreensTurn();
        debugAfterScreenTurn?.call();
      }
    }

    for (final key in keys) {
      // ⚠️Heard at once, and so not an error nobody handled where it fails
      // while the one before it is still awaited: it is thrown at its turn.
      underWay.add(resolve(key)..ignore());
      if (underWay.length == 2) {
        await take(underWay.removeAt(0));
      }
    }
    for (final next in underWay) {
      await take(next);
    }
    return done;
  }

  /// Whether the archive at [filePath] is the one [projectIdValue] names.
  ///
  /// Reads and decodes the target's own manifest, so it is asked only when
  /// nothing cheaper can answer — false for anything it cannot read, since
  /// an append onto a file whose identity is unknown is the loss this
  /// guards against.
  static bool _targetIsThisProject({
    required String filePath,
    required AnicelZipLayout layout,
    required String projectIdValue,
  }) {
    final targetProjectEntry = layout.projectEntry();
    if (targetProjectEntry == null) {
      return false; // Not an archive of ours — replace, don't append.
    }
    try {
      final raf = AppFile.openSync(filePath);
      Object? targetId;
      try {
        raf.setPositionSync(targetProjectEntry.dataOffset);
        final decoded = jsonDecode(
          utf8.decode(
            decodeAnicelProjectEntryBytes(
              targetProjectEntry.name,
              raf.readSync(targetProjectEntry.length),
            ),
          ),
        );
        final targetProject = decoded is Map ? decoded['project'] : null;
        targetId = targetProject is Map ? targetProject['id'] : null;
      } finally {
        raf.closeSync();
      }
      final targetValue = targetId is Map ? targetId['value'] : null;
      return targetValue == projectIdValue;
    } on Object {
      return false; // Unreadable target manifest — replace, don't append.
    }
  }

  /// The layout of [filePath] when appending onto it is SOUND — with the
  /// names this save takes out of its directory, and whether it compacts —
  /// or null when the caller must rewrite the file whole instead.
  ///
  /// Two separate ways an append would lose data, asked in the order that
  /// costs the least: a torn tail, and refs whose bytes are not where they
  /// say. A file so full of garbage that appending more is the wrong move
  /// is not a third any more: it is [compact], and the same save packs it
  /// in place (유저 2026-09-23, deleting-save-compacts-Q1).
  ///
  /// 🚨THE GARBAGE IS JUDGED ON THE DIRECTORY THIS SAVE LEAVES BEHIND, not
  /// on the one it found. A save that dropped a carried 157MB PDF judged
  /// the file with the PDF still named — garbage ≈ 0, so it appended — and
  /// only the NEXT save saw the 157MB it had left unnamed and compacted
  /// (유저 2026-09-13: 「삭제하고 저장해도 파일 크기 안 줄어든다 … 두 번째
  /// 저장 시 줄어드네」). What a save REMOVES is known before a byte is
  /// written, so [namesLeaving] is counted here; what it REPLACES (a
  /// rewritten cel, the manifest) is not sized until it is written, and
  /// those old bytes count from the next save on, as they always did. One
  /// rule — the ratio — for a 157MB movie and a 79KB still alike; size
  /// only ever enters through the ratio (유저: 「큰 미디어든 아니든 법
  /// 하나로」).
  static ({AnicelZipLayout layout, Set<String> leaving, bool compact})?
  _layoutSafeToAppendOnto({
    required String filePath,
    required CleanRefs cleanRefsToVerify,
    required String projectIdValue,
    required Set<String> Function(
      AnicelZipLayout layout,
      List<String> celsNoCleanRefClaims,
    )
    namesLeaving,
  }) {
    final AnicelZipLayout layout;
    try {
      layout = parseAnicelZipLayoutFile(filePath);
    } on FormatException {
      return null; // Torn tail — the whole write is the recovery.
    }
    final unclaimed = _celsNoCleanRefClaims(layout, cleanRefsToVerify);
    if (unclaimed == null) {
      return null;
    }
    // With zero clean refs the check above proved nothing — a fresh
    // project's cels are all dirty, so the soundness precondition passed
    // VACUOUSLY and this could be anyone's archive (Save As onto an
    // existing name). Appending would keep every foreign entry alive
    // under the new project.json, silently retaining the replaced
    // project's content in the file. Only then is the target's own
    // manifest read and its project id compared — on the ordinary save
    // the verified refs already prove ownership, and project.json can be
    // megabytes this path must not decode every Ctrl+S.
    if (cleanRefsToVerify.names.isEmpty &&
        !_targetIsThisProject(
          filePath: filePath,
          layout: layout,
          projectIdValue: projectIdValue,
        )) {
      return null;
    }
    final leaving = namesLeaving(layout, unclaimed);
    final compact = anicelNeedsCompaction(
      fileLength: File(filePath).lengthSync(),
      entries: [
        for (final entry in layout.entries)
          if (!leaving.contains(entry.name))
            (name: entry.name, length: entry.length),
      ],
      garbageRatio: _compactionGarbageRatio,
    );
    return (layout: layout, leaving: leaving, compact: compact);
  }

  /// The refs' claim — "my bytes are already in this file" — verified
  /// against the file itself before anything appends, because path
  /// equality is not proof. Every cel this append will NOT write must be
  /// in [layout] exactly where its ref says: a name present at the wrong
  /// offset or length means the file was replaced out from under the refs
  /// (the pre-F-14 Save As placeholder did exactly that to the live
  /// project), and appending onto it would silently drop every clean cel.
  /// Replacing is the full rewrite's job, so a mismatch answers false.
  ///
  /// 🔬Found by place — one entry has its bytes at an offset — and then
  /// asked its name: the map by 209-character names took 0.09 s of every
  /// save at 1500 cuts, 187,673 of them (F-534, 11-30).
  ///
  /// Answers the cel entries NO clean ref claimed — the walk that checks
  /// the claims finds them for nothing (keep-every-save-light) — or null
  /// when a claim does not hold.
  static List<String>? _celsNoCleanRefClaims(
    AnicelZipLayout layout,
    CleanRefs clean,
  ) {
    final (:names, :dataOffsets, :lengths) = clean;
    final entriesAt = {
      for (final entry in layout.entries) entry.dataOffset: entry,
    };
    for (final (index, name) in names.indexed) {
      final there = entriesAt.remove(dataOffsets[index]);
      if (there == null ||
          there.name != name ||
          there.length != lengths[index]) {
        return null;
      }
    }
    return [
      for (final entry in entriesAt.values)
        if (isAnicelCelEntryName(entry.name)) entry.name,
    ];
  }

  /// Appends only the dirty cels (+ a superseding project.json), and packs
  /// what it wrote down over the directory and manifest it superseded —
  /// the whole file, when garbage has passed the ratio — in place in the
  /// same save. Returns the refs to adopt and the spans of the file it
  /// wrote, or null when the file needs a full rewrite instead (unparseable
  /// tail, or refs it does not back).
  Future<_Appended?> _saveIncremental({
    required AnicelProjectPieces pieces,

    /// Whose project this is — what [_targetIsThisProject] asks the file.
    required String projectIdValue,
    required _CelSources sources,

    /// The refs the append leaves where they are ([cleanRefsLeftInPlace]).
    required CleanRefs cleanRefsToVerify,
    required Set<BrushFrameKey> dirty,
    required String filePath,

    /// [filePath] as it is before the append.
    required _LastSave lastSave,
    required String saveDirectory,
    required AnicelSessionFields sessionFields,
    Map<MediaCarry, MediaByteSource> mediaToStore = const {},

    /// Every kind of thing the project carries beside its cels
    /// ([_carriedKinds]): an entry of a kind under a name that kind does
    /// not hold is REMOVED — for the conforms, that is the settings-change
    /// sweep.
    List<_CarriedKind> carried = const [],

    /// The writer's fraction — its part of the bar, after [ready]'s.
    void Function(double)? onProgress,
    void Function(SaveStretch stretch)? onStretch,

    /// The cels from RAM made ready before the writer starts, counted.
    required _CelsMadeReady ready,

    /// Entries the push-down leaves where they are — see `save`'s.
    Set<String> heldEntries = const {},

    /// Moves the session's refs off bytes the push-down is about to write
    /// over — see `save`'s `moveRefs`.
    required _MovesRefs onMoveRefs,
  }) async {
    final (:works, :removedNames) = await _dirtyCelWork(
      dirty,
      sources,
      ready,
    );
    final goesWithout = sources.goesWithout;
    // One that turns out not to read among them: what the file holds under
    // its name is what it last saved of it, and stays.
    final inHand = {for (final work in works) work.name};
    // 🚨Refs a DIRTY cel still holds into this file — a rekeyed cel keeps
    // pointing at the bytes of its old name (`rekeyFrames`), and this save
    // takes that name out of the directory. The push-down may write over
    // those bytes, so before it starts each ref moves to the entry this
    // save wrote for its key. By entry name → where the ref points now.
    final heldByDirtyCels = <String, int>{
      for (final key in dirty)
        if (sources.fileRefs[key] case final ref?
            when namesTheSameFile(ref.filePath, filePath))
          anicelCelEntryName(sources.names.of(key)): ref.dataOffset,
    };
    // ⛔A bool, not [onProgress]: the port now opens for the refs even with
    // no one watching the bar, and a callback reaching into the isolate
    // drags the session along with it — the send refuses (a `Future` deep
    // in its settings is unsendable), and every Save from the menu failed.
    final reportsProgress = onProgress != null || onStretch != null;

    onStretch?.call(SaveStretch.project);
    return _reportingProgress(
      onProgress,
      onStretch: onStretch,
      onMoveRefs: onMoveRefs,
      (port) => onAnIsolateOfItsOwn(() => _recordingWrites(() async {
        final sound = _layoutSafeToAppendOnto(
          filePath: filePath,
          cleanRefsToVerify: cleanRefsToVerify,
          projectIdValue: projectIdValue,
          // Everything this save takes out of the directory — cels the
          // project no longer has, media it no longer carries, conforms
          // outside the current settings. Computed once: the judgment
          // above and the append below must agree on what leaves.
          namesLeaving: (layout, celsNoCleanRefClaims) => {
            ...removedNames,
            // A held entry is not among them: what a reader holds is in
            // [mediaToStore] (`ProjectFileDoor._carryFor`).
            ..._namesToDrop(layout, carried),
            // And the cels no store holds: a whole write writes the cels
            // the stores hold and no others, so an append keeps no others
            // either. Each one is held by a clean ref or in this save's
            // hand — what is left is what a session let go of: ink pruned
            // as the file opened (R5 「the next full save drops the dead
            // bytes」, which an append never did), a cel lost with its
            // file.
            for (final name in celsNoCleanRefClaims)
              if (!inHand.contains(name)) name,
          },
        );
        if (sound == null) {
          return null;
        }
        final (:layout, :leaving, :compact) = sound;
        // Resolved BEFORE the cels so the progress count is complete: a
        // fraction needs its denominator before the first thing it divides.
        final streamed = _entriesToAppend(layout, carried);
        // ⚠️ Media counts once PER PASS, not once. This writer reads every
        // streamed entry twice (checksum, then copy), and counting it once
        // put `_done` at `_total` when the checksum pass ended — the window
        // said 100% and then sat there through the whole byte copy, which on
        // a large import is most of the wait. The push-down is one more
        // unit, filled by the fraction of its bytes copied: on the save that
        // drops a big asset it IS the wait.
        final progress = _SaveProgress(
          reportsProgress ? port : null,
          1 + works.length + streamed.length * anicelAppendStreamPasses + 1,
        );
        final projectEntry = pieces.entry(
          saveDirectory: saveDirectory,
          mediaEntryNames: mediaEntryNamesFor(mediaToStore),
          sessionFields: sessionFields,
        );
        progress.step();
        final (:blobs, :leftOut, :tells, :lastHeld) = _resolvedBlobs(
          works,
          progress,
          goesWithout: goesWithout,
          lastSave: lastSave,
        );
        final appended = appendAnicelEntries(
          path: filePath,
          // The manifest LAST: every save supersedes it, so the next save
          // finds it dead right behind the cels this one wrote — inside
          // the tail that save packs (H110), not a hole left in front of
          // cels that stay.
          newEntries: {
            for (final (_, name, cel) in blobs) name: cel.bytes,
            for (final MapEntry(key: name, value: bytes) in lastHeld.entries)
              name: ?bytes,
            projectEntry.name: projectEntry.bytes,
          },
          tells: tells,
          removeNames: {
            ...leaving,
            for (final MapEntry(key: name, value: bytes) in lastHeld.entries)
              if (bytes == null) name,
          },
          streamedEntries: [
            for (final entry in streamed)
              _progressed(entry, progress, passes: _appendPasses(entry)),
          ],
          // The directory the soundness above was judged on — nothing has
          // been written since.
          found: layout,
        );
        // The push-down and the cut, here in the isolate that just appended.
        // Before anything is written over, every ref a dirty cel holds into
        // the file moves to its new home; then each round's moves are
        // announced the same way.
        //
        // 🗣️EVERY SAVE packs what it wrote down over what it left dead
        // behind the entries it found (H110, 유저 2026-11-30: 「저장시
        // 규격데이터? 계속 늘어나는건 어떻게됫지?」): the directory it
        // superseded, and its manifest. 🔬Left there, each save grew the
        // file by its whole directory — +72.7 MB a save at 1500 cuts with
        // their 원화, where [_compactionGarbageRatio] is ~470 saves away
        // (F-534, 11-04). Only the save whose garbage passed the ratio packs
        // the whole file: a hole near the front moves everything behind it,
        // 6–13 minutes there.
        Future<void> moveRefs(Map<int, AnicelRelocation> moved) =>
            _askToMoveRefs(port!, moved);
        await moveRefs(_rehomedRefs(appended, heldByDirtyCels));
        progress.stretch(SaveStretch.compacting);
        final written = await compactAnicelInPlace(
          path: filePath,
          layout: appended,
          readers: (move: moveRefs, holding: heldEntries),
          from: compact ? 0 : layout.centralDirectoryOffset,
          onProgress: progress.within,
        );
        progress.step();
        progress.finish();
        return (
          refs: _refsForBlobs(blobs, appended: written, filePath: filePath),
          leftOut: leftOut,
          conforms: _conformsIn(written, filePath),
        );
      })),
    );
  }

  /// [append] with every write it makes into the file recorded
  /// ([recordingAnicelWrites]): its cels, and the spans it wrote — or null
  /// where it wrote nothing and the file needs a full rewrite.
  static Future<_Appended?> _recordingWrites(
    Future<_Written?> Function() append,
  ) async {
    final wrote = AnicelWrittenSpans();
    final cels = await recordingAnicelWrites(wrote, append);
    return cels == null ? null : (cels: cels, wrote: wrote);
  }

  /// Where each ref a dirty cel holds into the file goes before the
  /// push-down may write over its bytes: the entry this save wrote for its
  /// key ([appended]) — by the offset the ref points at now.
  ///
  /// ⚠️Every one of them HAS that entry. A dirty cel's bytes resolve from
  /// the file its ref names, and a cel only gives up its bytes when that
  /// file is gone ([_CelWork.resolveBlob]) — this is the file the append
  /// just wrote into. Nor does a save go without one: a cel with a ref is
  /// read from it ([_CelSources.fromRam]), that file refused stops the
  /// save, and bytes torn in it are written as they lie ([_CelWork.taken]).
  static Map<int, AnicelRelocation> _rehomedRefs(
    AnicelZipLayout appended,
    Map<String, int> heldByDirtyCels,
  ) {
    final rehomed = <int, AnicelRelocation>{};
    for (final MapEntry(key: name, value: dataOffset)
        in heldByDirtyCels.entries) {
      final home = appended.entryNamed(name)!;
      rehomed[dataOffset] = (dataOffset: home.dataOffset, length: home.length);
    }
    return rehomed;
  }

  /// Every dirty cel's bytes, in [works] order — and the ones that would
  /// not read, where the save [goesWithout] them ([_CelWork.taken]), with
  /// what the directory [tells] of those written as they lie.
  ///
  /// What the file last held of one it goes without stays under its name —
  /// and where the file calls that cel otherwise till now, what is under the
  /// name is another's: [lastHeld] is what goes there in its place, null
  /// where the file holds nothing of the cel.
  ///
  /// ⛔The progress steps for EVERY work, including the ones that resolve
  /// to nothing: the fraction has to reach its denominator or the window
  /// stops short of 100% and looks hung.
  static ({
    List<(BrushFrameKey, String, _CelBytes)> blobs,
    List<CelUnreadableNow> leftOut,
    AnicelEntryTells tells,
    Map<String, Uint8List?> lastHeld,
  })
  _resolvedBlobs(
    List<_CelWork> works,
    _SaveProgress progress, {
    required bool goesWithout,
    required _LastSave lastSave,
  }) {
    final blobs = <(BrushFrameKey, String, _CelBytes)>[];
    final lastHeld = <String, Uint8List?>{};
    final took = _CelsTaken(goesWithout: goesWithout);
    for (final work in works) {
      progress.stretch(SaveStretch.cels);
      final (:cel, :miss) = took.take(work);
      if (cel != null) {
        blobs.add((work.key, work.name, cel));
      } else if (miss != null && !lastSave.callsAsItIsNamed(work)) {
        lastHeld[work.name] = took.asLastHeld(work, lastSave);
      }
      progress.step();
    }
    return (
      blobs: blobs,
      leftOut: took.leftOut,
      tells: took.tells,
      lastHeld: lastHeld,
    );
  }

  /// The refs to adopt: where each blob actually LANDED, read back from
  /// the layout the append returned rather than predicted.
  static Map<BrushFrameKey, AnicelCelFileRef> _refsForBlobs(
    List<(BrushFrameKey, String, _CelBytes)> blobs, {
    required AnicelZipLayout appended,
    required String filePath,
  }) => {
    for (final (key, name, cel) in blobs)
      key: _refOf(filePath, appended.entryNamed(name)!, cel.head),
  };

  /// The media this append has to write: only what is not already in the
  /// file.
  ///
  /// Media is written once and never edited, so an asset already inside
  /// is a survivor of the append like any untouched cel — re-streaming it
  /// every save would rewrite the project's whole media area to change
  /// one drawing.
  ///
  /// 🚨That holds because the name is the CARRY's ([anicelMediaEntryName]).
  /// Named by the path, a file carried again after a removal found its old
  /// entry here and was never written — the save kept the old bytes (card
  /// `recarry-after-remove-reads-the-old`).
  ///
  /// ↩️That was `_mediaToAppend`, and the conforms had a walk of their own
  /// beside it (below). The fonts a project carries are the third kind
  /// (R9-rest, 2026-10-06), so the walk is one — [_entriesToAppend] — and
  /// what differs between the kinds is said by each kind
  /// ([_CarriedKind.rewrittenAtAnotherLength]).
  ///
  /// THE CONFORMS this append has to write:
  ///
  /// A conform, unlike media, CAN be replaced under the same name: it is
  /// derived, and a rebuilt one lands at the same cache address. So
  /// presence is not enough — the LENGTH has to agree too.
  ///
  /// 🚨What being wrong costs, stated honestly: two different conforms of
  /// one source at one setting that happen to compress to the exact same
  /// byte count would leave the stale one carried. The pipeline checks
  /// the source fingerprint before it uses a conform, so that costs dead
  /// bytes until the next differing save and can never play the wrong
  /// sound. Re-streaming every conform on every save instead would
  /// rewrite hundreds of megabytes to change one line of dialogue.
  ///
  /// THE FONTS it has to write: as media — a font file is written once
  /// under a name minted for it, and never edited.
  static List<_Streamed> _entriesToAppend(
    AnicelZipLayout layout,
    List<_CarriedKind> carried,
  ) => [
    for (final kind in carried)
      for (final MapEntry(key: name, value: source) in kind.sources.entries)
        if (_needsStreaming(layout, name, source, kind))
          _streamedEntryOf(name, source, kind),
  ];

  /// [source], as the entry called [name] a writer streams into the file,
  /// in [kind]'s stretch.
  static _Streamed _streamedEntryOf(
    String name,
    MediaByteSource source,
    _CarriedKind kind,
  ) => (
    entry: AnicelStreamedEntry(
      name: name,
      length: source.lengthSync(),
      readInto: source.readIntoSync,
    ),
    stretch: kind.stretch,
  );

  /// Every kind of thing a project carries BESIDE ITS CELS, as a save sees
  /// each: media, conforms, fonts — in the order they are written.
  static List<_CarriedKind> _carriedKinds({
    required Map<MediaCarry, MediaByteSource> mediaToStore,
    required ProjectConforms conforms,
    required ProjectFontsToStore fonts,
  }) {
    final media = {
      for (final entry in mediaToStore.entries)
        anicelMediaEntryName(entry.key, framed: entry.value.storedIsFramed):
            entry.value,
    };
    return [
      (
        prefix: anicelMediaEntryPrefix,
        held: media.keys.toSet(),
        sources: media,
        rewrittenAtAnotherLength: false,
        stretch: SaveStretch.media,
      ),
      (
        prefix: anicelConformEntryPrefix,
        held: conforms.entries.keys.toSet(),
        sources: conforms.entries,
        rewrittenAtAnotherLength: true,
        stretch: SaveStretch.conforms,
      ),
      (
        prefix: anicelFontEntryPrefix,
        held: fonts.held,
        sources: fonts.entries,
        rewrittenAtAnotherLength: false,
        stretch: SaveStretch.fonts,
      ),
    ];
  }

  /// The names this save takes OUT of the central directory.
  ///
  /// Media the project no longer carries leaves with this save. An entry
  /// nothing names was invisible garbage that the compaction maths
  /// counted as ACTIVE media — raising the very floor that suppresses
  /// compaction, so a deleted 500MB track could sit in the file for ever
  /// — and worse, a live name silently reattached a RE-imported same-path
  /// asset to the OLD bytes (the presence check in [_mediaToAppend] skips
  /// streaming when the name already exists). That half is the carry's
  /// name's job now ([anicelMediaEntryName]): this sweep only ran at a
  /// save, and a file carried again BEFORE one still found the old name.
  ///
  /// 🚨★★★**AND THIS IS THE SETTINGS-CHANGE SWEEP** (유저 2026-08-30:
  /// 「레이트 변경 등 죽은파일만 깔끔하게 잘 걷어낼것」).
  ///
  /// ⛔Against [ProjectConforms.liveNames], NOT against what is being
  /// written. Those are different sets and the difference is the bug this
  /// shape exists to avoid: a machine that has only just opened the
  /// project writes NOTHING (its cache is empty and the bytes are already
  /// in the file), and sweeping by「what was written」would have taken
  /// every conform the project carried on exactly that journey.
  /// `liveNames` says what the project may legitimately HOLD at the
  /// current settings; a conform built under others is under a name
  /// outside it, and that is the whole test.
  ///
  /// 🚨AND IT IS HOW A FONT LEAVES (R9-rest): a font entry stays for as long
  /// as the project's own list names it (`Project.fonts` — 유저 2026-10-06:
  /// 「뺄때까지 두는게 맞지않나」) and goes with the first save after a person
  /// took it out. ⛔Against [ProjectFontsToStore.held], not against what has
  /// bytes to write: a machine that was never brought the font writes
  /// nothing and must take nothing away — the same journey, the same law.
  ///
  /// ↩️It was a loop a kind — media, then conforms — and the fonts would
  /// have been the third (2026-10-06). One walk: an entry under a kind's
  /// prefix that the kind does not hold.
  static Set<String> _namesToDrop(
    AnicelZipLayout layout,
    List<_CarriedKind> carried,
  ) => {
    for (final kind in carried)
      for (final entry in layout.entries)
        if (entry.name.startsWith(kind.prefix) &&
            !kind.held.contains(entry.name))
          entry.name,
  };

  /// Whether the entry called [name] has to be streamed (again).
  ///
  /// Absent — or, for a kind that can be rebuilt under the same name
  /// ([_CarriedKind.rewrittenAtAnotherLength]), present at a different
  /// length. Media and fonts never take the second branch: each is written
  /// once and never edited. A conform is derived, and a rebuilt one lands
  /// under the same name.
  static bool _needsStreaming(
    AnicelZipLayout layout,
    String name,
    MediaByteSource source,
    _CarriedKind kind,
  ) {
    final existing = layout.entryNamed(name);
    return existing == null ||
        (kind.rewrittenAtAnotherLength &&
            existing.length != source.lengthSync());
  }

  /// Full atomic rewrite (first save, save-as, compaction, recovery):
  /// clean file-backed cels stream through from their source file (which
  /// may be a DIFFERENT path on save-as), cold blobs pass through
  /// byte-identically, hot cels encode — all off the UI isolate. Returns
  /// refs into the finished file for every cel it wrote.
  Future<_Written> _saveFull({
    required AnicelProjectPieces pieces,
    required _CelSources sources,

    /// The cels no owner shows whose bytes are not in [filePath] —
    /// `save`'s `notHere`: not written.
    required Set<BrushFrameKey> left,

    /// The file whose picture of a cel the save goes without is written in
    /// its place.
    required _LastSave lastSave,
    required String filePath,
    required String saveDirectory,
    required AnicelSessionFields sessionFields,
    Map<MediaCarry, MediaByteSource> mediaToStore = const {},

    /// Every kind of thing the project carries beside its cels
    /// ([_carriedKinds]). A whole write has no survivors to inherit from,
    /// so the sweep needs no list here: what no kind hands over is not
    /// written.
    List<_CarriedKind> carried = const [],
    void Function(double)? onProgress,
    void Function(SaveStretch stretch)? onStretch,
    void Function(String tempPath)? onFullWriteLeftAt,
    Future<void> Function()? beforeReplacing,
  }) async {
    final allKeys = <BrushFrameKey>{
      ...sources.hot.keys,
      ...sources.cold.keys,
      ...sources.fileRefs.keys,
    }..removeAll(left);
    // The whole write's entries: its manifest, each cel, each streamed one
    // a pass.
    final ready = _CelsMadeReady(
      cels: allKeys.where(sources.fromRam).length,
      writerEntries:
          1 +
          allKeys.length +
          carried.fold(0, (sum, kind) => sum + kind.sources.length) *
              anicelArchiveStreamPasses,
      onProgress: onProgress,
      onStretch: onStretch,
    );
    ready.begin();
    final works = await _celWorksTwoUnderWay(
      allKeys,
      (key) async => (await ready.counted(
        sources.workFor(key),
        fromRam: sources.fromRam(key),
      ))!,
    );

    final temp = File('$filePath.tmp-${DateTime.now().microsecondsSinceEpoch}');
    await temp.parent.create(recursive: true);
    final tempPath = temp.path;

    // The isolate writes STRAIGHT to the temp file, one entry at a time,
    // and hands back only the refs. Building a whole-project `Uint8List`
    // here and returning it held the project twice — once built, once
    // copied across the port — before anything reached the disk, and the
    // full-save path is exactly what a backgrounding tablet runs when it
    // has the least headroom to spare.
    // A throw inside the isolate leaves the temp behind — it is created the
    // moment the write starts, before the first entry is even resolved.
    // Nothing else in the app knows the name (the suffix is a timestamp),
    // and a failing save RETRIES, so orphans would accumulate one per
    // attempt at project size each. The old builder could not leak because
    // it only touched the disk after the isolate returned.
    final _Written written;
    try {
      written = await _writeArchiveInIsolate(
        tempPath: tempPath,
        // The refs name the file the bytes will be READ from: [filePath]
        // once the rename below has run, the temp itself when the caller is
        // taking the swap and the bytes stay there until it does.
        filePath: onFullWriteLeftAt == null ? filePath : tempPath,
        pieces: pieces,
        saveDirectory: saveDirectory,
        works: works,
        goesWithout: sources.goesWithout,
        lastSave: lastSave,
        mediaToStore: mediaToStore,
        carried: carried,
        sessionFields: sessionFields,
        onProgress: ready.writer,
        onStretch: onStretch,
      );
    } on Object {
      if (temp.existsSync()) {
        temp.deleteSync();
      }
      rethrow;
    }

    // The caller with a file coordinator swaps for itself (see `save`):
    // the archive stays beside the file, the refs already point into it,
    // and nothing is swept — the temp IS the save until the caller has
    // moved it, and the caller's next whole write collects strays.
    if (onFullWriteLeftAt != null) {
      onFullWriteLeftAt(tempPath);
      return written;
    }
    // The readers of the file let go FIRST ([save]'s `beforeReplacing`) —
    // awaited here, before the swap, where the refs still read the old file
    // in its place; nothing may wait between the swap and the adopt below.
    await beforeReplacing?.call();
    // The rename itself is SYNC, run the moment no worker reads the file
    // ([replaceWithRetry]): existing refs into the replaced file carry
    // offsets of the OLD layout, so no event may run between the swap and
    // the caller's adoptSavedFile — swap-to-return is microtask-tight.
    //
    // Retried on failure: the moment after a file changes is exactly when
    // a sync client, indexer or AV holds it — and cloud-synced folders are
    // this app's home turf (Krita and Blender both landed on the same
    // absorb-the-transient-lock answer). A rename that still fails leaves
    // the temp IN PLACE — it holds the only complete copy of this save —
    // and SAYS where: the session keeps the work in its failed copy and
    // only then lets the temp go (유저 2026-09-23, whole-write-temp-beside-
    // the-file: 「실패 시 앱 룸으로 옮겨 보관」, never beside the file).
    try {
      await replaceWithRetry(temp, filePath);
    } on FileSystemException catch (error) {
      throw SaveNotSwappedIn(archive: tempPath, error: error);
    }
    return written;
  }

  /// [temp] put in [filePath]'s place ([_renameWithRetry]) once no worker
  /// reads [filePath] — the ONE door a file is replaced by a rename
  /// through.
  ///
  /// 🚨★★★A WORKER THAT READS A KEPT CEL HOLDS THE FILE OPEN WHILE IT DOES
  /// ([WorkerFileReads], card a-thawed-cel-is-adopted-on-the-ui-thread),
  /// and that handle is this process's as the session's is: Windows
  /// refuses the rename under it. ⛔Not left to the retry below — its
  /// sleeps would outlast one read, and a frame's rows thawing one after
  /// another could hold a handle at every attempt; then the save fails
  /// and blames a sync client. So the reads in flight end first, none
  /// begins meanwhile, and the rename runs with nothing between
  /// ([WorkerFileReads.replacing]).
  ///
  /// 🚨NOR WHILE A CEL'S BYTES ARE ON THEIR WAY OUT OF IT
  /// ([BrushFrameStore.comingOutOf]): what is read of the file after the
  /// rename is another layout's. Asked in the very turn the rename runs —
  /// an edit may land while the readers end.
  static Future<void> replaceWithRetry(File temp, String filePath) async {
    Future<void>? comingOut;
    do {
      await comingOut;
      await WorkerFileReads.replacing(filePath, () {
        comingOut = BrushFrameStore.comingOutOf(filePath);
        if (comingOut == null) {
          _renameWithRetry(temp, filePath);
        }
      });
    } while (comingOut != null);
  }

  /// [temp] onto [filePath], absorbing the moment-after-write lock a sync
  /// client or scanner can hold on the destination. Bounded: this blocks
  /// the UI isolate on purpose (the swap must stay microtask-tight), so
  /// the worst case is a beat, not a hang.
  static void _renameWithRetry(File temp, String filePath) {
    // 🚨★★★**OUR OWN HANDLE FIRST, OR THE RETRY BELOW IS RETRYING US.**
    // The session holds the project file open so the user cannot delete the
    // cold tier out from under it ([OpenProjectFile]) — and renaming ONTO a
    // file this process holds open is blocked on Windows exactly like a
    // scanner's lock. Measured 2026-09-07: `PathAccessException`. Without
    // this line every full save and every compaction would spend the three
    // attempts and then throw, and the message would blame a sync client.
    // ⚠️Nothing to restore afterwards: the next cel read opens it again.
    OpenProjectFile.instance.releaseFor(filePath);
    BusyFile.renamed(temp, filePath);
  }

  /// Collects `<project>.anicel.tmp-<micros>` strays beside the project.
  ///
  /// A process kill mid-full-save, or a rename the retry could not land,
  /// leaves a project-sized temp in the USER'S folder — visible, and in a
  /// cloud-synced folder, uploaded. Swept on the next successful save,
  /// like the recovery folder — but matching only this project's own temp
  /// prefix: the folder is the user's, so the recovery folder's broader
  /// `.tmp-` sweep must not run here.
  /// Deletes the `<filePath>.tmp-…` strays a failed swap left beside the
  /// file — and the one a caller that swaps for itself moved in, where the
  /// platform copied it: no ref reads from it once the swap is told
  /// (`replaceProjectFileCoordinated`). One a cel's bytes are on their way
  /// out of still ([BrushFrameStore.comingOutOf]) is the NEXT whole write's
  /// stray, not this one's.
  ///
  /// The folder is the user's, a cloud's as likely as not: a worker lists it
  /// and takes the strays, and this thread only says which.
  static Future<void> sweepStaleSaveTemps(String filePath) async {
    try {
      final strays = [
        for (final stray in await onAWorker(_straysBeside(filePath)))
          if (BrushFrameStore.comingOutOf(stray) == null) stray,
      ];
      if (strays.isNotEmpty) {
        await onAWorker(_deleting(strays));
      }
    } on Object {
      // Housekeeping never fails a save.
    }
  }

  static List<String> Function() _straysBeside(String filePath) => () {
    final prefix = '${filePath.replaceAll('\\', '/')}.tmp-';
    return [
      for (final entity in File(filePath).parent.listSync())
        if (entity.path.replaceAll('\\', '/') case final path
            when entity is File && path.startsWith(prefix))
          path,
    ];
  };

  static void Function() _deleting(List<String> paths) => () {
    for (final path in paths) {
      File(path).deleteSync();
    }
  };

  /// The archive write itself, off the UI isolate. Returns only the refs —
  /// the bytes never cross the port — and the cels it went without.
  static Future<_Written> _writeArchiveInIsolate({
    required String tempPath,
    required String filePath,
    required AnicelProjectPieces pieces,
    required String saveDirectory,
    required List<_CelWork> works,
    required bool goesWithout,
    required _LastSave lastSave,
    required Map<MediaCarry, MediaByteSource> mediaToStore,
    required List<_CarriedKind> carried,
    // Plain maps inside, so the closure carries values the port can copy —
    // the picker's grant type could not cross this boundary at all.
    required AnicelSessionFields sessionFields,
    void Function(double)? onProgress,
    void Function(SaveStretch stretch)? onStretch,
  }) {
    onStretch?.call(SaveStretch.project);
    return _reportingProgress(
      onProgress,
      onStretch: onStretch,
      (port) => onAnIsolateOfItsOwn(() {
        // One pass here, unlike the append path above — this writer patches
        // the CRC by seeking back rather than pre-reading.
        //
        // 🚨Conforms count. They are streamed entries like the media, they
        // are written LAST, and they are the biggest things in the file —
        // so leaving them out of the denominator does not shave the bar, it
        // parks it at 100% for the whole of the largest write. The append
        // path above has always counted them; this one was missed when
        // conforms started riding in the archive, and nothing failed.
        //
        // ↩️And they were counted a kind at a time — media plus conforms —
        // which is how the fonts would have been the next kind missed. The
        // list that is written below is the list that is counted.
        final streamed = [
          for (final kind in carried)
            for (final MapEntry(key: name, value: source)
                in kind.sources.entries)
              _streamedEntryOf(name, source, kind),
        ];
        final progress = _SaveProgress(
          port,
          1 + works.length + streamed.length * anicelArchiveStreamPasses,
        );
        // Heads only. Holding the BLOB here to read its geometry later
        // would keep every cel resident and give back exactly the memory
        // this streams to avoid.
        final heads = <BrushFrameKey, ({String name, AnicelCelSummary head})>{};
        final took = _CelsTaken(goesWithout: goesWithout);
        final layout = writeAnicelArchiveFile(
          path: tempPath,
          tells: took.tells,
          entries: () sync* {
            final projectEntry = pieces.entry(
              saveDirectory: saveDirectory,
              mediaEntryNames: mediaEntryNamesFor(mediaToStore),
              sessionFields: sessionFields,
            );
            yield (name: projectEntry.name, bytes: projectEntry.bytes);
            progress.step();
            for (final work in works) {
              // Resolved HERE rather than up front: the generator is pulled
              // lazily, so exactly one cel is resident at a time.
              progress.stretch(SaveStretch.cels);
              final (:cel, :miss) = took.take(work);
              if (cel != null) {
                heads[work.key] = (name: work.name, head: cel.head);
                yield (name: work.name, bytes: cel.bytes);
              } else if (miss != null) {
                // ⛔Not into [heads]: this entry is what the file last held
                // of the cel, not the picture it shows.
                if (took.asLastHeld(work, lastSave) case final bytes?) {
                  yield (name: work.name, bytes: bytes);
                }
              }
              // Neither: the file this ref pointed into is gone. Skipping
              // keeps everything still readable — which is everything the
              // user can still see — instead of losing that too.
              progress.step();
            }
          }(),
          // Every asset, every time — a full rewrite has no survivors to
          // inherit from. The sources may point INTO the file being
          // replaced (a compaction) or into the one being left behind (a
          // save-as); either way the writer streams them across without
          // re-encoding, which is what makes save-as carry media without a
          // copy step of its own.
          //
          // Conforms and fonts the same way, each under its own prefix. A
          // full rewrite has no survivors to inherit from, so the sweep
          // here needs no removal list: an entry no kind hands over simply
          // is not written.
          streamedEntries: [
            for (final entry in streamed)
              _progressed(entry, progress, passes: [entry.stretch]),
          ],
        );
        progress.finish();
        // 🔬One lookup per cel: by a walk of the entries each, 187,673
        // walks of 187,678 at 1500 cuts (F-534, 11-30). A whole write
        // names each entry once.
        final written = {
          for (final entry in layout.entries) entry.name: entry,
        };
        return (
          refs: {
            for (final MapEntry(:key, value: (:name, :head)) in heads.entries)
              key: _refOf(filePath, written[name]!, head),
          },
          leftOut: took.leftOut,
          conforms: _conformsIn(layout, filePath),
        );
      }),
    );
  }

  /// Every conform [layout] holds, by its entry's name, as it is read out of
  /// [filePath] ([ConformsInTheFile.adoptSavedFile]).
  static Map<String, MediaArchiveBytes> _conformsIn(
    AnicelZipLayout layout,
    String filePath,
  ) => {
    for (final entry in layout.entries)
      if (entry.name.startsWith(anicelConformEntryPrefix))
        entry.name: MediaArchiveBytes.ofEntry(
          archivePath: filePath,
          entry: entry,
        ),
  };

  /// How much of a cel's entry an open reads first for its head — more
  /// only where the head says it is longer.
  static const int _celHeadRead = 4096;

  /// How much of [entry] an open reads: nothing where its directory record
  /// tells what the open keeps of it ([AnicelZipEntry.summary]), its head
  /// where it does not.
  static int _headReadOf(AnicelZipEntry entry) =>
      entry.summary == null ? math.min(entry.length, _celHeadRead) : 0;

  /// The key and the head of the cel in [entry], as an open keeps them —
  /// told by its directory record where it tells them, read off [raf]
  /// where it does not.
  ///
  /// 🔬F-534 (card a-cold-open-of-the-1500-cut-file-reads-every-cel-twice,
  /// 12-01): a head read a cel, 187,673 of them, was 19.5 s of an open
  /// from a cold disk.
  static ({BrushFrameKey key, AnicelCelSummary head}) _celHeadOf(
    AnicelZipEntry entry,
    AppFile raf,
  ) {
    if (entry.summary case final summary?) {
      return (
        key: anicelCelKeyOfEntryName(entry.name),
        head: AnicelCelBlob.summaryRead(summary),
      );
    }
    var headerBytes = raf.readAtSync(
      entry.dataOffset,
      math.min(entry.length, _celHeadRead),
    );
    // A cel's photo index can outgrow the first read (I-97) — many photos,
    // or long paths — and its head says how long it is.
    final headerLength = AnicelCelBlob.headerLengthOf(headerBytes);
    if (headerLength > headerBytes.length) {
      headerBytes = raf.readAtSync(entry.dataOffset, headerLength);
    }
    // Header-only parse.
    final header = AnicelCelBlob(headerBytes);
    return (
      key: header.key,
      head: (
        canvasSize: header.canvasSize,
        tileSize: header.tileSize,
        showsSomething: header.showsSomething,
        photoPaths: header.photoPaths,
      ),
    );
  }

  /// The cel in [entry] of the file at [filePath] kept where it lies, as
  /// its [head] tells it.
  static AnicelCelFileRef _refOf(
    String filePath,
    AnicelZipEntry entry,
    AnicelCelSummary head,
  ) => AnicelCelFileRef(
    filePath: filePath,
    dataOffset: entry.dataOffset,
    length: entry.length,
    canvasSize: head.canvasSize,
    tileSize: head.tileSize,
    photoPaths: head.photoPaths,
    showsSomething: head.showsSomething,
    crc32: entry.crc32,
  );

  /// The cel [ref] names, read whole out of its file, open as [raf].
  static AnicelCelBlob _celIn(AppFile raf, AnicelCelFileRef ref) =>
      AnicelCelBlob(raf.readAtSync(ref.dataOffset, ref.length));

  /// The cel [key] as the project file at [filePath] last saved it, for
  /// 마지막 저장 판 불러오기 (-Q2): its entry ([anicelCelEntryName]) and
  /// head, read on a worker as an open reads them ([_celHeadOf]). Null
  /// where the file holds no entry of it, or is gone, held or torn this
  /// moment.
  ///
  /// [key] is the one the cel was saved by, whichever it has since
  /// ([BrushFrameStore.keyAsSavedOf]). Its entry is named by it — or by what
  /// the file calls it: [names]
  /// ([BrushFrameStore.namesIn]), or, given none, as the file says itself.
  ///
  /// ⚠️A ref no store keeps: a save that moves the file's stretches moves
  /// only the refs kept, so what it names is read once and checked
  /// ([BrushFrameStore.lastSavedPicture]).
  static Future<LastSavedCel?> lastSavedOf({
    required String filePath,
    required BrushFrameKey key,
    CelNamesInFile? names,
  }) => onAWorker(() {
    try {
      final raf = AppFile.openSync(filePath);
      try {
        final layout = readAnicelZipLayoutOf(raf);
        final named =
            (names ?? _documentIn(raf, _projectEntryOf(layout)).celNames)
                .of(key);
        final entry = layout.entryNamed(anicelCelEntryName(named));
        return entry == null
            ? null
            : (
                named: named,
                ref: _refOf(filePath, entry, _celHeadOf(entry, raf).head),
              );
      } finally {
        raf.closeSync();
      }
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  });

  /// The project in [filePath] as its document says it — none of its cels
  /// and its media, which nobody asked for.
  Future<Project> projectIn(String filePath) => onAWorker(() {
    final raf = AppFile.openSync(filePath);
    try {
      return _documentIn(
        raf,
        _projectEntryOf(readAnicelZipLayoutOf(raf)),
      ).project;
    } finally {
      raf.closeSync();
    }
  });

  static AnicelZipEntry _projectEntryOf(AnicelZipLayout layout) =>
      layout.projectEntry() ??
      (throw const FormatException('Not an Anicel project (.anicel).'));

  static AnicelProjectDocument _documentIn(
    AppFile raf,
    AnicelZipEntry entry,
  ) => decodeAnicelProjectDocument(
    decodeAnicelProjectEntryBytes(
      entry.name,
      raf.readAtSync(entry.dataOffset, entry.length),
    ),
  );

  /// Opens [filePath].
  ///
  /// 🪦It took a recovery `overlayPath` to lay over the base until
  /// 2026-09-08 — a delta holding only the cels edited since the last save,
  /// merged in here so the caller never had to know which file a cel came
  /// from. The autosave tick saves the project file itself now, so there is
  /// no delta to merge and no stamp to refuse.
  ///
  /// [onRead] is told how much of what it reads is in — the project's
  /// entry, then each cel's head — as its 0–1, on this isolate.
  ///
  /// [held] is the file as whoever goes on holding it has it open
  /// ([OpenProjectFile.again]), given up for this to read through and close:
  /// by its places alone ([AppFile.readAtSync]), which the two share. None,
  /// and it is opened by its name.
  Future<AnicelOpenResult> open({
    required String filePath,
    void Function(double fraction)? onRead,
    AppFileElsewhere? held,
  }) async {
    // Everything off the UI isolate; only the project + small refs come
    // back. No pixel bytes load here — each cel is a ~200-byte header
    // read for its key + geometry.
    final (
      :document,
      :project,
      :cels,
      :celsMoved,
      :mediaEntryNames,
      :fontEntryNames,
      :counted,
      :countedWithin,
    ) = await onAWorkerReporting(onRead, (report) {
      final raf = held == null
          ? AppFile.openSync(filePath)
          : AppFile.handedOver(held);
      try {
        // A save that died partway opens as the last one that finished
        // (plus, if it died committing, what it had fully written). The
        // file stays torn on disk until the next save — which the service
        // forces down the FULL path (the incremental precondition re-parses
        // this same tail and fails) — so opening is enough to heal on save.
        final layout = readAnicelZipLayoutOf(raf);
        final projectEntry = _projectEntryOf(layout);
        final celEntries = [
          for (final entry in layout.entries)
            if (isAnicelCelEntryName(entry.name)) entry,
        ];
        // What this read reads of the file — the project's entry and each
        // cel's head it reads — counted for the window's bar (F-608-Q2).
        final budget = celEntries.fold(
          projectEntry.length,
          (sum, entry) => sum + _headReadOf(entry),
        );
        var done = 0;
        report(doneShare(done, budget));
        // 🚨The format before any cel: a cel's head is read as THIS build
        // writes it, so a file older than the floor
        // ([anicelOldestReadFormatVersion]) would stop at its first cel in
        // words that name nothing — the refusal by its number comes first,
        // as the whole-archive parse's does (`parseAnicelArchiveBytes`).
        //
        // 🔬ONE read ([OneRead]) of the document and of every cel's head,
        // here on the worker: a cel names its row by the id object the
        // document holds it by, so what comes back holds each id once and
        // the screen's isolate walks no key for it (저장 2026-11-30). An
        // id the document does not hold — a sheet's ink, a cel no row
        // draws — is as its cel wrote it.
        final read = OneRead();
        final document = read.reading(() => _documentIn(raf, projectEntry));
        done += projectEntry.length;
        report(doneShare(done, budget));
        final cels = <BrushFrameKey, AnicelCelFileRef>{};
        for (final entry in celEntries) {
          final (:key, :head) = read.reading(() => _celHeadOf(entry, raf));
          cels[document.celNames.read(key)] = _refOf(filePath, entry, head);
          done += _headReadOf(entry);
          report(doneShare(done, budget));
        }
        // Here, beside the file: which picture a linked row keeps is asked
        // of the cels themselves where two cuts drew one apiece.
        final linked = document.holdsDirectionRowsApart
            ? projectWithItsDirectionRowsLinked(
                document.project,
                shows: (cel) => cels[cel]?.showsSomething ?? false,
                samePicture: (a, b) => _celIn(raf, cels[a]!).holdsThePictureOf(
                  _celIn(raf, cels[b]!),
                ),
              )
            : null;
        linked?.superseded.forEach(cels.remove);
        return (
          document: document,
          project: linked?.project ?? document.project,
          cels: cels,
          celsMoved: linked?.rekeys ?? const <CelRekey>[],
          mediaEntryNames: {
            for (final MapEntry(key: path, value: name)
                in document.mediaEntryNames.entries)
              if (layout.entryNamed(name) != null) path: name,
          },
          fontEntryNames: {
            for (final entry in layout.entries)
              if (entry.name.startsWith(anicelFontEntryPrefix)) entry.name,
          },
          // The highest drawing number the read met ([countedSoFar]) — the
          // worker's count is its own, and the run's has to pass it.
          counted: countedSoFar(),
          countedWithin: countedSoFarWithin(),
        );
      } finally {
        raf.closeSync();
      }
    });
    // 🚨Before anything can mint for the project: a drawing made from here
    // on wears a number past every one the file holds (`FrameId.minted`),
    // and a layer made in one, past every one it holds
    // (`Frame.nextLayerNumber`).
    countedPast(counted);
    countedWithin.forEach(countedPastWithin);

    // Media resolution, INSIDE FIRST. A copy the project carries cannot be
    // moved away or renamed out from under it, so it answers before any
    // path does — and a file that happens to sit at the old location must
    // not win over the bytes that travel with the document.
    //
    // Then the relative one: an entry whose relative path exists next to
    // the .anicel wins (the folder traveled whole); otherwise the stored
    // absolute path stays and the existing missing-media relink flow takes
    // over.
    final directory = folderOfPath(filePath);
    final remap = <String, String>{};
    for (final entry in document.mediaRelativePaths.entries) {
      if (mediaEntryNames.containsKey(entry.key)) {
        continue;
      }
      final resolved = pathInFolder(directory, entry.value);
      if (await File(resolved).exists()) {
        remap[entry.key] = resolved;
      }
    }

    final remapped = projectWithMediaMoved(project, remap);
    return AnicelOpenResult(
      project: remapped,
      cels: cels,
      celNames: document.celNames,
      celsMoved: celsMoved,
      mediaEntryNames: mediaEntryNames,
      fontEntryNames: fontEntryNames,
      mediaMoved: remap,
      carriesNamedAnew: document.carriesNamedAnew,
      savedByANewerAnicel: document.savedByANewerAnicel,
      mayHoldEmptiedRows: document.mayHoldEmptiedRows,
      // Through the SAME remap the references just went through, and
      // narrowed to what the pool still holds. A fingerprint filed under a
      // path the project no longer uses describes nothing, and the one
      // moment that happens is this one — a project opened from a folder
      // that traveled has every reference rewritten to where it landed.
      session: document.session.withFingerprints(
        document.session.mediaFingerprints.narrowedTo(
          projectMediaPaths(remapped),
          moved: remap,
        ),
      ),
    );
  }

  /// 🚨★★★**A NAME THAT VANISHED WHILE WE HELD THE FILE IS NOT A LOSS.** On
  /// POSIX a delete or a move takes only the name; the bytes stay readable
  /// through the descriptor [OpenProjectFile] holds. The save's writer cannot
  /// use that descriptor — it runs in another isolate and opens by path — so
  /// the bytes are copied out through it into this run's room, every ref
  /// moves onto the copy, and the save goes on as though nothing had happened
  /// (F-72 follow-up; 유저 결정 2026-09-11 「복사 방향대로 가자」). Windows never
  /// gets here: it refuses to delete or move a file we hold.
  ///
  /// A no-op when there is nothing to rescue — or when the descriptor died with
  /// the name (a cloud provider evicting its local copy), the one loss left:
  /// the save then reports what it could not reach.
  ///
  /// ⚠️The files [stores] read from, each — the saving project's, never
  /// another open project's (I-7): the one held handle this used to ask
  /// belonged to whichever project read last.
  static void _rescueAVanishedProjectFile(List<BrushFrameStore> stores) {
    final open = OpenProjectFile.instance;
    final read = {for (final store in stores) ...store.filesReadFrom};
    for (final held in read) {
      if (!open.heldNameVanished(held)) {
        continue;
      }
      final rescued = open.copyOut(
        held,
        '${SessionScratch.stagedFolder()}/rescued-'
        '${DateTime.now().microsecondsSinceEpoch}.anicel',
      );
      if (rescued == null) {
        continue;
      }
      for (final store in stores) {
        store.repointFileRefs(held, rescued);
      }
      _retiring[rescued] = stores;
      // The refs read from the copy now; the vanished file's last
      // descriptor goes with this.
      open.releaseFor(held);
      open.hold(rescued);
    }
  }

  /// Archives a ref may still read from, each to go the moment none does
  /// ([_retireUnread]): a rescue copy, an archive a save wrote and could not
  /// swap in, and a failed copy its project's next save superseded
  /// ([retireWhenUnread]) — each WITH the stores whose refs it waits on.
  ///
  /// 🚨★★★Those stores are its own project's. The set used to be checked
  /// against whichever stores were SAVING, so with a project per tab (I-7,
  /// 유저 2026-09-26) one tab's save found nothing of its own reading
  /// another tab's rescue copy or superseded failed copy — and deleted it
  /// under that tab's refs.
  static final Map<String, List<BrushFrameStore>> _retiring = {};

  /// [archive] goes the moment no ref in [stores] reads from it — now, if
  /// none does. For an archive a save wrote and could not swap in once the
  /// work is safe elsewhere, and for a failed copy its project's next save
  /// superseded.
  static void retireWhenUnread(
    String archive,
    List<BrushFrameStore> stores,
  ) {
    _retiring[archive] = stores;
    _retireUnread();
  }

  /// An archive in [_retiring] goes the moment no ref of ITS stores reads
  /// from it — the staged media's rule (유저 2026-08-27: 「사본 남으면 진짜
  /// 용서안할게」). A cel drawn on while the save ran keeps its old ref and
  /// its dirt, so the archive can outlive the save that made it, but only
  /// until the save that carries that cel.
  static void _retireUnread() {
    final readBy = <List<BrushFrameStore>, Set<String>>{};
    _retiring.removeWhere((archive, stores) {
      final read = readBy[stores] ??= {
        for (final store in stores) ...store.filesReadFrom,
      };
      if (read.any((path) => namesTheSameFile(path, archive)) ||
          BrushFrameStore.comingOutOf(archive) != null) {
        return false;
      }
      OpenProjectFile.instance.releaseFor(archive);
      ScratchFile.remove(archive);
      return true;
    });
  }

  // 🪦`samePath` stood here — one of five spellings of 「is this the same
  // project file」, and the only one that folded case (audit 09-25). It is
  // [namesTheSameFile] now, for all five.
}
