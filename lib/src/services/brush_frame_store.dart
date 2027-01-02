import 'dart:async';
import 'dart:io' show FileSystemException, Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart' show GpuReadFailed;

import '../core/caught_errors.dart';
import '../core/in_flight.dart';
import '../core/one_pass_at_a_time.dart';
import '../core/turns.dart';
import '../core/worker_count.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/canvas_size.dart';
import '../models/cel_photo.dart' show celPhotoPaths;
import '../models/brush_frame_display_cache.dart';
import '../models/brush_frame_drawing_state.dart';
import '../models/brush_frame_key.dart';
import '../models/cut_id.dart';
import '../models/frame_id.dart';
import '../models/layer_id.dart';
import '../models/movie_cel.dart';
import '../models/pasteboard_bounds.dart';
import '../models/tile_coord.dart';
import '../models/track_id.dart';
import '../native/app_file.dart';
import '../native/drawing_engines.dart';
import '../native/engine_tile_ledger.dart' show EngineTileLedger;
import 'bitmap_surface_geometry.dart';
import 'cel_shells.dart';
import 'hot_cel_weights.dart';
import 'keys_as_saved.dart';
import 'memory_pressure_budget.dart';
import 'persistence/brush_drawing_binary_codec.dart';
import 'persistence/compress_in_worker.dart';
import 'persistence/busy_file.dart';
import 'persistence/cel_names_in_file.dart';
import 'persistence/open_project_file.dart';
import 'persistence/same_file.dart';
import 'persistence/anicel_incremental_writer.dart'
    show AnicelRelocation, anicelCrc32;
import 'persistence/scratch_cel_files.dart';
import 'persistence/scratch_file.dart';
import 'persistence/thaw_in_worker.dart';
import 'persistence/worker_file_reads.dart';
import 'undo_surface_snapshot.dart';

/// The hot-tier default for THIS machine: a quarter of physical RAM,
/// clamped to [384MB, 1536MB]. Null/zero RAM (the platform refused, or
/// no engine — tests, host runs) keeps the desktop-class 1536MB, which
/// is exactly what every machine got before this existed.
///
/// 유저 확정 (2026-08-16): 「추천대로」 — RAM 비례 기본값 + 압박 반응.
/// A 3GB tablet lands at ~768MB instead of being asked to hold a
/// desktop's 1.5GB of hot cels; a 12GB iPad keeps today's number.
int deviceScaledHotCelBudget({required int? physicalMemoryBytes}) =>
    deviceScaledBudget(
      physicalMemoryBytes: physicalMemoryBytes,
      divisor: 4,
      floor: 384 * 1024 * 1024,
      ceiling: 1536 * 1024 * 1024,
    );

/// What a read of a cel is for — the one thing the store's readers differ
/// in (card `render-reads-thaw-into-hot`, 2026-09-29).
///
/// 🚨The hot budget belongs to what feeds the screen first (the cache law's
/// third question). A render read cels nobody is drawing on as a USE: each
/// cold or file-backed one thawed into the hot tier — filling a 13-cut
/// film's storyboard took it from 149 to 529MB (measured 09-28) — and,
/// newest in line, pushed the cut being drawn toward cooling.
enum CelRead {
  /// The app working on the cel — the canvas, an edit, a copy: what the
  /// read thaws stays hot with its display cache seeded, and the read
  /// counts as the cel's latest use.
  use,

  /// A render looking at it — a storyboard or conte picture, an export
  /// frame: the same pixels, decoded for this read alone. Nothing the store
  /// keeps moves — no hot tier, no place in line, no display cache — and a
  /// parked copy stays parked. What the caller then holds is outside every
  /// budget, so it holds only what it is drawing (`ExportFrameRenderer`).
  ///
  /// A movie's picture is not thawed but decoded, by the hydrator, for
  /// whoever asked — a render included — so a look finds it where the
  /// hydrator just put it.
  look,
}

/// Where a cel's bytes are kept when no picture of it is in RAM — the file
/// a read of them reads ([CelUnreadableNow.keptIn]), and the file a
/// picture a save could not carry had its only copy in
/// (`AnicelFileService.save`).
///
/// 🚨Told to the person as it was (관제 12-16, card
/// an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read):
/// the notice said 「the project file was removed」 for a picture the app
/// had moved into its own room while memory was full — a wrong reason is
/// no transparency.
enum CelKeptIn {
  /// The saved project file, a stretch of it.
  projectFile,

  /// The copy the app kept in this run's room ([SessionScratch]).
  runsRoom,

  /// The copy a step of the history kept in this run's room
  /// (`UndoSurfaceSnapshot`): not the cel's own, which reads or not apart
  /// from it — a step is let go of where this one is gone
  /// (`HistoryManager.letGoOfWhatIsLeft`).
  history,

  /// The movie a reference row shows, decoded where it is looked at
  /// ([BrushFrameStore.refuseMovieCel]) — kept nowhere of the project's.
  movie;

  /// Where [key] is kept, of its [parks] in the run's room and its
  /// [stretches] of the project file — its park first: the ONE order every
  /// read of kept bytes takes, asked by the store ([BrushFrameStore]), by a
  /// save's writer and by what a save says it lost (`AnicelFileService`).
  ///
  /// 🔬Read with the store's every setter (12-16, 관제's keptIn ask): a
  /// cel is kept in one of the two at most — a park is kept only where
  /// nothing was, a stretch lets the park go, a cel renamed takes the one
  /// its old name had — so the order says only where a cel is kept, and
  /// ↩️till 2026-12-16 three answers that each wrote it out agreed.
  static ({AnicelCelFileRef ref, CelKeptIn keptIn})? of(
    BrushFrameKey key, {
    required Map<BrushFrameKey, AnicelCelFileRef> parks,
    required Map<BrushFrameKey, AnicelCelFileRef> stretches,
  }) {
    if (parks[key] case final parked?) {
      return (ref: parked, keptIn: runsRoom);
    }
    if (stretches[key] case final stretch?) {
      return (ref: stretch, keptIn: projectFile);
    }
    return null;
  }
}

/// Why a cel's kept bytes would not read ([CelUnreadableNow.why]).
enum CelReadMiss {
  /// The file is there and refused the read this moment — a sync client, a
  /// scanner, an antivirus holding it: read again, it may answer
  /// ([BrushFrameStore.readAgain]).
  busy,

  /// The file, or the place it was, is not there any more: no read brings
  /// the picture back from it.
  gone,

  /// The file read, and what lies where the picture was kept is no cel's
  /// ([AnicelCelBlob]): only a file read wrong this once brings it back.
  torn;

  /// Why a read of the file at [path] was refused: held this moment where
  /// the file stands, gone where it does not — the one judgment a save's
  /// read and the hand's read again ask ([BusyFile.stands]).
  static CelReadMiss of(String path) => BusyFile.stands(path) ? busy : gone;
}

/// Where a cel's bytes would not read from, and whether they read as no
/// cel's ([CelReadMiss.torn]) rather than not at all.
typedef _Refused = ({AnicelCelFileRef ref, CelKeptIn keptIn, bool torn});

/// A cel as the project file last saved it
/// (`AnicelFileService.lastSavedOf`): the key the file names it by, which is
/// the label of its bytes, and where those lie.
typedef LastSavedCel = ({BrushFrameKey named, AnicelCelFileRef ref});

/// A cel that keeps a picture whose bytes would not read this moment — its
/// park in the run's room or its stretch of the project file, a volume
/// that blinked, a file an antivirus holds, one removed — read by one who
/// may not take it for none ([BrushFrameStore.bakedSurfaceOrNone]). Its
/// next read tries again.
final class CelUnreadableNow implements Exception {
  CelUnreadableNow(this.cel, {required this.why, required this.keptIn});

  /// The cel read.
  final BrushFrameKey cel;

  /// Why its bytes would not read.
  final CelReadMiss why;

  /// The file its bytes would not read from — what the window says of it
  /// (공통's four: the project file or the run's room, gone or busy).
  final CelKeptIn keptIn;

  /// This refusal, said of [asked] — the name a reader asked the cel by.
  CelUnreadableNow askedAs(BrushFrameKey asked) =>
      CelUnreadableNow(asked, why: why, keptIn: keptIn);

  @override
  String toString() =>
      'CelUnreadableNow: the picture of ${cel.layerId.value}/'
      '${cel.pictureId.value} would not read this moment from the '
      '${keptIn.name} (${why.name})';
}

class BrushFrameStore {
  /// [shells] keeps what the engine holds of a cel a look let go of
  /// ([keepShellOf]) — the app's engine's where none is given
  /// ([DrawingEngines.celShells]): every store's looks keep the same.
  BrushFrameStore({CelShells? shells})
    : _celShells = shells ?? DrawingEngines.celShells {
    _everyStore.add(WeakReference(this));
  }

  /// Every store somebody has: whose cels may stand on the bytes another's
  /// are kept as ([_KeptBytes.store]). One closed has no cel left to stand
  /// on them ([_letGoOfEveryCel]).
  static final List<WeakReference<BrushFrameStore>> _everyStore = [];

  static List<BrushFrameStore> _everyStoreNow() {
    _everyStore.removeWhere((store) => store.target == null);
    return [for (final store in _everyStore) ?store.target];
  }

  final CelShells _celShells;

  /// The shell of each cel a look let go of ([keepShellOf]), under the kept
  /// bytes it was read from: what the next look at those bytes is handed
  /// ([lookAhead]) — and what a use of a cel kept in the file takes as
  /// that cel, hot ([_usedAsItsShell]). Any other cel made hot lets its
  /// shell go ([_storeHot]), one some of whose slots the engine let go
  /// goes as the first does ([_shellLost]), and one whose bytes are kept
  /// no more where it is asked for.
  final Map<BrushFrameKey, ({AnicelCelFileRef ref, BitmapSurface shell})>
  _shells = {};

  /// The shells kept now ([keepShellOf]), for whoever weighs what the
  /// engine holds of cels that are not hot.
  Iterable<BitmapSurface> get shells =>
      _shells.values.map((kept) => kept.shell);

  /// [looks] stands on what [tiles] answers ([CelShells.standsOn]): what
  /// a look at this store's cels holds keeps its slots on the engine for
  /// as long as it is held (`CelLooks`).
  void looksStandOn(Object looks, Iterable<BitmapTile> Function() tiles) =>
      _celShells.standsOn(looks, tiles);

  /// Lays [surface] on the engine as [cel]'s ([BrushFrameKey.cel]) ahead
  /// of the frame that shows it ([CelShells.layAhead]) — a cel an import
  /// has made and not landed yet, one of many that come up in one frame:
  /// what that frame finds there it does not put there.
  void layAhead(BitmapSurface surface, {required (LayerId, PictureId) cel}) =>
      _celShells.layAhead(surface, cel: cel);

  /// What a look was handed of a cel's kept bytes, thawed for it
  /// ([lookAhead], or read under [CelRead.look]) — under the very ref
  /// it was read from, from that read till the looks let go of it
  /// ([keepShellOf]): what another look at those bytes is handed
  /// ([_lookedInHand]), and what a use of the cel takes as that cel,
  /// hot ([_usedAsLooked]). Weak, and the ref's: this store holds no
  /// byte for it — a look that goes without a word leaves nothing
  /// here — and bytes kept anew are another ref's, with none.
  final Expando<WeakReference<BitmapSurface>> _lookedOf = Expando(
    'looked at',
  );

  /// What each kept cel's shells read again ([_KeptBytes]), by their
  /// cel — with the tiles a use took kept, in the saved file or parked
  /// in the run's room, and not here ([_usedAsItsShell]), each where it
  /// lies. Whoever holds one — the cel, a step back over it, what was
  /// copied of it — holds no bytes of it, so what keeps them is held on
  /// in the run's room as it stops being that cel's
  /// ([_letTheFileRefGo], [_heldOn]). Weak: a tile nobody holds needs
  /// none.
  final Map<BrushFrameKey, _KeptBytes> _keptBytes = {};

  /// 🚨THE KEPT BYTES AN EDIT ENDED, EACH HELD ON IN THE RUN'S ROOM FOR
  /// THE TILES OF IT THAT WAIT STILL ([_KeptBytes.held]) — the cel's
  /// untouched tiles, and those a step back holds: a tile of them whose
  /// slot the engine lets go reads them there, and none holds a byte
  /// here for it. Let go once no tile of them waits, or once each that
  /// waits is its cel's again as that cel is kept anew
  /// ([_letGoOfHeldBytes]).
  ///
  /// 🗣️Card cel-originals-are-held-twice-in-ram-and-on-the-gpu: 유저
  /// 2026-11-21 02:55 on Q4, 「최대한 사본안만드는게 중요」, and 04:28 on
  /// Q6, 「사본이나 ram에있는걸 최대한 없애고싶어서」 … 「디스크없으면
  /// vram, 없으면 ram인건 이해했어」. 🔢브러시/렌더링's (said on the card
  /// that day, 11:13) that it reaches here: ↩️till then the first edit
  /// of a kept cel handed every living tile of it its bytes
  /// ([_hand]) — the cel read and thawed whole for them, and an edited
  /// cel all here from that edit on. 🔬The user's line art (a .tvpp's
  /// copy, main PC, that day): 337 tiles a cel the mean, 21 MiB, where
  /// a long line crosses 12.
  final List<_KeptBytes> _heldOn = [];

  /// How many tiles are written down there — a probe: each once,
  /// however often its cel cools and is used again.
  @visibleForTesting
  int get tilesWrittenDown => _keptBytes.values.fold(
    0,
    (sum, each) => sum + each.tiles.length,
  );

  /// How many kept bytes an edit ended are held on in the room — a
  /// probe.
  @visibleForTesting
  int get keptBytesHeldOn => _heldOn.length;

  /// Link resolution (L1): every SINGLE-CEL public operation resolves its
  /// key through this first, so linked layers address ONE physical cel —
  /// "the picture exists once; the members are windows onto it". Editing
  /// through any member bumps the canonical revision, which every
  /// member's caches see (revision-based validation needs no fan-out).
  ///
  /// Invariant: because writes resolve too, NON-canonical keys never
  /// enter the maps — enumeration and persistence stay canonical-only
  /// (the .anicel saves each linked bank exactly once). Cut-scoped physical
  /// ops (rekey/translate/resize/snapshot) intentionally stay RAW: they
  /// manage canonical storage directly. A row's carry is not one of them
  /// — its keys are the rows' ([carryCels], F-413).
  BrushFrameKey Function(BrushFrameKey key) _canonicalize = _identityKey;

  static BrushFrameKey _identityKey(BrushFrameKey key) => key;

  /// Installs (or clears, with null) the canonical-key resolver — wire it
  /// to the current project's [LayerLinkRegistry.canonicalCelKey]. The
  /// resolver must be idempotent.
  void setLinkResolver(BrushFrameKey Function(BrushFrameKey key)? resolver) {
    _canonicalize = resolver ?? _identityKey;
  }

  /// The PHYSICAL cel [key] addresses — linked rows are windows onto one
  /// bank, and two different row keys can name the same pixels.
  ///
  /// Callers that walk several rows in one pass need this to avoid acting
  /// on one cel twice: a second recolour of the same bank would record the
  /// colour the first one just wrote as "the original", and undo would
  /// stop halfway.
  BrushFrameKey canonicalKeyOf(BrushFrameKey key) => _canonicalize(key);

  /// How far past the paper every picture this store keeps reaches: the
  /// project's pasteboard for the canvas's store (I-109), the whole 3x for
  /// a sheet's ink, whose panel shows no pasteboard and sets no size.
  ///
  /// 🚨ONE WALL PER STORE. Every picture that enters is put behind it
  /// ([surfaceBehindReach]) — at the hot tier's one door ([_storeHot]) and
  /// at every read of kept bytes, which carry no reach of their own — so no
  /// picture this store hands out stands at another wall, and nothing a
  /// tool writes on one can go past it. The wall moves only with every
  /// picture: [adoptPasteboardReach], or a whole store laid in at one
  /// ([restoreFromFile]).
  PasteboardReach get pasteboardReach => _pasteboardReach;
  PasteboardReach _pasteboardReach = PasteboardReach.whole;

  /// Whether the wall moved to [reach] stands closer to the paper — the
  /// only move with anything of a picture to cut ([adoptPasteboardReach]),
  /// and so with anything to work out ahead of it ([cutCelsAhead]).
  bool wallShrinksTo(PasteboardReach reach) =>
      reach.quartersPerEdge < _pasteboardReach.quartersPerEdge;

  BitmapSurface _behind(BitmapSurface surface) {
    if (surface.pasteboardReach != _pasteboardReach) {
      celsWalledHere += 1;
    }
    return surfaceBehindReach(surface, _pasteboardReach);
  }

  /// [surface] cut behind this store's wall here, on this isolate, when the
  /// wall takes anything of it ([cutBehindReach]) — counted as [_behind]
  /// counts.
  BitmapSurface? _cutHere(BitmapSurface surface) {
    if (surface.pasteboardReach != _pasteboardReach) {
      celsWalledHere += 1;
    }
    return cutBehindReach(surface, _pasteboardReach);
  }

  /// How many pictures [_behind] has put behind this store's wall here, on
  /// this isolate — none that a worker laid behind it already
  /// ([_adoptedBehind]).
  @visibleForTesting
  int celsWalledHere = 0;

  /// [laid] — a kept cel a worker laid behind [standsBehind], the wall it
  /// was asked for ([layCelInWorker]) — adopted here behind this store's
  /// wall: as it came, unless the wall moved while it was worked out. The
  /// blocks the engine stored ([onEngine]) are the tiles they became there
  /// ([laidCelSurface]).
  BitmapSurface _adoptedBehind(
    AnicelLaidCel laid,
    PasteboardReach standsBehind, {
    Map<int, BitmapTile> onEngine = const {},
  }) => _behind(
    laidCelSurface(laid, standsBehind: standsBehind, onEngine: onEngine),
  );

  /// Moves every picture's wall to [reach] (I-109) — in every tier, hot,
  /// parked and saved, one cel at a time as a resize walks them, so a
  /// project that is mostly cold never materializes whole. What lies past
  /// the new wall is cut away ([surfaceBehindReach]); a cel the cut does
  /// not touch keeps its bytes where they are.
  ///
  /// Returns the pictures the cut changed, as they were before it, each
  /// with the revision that named it — the undo's whole payload: laid back
  /// under that name once the wall is moved back ([markCelEdited]'s
  /// `backTo`), they restore every pixel, and every picture made of them
  /// answers again.
  ///
  /// What the kept cels make of it may have been worked out AHEAD
  /// ([cutCelsAhead]); this takes those answers, and lets them go
  /// whichever way it moves.
  Map<BrushFrameKey, WallCut> adoptPasteboardReach(
    PasteboardReach reach,
  ) {
    final ahead = _cutAhead;
    _cutAhead = null;
    if (reach == _pasteboardReach) {
      _dropCutAhead(ahead);
      return const {};
    }
    final shrinks = wallShrinksTo(reach);
    final from = _pasteboardReach;
    _pasteboardReach = reach;
    clearDisplayCaches();
    final cut = <BrushFrameKey, BitmapSurface>{};
    final hotAhead = ahead?.reach == reach ? ahead?.hot : null;
    for (final key in _bakedSurfaces.keys.toList()) {
      final surface = _bakedSurfaces[key]!;
      final worked = hotAhead?[key];
      // Taken only for the very picture it was worked out from: what the
      // worker cut of it, or null where it took nothing.
      final behind = identical(worked?.from, surface)
          ? worked!.made
          : _cutHere(surface);
      if (behind == null) {
        // The wall moved and not a pixel with it: the cel stays as clean as
        // it was, its very tiles.
        _storeHot(key, surface.copyWith(pasteboardReach: reach));
      } else {
        cut[key] = surface;
        storeBakedSurface(key, behind);
      }
    }
    // Kept bytes carry no reach: a wall that grows reaches them on their
    // next read, and only one that shrinks has anything of theirs to cut.
    if (shrinks) {
      cut.addAll(_cutKeptCels(reach, from: from, ahead: ahead));
    }
    _dropCutAhead(ahead);
    final named = <BrushFrameKey, WallCut>{};
    for (final MapEntry(:key, value: picture) in cut.entries) {
      final cel = _canonicalize(key);
      final revision = getOrCreateFrame(cel).sourceRevision;
      named[key] = (picture: picture, revision: revision);
      _update(cel, _markCacheDirty);
      // Named, not left: the undo gives it back ([revisionsLastLeft]).
      _leaving.remove(revision);
    }
    if (cut.isNotEmpty) {
      _announcePixels();
    }
    _announceCrossings();
    _scheduleCooling();
    return named;
  }

  /// The kept cels a wall moved [from] one reach to [reach] cuts, cut —
  /// what [ahead] worked out of them taken — each as it was, behind the
  /// wall it was kept at.
  Map<BrushFrameKey, BitmapSurface> _cutKeptCels(
    PasteboardReach reach, {
    required PasteboardReach from,
    required _CutAhead? ahead,
  }) {
    final kept = _rewriteKeptCels(
      skips: (key, ref) => _wallPasses(key, ref, reach),
      remake: cutBehind(reach),
      wasBehind: from,
      ahead: ahead?.reach == reach ? ahead?.answers : null,
      stands: (ref) => _standsBehind[ref] = reach,
    );
    for (final key in kept.keys) {
      _recordCelContent(key);
    }
    return kept;
  }

  /// What [adoptPasteboardReach] to [reach] will make of the cels, worked
  /// out AHEAD on the machine's workers ([cutCelInWorker] for a kept one,
  /// [cutHotCelInWorker] for a hot one, in [celThawTurns]) and held for it —
  /// while a wait window is up, which hears through [report] how much is
  /// done, from 0 to 1.
  ///
  /// 🗣️F-432 (유저 2026-10-21: 「페이스트 보드 배율 전환이 너무 느리고」 — a
  /// project saved and opened again, S5_BA's 127 cels): 3x → 1.5x took
  /// 3.4 s with nothing to cut and 1.5x → off 35 s, 92 cels cut — every
  /// kept cel inflated on the UI thread to see whether the wall cut it,
  /// and every one it cut compressed again there.
  ///
  /// ★Each answer is held by the REF it was worked out from — a hot cel's by
  /// its very picture — and the move takes it only for those very bytes: a
  /// cel kept anew since, drawn on or made hot, is worked out there as it
  /// always was. ⛔So an answer can go stale, and never wrong. A read or a
  /// worker that fails leaves its cel to the move the same way.
  ///
  /// 🗣️[a-pasteboard-redo-cuts-hot-cels-on-the-ui-thread]: an undo lays
  /// back hot every cel its step cut, and the redo cut them on the UI
  /// thread — 0.68 s of S5_BA's 0.7 s redo, 1.5x → off, 92 cels.
  Future<void> cutCelsAhead(
    PasteboardReach reach, {
    void Function(double done)? report,
  }) async {
    _dropCutAhead(_cutAhead);
    final answers = Map<AnicelCelFileRef, _KeptCelRewrite?>.identity();
    final hot = <BrushFrameKey, _RemadeCel>{};
    final ahead = (reach: reach, answers: answers, hot: hot);
    _cutAhead = ahead;
    if (!wallShrinksTo(reach)) {
      return;
    }
    final jobs = [
      for (final from in [_coldCels, _fileCels])
        for (final MapEntry(:key, value: ref) in from.entries)
          if (!_wallPasses(key, ref, reach)) (key: key, ref: ref),
    ];
    final hotCels = {..._bakedSurfaces};
    var done = 0;
    void counted() {
      done += 1;
      report?.call(done / (jobs.length + hotCels.length));
    }

    await Future.wait([
      for (final MapEntry(:key, value: surface) in hotCels.entries)
        _cutHotAhead(key, surface, ahead).whenComplete(counted),
      for (final job in jobs)
        celThawTurns
            .run(() => _cutKeptAhead(job.key, job.ref, ahead))
            .whenComplete(counted),
    ]);
  }

  /// HOT [key]'s [surface] cut behind [ahead]'s wall on a worker, held in
  /// [ahead] for the move to take.
  Future<void> _cutHotAhead(
    BrushFrameKey key,
    BitmapSurface surface,
    _CutAhead ahead,
  ) async {
    final worked = await _remadeOnAWorker(
      surface,
      () => cutHotCelInWorker(key, surface, ahead.reach),
    );
    if (worked != null) {
      ahead.hot[key] = worked;
    }
  }

  /// A KEPT cel's bytes — [key]'s, by [ref] — read ([_withKeptRead]) and
  /// cut behind [ahead]'s wall on workers, parked under a name of their own
  /// and held in [ahead] by the ref they were read off.
  Future<void> _cutKeptAhead(
    BrushFrameKey key,
    AnicelCelFileRef ref,
    _CutAhead ahead,
  ) async {
    try {
      await _withKeptRead<void>(key, ref, (kept) async {
        final standsBehind = _pasteboardReach;
        final cut = await remakeKeptCelInWorker(
          key,
          kept,
          cutBehind(ahead.reach),
          // ⛔Never the name the cel is parked under: these bytes are not
          // the cel's until the move takes them ([ScratchCelFiles.newPath])
          // — and the room can tell what was worked out ahead from what was
          // not.
          parkAt: ScratchCelFiles.newPath(workedOutAhead: true),
          wasBehind: standsBehind,
        );
        ahead.answers[ref] = cut == null
            ? null
            : _keptRewrite(cut.path, cut.blob, cut.was, standsBehind);
        if (!identical(_cutAhead?.answers, ahead.answers)) {
          _dropCutAhead(ahead);
        }
      });
    } on Object {
      // The move reads it again, as it always did. A throw after the park
      // leaves its bytes to the room's own ending, as a removal that fails
      // does ([ScratchFile.letGo]).
    }
  }

  /// What [cutCelsAhead] last worked out — until the next
  /// [adoptPasteboardReach] takes it or lets it go.
  _CutAhead? _cutAhead;

  /// HOT [key] as [cutCelsAhead] worked out its cut, while it is held.
  @visibleForTesting
  BitmapSurface? cutAheadOf(BrushFrameKey key) =>
      _cutAhead?.hot[_canonicalize(key)]?.made;

  /// Lets go of [ahead] — what was worked out ahead and not taken — and of
  /// the bytes it parked in the room.
  static void _dropCutAhead(_CutAhead? ahead) {
    for (final rewrite in ahead?.answers.values ?? const <Never>[]) {
      if (rewrite != null) {
        ScratchFile.letGo(rewrite.kept.filePath);
      }
    }
    ahead?.answers.clear();
    ahead?.hot.clear();
  }

  /// Whether a move of the wall to [reach] leaves [key]'s kept [ref] as it
  /// is, before a byte is read: the cel is hot, and cut by its own pass —
  /// or those very bytes stood behind [reach] when they were last read
  /// ([_standsBehind]).
  bool _wallPasses(
    BrushFrameKey key,
    AnicelCelFileRef ref,
    PasteboardReach reach,
  ) =>
      _bakedSurfaces.containsKey(key) ||
      (_standsBehind[ref]?.quartersPerEdge ?? _unknownReach) <=
          reach.quartersPerEdge;

  static final int _unknownReach = PasteboardReach.whole.quartersPerEdge + 1;

  /// The nearest wall each kept ref's picture is known to stand behind —
  /// learnt where its bytes were read for a move of the wall, so a move
  /// back and forth, an undo's redo among them, reads them once. A
  /// property of the bytes alone: a ref kept anew knows nothing.
  ///
  /// ⚠️Learnt only where the wall did not pass ([_wallPasses]), so what is
  /// learnt is always nearer than what was known.
  final Expando<PasteboardReach> _standsBehind = Expando('stands behind');

  final Map<BrushFrameKey, BrushFrameDrawingState> _frames = {};

  /// How many times a cel's revision has moved here ([sourceRevisionOf]) —
  /// an edit's new one, an undo's way back, a copy, a move to another key,
  /// a whole store laid anew — or a cel's pixels came back within its
  /// content ([readsAgainOf]): for whoever keeps what it read of the cels'
  /// revisions, and reads them again only once this moved
  /// (`FramePictures`' kept keys). Every state is put through [_put].
  ///
  /// ⛔Not [celPixelRevision]: a copy kept at its source's size gives its
  /// cel a revision and announces no pixels (`_keepCopy`), and a reader
  /// waiting on that bump would go on reading the revision it had.
  int get revisionsMoved => _revisionsMoved;
  int _revisionsMoved = 0;

  /// [state] made [key]'s — what moves [revisionsMoved] where its revision
  /// is not the one [key] had.
  void _put(BrushFrameKey key, BrushFrameDrawingState state) {
    final had = _frames[key]?.sourceRevision ?? 0;
    _frames[key] = state;
    if (state.sourceRevision != had) {
      _revisionsMoved += 1;
    }
  }

  /// R27 #13: bumps whenever a cel crosses the EMPTY ↔ has-picture line.
  ///
  /// The timeline's "no picture yet" tint reads [celHasRenderableContent],
  /// which flips on the first committed stroke — but nothing told the
  /// timeline to look again, so the tint sat there until some unrelated
  /// rebuild (switching layers) came along. Only the CROSSING bumps, so a
  /// stroke on an already-drawn cel costs nothing.
  ///
  /// 🚨It is the tint's ONLY pixel event (F-166, 2026-09-26): the per-edit
  /// signal below stopped reaching it, because it repainted every row after
  /// every stroke. So every surface this store replaces runs the detector —
  /// a way of emptying a cel that skips it leaves a block white over nothing.
  final ValueNotifier<int> celContentRevision = ValueNotifier<int>(0);

  /// The cels the last bump of [celContentRevision] announced crossed, by
  /// the keys this store keeps them under.
  ///
  /// 🚨A listener that answers for a cel by more than this store — the live
  /// stroke counts its cel as drawn before any pixel lands here
  /// (`LayerStack.celHoldsAPicture`) — has to know WHICH cels crossed, or
  /// the stroke landing reads as every block changing (pen-up-dock-tail,
  /// 2026-10-24: a first stroke's commit repainted every row of the
  /// timeline, and not one of the panel's pixels moved).
  Set<BrushFrameKey> get celsLastCrossed => _celsLastCrossed;
  Set<BrushFrameKey> _celsLastCrossed = const {};

  /// The cels crossed since the last bump — what [_announceCrossings]
  /// tells.
  final Set<BrushFrameKey> _crossing = {};

  /// Bumps on EVERY pixel edit ([markCelEdited]), crossing or not.
  ///
  /// Playback composites self-validate against a signature that folds in
  /// each cel's `sourceRevision`, so a stroke silently invalidates them —
  /// nothing raises an "invalidated" event. Cheap UI that DISPLAYS
  /// cached-ness (the rulers' green bar) therefore has no token to compare
  /// and must simply re-read after any edit; this is that signal. Keep the
  /// listeners cheap: this fires as often as the user draws.
  ///
  /// What a bump left for good is named with it ([revisionsLastLeft]) — the
  /// frames' pictures let go of what they made of it (F-569).
  final ValueNotifier<int> celPixelRevision = ValueNotifier<int>(0);

  /// The revisions the last bump of [celPixelRevision] left for good: each
  /// named one content of one cel ([_nextRevision]), which no cel holds now
  /// and no undo gives back — so a picture made of one is asked for by no
  /// key again, and a cache that kept it kept it for nothing.
  ///
  /// 🗣️F-569 (유저 2026-11-05 「메모리가 7000까지 상승」): a fill on a cel
  /// two frames show moved the picture of the frame drawn on and left the
  /// other frame's, laid again at every fill, under the revision it left —
  /// 🔬one picture of 21 MB a fill until the playback budget (6 GB on the
  /// main PC), which a Surface's GPU holds in its RAM.
  ///
  /// ⛔Not one [adoptPasteboardReach] names: its undo lays those pixels back
  /// under the revision that named them, and the frame's picture of them
  /// answers again (F-432 ④).
  Set<int> get revisionsLastLeft => _revisionsLastLeft;
  Set<int> _revisionsLastLeft = const {};

  /// The revisions left since the last bump — what [_announcePixels] tells.
  final Set<int> _leaving = {};

  /// [revision] is left for good — where it named a content: a cel nothing
  /// was put in yet has none.
  void _leave(int revision) {
    if (revision > 0) {
      _leaving.add(revision);
    }
  }

  /// One bump of [celPixelRevision], naming the revisions left since the
  /// last in [revisionsLastLeft] — held to the end of [asOneEdit].
  void _announcePixels() {
    if (_inOneEdit > 0) {
      _pixelsHeld = true;
      return;
    }
    _revisionsLastLeft = Set.unmodifiable(_leaving);
    _leaving.clear();
    celPixelRevision.value += 1;
  }

  /// [edits] — a step that lands its cels one at a time — heard as ONE
  /// edit: what each cel it writes would announce, its pixels
  /// ([celPixelRevision]) and its crossing ([celContentRevision]), is
  /// announced once when it is done, naming every revision it left and
  /// every cel it crossed. Every history step, its undo and its redo land in
  /// one (`RepositoryStepScope` ⑤). The store's own runs of cels — a canvas
  /// resize ([adoptCutCanvasSize]), a pasteboard's wall — bump once already.
  ///
  /// 🔬F-615 (S5_BA cut 352, a colour delete landing 85 cels): a pixel
  /// announcement each, every one walking every picture the frames keep
  /// (`FramePictures.letGoOfLeftRevisions`) — 310 of the landing's 722 ms.
  T asOneEdit<T>(T Function() edits) {
    _inOneEdit += 1;
    try {
      return edits();
    } finally {
      _inOneEdit -= 1;
      if (_inOneEdit == 0) {
        if (_pixelsHeld) {
          _pixelsHeld = false;
          _announcePixels();
        }
        _announceCrossings();
      }
    }
  }

  /// How deep in [asOneEdit] the store is — announcing nothing while in it.
  int _inOneEdit = 0;

  /// Whether an edit in [asOneEdit] announced its pixels.
  bool _pixelsHeld = false;

  /// Keys last seen holding a picture — the crossing detector's memory.
  final Set<BrushFrameKey> _celsWithContent = {};

  void _noteCelContent(BrushFrameKey canonicalKey) {
    _recordCelContent(canonicalKey);
    _announceCrossings();
  }

  /// Brings the detector's memory up to date for [canonicalKey], noting a
  /// crossing for the next [_announceCrossings] — a batch records each of
  /// its cels and bumps once.
  void _recordCelContent(BrushFrameKey canonicalKey) {
    // ⛔The SAME question the block draws, not a second copy of it — a
    // detector that crossed on one rule while the paint read another is how
    // the block came to disagree with the drawing in the first place.
    final has = _showsSomething(canonicalKey);
    _askAgainOnceTold(canonicalKey);
    final had = _celsWithContent.contains(canonicalKey);
    if (has == had) {
      return;
    }
    if (has) {
      _celsWithContent.add(canonicalKey);
    } else {
      _celsWithContent.remove(canonicalKey);
    }
    _crossing.add(canonicalKey);
  }

  /// [canonicalKey]'s cel asked again ([_noteCelContent]) once the tiles of
  /// it whose ink is still to be told are told ([BitmapTile.inkTold]) —
  /// drawn meanwhile, as under the pen ([BitmapSurface.showsSomethingNow]):
  /// asked as it stands then, so a cel that has moved on crosses no more.
  /// One not put after all is taken out of it first ([_takeAnewWhatWasNotPut]).
  ///
  /// 🗣️관제 2026-11-24 (card the-start-of-every-stroke-stalls-on-the-galaxy-
  /// tab ③-2): 「모름 → 아는 것으로 그리고, 답이 오면 고침」 — a crossing told
  /// then is told as every other is ([celContentRevision]).
  void _askAgainOnceTold(BrushFrameKey canonicalKey) {
    final told = [
      for (final tile
          in _bakedSurfaces[canonicalKey]?.tiles.values ??
              const <BitmapTile>[])
        ?tile.inkTold,
    ];
    if (told.isNotEmpty) {
      unawaited(
        Future.wait(told).then((_) {
          _takeAnewWhatWasNotPut(canonicalKey);
          _noteCelContent(canonicalKey);
        }),
      );
    }
  }

  /// Every tile of [key]'s cel the engine did not put, and made again since
  /// ([EngineTileLedger.notPut]), in another tile's place: the same pixels,
  /// held by a tile no frame has drawn — what was drawn of the one it stands
  /// for shows what its slot held before it.
  ///
  /// 🚨STORED AS AN EDIT'S IS ([storeBakedSurface]): a save or a park that
  /// read the cel meanwhile read that slot. AND ITS REVISION MOVES
  /// ([_changedWithNoEdit]): a picture made of it is kept under it.
  void _takeAnewWhatWasNotPut(BrushFrameKey key) {
    final surface = _bakedSurfaces[key];
    if (surface == null) {
      return;
    }
    final anew = [
      for (final MapEntry(key: coord, value: tile) in surface.tiles.entries)
        if (EngineTileLedger.wasNotPut(tile))
          (
            coord: coord,
            tile: BitmapTile(size: tile.size, pixels: tile.pixels),
          ),
    ];
    if (anew.isEmpty) {
      return;
    }
    storeBakedSurface(key, surface.putMaterializedTiles(anew));
    _changedWithNoEdit(key);
  }

  /// One bump of [celContentRevision] for every cel crossed since the last
  /// — none when nothing did — naming them in [celsLastCrossed]; held to
  /// the end of [asOneEdit].
  void _announceCrossings() {
    if (_crossing.isEmpty || _inOneEdit > 0) {
      return;
    }
    _celsLastCrossed = Set.unmodifiable(_crossing);
    _crossing.clear();
    celContentRevision.value += 1;
  }

  /// Records every cel's content anew as the app lets go of an engine whose
  /// device is gone — told by the session's caches (`RenderCaches`), for
  /// each of its cel stores.
  ///
  /// 🚨A DEVICE GONE EMPTIES CELS NO EDIT DID. A tile whose only copy was
  /// there reads as the picture it landed on (`EngineTileLedger`), and
  /// what its maker said of its ink was said of the pixels that went
  /// ([BitmapTile.forgetInk]): a cel that held nothing but what landed
  /// since the last copy came here is empty now, and one cleared since may
  /// be drawn again. Its crossing is told as every other is
  /// ([celContentRevision]) — the block's tint, a frame's key
  /// (`FramePictures`). ↩️Told by none till 2026-11-16: a frame's key was
  /// kept over a row its cel no longer drew
  /// (the_rig_is_wired_the_moment_the_session_is_test.dart).
  ///
  /// ⚠️EVERY CEL, not only one holding such a tile: a read between the loss
  /// and this has laid some already, telling no crossing.
  void recordWhatWentWithTheDevice() {
    for (final surface in _bakedSurfaces.values) {
      for (final tile in surface.tiles.values) {
        if (tile.isOnlyOnEngine) {
          tile.forgetInk();
        }
      }
    }
    for (final key in _bakedSurfaces.keys) {
      _recordCelContent(key);
    }
    _announceCrossings();
  }

  /// Derived preview caches. NOT byte-budgeted (R19 P3a): every donated or
  /// baked-seeded entry ALIASES the cel's [_bakedSurfaces] truth (the same
  /// immutable surface object), so evicting one freed nothing — the old
  /// budget/LRU/protected-cut machinery (R13/R16-⑤) only ever caused
  /// rebuild storms. Replay-built entries (legacy this-session command
  /// cels) are superseded by donations on the next edit.
  final Map<BrushFrameKey, BrushFrameDisplayCache> _displayCaches = {};

  BrushFrameDrawingState getOrCreateFrame(BrushFrameKey key) =>
      _stateOf(_canonicalize(key));

  /// The state kept under [key] itself.
  BrushFrameDrawingState _stateOf(BrushFrameKey key) =>
      _frames.putIfAbsent(key, () => BrushFrameDrawingState(key: key));

  /// The revision [_nextRevision] gave last.
  int _lastRevision = 0;

  /// 🚨A REVISION NO CEL OF THIS STORE HAS HELD — every content a cel
  /// takes is given one: a frame's picture is kept under its cels'
  /// revisions (`FramePictureKey`), and a cel that came back to a revision
  /// it once had at other pixels was shown the picture of those. A cel
  /// carried onto a row's key took the revision it had where it came from
  /// — the same number the cel it replaced had been drawn at, and the
  /// screen showed the cel that was gone (F-313 again, under the frame's
  /// one picture: one-picture-per-frame ②-5b-1, 2026-10-25). ↩️Each cel
  /// counted its own, until then.
  ///
  /// 🚨THE CELS A FILE GIVES ARE NO EXCEPTION ([_restoreAll]). ↩️They were
  /// all seeded at one revision until 2027-01-02, so a row that came to show
  /// another of them under the same ids — a cut parted from another, drawn
  /// on, saved and opened, then linked with it again — kept its frames'
  /// keys, and the canvas and a run showed the picture that was gone
  /// (`a_cut_linked_again_after_opening_asks_for_its_pictures_test`). And
  /// what the first edit of such a cel left was named by none: its frames'
  /// pictures stayed till the playback budget (F-569).
  int _nextRevision() => _lastRevision += 1;

  /// A MOVIE cel exists before anything decodes it — its held cel is on the
  /// timeline, and a movie always has a picture — so its state is made on
  /// first ask ([installMovieCel] moves it on).
  BrushFrameDrawingState? frameOrNull(BrushFrameKey key) {
    final canonical = _canonicalize(key);
    return _frames[canonical] ??
        (movieCelOf(canonical.pictureId.cel) == null
            ? null
            : getOrCreateFrame(canonical));
  }

  /// The revision [key]'s cel stands at — what a composite signature reads
  /// it by; 0 for a cel the store has never held.
  ///
  /// ↩️The export renderer and the playback's frame pictures each read it
  /// for themselves; the merge (I-78) was the third.
  int sourceRevisionOf(BrushFrameKey key) =>
      frameOrNull(key)?.sourceRevision ?? 0;

  BrushFrameDisplayCache? displayCacheOrNull(BrushFrameKey key) =>
      _displayCaches[_canonicalize(key)];

  bool hasValidDisplayCache(BrushFrameKey key) =>
      displayCacheOrNull(key)?.isValid ?? false;

  BitmapSurface? validPreviewSurfaceOrNull(BrushFrameKey key) {
    final cache = displayCacheOrNull(key);
    return cache != null && cache.isValid ? cache.previewSurface : null;
  }

  void _putDisplayCache(BrushFrameKey key, BrushFrameDisplayCache cache) {
    _displayCaches[key] = cache;
  }

  // --- Movie cels -------------------------------------------------------
  //
  // A movie kept as a reference is decoded when it is shown (08-31 「굽지
  // 않고 재생할 때 디코드」). Its pictures live HERE, beside the tiers and
  // never in them: they are not the project's — nothing saves them, nothing
  // marks them edited, no display cache is banked for them — and a picture
  // let go of is decoded again.

  /// Decoded movie pictures by cel key, least recently used first.
  /// Positions that show one movie frame hold the SAME surface.
  ///
  /// 🚨BOUNDED IN BYTES, BY THE HOT TIER'S OWN BUDGET — the law the viewer's
  /// rasters were brought under (「a count is not a bound」): one
  /// full-canvas picture is megabytes, so no number of them is a limit on
  /// anything. They take only the room the DRAWINGS leave, and they give way
  /// first: a decode is the cheapest thing here to redo, while a drawing
  /// that cools pays an encode — so a movie never pushes a drawing out.
  final Map<BrushFrameKey, BitmapSurface> _movieCels = {};

  /// How many keys hold each distinct picture: a picture two positions
  /// share is paid for once.
  final Map<BitmapSurface, int> _movieCelHolders = Map.identity();

  int _movieCelBytes = 0;

  /// The movie cels whose picture cannot be had, each with why
  /// ([refuseMovieCel]).
  final Map<BrushFrameKey, CelReadMiss> _movieCelsRefused = {};

  /// What the decoded movie pictures hold right now.
  int get movieCelBytes => _movieCelBytes;

  /// Whether [key]'s movie picture is decoded, at [canvasSize].
  bool hasMovieCel(BrushFrameKey key, CanvasSize canvasSize) =>
      _movieCels[_canonicalize(key)]?.canvasSize == canvasSize;

  /// Installs [surface] as [key]'s movie picture. The cel's revision moves,
  /// so every cache keyed on it — the composite, the layer image, the
  /// canvas — lets go of what it made without the picture, and the pixel
  /// signal wakes the surfaces that draw. The same picture again moves
  /// nothing.
  void installMovieCel(BrushFrameKey key, BitmapSurface surface) {
    key = _canonicalize(key);
    if (_holdMovieCel(key, surface)) {
      _changedWithNoEdit(key);
    }
  }

  /// Puts [surface] back as [key]'s movie picture: the one its revision is
  /// of, let go of ([_fitMovieCels], memory pressure) and decoded again.
  /// The revision stays, so what was made with the picture stands — as a
  /// file that comes back changes no content, only what could not be read
  /// meanwhile is asked again ([readsAgainOf]) — and the pixel signal wakes
  /// whoever drew without it.
  ///
  /// 🐞↩️Until 12-19 a picture decoded again was installed as a new one
  /// (card a-movie-row-plays-slower-after-twenty-seconds-on-the-galaxy-tab):
  /// in a loop longer than the pictures the budget holds, the playhead's
  /// frame decoded its cel again and its picture, made seconds ahead, was
  /// of a revision left — every frame was made a second time right under
  /// the playhead. 🔬Galaxy Tab S9 Ultra, one 1920×1080 movie row of 240
  /// frames: 52 pictures made a second for 24 shown, the run at 7–18 fps.
  void putBackMovieCel(BrushFrameKey key, BitmapSurface surface) {
    key = _canonicalize(key);
    if (_holdMovieCel(key, surface)) {
      _readAnew(key);
      _announcePixels();
    }
  }

  /// Holds [surface] as [key]'s movie picture, the newest, and lets the
  /// oldest go till they fit. False where [key] holds it already.
  bool _holdMovieCel(BrushFrameKey key, BitmapSurface surface) {
    if (identical(_movieCels[key], surface)) {
      return false;
    }
    _movieCelsRefused.remove(key);
    _releaseMovieCel(key);
    _movieCels[key] = surface;
    final holders = _movieCelHolders[surface] ?? 0;
    if (holders == 0) {
      _movieCelBytes += _residentBytes(surface);
    }
    _movieCelHolders[surface] = holders + 1;
    _fitMovieCels();
    return true;
  }

  /// Lets go of [key]'s movie picture, or of what was said of one that
  /// cannot be had ([refuseMovieCel]), because it is no longer the row's —
  /// its movie is past the allowance, or the row names another — where
  /// [installMovieCel] put one. The revision moves as an install moves it,
  /// so nothing made with the picture stays shown; a key with neither moves
  /// nothing.
  ///
  /// ⛔Not the budget's letting go ([_fitMovieCels]), which keeps the
  /// revision because what was drawn with the picture is still right.
  void forgetMovieCel(BrushFrameKey key) => _standWithNoMovieCel(key, null);

  /// [key]'s movie picture cannot be had, for [why]: its movie is not where
  /// the row names it ([CelReadMiss.gone]), or is there and this device
  /// does not read it ([CelReadMiss.busy]) — the movie or that one frame of
  /// it. A read of it is refused so ([unreadNow]), as one of a cel's kept
  /// bytes that would not read is, till a picture is put there
  /// ([installMovieCel]) or the row shows none of it ([forgetMovieCel]).
  ///
  /// ↩️Till 2026-12-20 it was let go of as a picture that is no longer the
  /// row's: the canvas showed white paper and an export wrote it, neither
  /// saying a word (card a-placed-movie-that-does-not-open-leaves-a-blank-
  /// without-a-word).
  void refuseMovieCel(BrushFrameKey key, CelReadMiss why) =>
      _standWithNoMovieCel(key, why);

  /// [key] has no movie picture from now on: for [why] it cannot be had, or
  /// null where it is no longer the row's.
  void _standWithNoMovieCel(BrushFrameKey key, CelReadMiss? why) {
    key = _canonicalize(key);
    if (_movieCelsRefused[key] == why && !_movieCels.containsKey(key)) {
      return;
    }
    if (why == null) {
      _movieCelsRefused.remove(key);
    } else {
      _movieCelsRefused[key] = why;
    }
    _releaseMovieCel(key);
    _changedWithNoEdit(key);
  }

  /// What [key]'s cel shows changed, and no edit of it did that — its movie
  /// picture, a tile made again: its caches go and its revision moves.
  void _changedWithNoEdit(BrushFrameKey key) {
    _displayCaches.remove(key);
    final state = getOrCreateFrame(key);
    _leave(state.sourceRevision);
    _put(key, state.copyWith(sourceRevision: _nextRevision()));
    _announcePixels();
  }

  /// Lets the least recently used movie pictures go until they and the hot
  /// drawings fit the hot budget together — always keeping the newest, the
  /// one about to be drawn. A picture let go of keeps its revision: nothing
  /// drawn with it is wrong, and the next ask decodes it again and puts it
  /// back ([putBackMovieCel]).
  ///
  /// ⛔Not the shared LRU (board every-bounded-cache-is-one-lru — decided
  /// on storyboard-thumbnails-let-go-by-the-one-order, 2026-10-16): a
  /// picture two keys share is paid for once, so letting a key go frees
  /// nothing until the picture's last holder goes, and the sum is read
  /// again each turn — where the shared one fixes an entry's cost as it
  /// goes in. A third cache of this shape is when to share one.
  void _fitMovieCels() {
    while (_hotWeights.bytes + _movieCelBytes > hotCelByteBudget &&
        _movieCels.length > 1) {
      _releaseMovieCel(_movieCels.keys.first);
    }
  }

  void _releaseMovieCel(BrushFrameKey key) {
    final surface = _movieCels.remove(key);
    if (surface == null) {
      return;
    }
    final holders = _movieCelHolders[surface]! - 1;
    if (holders > 0) {
      _movieCelHolders[surface] = holders;
      return;
    }
    _movieCelHolders.remove(surface);
    _movieCelBytes -= _residentBytes(surface);
  }

  void _dropMovieCels() {
    _movieCels.clear();
    _movieCelsRefused.clear();
    _movieCelHolders.clear();
    _movieCelBytes = 0;
  }

  /// What [surface] holds in RAM — ONE measure for the hot drawings
  /// ([HotCelWeights], which asks the same of each) and the movie
  /// pictures, because the two are paid from one budget. The plates of
  /// the texts a picture carries are tiles like its own, and counted; a tile
  /// of one colour holds no block of its own, and weighs nothing
  /// (`BitmapTile.ownBytes`).
  static int _residentBytes(BitmapSurface surface) => surface.keptTileBytes;

  /// Drops every derived display cache, e.g. after a canvas resize makes the
  /// cached preview surfaces the wrong size. Source paint commands are kept.
  void clearDisplayCaches() {
    _displayCaches.clear();
  }

  // -------------------------------------------------------------------
  // Baked raster truth (R19 bake-only / R20-A1 / R22-C three-tier).
  //
  // A cel's picture IS its baked tile raster. The truth lives in THREE
  // forms, sized for 400-cut TV / 1500-cut theatrical projects.
  //
  //  - HOT: a BitmapSurface, insertion-ordered as an LRU (access
  //    re-inserts). Byte-budgeted by [hotCelByteBudget].
  //  - COLD-PARKED: one file per cel in the run's 이사대기 room, holding
  //    the cel encoded + COMPRESSED — the SAME bytes the .anicel archive
  //    stores. zstd unless the engine refuses, deflate as the floor, and
  //    the blob's codec byte says which (see [compressAnicelPayload] — ONE
  //    place decides). Over-budget hot cels cool here in a background
  //    isolate.
  //
  //    🪦**IT WAS A RAM TIER, AND「unsaved cels never leave RAM」WAS THE
  //    RULE.** That is what capped a session: a project big enough to
  //    exceed the hot budget carried its overflow in memory, because the
  //    archive did not hold those bytes and there was nowhere else to put
  //    them. There is now — the room whose contents a CRASH LEAVES
  //    STANDING, which is the only kind of place unsaved pixels may go.
  //    ⛔The failure mode is new and it is the one to respect: a map put
  //    cannot fail and a file write can, so a cel that will not park stays
  //    HOT and a parked cel that will not read is「unavailable」, never
  //    「empty」.
  //  - COLD-FILE: {the .anicel itself, offset, length} — cels whose bytes
  //    are ALREADY in the saved project file drop their RAM entirely
  //    after a save; opens land every cel here (near-zero RAM).
  //
  // A file ref means "the saved file holds this cel's exact current
  // bytes" — it SURVIVES a clean promotion to hot (so cooling a clean
  // cel is a free drop and incremental saves skip it) and dies on any
  // pixel edit, which also marks the cel dirty. Hot/cold-RAM remain
  // mutually exclusive. Truth is never evicted — the tier is
  // representation, not existence. Undo snapshots hold their own
  // surface references, budgeted separately (HistoryManager.byteBudget)
  // — and they share THESE tile objects wherever an edit did not reach,
  // which is why an undo entry's weight is only the tiles the live
  // surface no longer holds (`BitmapSurface.keptTilesNotSharedWith`).
  //
  // ⚠️AND THEY TIER TOO NOW, into the OTHER room. `fdd328ba` wrote the
  // line above when RAM was the only place an undo payload could be, so
  // 「budgeted separately」 meant 「deleted separately」. It parks
  // separately as well (see `UndoSurfaceSnapshot`), in 휘발성 rather than
  // this tier's 이사대기 — a cooled cel is unsaved work waiting to move
  // INTO the project file and must survive a crash, an undo payload dies
  // with its run. One room for both would let a save's own deletion take
  // the history down with it, and it would not look like a bug: the save
  // succeeds, the file is intact, and only Ctrl+Z shows what went.
  //
  // 🪦**THE 「NO TEMP FILES」 HALF OF THIS IS RETRACTED; THE OTHER HALF IS
  // NOT.** `fdd328ba` (#493) deleted the R20-A2 spill machinery citing a
  // user rule with TWO reasons — 「**no temp files, no drive-sync
  // pollution**」 — and only the first is being taken back (유저
  // 2026-09-07, who asked for an app-container room with three kinds of
  // tenant). ⛔The second stands, and it is now the reason that room is in
  // the app container: scratch written BESIDE a `.anicel` lands in the
  // user's Drive or Dropbox folder and gets uploaded, byte for byte, every
  // time. See [SessionScratch].

  final Map<BrushFrameKey, BitmapSurface> _bakedSurfaces = {};

  final Map<BrushFrameKey, AnicelCelFileRef> _coldCels = {};
  final Map<BrushFrameKey, AnicelCelFileRef> _fileCels = {};

  /// What each hot cel weighs, and all of them ([HotCelWeights]): weighed
  /// where a cel enters [_bakedSurfaces], let go where it leaves.
  ///
  /// ⚠️The cooling is asked where a cel is stored or thawed
  /// ([_scheduleCooling]) and by nothing else: bytes that come to a hot
  /// cel's tiles with no store — the copies of what just landed, once the
  /// hand rests — may stand past the budget till the next of those. A
  /// stroke's own are seldom past it: the tiles it lands on leave the cel
  /// as its tiles enter.
  final HotCelWeights _hotWeights = HotCelWeights();
  int _coldBytes = 0;

  /// Cels edited since the last successful save (donations, removals,
  /// moves and rewrites — not mere promotions) — exactly the set an
  /// incremental save must write — each with the tick of its last edit.
  ///
  /// The tick answers the one question the set cannot: "was this cel
  /// edited AFTER the save snapshot was taken?" The marks survive the
  /// whole save, so at adoption time a key that was dirty when the
  /// snapshot was captured and a key that went dirty DURING the save look
  /// identical without it — and treating them the same is how an in-flight
  /// stroke used to vanish: adoption re-installed the pre-edit file ref,
  /// the wholesale clear() wiped the mark, and cooling then "free-dropped"
  /// the only copy of the new pixels. Marks are removed when their edit is
  /// adopted into a save, so the map holds only unsaved work.
  ///
  /// 🚨ONE MAP, ONE WAY IN ([_markDirty]). The mark and its tick were two
  /// fields, and five of the eight places that marked a cel set only the
  /// mark — a resize, an anchored resize, a kept cel's rewrite, a cel
  /// moved to another frame, a cel an undo laid back where it had been
  /// emptied. Each, landing while a save ran, was adopted as the save's
  /// own: the cel went clean on the bytes from before (card
  /// a-resize-during-a-save-can-lose-the-resize, 2026-10-21). A mark
  /// without its tick cannot be written now.
  final Map<BrushFrameKey, int> _dirtySinceSave = {};
  int _editTick = 0;

  /// [key] edited now — dirty, at a tick no earlier edit carries.
  void _markDirty(BrushFrameKey key) => _dirtySinceSave[key] = ++_editTick;

  /// The file ref each cel a rehome took away ([_rehome]) held while it
  /// was clean: the saved file's entry of that cel, under its own name —
  /// a clean cel's ref is one a save or an open took for it. One that
  /// comes back to its cel is that cel as the file holds it
  /// ([_markDirtyUnlessHome]).
  ///
  /// 🔬Three cuts of S5_BA duplicated, the three copies deleted and both
  /// undone (keep-every-save-light-and-every-file-small, 2026-12-13): the
  /// delete re-keyed the cels of two linked cuts away and the undo back,
  /// each to the ref it had left with — and 124 cels stayed dirty for it.
  /// The save rewrote them, and wrote the 61 copies undone that kept their
  /// bytes (a copy keeps its source's bytes till drawn on, and no clean
  /// ref held those any more): the file 199.6 → 246.4 MB.
  ///
  /// ⚠️Till the next save begins ([bakedSnapshotForSave]): a cel that came
  /// home while a save ran may come home to an entry that save took out
  /// of the file, and to bytes its push-down wrote over.
  final Map<BrushFrameKey, AnicelCelFileRef> _homes = {};

  /// [key]'s ref taken for its home ([_homes]) where it is clean.
  void _rememberHome(BrushFrameKey key) {
    final ref = _fileCels[key];
    if (ref != null && !_dirtySinceSave.containsKey(key)) {
      _homes[key] = ref;
    }
  }

  /// [key] dirty ([_markDirty]) — or clean again where it holds the very
  /// ref it left home with ([_homes]).
  void _markDirtyUnlessHome(BrushFrameKey key) {
    final home = _homes[key];
    if (home != null && identical(_fileCels[key], home)) {
      _homes.remove(key);
      _dirtySinceSave.remove(key);
      return;
    }
    _markDirty(key);
  }

  final KeysAsSaved _keysAsSaved = KeysAsSaved();

  /// The key the project file has [key]'s cel by, where it has it at all:
  /// another than its own where it was moved since ([KeysAsSaved]).
  BrushFrameKey keyAsSavedOf(BrushFrameKey key) =>
      _keysAsSaved.of(_canonicalize(key));

  Set<BrushFrameKey> get dirtyCelKeysSinceSave =>
      Set.unmodifiable(_dirtySinceSave.keys);

  /// Hot-tier byte budget. Cels beyond it cool (encode + compress) in LRU
  /// order in a background isolate. Test-settable; the session seeds it
  /// with [deviceScaledHotCelBudget] at construction (유저 확정
  /// 2026-08-16: RAM 비례 + 메모리 압박 반응 — a 3GB tablet was being
  /// asked to hold a desktop's 1.5GB of hot cels).
  int get hotCelByteBudget => _hotBudget.bytes;
  set hotCelByteBudget(int value) => _hotBudget.bytes = value;

  /// Cools what the budget no longer holds — asked when a budget MOVES (a
  /// new allowance, a project tab sent behind, I-7) rather than left for
  /// the next cel to arrive, which a tab behind the one on screen never
  /// gets. The budget write itself stays a write: the memory warning is
  /// its own kick ([respondToMemoryPressure]).
  void coolToBudget() => _scheduleCooling();

  /// The least a memory warning leaves the hot tier — and the least the
  /// memory tab's allowance may scale it to ([CacheBudgets.floors]).
  static const int hotCelFloorBytes = 256 * 1024 * 1024;

  /// Halving, floored at 256MB so the working set never thrashes. The
  /// lowers-only guard lives in [MemoryPressureBudget] — it was written
  /// out longhand here, again in `HistoryManager`, and would have been a
  /// third time in the viewer.
  final MemoryPressureBudget _hotBudget = MemoryPressureBudget.halving(
    normal: 1536 * 1024 * 1024,
    floor: hotCelFloorBytes,
  );

  /// The OS said memory is tight (`didHaveMemoryPressure`): halve the
  /// budget — floored so the working set never thrashes — and cool NOW.
  /// Lowering the budget loses nothing: over-budget cels encode to the
  /// cold tier, and dirty cels never leave RAM by design.
  void respondToMemoryPressure() {
    // Decoded movie pictures are the cheapest thing here to give back: a
    // frame shown again is decoded again.
    _dropMovieCels();
    _hotBudget.respondToMemoryPressure();
    // Cool even when the budget did not move: a warning arriving while
    // the hot tier is already over an ALREADY-low budget is exactly when
    // cooling matters most.
    _scheduleCooling();
    // ⛔NOT PARKED — RECLAIMED. What an open tool holds is a VIEW now (an
    // open move session's holed cel), and a view can be rebuilt from the
    // picture it was derived from. Parking it would encode bytes to disk
    // that the very next paint needs back, and a painter reaching for a
    // parked surface is the blank frame 유저 forbade outright for this
    // round: 「조작 전/중/후가 빈 프레임 존재안하고 눈에 보이는 결과가
    // 달라지지 않는건 절대조건」.
    //
    // 🚨★★★**A COPY OF THE LIST, AND `.values` WAS A CRASH** — kept from
    // the parking pass this replaced, because the hazard is the same one:
    // reclaiming can end a session, and `Map.values` is a LIVE view, so a
    // loop standing on it died with a ConcurrentModificationError inside a
    // future nobody awaits (press Enter during a memory warning; the OS
    // sends them in bursts).
    for (final view in _reclaimableViews.values.toList()) {
      view.reclaim();
    }
  }

  /// Pictures a TOOL has DERIVED and is holding while it works — the cel
  /// with the hole an open move session shows, and nothing else today.
  ///
  /// 🚨★★★**THE SAME BYTES WERE DISCIPLINED ON ONE SIDE OF A CONFIRM AND
  /// NOT THE OTHER**, and that half of 유저 확정 2026-09-08
  /// (`undo-41-hole-scope` = ①) SURVIVES the 09-17 reversal of the other
  /// half. The moment a confirm turns a move into a history entry its
  /// pixels are budgeted and parkable ([UndoSurfacePair]); while the box is
  /// open they were a plain Map field in a widget's State, with no budget,
  /// no cap and no spill — so a user who had NOT confirmed was held to less
  /// discipline than one who had. Measured on a 2340×1654 cel: a
  /// whole-picture Ctrl+T pins 17.5 MiB, and the image cache keys on these
  /// very tile objects, so up to 17.5 MiB of GPU textures ride along.
  ///
  /// ↩️**What changed on 09-17 is WHICH bytes and HOW they come back.** The
  /// session used to hold a pre-lift SNAPSHOT — the picture as it was
  /// before an erase that had already been committed — and a snapshot can
  /// only be given back by parking it to disk, because losing it loses the
  /// user's pixels. A session holds a DERIVED surface now (the cel plus the
  /// erase, computed and never written), and a derivation cannot be lost:
  /// dropping it costs one recompute on the next paint. So the discipline
  /// is the same and the recovery is cheaper and safer — no isolate, no
  /// encode, no file, and nothing that can refuse to come back.
  ///
  /// 🔬**The 09-08 research still stands** and is why this is not a claim
  /// about pro tools being non-destructive: Krita clears the source device
  /// the moment the box opens, and the lifted content becomes a
  /// `KisPaintDevice` — a document device like any other — so its tile
  /// swapper spills it under pressure and the transform tool contains no
  /// memory-pressure code at all. OpenToonz holds raw rasters on a global
  /// tool object, outside the image cache, where a floating selection
  /// outlives pressure while cold cels and undo entries die first.
  ///
  /// ⛔The TOOL still owns the lifetime — it mints the token and releases
  /// it on confirm, revert or landing. This owns only the DISCIPLINE.
  ///
  /// Any object is a token: a lift's count, or a holder that is one view
  /// itself (the colour edit list's preview, I-164).
  final Map<Object, ({int Function() bytes, void Function() reclaim})>
  _reclaimableViews = {};

  /// Holds [token]'s derived view under the store's discipline: [bytes]
  /// says what it is worth right now, [reclaim] gives it back.
  ///
  /// ⚠️[reclaim] must leave the holder able to rebuild — it is called on a
  /// memory warning, not at the end of the session.
  void holdReclaimableView(
    Object token, {
    required int Function() bytes,
    required void Function() reclaim,
  }) {
    _reclaimableViews[token] = (bytes: bytes, reclaim: reclaim);
  }

  void releaseReclaimableView(Object token) {
    _reclaimableViews.remove(token);
  }

  /// How many derived views a tool is holding (diagnostics/tests).
  ///
  /// 🚨★★★**COUNT, NOT BYTES — and it exists because the bytes could not
  /// answer.** [reclaimableViewBytes] asks what a view is WORTH, and an
  /// open move session is worth 0: its holed surface shares every tile it
  /// did not hole. 🧪Measured in F-164 while trying to pin exactly this —
  /// a session that never closed reported zero bytes and looked like no
  /// session at all.
  ///
  /// A view that is still held is a tool that still thinks it is mid-edit,
  /// whatever it weighs, and that is what a test about lifetimes means.
  int get reclaimableViewCount => _reclaimableViews.length;

  /// Bytes a tool's derived views are holding right now
  /// (diagnostics/tests) — zero once they have been reclaimed.
  int get reclaimableViewBytes =>
      _reclaimableViews.values.fold(0, (sum, view) => sum + view.bytes());

  /// Bytes currently resident in the hot tier (diagnostics/tests).
  int get hotBakedBytes => _hotWeights.bytes;

  /// Bytes PARKED in the run's 이사대기 room (diagnostics/tests): every
  /// park's, a hot cel's too ([isCelParked]).
  int get coldBakedBytes => _coldBytes;

  /// Keys of the COLD cels (diagnostics/tests): [isCelCold].
  Iterable<BrushFrameKey> get coldCelKeys => _coldCels.keys.where(isCelCold);

  /// Keys currently backed by the saved project file (diagnostics/tests).
  Iterable<BrushFrameKey> get fileCelKeys => _fileCels.keys;

  /// Whether [key] is COLD: parked in the room, and not hot.
  ///
  /// ↩️It read the park alone till 2026-11-21, when a park was a cel that
  /// was not hot. A parked cel made hot keeps its park since (card
  /// cel-originals-are-held-twice-in-ram-and-on-the-gpu, Q6 —
  /// [_keepThawed]), so 「parked」 and 「not here」 are two questions, and
  /// [isCelParked] answers the first.
  bool isCelCold(BrushFrameKey key) =>
      _coldCels.containsKey(key) && !_bakedSurfaces.containsKey(key);

  /// Whether [key] has a park in the room, hot or not — a probe.
  @visibleForTesting
  bool isCelParked(BrushFrameKey key) => _coldCels.containsKey(key);

  bool isCelFileBacked(BrushFrameKey key) => _fileCels.containsKey(key);

  /// The cel's baked raster truth, or null for a never-drawn cel. A cold
  /// cel materializes (inflate + decode) and promotes to hot right here;
  /// a file-backed cel reads its bytes from the saved .anicel first — this
  /// is the ONE seam every pixel consumer goes through.
  ///
  /// [read] says what the read is for ([CelRead]): a [CelRead.look] gets
  /// the same pixels and leaves the store as it found it.
  BitmapSurface? bakedSurfaceOrNull(
    BrushFrameKey key, {
    CelRead read = CelRead.use,
  }) => _baked(key, read, _keptPictureOrNull);

  /// [bakedSurfaceOrNull] for a reader whose read is written back as the
  /// cel — an edit seeded of it, an undo's picture of it before — or goes
  /// out with it: null only where the cel holds no picture. One kept whose
  /// bytes would not read this moment ([_takeKept]) throws
  /// [CelUnreadableNow], why told — never an answer of none, which such a
  /// reader writes over the picture.
  BitmapSurface? bakedSurfaceOrNone(
    BrushFrameKey key, {
    CelRead read = CelRead.use,
  }) => _baked(key, read, _keptPicture);

  /// [key]'s picture for a copy, by value ([bakedSurfaceOrNone]) — 🚨THE ONE
  /// DOOR A PICTURE GOES OUT OF ITS PROJECT BY: the clipboard is the app's,
  /// and whatever another project has of this one, its undo too, was pasted
  /// from there. Its tiles are told ([BitmapTile.isCopied]): theirs are the
  /// bytes this store holds on past itself ([_letGoOfEveryCel]).
  CopiedPicture? pictureForACopy(BrushFrameKey key) {
    final surface = bakedSurfaceOrNone(key);
    if (surface == null) {
      return null;
    }
    for (final tile in surface.tiles.values) {
      tile.isCopied = true;
    }
    return (surface: surface, notAsSaved: isNotAsSaved(key));
  }

  /// [key]'s picture as [read] asks for it, its kept bytes read by [kept]
  /// where it is not in hand.
  BitmapSurface? _baked(
    BrushFrameKey key,
    CelRead read,
    BitmapSurface? Function(BrushFrameKey) kept,
  ) {
    key = _canonicalize(key);
    final hot = _bakedSurfaces[key];
    if (hot != null) {
      if (read == CelRead.use) {
        // LRU touch.
        _bakedSurfaces
          ..remove(key)
          ..[key] = hot;
      }
      return hot;
    }
    final inHand = switch (read) {
      CelRead.use => _usedAsInHand(key),
      // ⛔Not a shell: one read with no door before it is read on the
      // CPU by who asked — a sheet's ink for a file, a row's cels moved
      // — and a shell's tile holds no byte here ([lookAhead] hands
      // one to a frame, which lays it). ⚠️What a look holds is one
      // where the engine stored its thaw ([_layThawedAsAShell]), and
      // is handed so: its tiles read back from their slots — no
      // measure says what that costs such a reader.
      CelRead.look => _lookedInHand(key),
    };
    if (inHand != null) {
      return inHand;
    }
    final surface = kept(key);
    if (surface == null) {
      return null;
    }
    switch (read) {
      case CelRead.use:
        _keepThawed(key, surface);
      case CelRead.look:
        _lookedOf[_kept(key)!.ref] = WeakReference(surface);
    }
    return surface;
  }

  /// What a use of [key] takes in place of a thaw: the shell the looks
  /// let go of ([_usedAsItsShell]), else what a look holds
  /// ([_usedAsLooked]) — the shell first, which the engine holds whole
  /// and no byte here weighs. A look asks no tile's ink box, which a use's
  /// transform will: the engine is asked it here, ahead
  /// ([CelShells.tellInkOf]).
  BitmapSurface? _usedAsInHand(BrushFrameKey key) {
    final taken = _usedAsItsShell(key) ?? _usedAsLooked(key);
    if (taken != null) {
      _celShells.tellInkOf(taken);
    }
    return taken;
  }

  /// 🚨A USE OF A KEPT CEL A LOOK HAS IN HAND TAKES WHAT THE LOOK WAS
  /// HANDED ([_lookedOf]) — hot from here on as that surface, its bytes
  /// here as a thaw's are, nothing read and nothing thawed again; null
  /// where no look holds what its kept bytes are now.
  ///
  /// ONE THAW OF A CEL'S KEPT BYTES, WHOEVER ASKS FIRST. A look waits
  /// for the use thawing it and is handed a hot cel as it is
  /// ([lookAhead], 저장 2026-11-15); a use waits for the look thawing
  /// it ([thawAhead]) and takes what a look holds, here; a look is
  /// handed what another holds ([_lookedInHand]). The other half of
  /// [_usedAsItsShell], which takes what the looks LET GO.
  ///
  /// 🔢브러시/렌더링's (2026-11-20, card
  /// the-first-stroke-after-a-file-opens-comes-late — no rule of the
  /// user's; the nearest is F-610-Q2, 「같은 타일은 한 벌만」). ↩️Till
  /// then a use thawed its own whatever a look held. A frame stood on
  /// as its file opens is looked at by the band's walk and used by the
  /// canvas at once; the walk drew every frame after from the tiles
  /// it had read first (`CelLooks` reads a cel held from the frame
  /// before no more), and the cel's own never came to the engine till
  /// a screen laid the rows live — at the first stroke. 🔬Main PC,
  /// S5_BA cut 352 with every eye on, opened from its file, no window
  /// (five runs, with [_usedAsItsShell] and without): of the 2,380
  /// tiles of the 55 cels hot there, 182 to 1,866 had a slot once the
  /// band was full, and the first stroke's first frame stored the
  /// rest — 291 to 2,199 tiles, 300 to 1,110 ms of the UI thread in
  /// the test VM; the strokes after it none, 10 to 40 ms. Taken from the
  /// look, each of the 2,380 had its slot by the band's first frames and
  /// the first stroke stored none (two runs). ⚠️That stroke's first
  /// frame is 230 to 280 ms there still, and its pen going down 130:
  /// no tile stored is in those.
  BitmapSurface? _usedAsLooked(BrushFrameKey key) {
    final looked = _lookedInHand(key);
    if (looked == null) {
      return null;
    }
    // A look's thaw is a shell where the engine stored it
    // ([_layThawedAsAShell]): its tiles wait on the kept bytes as a shell
    // taken does ([_usedAsItsShell]).
    _writeDownWhatWaits(key, looked);
    _keepThawed(key, looked);
    return _bakedSurfaces[key];
  }

  /// What a look holds of [key]'s kept bytes as they are now
  /// ([_lookedOf]), behind this store's wall; null where none does, or
  /// the cel is kept nowhere.
  BitmapSurface? _lookedInHand(BrushFrameKey key) {
    final kept = _kept(key);
    final looked = kept == null ? null : _lookedOf[kept.ref]?.target;
    return looked == null ? null : _behind(looked);
  }

  /// 🚨A USE OF A KEPT CEL TAKES THE SHELL A LOOK LEFT OF IT
  /// ([keepShellOf]) — hot from here on as that shell, nothing thawed
  /// and nothing put on the engine again; null where it has none whole.
  /// Kept in the saved file or parked in the run's room alike: a park
  /// is its cel's bytes for as long as no edit ends it
  /// ([_letTheKeptGo]), as a stretch of the file is (유저 2026-11-21
  /// on Q6, 「사본이나 ram에있는걸 최대한 없애고싶어서」). ↩️Till that
  /// day a parked cel took none: its park was let go as it was made
  /// hot, and a shell holds no bytes to let it go for.
  ///
  /// 🗣️Card cel-originals-are-held-twice-in-ram-and-on-the-gpu ②: 유저
  /// 2026-11-19 on Q1 「브러시가 맡고, 저장과 맞닿는 곳은 저장이 같이
  /// 정한다」 and on Q3 「놓는다」 — a cel the file holds keeps no bytes
  /// here; 저장's draft the same day names the steps, this one 「hot 셸
  /// 본체」. ↩️Till 2026-11-20 hot won: a cel made hot let its shell go
  /// and was thawed from the file. 🔬Main PC, S5 cut 352, every eye on,
  /// a row of drawings stepped through frame by frame (브러시/렌더링,
  /// that day): standing on a frame thawed the cel of every row shown
  /// there (`FramePictures.readInStack`) — 18 to 38 MiB of bytes here
  /// a frame — and let 290 to 600 slots of their shells go, and the
  /// first stroke there put as many tiles on the engine again, in that
  /// stroke's first frame. Taken as shells, an arrival moves no slot
  /// and no byte, and the first stroke lands its own 4 tiles.
  ///
  /// What it takes holds no bytes, so its tiles are written down
  /// ([_keptBytes]): what keeps them is held on for them as it stops
  /// being this cel's ([_letTheKeptGo]).
  BitmapSurface? _usedAsItsShell(BrushFrameKey key) {
    final kept = _kept(key);
    if (kept == null) {
      return null;
    }
    final shell = _shellAt(key, kept.ref.canvasSize);
    if (shell == null) {
      return null;
    }
    _writeDownWhatWaits(key, shell);
    _storeHot(key, shell);
    storeRebuiltDisplayCache(key: key, previewSurface: shell);
    return _bakedSurfaces[key];
  }

  /// The tiles of [shell] — [key]'s cel, kept — that hold no bytes
  /// here are written down ([_keptBytes]), each
  /// once: a shell cooled is the looks' again with its tiles still
  /// written down ([_coolLoop]), and the next use takes the same
  /// tiles.
  void _writeDownWhatWaits(BrushFrameKey key, BitmapSurface shell) {
    final taken = _keptBytesOf(key).tiles;
    final written = Set<BitmapTile>.identity()
      ..addAll(taken.map((each) => each.tile.target).nonNulls);
    taken
      ..removeWhere((each) => !_waits(each))
      ..addAll([
        for (final MapEntry(key: at, value: tile) in shell.tiles.entries)
          if (!tile.hasItsBytesHere && written.add(tile))
            (tile: WeakReference(tile), at: at),
      ]);
  }

  /// 🚨A HOT CEL THAT IS KEPT HOLDS NO BYTES HERE PAST A REST — kept in
  /// the saved file, or parked in the run's room. Asked as the engine's
  /// tiles come to rest (`TilesAtRest`): each such cel with bytes here
  /// has its tiles laid on the engine ([CelShells.lay]) and becomes its
  /// shell ([_becomesItsShell]) — hot as it was and where it was in the
  /// line, a rest being no use of it; the tiles the engine holds are
  /// the shell's from there on, and one it had no room for stays as it
  /// is till a rest after. A rest is asked for as such bytes come here
  /// ([_aRestLetsItsBytesGo]). Nor what made a tile the engine alone
  /// holds of it: that tile is a shell's from there on, the same one
  /// ([_holdsWhatARestLetsGo]).
  ///
  /// 🗣️Card cel-originals-are-held-twice-in-ram-and-on-the-gpu: 유저
  /// 2026-11-19 on Q3 「놓는다」, 2026-11-21 02:55 on Q4 「최대한
  /// 사본안만드는게 중요」, and 04:28 on Q6 — a parked cel as one the
  /// file keeps. ↩️Till 2026-11-21 a use took a shell only where a look
  /// had left one ([_usedAsItsShell]); one that thawed its kept bytes —
  /// a frame a screen stood on before any look made it — kept every
  /// byte here beside the same tiles on the engine, for as long as it
  /// was hot.
  ///
  /// ↩️TILL 2026-11-21 TWO KINDS OF CEL KEPT THEIR BYTES THROUGH A REST
  /// (both 🔢브러시/렌더링's of 11-20 and 11-21, no rule of the user's):
  /// one the engine held no tile of, which waited for a screen to lay
  /// it, and the cels a canvas stood on ([setCelsStoodOn]) — for the
  /// tree that canvas drew holding their tiles till it was drawn again,
  /// and a pen coming down on one waiting for no read (저장's draft on
  /// the card, ②(3): 「편집하는 셀만 지금처럼 두 벌」). 🔬The main PC,
  /// a copy of S5_BA cut 352 opened from its file, played ten seconds
  /// and left to rest, no window (k1947): 43.7 MiB of drawings in RAM
  /// at that rest, all of it cels the file keeps — three of 14 MiB
  /// each, thawed ahead of a step into the next cut
  /// (`EditorSessionManager._thawTheCelsAStepLandsOn`) or stood on, with
  /// no tile of their own on the engine: the screens showed them by
  /// the pictures the band had made. 1.2 MiB at that rest with each of
  /// them laid there and its shell (k1965). A pen that comes down on a shell
  /// waits for no read either: what kept the cel is held on ahead as
  /// the pen goes down ([holdOnAhead]).
  void letGoOfBytesTheEngineHolds() {
    final stood = _stoodOn();
    // What was held ahead of an edit that did not come ([holdOnAhead]).
    for (final key in _heldAhead.keys.toList()) {
      if (!stood.contains(key)) {
        _letTheAheadGo(key);
      }
    }
    _letGoOfHeldBytes(takenOver: (from) => _takesOver(from.key, from));
    _letTheClosedLetGo();
    for (final key in _bakedSurfaces.keys.toList()) {
      final hot = _withWhatARestLetsGo(key);
      if (hot != null) {
        // ⛔The rest's alone, not the parking behind's ([_parkALane]):
        // a cel parked away from the canvas goes to the room and leaves
        // here, with nothing laid on the engine for it (🗣️유저
        // 2026-11-21 on Q6: 「애초에 vram에 안두고 바로 그냥 디스크로
        // 내리는건? 못내리면 vram이란느낌으로」).
        _celShells.lay(hot, cel: key.cel);
        _becomesItsShell(key);
      }
    }
  }

  /// [key]'s hot surface where a rest lets go of something of it: the cel
  /// kept, and what a rest lets go of in it ([_holdsWhatARestLetsGo]).
  BitmapSurface? _withWhatARestLetsGo(BrushFrameKey key) {
    final hot = _bakedSurfaces[key];
    return hot != null && _kept(key) != null && _holdsWhatARestLetsGo(hot)
        ? hot
        : null;
  }

  /// Whether a rest lets go of anything of [hot], its cel kept: its bytes
  /// here, laid on the engine — or a tile the engine alone holds, made a
  /// shell in place and keeping nothing of how it was made
  /// ([CelShells.shellOf]).
  ///
  /// 🗣️a-transform-box-that-ended-keeps-its-mask-and-pictures-alive ⓐ
  /// (관제 2026-12-01 07:40): 「파일·방이 지키는 셀의 엔진만 쥔 타일도 쉼에서
  /// 껍데기로」. ↩️Till then only bytes here: a confirm saved kept its
  /// landings' records — and each tile it landed on — for as long as its
  /// cel stayed hot.
  static bool _holdsWhatARestLetsGo(BitmapSurface hot) =>
      hot.keptTileBytes > 0 ||
      hot.tiles.values.any((tile) => tile.isOnlyOnEngine);

  /// The hot cel [key] — kept, with what a rest lets go of — made its
  /// shell ([CelShells.shellOf]) in its place in the line: true where the
  /// engine holds a tile of it. As a shell a use took: its tiles are
  /// written down ([_writeDownWhatWaits]), and what keeps them is held
  /// on for them as an edit ends it ([_letTheKeptGo], [_heldOn]).
  bool _becomesItsShell(BrushFrameKey key) {
    final kept = _kept(key);
    final hot = _bakedSurfaces[key];
    if (kept == null || hot == null || !_holdsWhatARestLetsGo(hot)) {
      return false;
    }
    final shell = _shellOfKept(key, hot, kept.ref.canvasSize);
    if (shell == null || identical(shell, hot)) {
      return false;
    }
    final behind = _behind(shell);
    _writeDownWhatWaits(key, behind);
    _inItsPlace(key, behind);
    return true;
  }

  /// Which cels a canvas of this store's project stands on, as its
  /// session says ([setCelsStoodOn]) — none where none said.
  Iterable<BrushFrameKey> Function()? _celsStoodOn;

  /// Has [stoodOn] say which cels a canvas stands on — a session's
  /// word: a store knows no playhead. What an edit of one was held
  /// ahead for stays through a rest ([letGoOfBytesTheEngineHolds]),
  /// and they keep their bytes here through the parking behind
  /// ([parkBehind]).
  void setCelsStoodOn(Iterable<BrushFrameKey> Function()? stoodOn) {
    _celsStoodOn = stoodOn;
  }

  Set<BrushFrameKey> _stoodOn() => {
    for (final key in _celsStoodOn?.call() ?? const <BrushFrameKey>[])
      _canonicalize(key),
  };

  /// 🚨A REST IS ASKED FOR AS BYTES COME TO BE HERE THAT ONE LETS GO OF
  /// ([CelShells.restBeforeLong], [letGoOfBytesTheEngineHolds]): [key]'s
  /// cel hot with bytes here, and kept. A cel thawed ([_keepThawed]), a
  /// hot one parked ([_keepCold]), a hot one a save's file comes to keep
  /// ([adoptSavedFile]) — none of them stores a tile on the engine,
  /// which is what else brings its tiles to rest.
  ///
  /// 🔬The run [letGoOfBytesTheEngineHolds] tells of, the cels away
  /// from the canvas let go at each rest for the measure (k1933): the
  /// 15.2 MiB of the cels thawed once the playback had stopped stayed
  /// through the seconds of rest after it — a rest is asked for by what
  /// is stored or landed on the engine, and nothing was.
  ///
  /// So is one where a closed store holds bytes on still: [key], kept from
  /// here on, may be what was pasted of it ([_letTheClosedLetGo]).
  void _aRestLetsItsBytesGo(BrushFrameKey key) {
    if (_withWhatARestLetsGo(key) != null || _closedHoldingOn.isNotEmpty) {
      _celShells.restBeforeLong();
    }
  }

  /// 🚨A CEL'S FILE REF GOES THROUGH HERE, AND THE BYTES IT NAMED ARE
  /// HELD ON IN THE RUN'S ROOM FIRST — for every living tile a use took
  /// kept in them ([_usedAsItsShell]): the cel's own, those a step back
  /// holds, those copied ([_holdOn]). Answers the ref, as a map's
  /// removal does.
  ///
  /// 🗣️저장's draft on the card (2026-11-19, ②(3)): 「깨끗한 셀이
  /// 편집되면 파일 참조가 죽고 … 손 안 댄 셸 타일과 undo 가 쥔 옛 타일이
  /// 다시 읽을 곳을 잃는다」. The next save writes over the stretch a
  /// ref no cel keeps named ([_withKeptRead] has that law) — once what is
  /// read of it for the room is out ([_heldReadBehind]), which it waits for
  /// ([comingOutOf]).
  ///
  /// ↩️Till 2026-11-21 the bytes came INTO THE TILES THEMSELVES here
  /// (저장's draft: 「셀을 처음 더럽히기 직전에 그 셀의 바이트를 다시
  /// 든다(= 편집하는 셀만 지금처럼 두 벌)」) — an edited cel was all here
  /// from its first edit ([_heldOn] has what moved it). They come so
  /// still where the room will not hold them ([_hand]): the file gone
  /// under the app (유저 on Q3: 「그런 치우는일은 어쩔수없는거임.
  /// 감안해야할것」), the room refusing — 유저 on Q6, 「디스크없으면
  /// vram, 없으면 ram」.
  AnicelCelFileRef? _letTheFileRefGo(BrushFrameKey key) {
    _holdOn(key);
    return _fileCels.remove(key);
  }

  /// What [key] is kept as held on in the run's room ([_heldInTheRoom])
  /// for the tiles written down as its shells' that wait — its
  /// [_KeptBytes] theirs alone from here ([_heldOn]), and the next kept
  /// bytes of this cel another's. Where the room holds none, each is
  /// handed its bytes ([_hand]).
  void _holdOn(BrushFrameKey key) {
    final from = _keptBytes.remove(key);
    final ahead = _heldAhead.remove(key);
    final held = from != null && from.tiles.any(_waits)
        ? _heldInTheRoom(
            key,
            ahead,
            (stretch) => _heldReadBehind(from, stretch).held,
          )
        : null;
    if (ahead != null && !identical(ahead, held)) {
      _letGoUnlessKept(ahead);
    }
    if (from == null) {
      return;
    }
    if (held == null) {
      _hand(from.tiles, () => _asKeptOrNull(key));
      return;
    }
    from.held = held;
    _heldOn.add(from);
  }

  /// [key]'s kept bytes as a file of the run's room, to be held on
  /// there: its park as it lies — 유저 2026-11-21 on Q6, a cel made hot
  /// keeps its park —, else its stretch of the saved file written to
  /// one, pressed as it is: what is held [ahead] ([holdOnAhead]), else as
  /// [stretchHeld] brings it. Null where it is kept nowhere, or its park's
  /// file is gone from the room.
  ///
  /// What is held ahead is the cel's kept bytes still, whatever ref
  /// names them by now — moved in their file, saved again under another
  /// name: they change by this door alone, which takes it ([_holdOn]).
  AnicelCelFileRef? _heldInTheRoom(
    BrushFrameKey key,
    AnicelCelFileRef? ahead,
    AnicelCelFileRef Function(AnicelCelFileRef stretch) stretchHeld,
  ) {
    final kept = _kept(key);
    if (kept == null) {
      return null;
    }
    if (kept.keptIn == CelKeptIn.runsRoom) {
      return BusyFile.stands(kept.ref.filePath) ? kept.ref : null;
    }
    return ahead ?? stretchHeld(kept.ref);
  }

  /// [stretch] of the saved file held on in a new file of the run's room,
  /// read AND written there on a worker, for the tiles of [from]: as an
  /// edit lands, ahead of one ([holdOnAhead]), and where a store lets go of
  /// every cel ([_letGoOfEveryCel]). Till it lands a read of it reads the
  /// file, where it lies ([_FileLeft.read]).
  ///
  /// 🚨★★★NOTHING OF IT IS READ HERE, AN EDIT'S NO MORE THAN ANY OTHER'S
  /// (card the-app-halts-for-two-seconds-just-after-the-pen-is-down). 🗣️유저
  /// 2026-12-24: 「펜다운하고 0.1초쯤 시점에서? 앱이 자주 멈칫해서 2초뒤쯤
  /// 돌아오는데」 · 「멈칫은 최대한 근본적으로 해결되면 좋겠어」. ↩️Till
  /// 2026-12-25 an edit no press came before, and a stroke shorter than the
  /// read its press had asked for, read its stretch on this thread: 🔬the
  /// app on a drive that answered nothing for three seconds (main PC, that
  /// day) stood 2.3–2.7 s inside such a read. It was read so for the
  /// next save, which writes over a stretch no ref names (🗣️저장 on the
  /// card cel-originals-are-held-twice-in-ram-and-on-the-gpu, 2026-11-21
  /// 11:16, 「읽기는 손대는 순간 동기로」): it is the save that waits now.
  ///
  /// ⛔Nor brought where its tiles are gone by its turn: what a copy took
  /// and nothing has now — a paste stepped back, a copy another took the
  /// place of — goes as the collector finds it.
  ///
  /// 🚨THE FILE IS NOT TO BE WRITTEN OVER, NOR TO GO, TILL IT LANDS: no
  /// ref names the stretch from here on, so who writes that file or
  /// deletes it asks first ([comingOutOf]).
  ({AnicelCelFileRef held, Future<void> landed}) _heldReadBehind(
    _KeptBytes from,
    AnicelCelFileRef stretch,
  ) {
    final file = _left.firstWhere(
      (file) => namesTheSameFile(file.path, stretch.filePath),
      orElse: () => _FileLeft(stretch.filePath),
    );
    _left.add(file);
    final behind = _heldBehind(
      stretch,
      bytes: () => file.read(stretch),
      write: (path) => _comingOutTurns.run(() async {
        if (debugComesOutAfter case final late?) {
          await late;
        }
        return from.tiles.any(_waits)
            ? ScratchCelFiles.bringOnAWorker(
                (
                  path: stretch.filePath,
                  offset: stretch.dataOffset,
                  length: stretch.length,
                ),
                to: path,
                held: file.held,
              )
            : null;
      }),
    );
    file.landings.add(behind.landed);
    unawaited(
      behind.landed.whenComplete(() {
        file.landings.remove(behind.landed);
        if (file.landings.isEmpty) {
          _left.remove(file);
          file.held?.closeSync();
        }
      }),
    );
    return behind;
  }

  /// One at a time: a close may leave hundreds behind, and each is a
  /// worker's.
  final Turns _comingOutTurns = Turns(1);

  /// Test seam: a file that answers late — nothing is read of one for what
  /// is held on till this is done ([_heldReadBehind]).
  @visibleForTesting
  static Future<void>? debugComesOutAfter;

  /// The saved files something is on its way out of ([_heldReadBehind]).
  /// ⚠️Every store's: who writes the file next may be another project's.
  static final Set<_FileLeft> _left = {};

  /// Done once what is on its way out of the file at [path] now
  /// ([_heldReadBehind]) is out; null where nothing is. What a writer of
  /// that file, or whoever deletes it, waits for — and asks again then: an
  /// edit may have landed meanwhile.
  static Future<void>? comingOutOf(String path) {
    final landings = [
      for (final file in _left)
        if (namesTheSameFile(file.path, path)) ...file.landings,
    ];
    return landings.isEmpty ? null : Future.wait(landings);
  }

  /// [ref]'s bytes held on in a new file of the run's room, which [write]
  /// writes: the ref that names them, at once, and its landing. Till then
  /// a read of them reads [bytes] ([_heldOnTheWay]).
  ({AnicelCelFileRef held, Future<void> landed}) _heldBehind(
    AnicelCelFileRef ref, {
    required Uint8List Function() bytes,
    required Future<String?> Function(String path) write,
  }) {
    final held = _nowInTheRoom(_heldAt(ScratchCelFiles.newPath(), ref));
    final landed = _heldLands(held, write(held.filePath));
    _heldOnTheWay[held.filePath] = (bytes: bytes, landed: landed);
    return (held: held, landed: landed);
  }

  /// The bytes held on that are written to the room still
  /// ([_heldBehind]), by the file they will be: what a read of them reads
  /// meanwhile ([_heldBlob]), and the landing a drain waits for.
  final Map<
    String,
    ({Uint8List Function() bytes, Future<void> landed})
  >
  _heldOnTheWay = {};

  /// [held]'s write [written] lands: where the room refused it, each tile
  /// that waits in it is handed its bytes ([_hand]) and it is held on no
  /// more — 유저 on Q6, 「디스크없으면 vram, 없으면 ram」, as the room
  /// refusing at once did; where nothing holds it on by then, its file
  /// goes, as it would have gone ([_letGoUnlessKept]).
  Future<void> _heldLands(
    AnicelCelFileRef held,
    Future<String?> written,
  ) async {
    bool wrote;
    try {
      wrote = await written != null;
    } on Object {
      wrote = false;
    }
    if (!wrote) {
      _heldAhead.removeWhere((_, ahead) {
        final gone = identical(ahead, held);
        if (gone) {
          _coldBytes -= held.length;
        }
        return gone;
      });
      for (final from in [..._heldOn]) {
        if (identical(from.held, held)) {
          _hand(from.tiles, () => _readHeld(held));
          _letGoOfHeld(from);
        }
      }
    }
    _heldOnTheWay.remove(held.filePath);
    if (wrote && !_parkedFileKept(held)) {
      ScratchFile.letGo(held.filePath);
    }
  }

  /// [ref]'s bytes as they lie alone at [path], in the run's room.
  static AnicelCelFileRef _heldAt(String path, AnicelCelFileRef ref) =>
      AnicelCelFileRef(
        filePath: path,
        dataOffset: 0,
        length: ref.length,
        canvasSize: ref.canvasSize,
        tileSize: ref.tileSize,
        photoPaths: ref.photoPaths,
        showsSomething: ref.showsSomething,
      );

  /// [held] — a file no cel parked, written to the room to be held on —
  /// counted among the room's bytes ([_letGoUnlessKept] takes it out).
  AnicelCelFileRef _nowInTheRoom(AnicelCelFileRef held) {
    _coldBytes += held.length;
    return held;
  }

  /// 🚨HELD BYTES GO WITH THE LAST TILE THAT WAITS FOR THEM — and, their
  /// cel kept anew, once every tile that waits is that cel's still, at
  /// its place: those read what it is kept as now, by its name
  /// ([_KeptBytes.follows]). Asked as the engine's tiles come to rest
  /// ([letGoOfBytesTheEngineHolds]).
  ///
  /// 🔢브러시/렌더링's, no rule of the user's — the nearest is 유저
  /// 2026-11-21 on Q6, of the room's files: 「제대로 지우기만한다면」. A
  /// cel edited, saved and left keeps its untouched tiles as its
  /// shell's for as long as the engine holds them, and each edit after
  /// would leave one more whole cel in the room behind them.
  ///
  /// Which cel that is, [takenOver] asks: this store's own of that name —
  /// or, its project closed, one another store has ([_letTheClosedLetGo]).
  void _letGoOfHeldBytes({
    required bool Function(_KeptBytes from) takenOver,
  }) {
    for (final from in [..._heldOn]) {
      if (!from.tiles.any(_waits) || takenOver(from)) {
        _letGoOfHeld(from);
      }
    }
  }

  /// Whether [key]'s cel, kept here, shows every tile of [from] that waits,
  /// each at its place: they read what it is kept as from here on, and go
  /// where that goes, as its own do ([_KeptBytes.follows]).
  ///
  /// ⚠️A HOT CEL THAT IS KEPT SHOWS WHAT IT IS KEPT AS (every door its
  /// pixels change by ends that, [_letTheKeptGo]), and a shell the
  /// looks keep under the very ref it is kept by ([_shells]) too: a
  /// tile either holds at its place is a tile of those bytes. ⛔Not
  /// while one a step back holds waits: its place is another tile's
  /// now. ⛔Nor of a cel kept at another size: a tile is read again at the
  /// size it was made a shell's at ([_readAgain]).
  bool _takesOver(BrushFrameKey key, _KeptBytes from) {
    final now = _showsWhatItIsKeptAs(key);
    if (now == null ||
        _kept(key)?.ref.canvasSize != from.held?.canvasSize ||
        !from.tiles.every((taken) {
          final tile = _waiting(taken);
          return tile == null || identical(now.tiles[taken.at], tile);
        })) {
      return false;
    }
    final kept = _keptBytesOf(key);
    final written = Set<BitmapTile>.identity()
      ..addAll(kept.tiles.map((each) => each.tile.target).nonNulls);
    kept.tiles.addAll([
      for (final taken in from.tiles)
        if (_waiting(taken) case final tile? when written.add(tile)) taken,
    ]);
    from.follows = kept;
    return true;
  }

  /// 🚨WHAT A CLOSED STORE HOLDS ON ([_closedHoldingOn]) GOES ONCE A CEL OF
  /// THIS ONE, KEPT, SHOWS IT: pasted here and saved, a picture is in this
  /// project's own file. ↩️A closed store asked its own cels alone, and has
  /// none: every cel pasted out of it lay in the run's room till the app
  /// was closed, its own file beside it (저장 2026-12-24 on the Surface, 542
  /// cels of four cuts: 144 MB — card the-bytes-held-for-a-pasted-cel-are-
  /// let-go-late).
  ///
  /// ⛔Asked only of what may go, never of what must stay (관제 2026-12-23,
  /// [_letGoOfEveryCel]): a store that rests no more leaves the bytes lying
  /// longer, and no picture without them.
  void _letTheClosedLetGo() {
    if (_closedHoldingOn.isEmpty) {
      return;
    }
    final showing = Map<BitmapTile, List<BrushFrameKey>>.identity();
    for (final key in {..._bakedSurfaces.keys, ..._shells.keys}) {
      for (final tile
          in _showsWhatItIsKeptAs(key)?.tiles.values ??
              const Iterable<BitmapTile>.empty()) {
        if (tile.isCopied) {
          (showing[tile] ??= []).add(key);
        }
      }
    }
    for (final closed in _closedHoldingOn.toList()) {
      closed._letGoOfHeldBytes(
        takenOver: (from) {
          final waiting = from.tiles.map(_waiting).nonNulls.first;
          return showing[waiting]?.any((key) => _takesOver(key, from)) ??
              false;
        },
      );
      if (closed._heldOn.isEmpty) {
        _closedHoldingOn.remove(closed);
      }
    }
  }

  /// What holds [key]'s tiles as its kept bytes hold them: the cel hot
  /// and kept, else the shell the looks keep under the ref it is kept
  /// by; null where neither.
  BitmapSurface? _showsWhatItIsKeptAs(BrushFrameKey key) {
    final kept = _kept(key);
    if (kept == null) {
      return null;
    }
    final shell = _shells[key];
    return _bakedSurfaces[key] ??
        (shell != null && identical(shell.ref, kept.ref) ? shell.shell : null);
  }

  /// [from]'s held bytes are held on no more, and their file goes with
  /// the last that keeps it ([_letGoUnlessKept]).
  void _letGoOfHeld(_KeptBytes from) {
    _heldOn.remove(from);
    from.tiles.clear();
    final held = from.held;
    from.held = null;
    if (held != null) {
      _letGoUnlessKept(held);
    }
  }

  /// 🚨WHAT [key] IS KEPT AS STOPS BEING ITS CEL'S — its park in the
  /// run's room with its stretch of the saved file ([_letTheFileRefGo]),
  /// held on first for the tiles that wait in whichever kept them
  /// ([_holdOn]): every door a HOT cel's pixels change by goes through
  /// here, and a kept cel remade where it is not hot
  /// ([_rewriteKeptCels]). A cel made hot keeps its park (유저
  /// 2026-11-21 on Q6), so a hot cel's park names what it shows exactly
  /// as its file ref does, and ends where that ends. Answers the file's
  /// ref.
  ///
  /// ⛔[_letTheFileRefGo] alone only where the park is the cel's still,
  /// or is replaced beside it: a copy's keep ([_keepCopy]), a file
  /// lost with its cels ([forgetCelsLostWithTheirFile]).
  AnicelCelFileRef? _letTheKeptGo(BrushFrameKey key) {
    final inTheFile = _letTheFileRefGo(key);
    _dropCold(key);
    _readThisMoment(key);
    return inTheFile;
  }

  /// [taken]'s tile where it lives and holds no bytes here yet —
  /// held by who asked, so it lives till it is handed them.
  static BitmapTile? _waiting(_TakenTile taken) {
    final tile = taken.tile.target;
    return tile == null || tile.hasItsBytesHere ? null : tile;
  }

  static bool _waits(_TakenTile taken) => _waiting(taken) != null;

  /// Each of [written] that waits ([_waiting]) is handed its bytes, into
  /// the tile itself: from what [kept] reads — its cel as the file
  /// keeps it, asked for once and only where one waits —, else from
  /// where the engine holds it. One neither holds stays as it is.
  static void _hand(
    List<_TakenTile> written,
    BitmapSurface? Function() kept,
  ) {
    late final read = kept();
    for (final taken in written) {
      final tile = _waiting(taken);
      if (tile == null) {
        continue;
      }
      try {
        (read?.tiles[taken.at] ?? tile).readPixels(
          (_, pixels) => tile.keepBytesHere(pixels),
        );
      } on Object {
        // Neither the file nor the engine holds it.
      }
    }
  }

  /// 🚨WHAT KEEPS A CEL TAKEN AS ITS SHELL ([_usedAsItsShell]), HELD IN
  /// THE RUN'S ROOM AHEAD OF THE EDIT: its stretch of the saved file on its
  /// way there as an edit's own would be ([_heldReadBehind]), begun as a
  /// hand goes down on the cel (`BrushFrameEditingCoordinator.
  /// aStrokeGoesUp`). An edit that lands takes it, there by then or on its
  /// way still ([_heldInTheRoom]). A parked cel asks for nothing: its park
  /// is held on as it lies.
  ///
  /// ↩️Till 2026-11-21 the cel was read and THAWED here ahead, and its
  /// bytes handed to the tiles that waited (`bringBytesAhead`; 🔬9 to
  /// 75 ms a cel of 6 to 240 tiles on a worker, main PC, that day) — the
  /// thaw the card `cel-thaw-holds-the-ui-thread` had taken off this
  /// thread (13–32 ms a cel, 저장 2026-11-14). No tile is handed bytes
  /// now ([_heldOn]), so nothing is thawed. ↩️Till 2026-12-25 it was a road
  /// of its own, taken by an edit only once it had landed.
  ///
  /// Answers once it is there — the same future, asked again while it is on
  /// its way — and never throws: one that would not read is held ahead no
  /// more ([_heldLands]). It is the cel's kept bytes till the door they
  /// change by ([_heldInTheRoom]): a ref that changes with no door names
  /// the same bytes ([relocateFileRefs], [repointFileRefs], a save's of a
  /// cel not drawn on). One no edit came for goes as the engine's tiles
  /// rest ([letGoOfBytesTheEngineHolds]).
  Future<void> holdOnAhead(BrushFrameKey key) {
    key = _canonicalize(key);
    if (_heldAhead[key] case final ahead?) {
      return _heldOnTheWay[ahead.filePath]?.landed ?? Future<void>.value();
    }
    final kept = _kept(key);
    final from = _keptBytes[key];
    if (kept == null ||
        kept.keptIn == CelKeptIn.runsRoom ||
        from == null ||
        !from.tiles.any(_waits)) {
      return Future<void>.value();
    }
    final (:held, :landed) = _heldReadBehind(from, kept.ref);
    _heldAhead[key] = held;
    return landed;
  }

  /// What [holdOnAhead] holds in the room, by the cel it holds it for: its
  /// kept bytes, alone in a file there or on their way to it.
  final Map<BrushFrameKey, AnicelCelFileRef> _heldAhead = {};

  /// What was held ahead for [key] goes, its file with it.
  void _letTheAheadGo(BrushFrameKey key) {
    final ahead = _heldAhead.remove(key);
    if (ahead != null) {
      _letGoUnlessKept(ahead);
    }
  }

  /// What [from] is kept as — its park, its stretch of the file — is
  /// [to]'s from here on, with the tiles taken kept in it
  /// ([_keptBytes]): a cel renamed is kept where it was. What [to] was
  /// kept as goes first ([_letTheKeptGo]).
  bool _keptMoves(BrushFrameKey from, BrushFrameKey to) {
    // What an edit of [from] left held on is that cel's under its new
    // name — kept by then or not: the keep that comes after is asked by
    // that name ([_letGoOfHeldBytes]).
    for (final held in _heldOn) {
      if (held.key == from) {
        held.key = to;
      }
    }
    final parked = _coldCels.remove(from);
    final inTheFile = _fileCels.remove(from);
    if (parked == null && inTheFile == null) {
      return false;
    }
    _letTheAheadGo(from);
    _letTheKeptGo(to);
    if (parked != null) {
      _coldCels[to] = parked;
    }
    if (inTheFile != null) {
      _fileCels[to] = inTheFile;
    }
    // Read by their cel's new name.
    final taken = _keptBytes.remove(from);
    if (taken != null) {
      _keptBytes[to] = taken..key = to;
    }
    return true;
  }

  /// [key]'s pixels read where they are kept, for that read alone — the
  /// hot ones where no kept bytes are the cel's (an edited cel's are
  /// here). ⛔Never a hot cel still kept: that may be the very shell
  /// whose tile asks ([_readAgain]).
  BitmapSurface? _asKept(BrushFrameKey key) =>
      _asKeptReadBy(key, _keptPictureOrNull);

  /// [_asKept], its kept bytes read by [readKept]: [_takeKeptOrNull] for a
  /// reader that takes a park that would not read for none this moment,
  /// [_takeKept] for a shell's tile, which is told ([_readAgain]).
  BitmapSurface? _asKeptReadBy(
    BrushFrameKey key,
    BitmapSurface? Function(BrushFrameKey key) readKept,
  ) {
    final hot = _bakedSurfaces[key];
    return hot != null && _kept(key) == null ? hot : readKept(key);
  }

  /// [_asKept], and null where the kept bytes would not read.
  BitmapSurface? _asKeptOrNull(BrushFrameKey key) {
    try {
      return _asKept(key);
    } on Object {
      return null;
    }
  }

  /// Where a cel that is not hot is kept — its parked blob in the room,
  /// else its stretch of the saved file — or null when it has neither: the
  /// ONE order every read of the kept bytes takes ([CelKeptIn.of]).
  ({AnicelCelFileRef ref, CelKeptIn keptIn})? _kept(BrushFrameKey key) =>
      CelKeptIn.of(key, parks: _coldCels, stretches: _fileCels);

  /// [_kept]'s ref when it was kept at [canvasSize]: a read at another size
  /// thaws nothing ([currentSurfaceWithoutReplay]).
  AnicelCelFileRef? _keptAt(BrushFrameKey key, CanvasSize canvasSize) {
    final kept = _kept(key)?.ref;
    return kept?.canvasSize == canvasSize ? kept : null;
  }

  /// The picture a cel that is not hot is kept as ([_takeKept]), or null
  /// when it is kept nowhere.
  BitmapSurface? _keptPicture(BrushFrameKey key) => _takeKept(key, _pictureOf);

  BitmapSurface _pictureOf(AnicelCelBlob blob) => _behind(blob.toSurface());

  /// What [take] makes of the bytes a cel that is not hot is kept as
  /// ([_kept]), or null when it has none — thrown as [CelUnreadableNow]
  /// where they would not read, its file asked why ([CelReadMiss.of]), or
  /// read as no cel's, in their head or as [take] reads on: its park in the
  /// run's room or its stretch of the project file alike.
  ///
  /// ↩️Till 2026-12-16 a park that would not read answered null here and
  /// a stretch of the file threw the file's own refusal, which no reader
  /// that may not take a picture for none caught (card an-edit-can-start-
  /// from-an-empty-cel-when-its-room-file-misses-a-read).
  T? _takeKept<T extends Object>(
    BrushFrameKey key,
    T Function(AnicelCelBlob blob) take,
  ) {
    final kept = _kept(key);
    if (kept == null) {
      return null;
    }
    try {
      final read = _read(kept);
      final taken = take(read);
      _readThisMoment(key);
      _tellWhetherAsSaved(key, kept.ref, read.bytes);
      return taken;
    } on FileSystemException {
      throw _refusedOfItsOwn(key, kept, torn: false);
    } on FormatException {
      throw _refusedOfItsOwn(key, kept, torn: true);
    }
  }

  /// [key]'s own bytes, [kept], told refused ([celsRefusedThisMoment]).
  CelUnreadableNow _refusedOfItsOwn(
    BrushFrameKey key,
    ({AnicelCelFileRef ref, CelKeptIn keptIn}) kept, {
    required bool torn,
  }) {
    final refused = (ref: kept.ref, keptIn: kept.keptIn, torn: torn);
    _refusedThisMoment(key, refused);
    return _unread(key, refused);
  }

  /// The cels whose kept bytes would not read the last time they were
  /// read ([_takeKept]) — a park in the run's room or a stretch of the
  /// project file a moment away —, or those an edit left held on for them
  /// or of the cel it was pasted of ([_refusedWhereItWaits]), each till a
  /// read of them reads or they
  /// go ([_letTheKeptGo]): what the canvas says it could not read
  /// (`UnreadCelsPill`) and the app reads again (`UnreadCelsReadAgain`).
  ///
  /// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-
  /// read-Q6 a (유저 2026-12-18): 「읽지 못한 그림 n」 and read again every
  /// two seconds. ⛔It stops no read: the next read of such a cel tries
  /// again — it only tells. (What a frame's making stops at is its own note
  /// of the cel, `UnreadableCels`, taken back by the app's read.) ↩️Such a
  /// cel was noted nowhere, so nothing could say it (검증/서피스 12-18: the
  /// frame was white paper till the next stroke).
  Iterable<BrushFrameKey> get celsRefusedThisMoment => _refusedNow.keys;

  /// Each with the bytes that would not read: a cel drawn on is kept
  /// nowhere, so what it was refused for is not to be asked of it
  /// ([unreadNow]). Null where they are kept nowhere any more ([_lost]).
  final Map<BrushFrameKey, _Refused?> _refusedNow = {};

  /// Whether [key]'s kept bytes would not read the last time they were
  /// read ([celsRefusedThisMoment]).
  bool isRefusedThisMoment(BrushFrameKey key) =>
      _refusedNow.containsKey(_canonicalize(key));

  /// Whether [key]'s picture cannot be had as things stand: its kept bytes
  /// would not read ([isRefusedThisMoment]), or its movie's cannot be had
  /// ([refuseMovieCel]) — what [unreadNow] says why of.
  bool cannotBeHadNow(BrushFrameKey key) =>
      isRefusedThisMoment(key) ||
      _movieCelsRefused.containsKey(_canonicalize(key));

  /// Bumps whenever [celsRefusedThisMoment] moves.
  ValueListenable<int> get refusedThisMomentMoved => _refusedNowMoved;
  final ValueNotifier<int> _refusedNowMoved = ValueNotifier<int>(0);

  void _refusedThisMoment(BrushFrameKey key, _Refused? kept) {
    final told = _refusedNow.containsKey(key);
    _refusedNow[key] = kept;
    if (!told) {
      _refusedNowMoved.value += 1;
    }
  }

  void _readThisMoment(BrushFrameKey key) {
    if (_refusedNow.containsKey(key)) {
      _refusedNow.remove(key);
      _refusedNowMoved.value += 1;
    }
  }

  /// The cels whose picture read, and is not what was saved: the bytes in
  /// the project file no longer count to what its directory says
  /// ([AnicelCelFileRef.crc32]) — a disk that rotted, a copy that went
  /// wrong. Shown as they read, and told (`UnreadCelsPill`).
  ///
  /// 🗣️a-torn-picture-in-the-project-file-stops-every-save-Q1 (유저
  /// 2026-12-25): 「보여 주고 알린다」. ↩️Such a picture was shown and nothing
  /// said: 🔬a byte changed anywhere past its head, 229 of 315 read all the
  /// same.
  ///
  /// ⚠️Till a person says what is to be made of it ([settleAsItIs]) — drawn
  /// on, it is still that picture under the stroke; copied, the copy is that
  /// picture too ([CopiedPicture]); and saved, the file goes on saying it
  /// ([bakedSnapshotForSave]).
  final Set<BrushFrameKey> _notAsSaved = {};

  bool get anyCelIsNotAsSaved => _notAsSaved.isNotEmpty;

  /// Whether [key]'s picture is not what was saved ([_notAsSaved]).
  bool isNotAsSaved(BrushFrameKey key) =>
      _notAsSaved.contains(_canonicalize(key));

  /// Bumps whenever [isNotAsSaved] moves.
  ValueListenable<int> get notAsSavedMoved => _notAsSavedMoved;
  final ValueNotifier<int> _notAsSavedMoved = ValueNotifier<int>(0);

  /// [bytes], read for [key] by [ref], told where they are not what was
  /// saved there.
  void _tellWhetherAsSaved(
    BrushFrameKey key,
    AnicelCelFileRef ref,
    Uint8List bytes,
  ) {
    if (!ref.holdsWhatWasSaved(bytes)) {
      _sayNotAsSaved(key, true);
    }
  }

  /// [key]'s picture told not to be what was saved ([isNotAsSaved]).
  void tellNotAsSaved(BrushFrameKey key) =>
      _sayNotAsSaved(_canonicalize(key), true);

  /// [key]'s picture is what a person made of it: told no more.
  void settleAsItIs(BrushFrameKey key) =>
      _sayNotAsSaved(_canonicalize(key), false);

  /// [key] is the cel itself ([_update]).
  void _sayNotAsSaved(BrushFrameKey key, bool now) {
    if (now ? _notAsSaved.add(key) : _notAsSaved.remove(key)) {
      _notAsSavedMoved.value += 1;
    }
  }

  /// [key], kept as [kept], said unread: torn, or why as its file is asked
  /// ([CelReadMiss.of]) — the one refusal of kept bytes, thrown where they
  /// are read ([_takeKept]) and answered where a read took them for none
  /// ([unreadNow]).
  CelUnreadableNow _unread(BrushFrameKey key, _Refused kept) =>
      CelUnreadableNow(
        key,
        why: kept.torn
            ? CelReadMiss.torn
            : CelReadMiss.of(kept.ref.filePath),
        keptIn: kept.keptIn,
      );

  /// The refusal of [key]'s picture where no file keeps its bytes any more:
  /// gone, from the run's room — where the app held them
  /// ([ScratchCelFiles]).
  static CelUnreadableNow _lost(BrushFrameKey key) => CelUnreadableNow(
    key,
    why: CelReadMiss.gone,
    keptIn: CelKeptIn.runsRoom,
  );

  BitmapSurface? _keptPictureOrNull(BrushFrameKey key) =>
      _takeKeptOrNull(key, _pictureOf);

  /// [_takeKept] for a reader that takes a park that would not read for
  /// none this moment ([bakedSurfaceOrNull]), heard as an error caught
  /// ([CaughtErrors]) so the debug window says why a picture was missing;
  /// a stretch of the project file that would not read is thrown still,
  /// as it was.
  T? _takeKeptOrNull<T extends Object>(
    BrushFrameKey key,
    T Function(AnicelCelBlob blob) take,
  ) {
    try {
      return _takeKept(key, take);
    } on CelUnreadableNow catch (unread, stack) {
      if (unread.keptIn == CelKeptIn.projectFile) {
        rethrow;
      }
      // 🚨★★★**THE REF STAYS AND SO DOES THE FILE when this answers
      // null.** A cold cel is the only copy of that picture outside the
      // hot tier, so a read that fails right now — a volume that blinked,
      // an antivirus holding the file — must not be turned into 「this cel
      // is empty」, which is what dropping the ref would say to every
      // caller and to the next save. The picture is UNAVAILABLE this
      // moment; the next access tries again.
      CaughtErrors.hear(unread, stack);
      return null;
    }
  }

  /// [kept]'s bytes, the file's refusal thrown where they would not read.
  static AnicelCelBlob _read(
    ({AnicelCelFileRef ref, CelKeptIn keptIn}) kept,
  ) => kept.keptIn == CelKeptIn.runsRoom
      ? ScratchCelFiles.readOrRefused(kept.ref.filePath)
      // The ref stays: the file still holds these exact bytes, so a later
      // cooling of this (clean) cel is a free drop.
      : AnicelCelBlob(_readFileRefBytes(kept.ref));

  /// [key]'s kept bytes read again where they would not read
  /// ([CelUnreadableNow]), tried as a file held this moment is
  /// ([BusyFile.retriedAwaited]) — at once given up where it is gone —,
  /// this isolate going on between tries: true once the cel reads, its
  /// bytes thawed as a use keeps them ([_keepThawed]); false where they
  /// still would not.
  ///
  /// 🚨A picture in hand reads where what of it the engine let go reads
  /// again, as an edit of it reads it ([whyItWouldNotReadNow]) — tried as
  /// a held file is. ↩️Till 12-18 in hand was read: under a shell whose
  /// slots went, its room held, 다시 읽기 answered true, the window went
  /// down without a word, and the canvas stood black till the next stroke
  /// asked again (검증/서피스 12-18 19:59, 2/2).
  Future<bool> readAgain(BrushFrameKey key) async {
    key = _canonicalize(key);
    if (_bakedSurfaces.containsKey(key)) {
      final unread = await BusyFile.refusalAwaited(
        () => switch (_bakedSurfaces[key]) {
          final hot? => whyItWouldNotReadNow(key, hot),
          null => null,
        },
        busy: (unread) => unread.why == CelReadMiss.busy,
      );
      return unread == null && _readAnew(key);
    }
    final kept = _kept(key);
    if (kept == null) {
      // Keeping nothing to read: it reads.
      return _readAnew(key);
    }
    final BitmapSurface picture;
    final Uint8List bytes;
    try {
      (picture, bytes) = await BusyFile.retriedAwaited(
        kept.ref.filePath,
        () {
          final read = _read(kept);
          return (_pictureOf(read), read.bytes);
        },
      );
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
    if (!identical(_kept(key)?.ref, kept.ref)) {
      // Moved on meanwhile — made hot, kept anew, gone: what it is now is
      // read by its next asking.
      return _bakedSurfaces.containsKey(key) && _readAnew(key);
    }
    _keepThawed(key, picture);
    _tellWhetherAsSaved(key, kept.ref, bytes);
    return _readAnew(key);
  }

  /// [key] read anew ([readsAgainOf]): true. What was kept of the cels'
  /// readings is asked again ([revisionsMoved]) — a frame read without
  /// [key] is read with it now.
  bool _readAnew(BrushFrameKey key) {
    _readsAgain.update(key, (reads) => reads + 1, ifAbsent: () => 1);
    _revisionsMoved += 1;
    _readThisMoment(key);
    return true;
  }

  /// How many times [key]'s pixels came back within its content: its kept
  /// bytes read again by the hand ([readAgain]), its movie picture decoded
  /// again ([putBackMovieCel]) — what a note made of a read that failed
  /// holds till besides the cel's content (`CelContentNotes`): a file that
  /// comes back changes no content.
  int readsAgainOf(BrushFrameKey key) => _readsAgain[_canonicalize(key)] ?? 0;
  final Map<BrushFrameKey, int> _readsAgain = {};

  /// A thawed cel made the app's: hot, its display cache reseeded from the
  /// same object so first paint after a promotion is O(1) (mirroring what
  /// open used to do eagerly) — and kept where it was, its park as its
  /// stretch of the file: clean of those bytes till an edit ends them
  /// ([_letTheKeptGo]), so a cooling of it is for nothing
  /// ([_coolTheKept]) and its bytes here go once the engine holds its
  /// tiles ([letGoOfBytesTheEngineHolds]).
  ///
  /// 🗣️유저 2026-11-21 on Q6 (card
  /// cel-originals-are-held-twice-in-ram-and-on-the-gpu): 「사본이나
  /// ram에있는걸 최대한 없애고싶어서」. ↩️Till then a park was let go as
  /// its cel was made hot: every parked cel a screen stood on was the
  /// RAM's alone again, and pressed and written anew to leave it.
  void _keepThawed(BrushFrameKey key, BitmapSurface surface) {
    _storeHot(key, surface);
    storeRebuiltDisplayCache(key: key, previewSurface: surface);
    _scheduleCooling();
    _aRestLetsItsBytesGo(key);
  }

  /// [key]'s thaw made AHEAD, off the UI thread: what reading it at
  /// [canvasSize] would thaw here ([currentSurfaceWithoutReplay]) is
  /// inflated and laid into its tiles on a worker ([layCelInWorker]), and
  /// only adopted and kept here — as a [CelRead.use] keeps it. The card
  /// `cel-thaw-holds-the-ui-thread` holds its promises; in short:
  ///
  /// • it completes once reading the cel thaws nothing here — at once when
  ///   nothing would (hot, empty, kept at another size), else when the cel
  ///   is hot, its wait for a worker's turn included ([celThawTurns]);
  /// • asked again while it runs, it answers the same future;
  /// • a cel that moved on meanwhile — made hot, kept anew, gone — keeps
  ///   what it has: the thaw is let go, never written over it;
  /// • it never throws: a read or a decode that fails leaves the kept bytes
  ///   as they are, and the next read tries again here, as it always did.
  ///
  /// The bytes are read on a worker too ([_withKeptRead]) — the
  /// very bytes [bakedSurfaceOrNull] would read here, by a handle of the
  /// worker's own.
  Future<void> thawAhead(
    BrushFrameKey key, {
    required CanvasSize canvasSize,
  }) {
    key = _canonicalize(key);
    coolWhereTheEngineLetGo(key);
    if (!_thawsAt(key, canvasSize)) {
      return Future<void>.value();
    }
    return _thawing.join(key, () async {
      // A look thawing it thaws it for this use too: the use takes what
      // the look was handed ([_usedAsLooked]), where both at once
      // thawed it twice and each kept its own. No turn is given up
      // where no look thaws it: what is in hand is the cel before
      // this returns, on no worker.
      while (_looking.isRunning(key)) {
        await _looking.runOf(key);
      }
      if (_thawsAt(key, canvasSize) && _usedAsInHand(key) == null) {
        await _thawOnAWorker(
          key,
          () => _keptAt(key, canvasSize),
          _layThawed,
        );
      }
    });
  }

  final InFlight<BrushFrameKey, void> _thawing = InFlight();

  /// The looks' thaws under way ([lookAhead]): another look at the cel
  /// joins the one, and a use waits for it ([thawAhead]).
  final InFlight<BrushFrameKey, BitmapSurface?> _looking = InFlight();

  /// 🚨A HOT SHELL THE ENGINE HOLDS NO MORE WHOLE IS HOT NO MORE: let go
  /// as the file's own ([_coolTheKept]) before an ahead door answers
  /// for it ([thawAhead], [lookAhead]) and where a screen asks whether
  /// the cel is in hand (`LayerFrameImageCache.storedSurfaceIsInHand`),
  /// which is then no: read in, it is thawed on a worker as any cel the
  /// file keeps is.
  ///
  /// A full pool lets a shell's slots go as freely as any whose bytes are
  /// here (`EngineTileLedger.shellOf`), a hot one's among them, and a
  /// tile of it then reads its cel's kept bytes again — the whole cel
  /// decoded on the thread that asks (card cel-thaw-holds-the-ui-thread,
  /// 13 to 32 ms a cel). The looks never came there: a shell not whole
  /// is let go before a look is handed it ([_shellAt]). A use that took
  /// one keeps it hot for as long as it is, so the doors that go before
  /// a read ask the same of it (🔢브러시/렌더링's, 2026-11-20, said on
  /// the card cel-originals-are-held-twice-in-ram-and-on-the-gpu — no
  /// rule of the user's; theirs is 「놓는다」, Q3).
  ///
  /// ⚠️Not asked where a cel is read with no door before it
  /// ([bakedSurfaceOrNull]): every read would walk its tiles. A step of
  /// a stroke is composed so, its frame asked nothing first — so a full
  /// pool leaves the hot cels of the frame an editor stands on their
  /// slots (`TilesStoodOn`), and this door is every other cel's.
  void coolWhereTheEngineLetGo(BrushFrameKey key) {
    final hot = _bakedSurfaces[key];
    if (hot != null && _kept(key) != null && !_celShells.isWhole(hot)) {
      _coolTheKept(key);
    }
  }

  /// Whether reading [key] at [canvasSize] thaws its kept bytes here
  /// ([currentSurfaceWithoutReplay]) — the work a thaw made ahead takes off
  /// the UI thread.
  bool _thawsAt(BrushFrameKey key, CanvasSize canvasSize) =>
      !_bakedSurfaces.containsKey(key) && _keptAt(key, canvasSize) != null;

  /// [key]'s pixels at [canvasSize] as a look reads them
  /// ([currentSurfaceWithoutReplay], [CelRead.look]) — what that read would
  /// thaw here thawed AHEAD, on a worker, as [thawAhead] thaws it, and
  /// handed over where [thawAhead] keeps it: no hot tier, no place in line,
  /// no display cache, the kept bytes where they were. What the asker holds
  /// is outside every budget of this store (`CelLooks` holds it, and says
  /// for how long).
  ///
  /// Where the worker gave nothing — the cel moved on meanwhile, its bytes
  /// would not read — it is read here as a look always was, and that read
  /// says why: this throws what it throws.
  Future<BitmapSurface?> lookAhead(
    BrushFrameKey key, {
    required CanvasSize canvasSize,
  }) async {
    key = _canonicalize(key);
    // A use thawing it ahead ([thawAhead]) thaws it for this look too: the
    // cel is read hot once that lands, where both at once thawed it twice
    // and let one go (저장 2026-11-15 20:12). That thaw never throws.
    // ⛔No turn given up where no use thaws it: a use that came in that
    // turn would find no look to wait for ([thawAhead]) and thaw beside
    // this one — ↩️a turn was given up either way till 2026-11-20. Asked
    // each time round: the use waited for may have failed, and another
    // begun.
    while (_thawing.isRunning(key)) {
      await _thawing.runOf(key);
    }
    coolWhereTheEngineLetGo(key);
    final shell = _shellAt(key, canvasSize);
    if (shell != null) {
      return shell;
    }
    // What another look holds, or is thawing, is this one's too.
    final thawed = _thawsAt(key, canvasSize)
        ? _lookedInHand(key) ??
              await _looking.join(
                key,
                () => _thawOnAWorker(
                  key,
                  () => _keptAt(key, canvasSize),
                  (kept) => _layThawedAsAShell(key, canvasSize, kept),
                  read: CelRead.look,
                ),
              )
        : null;
    return thawed ??
        currentSurfaceWithoutReplay(
          key,
          canvasSize: canvasSize,
          read: CelRead.look,
        );
  }

  /// Keeps what the engine holds of [looked] — [key]'s pixels at
  /// [canvasSize] as a look read them at [revision] and lets them go — for
  /// the next look at the same kept bytes ([lookAhead]), which is handed
  /// them where it would thaw the file again and put every tile back on the
  /// engine (card `let-go-cels-keep-their-gpu-tiles`; 유저 2026-11-16
  /// 03:10). Nothing where the cel is hot, edited since, or kept at another
  /// size: those pixels are not what its kept bytes hold.
  void keepShellOf(
    BrushFrameKey key,
    BitmapSurface looked, {
    required CanvasSize canvasSize,
    required int revision,
  }) {
    key = _canonicalize(key);
    final ref = _keptAt(key, canvasSize);
    // In no look's hand from here ([_lookedOf]): what is kept of it is
    // its shell.
    if (ref != null && identical(_lookedOf[ref]?.target, looked)) {
      _lookedOf[ref] = null;
    }
    if (ref == null ||
        _bakedSurfaces.containsKey(key) ||
        sourceRevisionOf(key) != revision) {
      return;
    }
    final shell = _shellOfKept(key, looked, canvasSize);
    if (shell == null) {
      _shells.remove(key);
      return;
    }
    _shells[key] = (ref: ref, shell: shell);
  }

  /// [surface] made a shell of [key]'s cel ([CelShells.shellOf]): a tile
  /// of it whose slot the engine lets go reads the cel's kept bytes at
  /// [canvasSize] again ([_readAgain]), and the first slot let go is told
  /// to this store ([_shellLost]).
  BitmapSurface? _shellOfKept(
    BrushFrameKey key,
    BitmapSurface surface,
    CanvasSize canvasSize,
  ) {
    final from = _keptBytesOf(key);
    return _celShells.shellOf(
      surface,
      readAgain: () => _readAgain(from, canvasSize),
      lost: () => _shellLost(key),
    );
  }

  /// The engine let go of a slot a tile of [key]'s shell held
  /// ([CelShells.shellOf]'s `lost`): the shell kept for the next look
  /// goes now where it is whole no more — one kept since, whole, stays.
  ///
  /// 🗣️관제 (2026-12-03, card
  /// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file:
  /// 「B · C · D 순서는 그대로다」 — B, the shells go when broken). ↩️Till
  /// then one went where it was asked for next ([_shellAt]), which a cel
  /// no look comes back to never is. 🔬The Surface, a copy of the
  /// 1,500-cut file, its conte played ten seconds (h42): 20 MB of shells
  /// held at its end, three in four of them not whole.
  void _shellLost(BrushFrameKey key) {
    final kept = _shells[key];
    if (kept != null && !_celShells.isWhole(kept.shell)) {
      _shells.remove(key);
    }
  }

  /// The engine let go of a slot a tile of a look's thaw of [key] held
  /// ([_layThawedAsAShell]): what a look holds of it is handed to no other
  /// look nor use from here ([_lookedOf]) where it is whole no more, as a
  /// shell kept for the next look goes then ([_shellLost]) — the next
  /// thaws it on a worker, where a tile of it read again would decode the
  /// cel on the thread that draws.
  void _lookedLost(BrushFrameKey key) {
    final ref = _kept(key)?.ref;
    if (ref == null) {
      return;
    }
    final looked = _lookedOf[ref]?.target;
    if (looked != null && !_celShells.isWhole(looked)) {
      _lookedOf[ref] = null;
    }
  }

  /// What [key]'s shells read again from here, their cel kept as it is
  /// now ([_keptBytes]): the one it has, else one made. 🚨ONE FOR AS
  /// LONG AS THE CEL IS KEPT AS IT IS: every way what a cel is kept as
  /// changes takes it ([_holdOn] — an edit's door, and a kept cel
  /// remade, [_rewriteKeptCels]), so the one a cel has names the bytes
  /// it is kept as now
  /// (`what_a_cel_is_kept_as_goes_through_one_door_test.dart`).
  _KeptBytes _keptBytesOf(BrushFrameKey key) =>
      _keptBytes[key] ??= _KeptBytes(this, key);

  /// A cel's pixels at [canvasSize] as [from] keeps them, read again for
  /// a shell's tile whose slot the engine let go ([CelShells]) — decoded
  /// for that read alone ([CelRead.look]): the bytes held on in the
  /// run's room where an edit ended what kept them ([_heldOn]), else the
  /// cel's own, by its name.
  ///
  /// 🚨BYTES THAT WOULD NOT READ THIS MOMENT ARE SAID SO
  /// ([CelUnreadableNow] — why, and which file), as every read of kept
  /// bytes says it ([_takeKept]): the cel has not moved on. ↩️Till 12-18
  /// they read as none, and a shell's tile read while the run's room was
  /// held threw 「a shell of a cel that has moved on was read」 out of a
  /// frame's weighing, unheard, and out of a stroke, the stroke gone with
  /// no word (검증/서피스 12-18 16:24).
  ///
  /// 🚨AND SO ARE THOSE KEPT NOWHERE ANY MORE ([_lost]): mostly a content
  /// nothing asks for, its cel moved on — but where a cel shows such a tile
  /// its picture is gone, and it is told of that cel as any other that will
  /// not read. ↩️Till 12-24 it was an error with no cel in it, and one
  /// pasted cel whose source was closed kept the whole project from being
  /// saved, naming nothing (검증/서피스 12-23, card
  /// a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
  /// closes).
  static BitmapSurface _readAgain(_KeptBytes from, CanvasSize canvasSize) {
    final read = from.read;
    return read.store._readKept(read, canvasSize);
  }

  /// [_readAgain] of [from], this store's own.
  BitmapSurface _readKept(_KeptBytes from, CanvasSize canvasSize) {
    final held = from.held;
    final kept = held != null
        ? (ref: held, keptIn: CelKeptIn.runsRoom)
        : _kept(from.key);
    final BitmapSurface? surface;
    try {
      surface = held != null
          ? _readHeldOrRefused(from.key, held)
          : identical(_keptBytes[from.key], from)
          ? _asKeptReadBy(from.key, _keptPicture)
          : null;
    } on CelUnreadableNow catch (unread) {
      _refusedWhereItWaits(from, switch (kept) {
        (:final ref, :final keptIn) => (
          ref: ref,
          keptIn: keptIn,
          torn: unread.why == CelReadMiss.torn,
        ),
        null => null,
      });
      rethrow;
    }
    if (surface == null || surface.canvasSize != canvasSize) {
      _refusedWhereItWaits(from, null);
      throw _lost(from.key);
    }
    if (kept != null) {
      _readWhereItWaited(kept.ref);
    }
    return surface;
  }

  /// [_readHeld], thrown as [CelUnreadableNow] of [key] where [held]'s
  /// file would not read: bytes held on in the run's room.
  BitmapSurface _readHeldOrRefused(BrushFrameKey key, AnicelCelFileRef held) =>
      _readHeld(held) ??
      (throw _unread(
        key,
        (ref: held, keptIn: CelKeptIn.runsRoom, torn: false),
      ));

  /// 🚨THE CELS WHOSE PICTURE NOW WAITS IN THE BYTES OF [from] ARE TOLD
  /// REFUSED FOR [kept] ([celsRefusedThisMoment]) — or, null, for bytes kept
  /// nowhere any more ([_lost]) —, whichever cel's they
  /// are: one drawn on, for what its edit left ([_heldOn]), and one pasted
  /// of a kept cel, which is kept nowhere itself till a park or a save and
  /// holds that cel's very tiles ([storeCopiedPicture]) — in whichever
  /// project it was pasted: the store that reads the bytes is the one it was
  /// copied of, closed since or not. ↩️Told of that store's own cels alone
  /// till 2026-12-27, a cel pasted into another project left its frame
  /// blank with no word there, and so for good.
  ///
  /// ↩️Till 1.0.2 the refusal was told of a cel read by its own kept bytes
  /// alone ([_takeKept]): a frame standing on one of these was given up on
  /// with no cel to come back for (`FramePictures.noteFailureAt`), so the
  /// canvas stood blank with no word and stayed so once the room read
  /// (검증/서피스 2026-12-23: a cel pasted, then the room held).
  /// ⛔Not one the engine holds whole: only a step back waits, and the cel
  /// shows.
  static void _refusedWhereItWaits(_KeptBytes from, _Refused? kept) {
    for (final store in _everyStoreNow()) {
      final waiting = [
        for (final MapEntry(key: cel, value: now)
            in store._bakedSurfaces.entries)
          if (from.waitsIn(now) && !store._celShells.isWhole(now)) cel,
      ];
      for (final cel in waiting) {
        store._refusedThisMoment(cel, kept);
      }
    }
  }

  /// The bytes [ref] names read: whichever cel was refused for them
  /// ([_refusedWhereItWaits]) is no more.
  static void _readWhereItWaited(AnicelCelFileRef ref) {
    for (final store in _everyStoreNow()) {
      final read = [
        for (final MapEntry(key: cel, value: kept)
            in store._refusedNow.entries)
          if (identical(kept?.ref, ref)) cel,
      ];
      read.forEach(store._readThisMoment);
    }
  }

  /// Why [key]'s cel standing on [picture] — its hot picture, or one a way
  /// out of its window would put on it — would not read this moment: the
  /// tiles of it whose slots the engine let go read its kept bytes again
  /// ([CelShells.readWhatWasLetGo]), and those refused ([CelUnreadableNow]);
  /// null where they read, or every slot stands.
  ///
  /// 🚨Asked before an edit begins (`BrushFrameEditingCoordinator.
  /// whyAnEditOfItIsRefused`) — its window, not its stroke gone mid-way.
  CelUnreadableNow? whyItWouldNotReadNow(
    BrushFrameKey key,
    BitmapSurface picture,
  ) {
    try {
      _celShells.readWhatWasLetGo(picture);
      return null;
    } on CelUnreadableNow catch (unread) {
      return unread.askedAs(key);
    }
  }

  /// The picture [held] names in the run's room, behind this store's
  /// wall; null where its file will not read, or reads as no cel's.
  BitmapSurface? _readHeld(AnicelCelFileRef held) {
    try {
      return switch (_heldBlob(held)) {
        final blob? => _pictureOf(blob),
        null => null,
      };
    } on FormatException {
      return null;
    }
  }

  /// The bytes [held] names: those on their way to its file while they
  /// are ([_heldOnTheWay]), else its file's; null where they will not read.
  AnicelCelBlob? _heldBlob(AnicelCelFileRef held) {
    final onTheWay = _heldOnTheWay[held.filePath];
    if (onTheWay == null) {
      return _readScratchBlob(held);
    }
    try {
      return AnicelCelBlob(onTheWay.bytes());
    } on FileSystemException {
      return null;
    }
  }

  /// [key]'s shell ([keepShellOf]) where its kept bytes at [canvasSize] are
  /// still those it was read from and the engine holds every tile of it;
  /// else none, and a shell that is not so let go.
  BitmapSurface? _shellAt(BrushFrameKey key, CanvasSize canvasSize) {
    final kept = _shells[key];
    if (kept == null) {
      return null;
    }
    if (identical(kept.ref, _keptAt(key, canvasSize)) &&
        !_bakedSurfaces.containsKey(key) &&
        _celShells.isWhole(kept.shell)) {
      return kept.shell;
    }
    _shells.remove(key);
    return null;
  }

  /// [key]'s kept bytes — while they are what [keptNow] names — read
  /// ([_withKeptRead]) and thawed by [thaw], both on workers, and, where
  /// the [read] is a use, kept hot here: the surface thawed, or null when
  /// the cel moved on meanwhile (made hot, kept anew, gone) and keeps what
  /// it has, or when the bytes would not read. A look ([CelRead.look]) is
  /// handed its surface, and nothing of it is kept.
  Future<BitmapSurface?> _thawOnAWorker(
    BrushFrameKey key,
    AnicelCelFileRef? Function() keptNow,
    Future<BitmapSurface> Function(ReadBlock kept) thaw, {
    CelRead read = CelRead.use,
  }) => celThawTurns.run(() async {
    // Asked again in its turn: the cel may have moved on in the line.
    final kept = keptNow();
    if (_bakedSurfaces.containsKey(key) || kept == null) {
      return null;
    }
    bool movedOn() =>
        _bakedSurfaces.containsKey(key) || !identical(_kept(key)?.ref, kept);
    try {
      return await _withKeptRead(key, kept, (bytes) async {
        // Asked with the bytes in hand too: a cel made hot while they were
        // read is not thawed again for nothing.
        if (movedOn()) {
          return null;
        }
        final surface = await thaw(bytes);
        if (movedOn()) {
          return null;
        }
        switch (read) {
          case CelRead.use:
            _keepThawed(key, surface);
          case CelRead.look:
            _lookedOf[kept] = WeakReference(surface);
        }
        return surface;
      });
    } on Object {
      // The kept bytes stay as they are; the next read tries again.
      return null;
    }
  });

  /// [use] handed the bytes [key] is kept as by [ref], read off this thread
  /// ([WorkerFileReads.read]) into a block given back once [use] is done
  /// with it ([ReadBlock]) — null where they would not read, or where [key]
  /// no longer keeps [ref] once they are read.
  ///
  /// 🚨★★★GIVEN BACK HERE, AND ONLY HERE: [use] hands the block on to its
  /// worker by its address and never keeps it, and nothing of it is the
  /// collector's to free (h53 — [ReadBlock] has the count).
  ///
  /// 🗣️Card a-thawed-cel-is-adopted-on-the-ui-thread: these were read HERE
  /// — the saved file's through the session's one handle
  /// ([_readFileRefBytes]) — before a worker was handed them, a cel a row
  /// of a frame at once. 🔬The read alone, where the user keeps a project
  /// (a Google Drive folder, FNK_02 v35, 2026-11-15): 4.3 ms a cel the
  /// median and 112 the longest ([WorkerFileReads] holds the table).
  ///
  /// 🚨★★★A REF THE CEL NO LONGER KEEPS NAMES BYTES THAT MAY BE ANOTHER'S
  /// BY NOW ([WorkerFileReads]): a save that moves a stretch of the file
  /// moves the refs off it first and then writes over it, in another
  /// isolate, while this read is on its way. So they are handed to [use]
  /// only under the very ref they were read by — which every move
  /// re-issues ([AnicelCelFileRef.movedTo]) — and otherwise never looked
  /// at.
  ///
  /// ⚠️A worker opens the file by its name, where [_readFileRefBytes] reads
  /// through the handle the session holds — so a file whose NAME is gone
  /// (POSIX: deleted or moved under the session) reads there and not here:
  /// null, and the read that needs the cel reads it there, as after any
  /// read that fails. A park let go while a worker still reads it is left
  /// to the room's own ending, as a removal that fails is
  /// ([ScratchFile.letGo]).
  Future<T?> _withKeptRead<T>(
    BrushFrameKey key,
    AnicelCelFileRef ref,
    Future<T?> Function(ReadBlock read) use,
  ) async {
    final ReadBlock read;
    try {
      read = await WorkerFileReads.read(
        ref.filePath,
        ref.dataOffset,
        ref.length,
      );
    } on Object {
      return null;
    }
    try {
      bool keepsIt() =>
          identical(_coldCels[key], ref) || identical(_fileCels[key], ref);
      if (!keepsIt()) {
        return null;
      }
      final used = await use(read);
      if (keepsIt()) {
        _tellWhetherAsSaved(key, ref, read.bytes);
      }
      return used;
    } finally {
      read.giveBack();
    }
  }

  /// [saved] — a cel as the project file last saved it
  /// (`AnicelFileService.lastSavedOf`) — read and thawed on a worker as a
  /// kept cel is ([_layThawed]), for 마지막 저장 판 불러오기 (-Q2), and
  /// whether it is what was saved ([isNotAsSaved]). Null where it would not
  /// read, or what it read is not that cel; the error heard.
  ///
  /// ⚠️Read once, at once, and its head's key asked: a ref this store keeps
  /// none of, so a save moving the file's stretches meanwhile moves no ref
  /// of it ([_withKeptRead] hands on only bytes read under a ref kept) —
  /// what lies at its stretch by then is another cel's, or no cel.
  Future<({BitmapSurface picture, bool asSaved})?> lastSavedPicture(
    LastSavedCel saved,
  ) async {
    final (:named, :ref) = saved;
    try {
      final read = await WorkerFileReads.read(
        ref.filePath,
        ref.dataOffset,
        ref.length,
      );
      try {
        if (AnicelCelBlob(read.bytes).key != named) {
          return null;
        }
        return (
          picture: await _layThawed(read),
          asSaved: ref.holdsWhatWasSaved(read.bytes),
        );
      } finally {
        read.giveBack();
      }
    } on Object catch (error, stack) {
      CaughtErrors.hear(error, stack);
      return null;
    }
  }

  /// The kept cel [kept] holds thawed on a worker as a read here would thaw
  /// it — behind the wall there too.
  Future<BitmapSurface> _layThawed(ReadBlock kept) async {
    final reach = _pasteboardReach;
    return _adoptedBehind(
      await layCelInWorker(kept, reach: reach),
      reach,
    );
  }

  /// [kept] — [key]'s kept bytes at [canvasSize] — thawed for a look as
  /// [_layThawed] thaws it, its tiles stored on the engine as the tiles
  /// of a shell, their bytes given back by hand ([CelShells.shellsOfLaid]):
  /// a tile whose slot the engine lets go reads the cel's kept bytes again
  /// ([_readAgain]), as a shell kept for the next look does
  /// ([_shellOfKept]), and the first slot let go is told to this store
  /// ([_lookedLost]). A tile the engine did not store is adopted.
  ///
  /// Its tiles are laid where they lie in the bytes the cel was inflated
  /// into ([layLookInWorker]), the engine storing them from there; those
  /// bytes are given back once nothing waits on them ([LaidInPlace]).
  /// ⚠️Not where the store throws: what it handed the engine may be read
  /// yet, and bytes left behind are a leak where bytes given back early are
  /// a read of what is no longer there.
  ///
  /// 🚨WHERE THE ENGINE STORES NONE OF IT ([CelShells.storesLaidOf]) IT IS
  /// THAWED AS [_layThawed] THAWS IT — its tiles laid into blocks on the
  /// worker and adopted here as they are: laid in place, every one would be
  /// copied here as it was adopted.
  Future<BitmapSurface> _layThawedAsAShell(
    BrushFrameKey key,
    CanvasSize canvasSize,
    ReadBlock kept,
  ) async {
    final tileSize = _keptAt(key, canvasSize)?.tileSize;
    if (tileSize == null || !_celShells.storesLaidOf(tileSize)) {
      return _layThawed(kept);
    }
    final reach = _pasteboardReach;
    final laid = LaidInPlace(await layLookInWorker(kept, reach: reach));
    final from = _keptBytesOf(key);
    final onEngine = _celShells.shellsOfLaid(
      laid.blocks,
      cel: key.cel,
      readAgain: () => _readAgain(from, canvasSize),
      lost: () => _lookedLost(key),
    );
    try {
      return _adoptedBehind(laid.cel, reach, onEngine: onEngine);
    } finally {
      laid.adopted(onEngine);
    }
  }

  /// 🚨Through the SESSION'S handle, not a fresh open per cel.
  ///
  /// This used to `openSync`/`closeSync` around every read, which is why
  /// deleting the `.anicel` mid-session took the work with it: between two
  /// reads the app held nothing, so there was nothing to stop the delete
  /// and nothing left to read after it. See [OpenProjectFile] — including
  /// the measurement that says a full save has to make it let go first.
  static Uint8List _readFileRefBytes(AnicelCelFileRef ref) =>
      OpenProjectFile.instance.readAt(
        ref.filePath,
        ref.dataOffset,
        ref.length,
      );

  /// Parks [blob]'s bytes in the run's 이사대기 room and keeps a ref.
  ///
  /// 🚨★★★**ANSWERS FALSE WHEN THE ROOM REFUSED, AND THE CALLER MUST CARE.**
  /// A cooled cel is UNSAVED work — the archive does not hold it — so a
  /// write that fails cannot end with the blob dropped. The cooling pass
  /// parks first and only then lets go of the hot surface: over budget is
  /// a number, and losing the drawing is not.
  ///
  /// ⛔A refusal ends the WHOLE pass, not just that cel. Nothing about the
  /// next one is more likely to succeed (the room is full, read-only or
  /// gone), so carrying on asks the same failing question once per cel
  /// while the user waits.
  ///
  /// 🚨And the pass then DISARMS the next. Another pass is begun once one
  /// ends ([_cooling]) for exactly the case where a pass could not finish —
  /// which is this case, for ever: the budget is still exceeded,
  /// so it fires again immediately, fails again, and spins the isolate for
  /// as long as the room stays unwritable. A test found that as a
  /// 30-second hang; a user would have found it as a hot device.
  ///
  /// 🔬**WRITTEN ON A WORKER** (`_inTheRoom`, card
  /// a-park-writes-on-the-ui-thread, 2026-12-01). ↩️It was written on this
  /// thread, flush and all, since the cold tier left RAM (2d94ad819) — no
  /// one chose that: the map put it took the place of could not take long.
  /// 🔬S5_BA cut 352's 413 cels parked one by one on the Surface: p50 4.7 ·
  /// p90 22 · the longest 101 ms a write here, 3.3 s in all — and the
  /// cooling is asked after every cel that lands hot, a stroke's or a
  /// thaw's, so those writes fell between a stroke's events and a playing
  /// picture's frames. [holdOnAhead] had written to the room on a worker
  /// since 11-21; this is that road. The write ends after an await, so what
  /// it wrote is kept only where the cel is still [pressed], kept nowhere
  /// ([_parksAsPressed]) — else it goes, as an edit during the press already
  /// made the blob go.
  Future<bool> _storeCold(
    BrushFrameKey key,
    AnicelCelBlob blob, {
    required BitmapSurface pressed,
  }) async {
    final path = await _inTheRoom(blob.bytes);
    if (path == null) {
      return false;
    }
    if (!_parksAsPressed(key, pressed)) {
      ScratchFile.letGo(path);
      return true;
    }
    _keepCold(key, _parkedRef(path, blob));
    return true;
  }

  /// Whether the hot cel [key] is still the surface [pressed] was, kept
  /// nowhere — what a park's blob may be kept for ([_park]).
  bool _parksAsPressed(BrushFrameKey key, BitmapSurface pressed) =>
      identical(_bakedSurfaces[key], pressed) && _kept(key) == null;

  /// [blob] parked in the run's room on THIS thread and kept from there —
  /// the whole store laid at once, before anything is drawn ([restoreBaked]),
  /// where no park is under way to wait for.
  void _parkHere(BrushFrameKey key, AnicelCelBlob blob) {
    final path = ScratchCelFiles.write(blob.bytes);
    if (path != null) {
      _keepCold(key, _parkedRef(path, blob));
    }
  }

  /// [ref] — bytes already in the room, under a name of their own
  /// ([ScratchCelFiles.newPath]) — made [key]'s cold bytes, and the file it
  /// was kept in before let go, unless another cel keeps it.
  ///
  /// 🚨★★★**A PARKED FILE IS KEPT BY EVERY CEL WHOSE REF IS THAT VERY REF,
  /// AND GOES WITH THE LAST.** A copy at its source's size keeps its
  /// source's ref ([copyCel]), as a copy of a stretch of the saved file
  /// does — so "is this file still kept" is asked of [_coldCels] itself,
  /// never of a count beside it that could disagree with it.
  void _keepCold(BrushFrameKey key, AnicelCelFileRef ref) {
    if (!_parkedFileKept(ref)) {
      _coldBytes += ref.length;
    }
    final previous = _coldCels[key];
    _coldCels[key] = ref;
    if (previous != null) {
      _letGoUnlessKept(previous);
    }
    _aRestLetsItsBytesGo(key);
  }

  /// Whether a cel keeps [ref]'s file — by the very ref, the one way a
  /// parked file comes to be kept twice ([_keepCold]) —, or a save in
  /// flight is to read it still ([holdParksForSave]), or it is held on
  /// for the tiles that read it still ([_heldOn]) — a park an edit ended
  /// stays in the room for those — or for an edit to come ([_heldAhead]).
  bool _parkedFileKept(AnicelCelFileRef ref) =>
      _coldCels.values.any((kept) => identical(kept, ref)) ||
      _parksSavesRead.any((read) => read.contains(ref)) ||
      _heldOn.any((from) => identical(from.held, ref)) ||
      _heldAhead.values.any((ahead) => identical(ahead, ref));

  /// The parks each save in flight reads: the very refs its snapshot
  /// named, a set for each save ([holdParksForSave]).
  final List<Set<AnicelCelFileRef>> _parksSavesRead = [];

  /// Keeps the room's file of each of [parks] — the parks a save's
  /// snapshot named ([bakedSnapshotForSave]) — till the save is done with
  /// them, and answers the letting go, to be called once it is, written
  /// or not.
  ///
  /// 🚨★★★A SAVE READS A PARK LATE, AND A CEL LETS ITS PARK GO EARLY. The
  /// save takes its snapshot as it begins and reads the parks on its own
  /// isolate once the cels in RAM are made ready — seconds later in a big
  /// project; a change to the cel in between ends its park
  /// ([_letTheKeptGo]) and its file went at once. The save then found no
  /// file, left the cel out, and named it lost: the archive held no entry
  /// for a cel the person had when they saved (저장 2026-11-21 — every cel
  /// of an import is parked as it lands, card
  /// cel-originals-are-held-twice-in-ram-and-on-the-gpu).
  /// 🧪a_park_a_save_reads_stays_till_it_is_read_test.dart.
  ///
  /// ⚠️The very refs, as a cel keeps one: a set the save took, never a
  /// count beside [_coldCels] that could disagree with it.
  void Function() holdParksForSave(Iterable<AnicelCelFileRef> parks) {
    final read = Set<AnicelCelFileRef>.identity()..addAll(parks);
    if (read.isEmpty) {
      return () {};
    }
    _parksSavesRead.add(read);
    return () {
      _parksSavesRead.remove(read);
      read.forEach(_letGoUnlessKept);
    };
  }

  /// [ref]'s file let go, now that a cel let go of it — unless it is
  /// kept still ([_parkedFileKept]): by another cel, for a save that is
  /// to read it, or for the tiles that wait in it.
  void _letGoUnlessKept(AnicelCelFileRef ref) {
    if (_parkedFileKept(ref)) {
      return;
    }
    _coldBytes -= ref.length;
    ScratchFile.letGo(ref.filePath);
  }

  /// The ref of [blob] parked alone at [path]: one cel, one file.
  static AnicelCelFileRef _parkedRef(String path, AnicelCelBlob blob) =>
      AnicelCelFileRef(
        filePath: path,
        dataOffset: 0,
        length: blob.bytes.length,
        canvasSize: blob.canvasSize,
        tileSize: blob.tileSize,
        photoPaths: blob.photoPaths,
        showsSomething: blob.showsSomething,
      );

  /// Drops [key]'s cold ref, and the file behind it once no cel keeps it.
  void _dropCold(BrushFrameKey key) {
    final gone = _coldCels.remove(key);
    if (gone != null) {
      _letGoUnlessKept(gone);
    }
  }

  /// The blob [ref] names, read back out of the scratch room.
  ///
  /// ⛔A plain open, NOT [OpenProjectFile]: that handle is the session's
  /// hold on ONE file — the project — and pointing it at a scratch cel
  /// would drop the project's handle on every materialization and take it
  /// again on the next cel read.
  static AnicelCelBlob? _readScratchBlob(AnicelCelFileRef ref) =>
      ScratchCelFiles.read(ref.filePath);

  void _storeHot(BrushFrameKey key, BitmapSurface surface) {
    // A cel arriving in the hot tier is the app still working, which is
    // the moment to let the cooling pass try the room again — a volume
    // that was unmounted may be back, and standing down for ever would
    // turn one bad minute into a session with no cold tier at all.
    _coolingStoodDown = false;
    // Behind this store's wall, whatever it came from ([pasteboardReach]).
    final kept = _behind(surface);
    _shells.remove(key);
    _bakedSurfaces.remove(key);
    _bakedSurfaces[key] = kept;
    _hotWeights.weigh(key, kept);
    // A drawing that grew takes its room back from the movie pictures.
    _fitMovieCels();
  }

  void _removeBaked(BrushFrameKey key) {
    _bakedSurfaces.remove(key);
    _letTheKeptGo(key);
    _hotWeights.letGo(key);
    _markDirty(key);
    _noteCelContent(key);
  }

  /// Stores [surface] as the cel's baked truth (commit donations and
  /// snapshot restores land here) — always hot: it was just touched.
  void storeBakedSurface(BrushFrameKey key, BitmapSurface surface) {
    key = _canonicalize(key);
    if (identical(_bakedSurfaces[key], surface)) {
      // Re-donation of the identical truth (session seeding does this on
      // every cel view): bytes unchanged, so the cel stays CLEAN and any
      // file ref stays alive — only the LRU position refreshes. Real
      // edits always build a new immutable surface.
      _storeHot(key, surface);
      return;
    }
    // ⚠️NOTHING AT ALL — a cel that carries only texts has no tile and is
    // still a picture (유저 2026-10-06: a text is 「셀의 그림이랑 정확히
    // 동일」), and dropping it here would be a text lost on its way in.
    if (surface.holdsNothing) {
      _removeBaked(key);
      return;
    }
    _letTheKeptGo(key);
    _storeHot(key, surface);
    _markDirty(key);
    _noteCelContent(key);
    _scheduleCooling();
  }

  /// [to] in [from]'s place as [key]'s hot picture — the same pixels, held
  /// by other objects (`BrushFrameEditingCoordinator.takeToldTidied`) — and
  /// its display cache with it. ⛔NOT an edit: the cel stays as clean or as
  /// dirty as it was, at its revision, with what it keeps. False, and
  /// nothing changed, where [from] is its hot picture no longer.
  ///
  bool takeSamePicture(
    BrushFrameKey key,
    BitmapSurface from,
    BitmapSurface to,
  ) {
    key = _canonicalize(key);
    if (!identical(_bakedSurfaces[key], from)) {
      return false;
    }
    _inItsPlace(key, to);
    return true;
  }

  /// [surface] as [key]'s hot picture in its place in the line ([_storeHot]
  /// puts a cel last), weighed as what it holds, and its display cache
  /// with it: the same pixels, held by other objects — a shell
  /// ([_becomesItsShell]) or a told picture ([takeSamePicture]). ↩️Each
  /// wrote these lines itself till the second (2026-11-24, ③-1).
  void _inItsPlace(BrushFrameKey key, BitmapSurface surface) {
    _bakedSurfaces[key] = surface;
    _hotWeights.weigh(key, surface);
    if (_displayCaches.containsKey(key)) {
      storeRebuiltDisplayCache(key: key, previewSurface: surface);
    }
  }

  /// Every tile the HOT surfaces hold, into [tiles] (an identity set) — what
  /// a holder that shares tiles with this store must not count again (the
  /// app's clipboard, in the memory census). Cold and file cels hold no
  /// tile objects.
  void addHotTilesTo(Set<Object> tiles) {
    for (final surface in _bakedSurfaces.values) {
      tiles.addAll(surface.tiles.values);
    }
  }

  /// Whether a cel's HOT surface holds [tile] at [coord] — the question a
  /// copy-on-write fork makes necessary (undo-held-tile-pictures, stage 2).
  /// An independent paste or duplicate (`carryBakedPictures`) and an unlink
  /// (`UnlinkLayerCommand`) store the SAME surface under a second key, so a
  /// tile one cel's history holds alone can still be another cel's current
  /// picture. Cold and file cels hold no tile objects, so they cannot hold
  /// this one.
  bool holdsTile(TileCoord coord, BitmapTile tile) {
    for (final surface in _bakedSurfaces.values) {
      if (identical(surface.tileAt(coord), tile)) {
        return true;
      }
    }
    return false;
  }

  /// Every baked cel for the save payload: hot surfaces (the saver
  /// encodes them), cold blobs (already archive bytes — written through
  /// with ZERO re-encode) and file refs (already IN the saved .anicel; a
  /// compaction reads them back, an incremental save skips them
  /// entirely).
  ///
  /// 🚨A HOT CEL WITH A PARK IS HANDED OVER AS ITS PARK ALONE. The park
  /// is its bytes, pressed already — an edit ends it ([_letTheKeptGo]) —
  /// so the save writes it through where it would read the cel's tiles
  /// back and press them again, a shell's from the engine. Hot too only
  /// where the park's file is gone from the room: the picture is here,
  /// or on the engine, still (the save's own law for a clean cel whose
  /// file went, F-72).
  /// 🗣️유저 2026-11-21 on Q6 (card
  /// cel-originals-are-held-twice-in-ram-and-on-the-gpu): a cel made hot
  /// keeps its park. 🔢브러시/렌더링's reading of where that meets the
  /// save (Q1: 「저장과 맞닿는 곳은 저장이 같이 정한다」 — said to 저장 on
  /// the card, 11-21 04:30): the save's order, hot before cold, stands
  /// as it is.
  ///
  /// [notAsSaved] of them are not what was saved ([isNotAsSaved]): the file
  /// is to go on saying so. [keysAsSaved], of each moved since it was saved,
  /// is the key it had then ([KeysAsSaved]).
  ({
    Map<BrushFrameKey, BitmapSurface> hot,
    Map<BrushFrameKey, AnicelCelFileRef> cold,
    Map<BrushFrameKey, AnicelCelFileRef> fileRefs,
    Set<BrushFrameKey> notAsSaved,
    Map<BrushFrameKey, BrushFrameKey> keysAsSaved,
    Map<BrushFrameKey, int> dirtyTicks,
  })
  bakedSnapshotForSave() {
    _homes.clear();
    return (
      hot: Map.fromEntries(_hotTheSaveReads),
      cold: {..._coldCels},
      fileRefs: {..._fileCels},
      notAsSaved: {..._notAsSaved},
      keysAsSaved: _keysAsSaved.asASaveBegins(),
      // The dirty keys WITH their edit marks — what [adoptSavedFile] needs
      // to tell "written by this save" apart from "edited while it ran".
      dirtyTicks: {
        ..._dirtySinceSave,
      },
    );
  }

  /// The hot cels a save reads the tiles of ([bakedSnapshotForSave]): each
  /// but one handed over as its park.
  Iterable<MapEntry<BrushFrameKey, BitmapSurface>> get _hotTheSaveReads =>
      _bakedSurfaces.entries.where((entry) => !_parkIsThere(entry.key));

  /// How many tiles of the pictures a save of this store would read lost
  /// their landing with a device ([EngineTileLedger.lostItsLanding]) — the
  /// drawing's: a text's plate is baked again from its words.
  ///
  /// ⚠️Asked once [EngineTileLedger.readHereWhatWentWithItsDevice] has
  /// read what a device took: a tile not read yet has no mark.
  int tilesThatLostTheirLanding() => _hotTheSaveReads
      .expand((entry) => entry.value.tiles.values)
      .where(EngineTileLedger.lostItsLanding)
      .length;

  /// Whether [key] is parked and its park's file stands in the room — what
  /// a save asks of a park before it takes the park for a cel that is hot
  /// too ([bakedSnapshotForSave]). No where it cannot be asked: the cel's
  /// own tiles are then what is written.
  bool _parkIsThere(BrushFrameKey key) {
    final parked = _coldCels[key];
    return parked != null && BusyFile.stands(parked.filePath);
  }

  void _clearAllTiers() {
    _dropMovieCels();
    // 🚨★★★**THE FILE REFS GO, SO THE FILE GOES.** A handle nobody can read
    // through still keeps the OS from letting the file be deleted or moved.
    // Holding it past this point is not protection, it is a lock on a file
    // this session has closed.
    //
    // 🧪Found by a test, not by reasoning: `load_heals_mismatched_cels_test`
    // could not delete its own temp folder afterwards. That is exactly what
    // a user closing a project and then tidying the folder would hit.
    //
    // ⚠️**EVERY cel store of a session shares the one handle** — the main
    // cel store and each sheet's ink store, all holding refs into the SAME
    // `.anicel` (one open fills them all: `ProjectFileDoor.settle`). So
    // this is not「nothing can name the file any more」, it is「this store
    // cannot」, and it is only the whole truth because the product always
    // fills them together — and, since a file opens as a session of its own
    // (I-7), only once. ⛔Nothing rests on that: letting go early costs one
    // re-open on the next sibling's read, which is why the release is not
    // counted.
    //
    // ↩️It was UNCONDITIONAL — the one handle, whatever it held. With a
    // project per tab (I-7) that let go of every OTHER tab's file too, so it
    // lets go of the files THIS store read from and no others.
    releaseFilesReadFrom();
    _letGoOfEveryCel();
    // R27 #13: a whole-store swap (project open) is one crossing for
    // every cel there was — one bump covers the lot.
    _crossing.addAll(_celsWithContent);
    _celsWithContent.clear();
    _announceCrossings();
  }

  /// A CLOSED project's store lets go of every cel it holds — and the
  /// engine gives back its parking once the collector has found them
  /// ([DrawingEngines.giveBackOnceCollected]).
  ///
  /// 🗣️유저 2026-10-29 (F-505): 「무거운거 닫으면 … 초기프로젝트분만큼만
  /// 메모리 존재해야하는데 무거운 프로젝트의 메모리가 아직 남아있는듯함」.
  /// 🔬Measured (a heavy tab closed beside an empty one, two collections
  /// after): the session disposed, its store still holding 3,262MB of hot
  /// cels — whatever still reached the closed session reached them, and the
  /// panel read them as 「엔진·폰트·프레임워크」. A closed project's pictures
  /// go at the close, whoever still holds its session.
  ///
  /// ⚠️After its files are released (`EditorSessionManager`'s teardown reads
  /// [filesReadFrom] first) and announcing nothing: nobody listens to a
  /// closed project's crossings.
  void dispose() {
    for (final surface in [..._bakedSurfaces.values, ..._movieCels.values]) {
      DrawingEngines.giveBackOnceCollected(surface);
    }
    _dropMovieCels();
    _letGoOfEveryCel();
    // Its session's: a tile that waits still ([_heldOn]) reaches this
    // store, and is not to keep a closed session with it.
    _celsStoodOn = null;
    setLinkResolver(null);
    if (_heldOn.isNotEmpty) {
      _closedHoldingOn.add(this);
      // Of a store still open, which may keep it already.
      _celShells.restBeforeLong();
    }
    _refusedNowMoved.dispose();
  }

  /// The closed stores that hold bytes on still ([_heldOn]) for a tile
  /// another project or the clipboard has: no canvas rests on one, so a
  /// rest of any store asks them ([letGoOfBytesTheEngineHolds]).
  static final Set<BrushFrameStore> _closedHoldingOn = {};

  /// Every cel goes, whichever way the store is emptied — its project
  /// closed ([dispose]), or another laid in its place ([_clearAllTiers]).
  ///
  /// 🚨THE BYTES A TILE A COPY TOOK WAITS IN STAY TILL THE LAST SUCH TILE
  /// GOES, NOT TILL ITS STORE DOES: each cel's kept bytes go through the
  /// one door ([_holdOn]), as an edit's do. A picture is handed on by its
  /// surface ([pictureForACopy]) — a paste into another project
  /// (`carryBakedPictures`), what the clipboard holds — and its tiles hold
  /// no byte: they read what the cel they came of is kept as. ↩️Till 1.0.2 all of it was cleared here: a
  /// cel pasted into another project read as 「a shell of a cel that has
  /// moved on」 once its source was closed and the engine let its slots go
  /// — its picture nowhere, and every save of the project it was pasted in
  /// refused (공통 2026-12-23, card a-cel-pasted-into-another-project-
  /// loses-its-picture-once-its-source-closes).
  ///
  /// ⛔Not handed to whoever holds one, found by asking them (관제
  /// 2026-12-23): the other stores, their undo, the clipboard, each way a
  /// picture comes to be held anew — one not asked loses its picture. A
  /// tile lives for as long as anything holds it, and that is what is
  /// asked.
  ///
  /// ⚠️OF THE TILES A COPY TOOK, NO OTHER (관제 the same day): one of the
  /// project's own lives till the collector finds it, so asked of every
  /// tile a close wrote to the disk each kept cel anyone had looked at and
  /// the collector had not come to — of a project nothing was ever copied
  /// of, and never the same twice.
  ///
  /// 🚨AND EVERY OTHER PARK'S FILE GOES WITH ITS CEL, as an edit's does
  /// ([_letGoUnlessKept]): held on still for such a tile, or for a save
  /// that reads it yet ([holdParksForSave]), it goes with the last of
  /// those. ↩️Till 2026-12-27 the refs alone were cleared, and each park
  /// lay in the run's room till the app was closed (card
  /// a-closed-projects-parked-cels-stay-on-the-disk-till-the-app-ends) —
  /// every cel of an import closed unsaved, parked as it landed.
  void _letGoOfEveryCel() {
    for (final from in [..._keptBytes.values, ..._heldOn]) {
      from.tiles.removeWhere(
        (taken) => !(taken.tile.target?.isCopied ?? false),
      );
    }
    for (final key in _keptBytes.keys.toList()) {
      _holdOn(key);
    }
    _heldAhead.keys.toList().forEach(_letTheAheadGo);
    if (_refusedNow.isNotEmpty) {
      _refusedNow.clear();
      _refusedNowMoved.value += 1;
    }
    if (_notAsSaved.isNotEmpty) {
      _notAsSaved.clear();
      _notAsSavedMoved.value += 1;
    }
    _frames.clear();
    _revisionsMoved += 1;
    clearDisplayCaches();
    _bakedSurfaces.clear();
    _shells.clear();
    // Each park once, a file kept twice too — and asked with no cel left.
    final parks = Set<AnicelCelFileRef>.identity()..addAll(_coldCels.values);
    _coldCels.clear();
    parks.forEach(_letGoUnlessKept);
    _fileCels.clear();
    _hotWeights.clear();
    _dirtySinceSave.clear();
    _keysAsSaved.clear();
    _dropCutAhead(_cutAhead);
    _cutAhead = null;
    _movedAhead.clear();
    _fittedAhead.clear();
  }

  /// Replaces the WHOLE store with [cels] parked in the run's room on THIS
  /// thread ([_parkHere]), kept behind [pasteboardReach]: the tests' seed
  /// (`parkCold`). ↩️Nothing in the app has called it since the open read
  /// its cels where the file keeps them (R22-C, fdd328bad); 🔢저장
  /// 2026-12-01 (card
  /// an-edit-of-a-kept-cel-writes-its-room-copy-on-the-ui-thread) kept it
  /// for 97 calls in 50 files, which seed a store in one step, no await.
  void restoreBaked(
    Map<BrushFrameKey, AnicelCelBlob> cels, {
    PasteboardReach pasteboardReach = PasteboardReach.whole,
  }) => _restoreAll(cels, _parkHere, pasteboardReach);

  /// Replaces the WHOLE store with FILE-BACKED cels (project open,
  /// R22-C): near-zero RAM — every cel reads from the .anicel on first
  /// access. No temp files, ever. They are kept behind [pasteboardReach] —
  /// the project's, which the file's cels were saved at.
  ///
  /// [from]: the file, and what it calls their pictures ([namesInFile]) —
  /// each by its own key, given none.
  void restoreFromFile(
    Map<BrushFrameKey, AnicelCelFileRef> cels, {
    PasteboardReach pasteboardReach = PasteboardReach.whole,
    CelsFile? from,
  }) {
    _restoreAll(cels, (key, ref) => _fileCels[key] = ref, pasteboardReach);
    _celsFile = from;
  }

  /// The file this store's refs were last taken from: the one it was opened
  /// from, or was saved into since.
  CelsFile? _celsFile;

  /// What that file calls the pictures it holds: the next save asks which of
  /// them it will call otherwise.
  CelNamesInFile get namesInFile => _celsFile?.names ?? CelNamesInFile.none;

  /// What the file at [path] calls the pictures it holds — null for another
  /// than that one, which this store cannot tell of.
  CelNamesInFile? namesIn(String path) => switch (_celsFile) {
    final file? when namesTheSameFile(file.path, path) => file.names,
    _ => null,
  };

  /// The whole-store swap both entry points are: every tier cleared, the
  /// store's wall set at [reach] — every picture is new, so none stands at
  /// another — then each cel given a revision of its own ([_nextRevision]) and
  /// [place]d in the tier its payload belongs to.
  ///
  /// ⚠️[place] runs BEFORE [_noteCelContent], which asks
  /// [celHasRenderableContent] — and that reads the tiers.
  void _restoreAll<T>(
    Map<BrushFrameKey, T> cels,
    void Function(BrushFrameKey key, T cel) place,
    PasteboardReach reach,
  ) {
    _clearAllTiers();
    _pasteboardReach = reach;
    for (final entry in cels.entries) {
      _put(
        entry.key,
        BrushFrameDrawingState(
          key: entry.key,
          sourceRevision: _nextRevision(),
        ),
      );
      place(entry.key, entry.value);
      _noteCelContent(entry.key);
    }
  }

  /// After a successful save: every saved cel gains a file ref (hot
  /// cels KEEP their surface — hot + ref coexist until cooling drops
  /// the bytes for free), cold blobs are redundant with the file and
  /// drop, and the SNAPSHOT'S dirty marks clear — the next incremental
  /// save starts from what changed since.
  ///
  /// [dirtyTicksAtSnapshot] is this save's own capture (what
  /// [bakedSnapshotForSave] returned when it began). A cel whose edit
  /// tick moved past its captured mark was edited WHILE the save ran; its
  /// ref describes the pre-edit bytes and must not adopt. Adopting it —
  /// which the wholesale `_dirtySinceSave.clear()` here used to pair with
  /// — marked the stroke clean (the next incremental save skipped it) and
  /// handed cooling a "free drop" that reverted the pixels to the file's:
  /// total, silent loss of the edit. The pen already down when Ctrl+S
  /// fired was the reachable case. The cel stays hot and dirty instead,
  /// and the next save writes it.
  ///
  /// [into]: the file, and what it calls the pictures it holds from here on
  /// ([namesInFile]) — each by its own key, given none.
  void adoptSavedFile(
    Map<BrushFrameKey, AnicelCelFileRef> saved, {
    required Map<BrushFrameKey, int> dirtyTicksAtSnapshot,
    CelsFile? into,
  }) {
    _celsFile = into;
    bool editedSinceSnapshot(BrushFrameKey key) =>
        _editedSince(key, dirtyTicksAtSnapshot);
    // Taken while the save ran: what it named home may be gone ([_homes]).
    _homes.clear();
    _keysAsSaved.written();
    for (final entry in saved.entries) {
      if (editedSinceSnapshot(entry.key)) {
        continue;
      }
      _dropCold(entry.key);
      _fileCels[entry.key] = entry.value;
      _aRestLetsItsBytesGo(entry.key);
      // R27 #13: a ref landing on a key that held no tier at all is a
      // crossing (the cel emptied between the save snapshot and this
      // adoption), and this was the other silent tier move the timeline
      // never heard. No-op for the everyday save, where the cel is
      // already hot or cold.
      _noteCelContent(entry.key);
    }
    // The dirty CLEAR follows the same law, key by key. Keys the snapshot
    // captured (written or removed by this save) go clean unless re-edited
    // since; keys that went dirty during the save keep their mark.
    for (final entry in dirtyTicksAtSnapshot.entries) {
      if (!editedSinceSnapshot(entry.key)) {
        _dirtySinceSave.remove(entry.key);
      }
    }
  }

  /// Every cel the file does not hold under its name — moved to another
  /// frame, or copied — that is kept by a ref a save found and wrote anew:
  /// it is kept by that save's from here on. [was] the refs the save
  /// found, [now] the refs of what it wrote.
  ///
  /// 🚨Of one moved or copied WHILE the save ran the save knows nothing, so
  /// it has no ref for it to adopt — and it reads by the very ref the cel
  /// it came of was read by, which names the file from before. 🐛Where a
  /// whole write had put another file in that one's place it read the new
  /// file at an offset of the old: its picture was gone, and each save
  /// after threw on it (저장 2026-12-25, card
  /// a-picture-moved-while-its-whole-file-is-written-is-lost).
  ///
  /// ⚠️Refs only: it is as unsaved as it was.
  void unsavedRefsFollow(
    Map<BrushFrameKey, AnicelCelFileRef> was,
    Map<BrushFrameKey, AnicelCelFileRef> now,
  ) {
    // Asked of the unsaved cels, the few: [was] is walked — 277,125 refs at
    // 1500 cuts — only where one of them is kept in a file.
    final homes = Map<AnicelCelFileRef, AnicelCelFileRef?>.identity();
    for (final key in _dirtySinceSave.keys) {
      if (_fileCels[key] case final ref?) {
        homes[ref] = null;
      }
    }
    if (homes.isEmpty) {
      return;
    }
    for (final MapEntry(:key, value: ref) in was.entries) {
      if (homes.containsKey(ref)) {
        homes[ref] = now[key] ?? homes[ref];
      }
    }
    for (final key in _dirtySinceSave.keys) {
      if (homes[_fileCels[key]] case final home?) {
        _fileCels[key] = home;
      }
    }
  }

  /// The files this store's clean cels read from — the project file, or a
  /// copy a save moved them onto.
  Set<String> get filesReadFrom => {
    for (final ref in _fileCels.values) ref.filePath,
  };

  /// Lets go of the held handle on every file in [filesReadFrom] — the
  /// store's own, and no other open project's (see [OpenProjectFile]).
  void releaseFilesReadFrom() {
    for (final path in filesReadFrom) {
      OpenProjectFile.instance.releaseFor(path);
    }
  }

  /// Moves every ref into [from] onto [to] — same offsets, same lengths,
  /// nothing else touched: the bytes at [to] are a copy of [from] (the
  /// save's rescue of a file whose name vanished while the session held it;
  /// see `AnicelFileService.save`).
  ///
  /// ⛔Not [adoptSavedFile]: adopting CLEARS the dirt of what it adopts, and
  /// nothing was saved here — what was drawn since the last save is exactly
  /// as unsaved as it was.
  ///
  /// ⚠️The exact string, on purpose: every ref and the held path are made
  /// from the same argument (the save's `filePath`, the opened path), so
  /// there is no second spelling to normalise away.
  void repointFileRefs(String from, String to) {
    if (_celsFile case final file? when file.path == from) {
      _celsFile = (path: to, names: file.names);
    }
    for (final entry in _fileCels.entries.toList()) {
      final ref = entry.value;
      if (ref.filePath == from) {
        _fileCels[entry.key] = ref.movedTo(filePath: to);
      }
    }
  }

  /// Every ref into a file [inFile] accepts whose bytes were at a DATA
  /// offset in [moved] now reads them where they went — whatever key holds
  /// it (a rekeyed cel still points at its old name's bytes).
  ///
  /// 🚨★★★THE SAVE WAITS FOR THIS BEFORE IT WRITES OVER THE OLD BYTES. The
  /// in-place push-down (유저 2026-09-23, deleting-save-compacts-Q1) moves
  /// entries these refs read from, in another isolate, while the session
  /// keeps drawing and reading cold cels. A ref still aimed at the old
  /// offset once the next round had landed there would decode someone
  /// else's bytes as this picture — and the next save would write that back
  /// as the cel. `compactAnicelInPlace` announces each round's moves and
  /// does not continue until this has run.
  ///
  /// ⚠️Refs only. Clean or dirty is unchanged: the bytes are the same bytes.
  void relocateFileRefs(
    bool Function(String path) inFile,
    Map<int, AnicelRelocation> moved,
  ) {
    for (final entry in _fileCels.entries.toList()) {
      final ref = entry.value;
      if (!inFile(ref.filePath)) {
        continue;
      }
      final to = moved[ref.dataOffset];
      if (to == null) {
        continue;
      }
      _fileCels[entry.key] = ref.movedTo(
        dataOffset: to.dataOffset,
        length: to.length,
      );
    }
  }

  /// Lets go of the cels a save could not carry forward — each was only a
  /// ref into a file that is gone, descriptor and all
  /// (`AnicelFileService.save` returns them).
  ///
  /// 🚨★★★**THE REF DID NOT POINT AT NOTHING — IT POINTED INTO THE NEW
  /// FILE.** The save that reported the loss had just written a fresh
  /// archive at that very path, so the old offset landed inside whatever
  /// sits there now, and the next save APPENDED onto that file carrying the
  /// ref forward as this cel (F-72 follow-up, 2026-09-11). The pixels were
  /// gone either way; what goes here is the claim that they are still at
  /// that offset. The cel reads as empty from now on, which is what the
  /// person was told.
  void forgetCelsLostWithTheirFile(Iterable<BrushFrameKey> keys) {
    for (final key in keys) {
      if (_letTheFileRefGo(key) != null) {
        _noteCelContent(key);
      }
    }
  }

  /// Whether [a] and [b] show one picture — asked of two cels that were one
  /// and may have been drawn on apart since — as far as it is known with
  /// nothing read: null where only their bytes say it
  /// ([readWhetherOnePicture]).
  ///
  /// ⚡A cel copied and never drawn on is kept as its source is, the same
  /// surface or the same stretch of the file, and is known by that.
  bool? knownToShowOnePicture(BrushFrameKey a, BrushFrameKey b) {
    final one = _canonicalize(a);
    final other = _canonicalize(b);
    final shows = celHasRenderableContent(one);
    if (!shows || !celHasRenderableContent(other)) {
      return shows == celHasRenderableContent(other);
    }
    if (_kept(one)?.ref case final kept?
        when kept.isWhere(_kept(other)?.ref)) {
      return true;
    }
    final (hot, hotToo) = (_bakedSurfaces[one], _bakedSurfaces[other]);
    return hot == null || hotToo == null ? null : hot == hotToo;
  }

  /// [knownToShowOnePicture], read where it has to be: what the store keeps
  /// of the two off this thread, a cel's turn at a time ([celThawTurns]),
  /// and nothing of it kept hot.
  ///
  /// 🔬A hundred cels of 2560×1440 a save wrote apart, asked here one by one
  /// on this thread: 4.0–5.2 s (the Surface, `flutter test`, 2026-12-31).
  /// Two whose bytes are one's re-named ([AnicelCelBlob.isPressedAs]) are
  /// known by them, unthawed.
  ///
  /// ⚠️Two that will not read are not said to be one.
  Future<bool> readWhetherOnePicture(BrushFrameKey a, BrushFrameKey b) =>
      celThawTurns.run(() async {
        if (knownToShowOnePicture(a, b) case final known?) {
          return known;
        }
        try {
          return await _withThePictureOf(
                _canonicalize(a),
                (one, blob) => _withThePictureOf(
                  _canonicalize(b),
                  (other, itsBlob) async =>
                      blob != null &&
                          itsBlob != null &&
                          blob.isPressedAs(itsBlob) ||
                      await one() == await other(),
                ),
              ) ??
              false;
        } on Object catch (unread, stack) {
          CaughtErrors.hear(unread, stack);
          return false;
        }
      });

  /// [use] handed what makes the picture of [key], and the bytes it is kept
  /// as where it is not hot — null where those would not read
  /// ([_withKeptRead]).
  Future<T?> _withThePictureOf<T>(
    BrushFrameKey key,
    Future<T?> Function(
      Future<BitmapSurface> Function() picture,
      AnicelCelBlob? kept,
    )
    use,
  ) async => switch ((_bakedSurfaces[key], _kept(key)?.ref)) {
    (final hot?, _) => await use(() async => hot, null),
    (null, final ref?) => await _withKeptRead(
      key,
      ref,
      (read) => use(() => _layThawed(read), AnicelCelBlob(read.bytes)),
    ),
    (null, null) => null,
  };

  /// Whether the cel shows ANY picture content — the composite/export/
  /// fill resolvers' emptiness oracle. Every tier counts: representation
  /// is not existence.
  bool celHasRenderableContent(BrushFrameKey key) =>
      _showsSomething(_canonicalize(key));

  /// [celHasRenderableContent] of the cel kept under [key] itself.
  bool _showsSomething(BrushFrameKey key) {
    // A MOVIE cel has a picture before it is decoded. Answering "empty"
    // would let the display cache bank a blank stand-in as VALID — and a
    // valid cache is exactly what stops anyone looking again.
    if (movieCelOf(key.pictureId.cel) != null) {
      return true;
    }
    final baked = _bakedSurfaces[key];
    if (baked != null) {
      // 🚨A CLEARED CEL STILL HAS A SURFACE. 픽셀 비우기 writes alpha 0 across
      // the tiles and puts them straight back — it cannot drop them, because
      // undo computes its walk from the tiles that EXIST (see
      // `celPixelWalkFor`, and the round carded as `undo-weight`). So map
      // membership alone answered 「그려짐」 about a cel with nothing left in
      // it: the block stayed white and the pixel buttons stayed lit (유저
      // 2026-08-27: 「삭제눌렀으면 그림이 사라진거니 블록이 회색되고 버튼도
      // 비활성화되야하는데 둘다 아님」).
      // As it shows NOW: a tile whose ink is still to be told shows ink, as
      // under the pen, and the cel is asked again once told
      // ([_askAgainOnceTold]).
      return baked.showsSomethingNow;
    }
    // ⛔Cold and file-backed cels are NOT asked by decoding: that would
    // MATERIALIZE every cel of the project, and this is called per visible
    // block. They answer with what their head kept — the same question,
    // asked of the picture the moment its bytes were written
    // ([AnicelCelFileRef.showsSomething]).
    // ↩️They answered by membership until 2026-10-24, on the premise that
    // they were written from a surface that had ink. Three roads write one
    // that has none — the cooling pass, a wall that shrinks past a cel's
    // only lines, and a save of a cleared cel opened again — and each such
    // block read 「그려짐」 again (board a-cooled-empty-cel-reads-drawn).
    return _kept(key)?.ref.showsSomething ?? false;
  }

  /// The cel's current pixels: a VALID display cache at [canvasSize]
  /// first (donations keep it fresh), else the baked truth (a cold cel
  /// materializes if its recorded size matches). Null = the cel is empty
  /// (or sized for another canvas — resize flows reseed). [read] as
  /// [bakedSurfaceOrNull]'s.
  BitmapSurface? currentSurfaceWithoutReplay(
    BrushFrameKey key, {
    required CanvasSize canvasSize,
    CelRead read = CelRead.use,
  }) {
    key = _canonicalize(key);
    return switch (_tierAt(key, canvasSize)) {
      _HeldAt.preview => validPreviewSurfaceOrNull(key),
      _HeldAt.movie => _movieReadAsUse(key),
      _HeldAt.hot || _HeldAt.kept => bakedSurfaceOrNull(key, read: read),
      _HeldAt.refusedMovie || null => null,
    };
  }

  /// Whether [key]'s pixels are held at [canvasSize] in some tier — what
  /// [currentSurfaceWithoutReplay] reads there. One it read as nothing
  /// that is held so was not read THIS time: kept bytes that would not
  /// read a moment ([_takeKeptOrNull]), which the next read tries again —
  /// or a movie's picture that cannot be had ([refuseMovieCel]).
  bool holdsAt(BrushFrameKey key, CanvasSize canvasSize) =>
      _tierAt(_canonicalize(key), canvasSize) != null;

  /// Why [key] — held at a size a read of it answered none at ([holdsAt])
  /// — was not read: only its kept bytes answer none so, a park or a
  /// stretch that would not read this moment, and it is said of them as a
  /// read of them throws it ([_takeKept]) — or of those it was refused for
  /// ([celsRefusedThisMoment]), which a cel drawn on is kept in no more.
  /// Its file is asked, its bytes are not read again. A movie's that cannot
  /// be had ([refuseMovieCel]) is said of its movie.
  CelUnreadableNow unreadNow(BrushFrameKey key) {
    final cel = _canonicalize(key);
    if (_movieCelsRefused[cel] case final refused?) {
      return CelUnreadableNow(key, why: refused, keptIn: CelKeptIn.movie);
    }
    if (_refusedNow[cel] case final refused?) {
      return _unread(key, refused);
    }
    return switch (_kept(cel)) {
      (:final ref, :final keptIn) => _unread(
        key,
        (ref: ref, keptIn: keptIn, torn: false),
      ),
      null => _lost(key),
    };
  }

  /// Whether [key]'s pixels at [canvasSize] are only its kept bytes — none
  /// of them in hand: what a thaw ahead that would not read leaves it as
  /// ([thawAhead]), the read here then the one that says why.
  bool keepsOnlyItsBytesAt(BrushFrameKey key, CanvasSize canvasSize) =>
      _tierAt(_canonicalize(key), canvasSize) == _HeldAt.kept;

  /// The tier [key]'s pixels at [canvasSize] are read from — the ONE order
  /// [currentSurfaceWithoutReplay] reads by and [holdsAt] asks — or null
  /// where none holds them at that size: an empty cel, or one held at
  /// another size till a resize reseeds it.
  _HeldAt? _tierAt(BrushFrameKey key, CanvasSize canvasSize) {
    if (validPreviewSurfaceOrNull(key)?.canvasSize == canvasSize) {
      return _HeldAt.preview;
    }
    if (_movieCels[key] case final movie?) {
      return movie.canvasSize == canvasSize ? _HeldAt.movie : null;
    }
    if (_movieCelsRefused.containsKey(key)) {
      return _HeldAt.refusedMovie;
    }
    if (_bakedSurfaces[key] case final hot?) {
      return hot.canvasSize == canvasSize ? _HeldAt.hot : null;
    }
    return _keptAt(key, canvasSize) == null ? null : _HeldAt.kept;
  }

  /// [key]'s movie picture, read as a use: it goes back in as the newest.
  BitmapSurface _movieReadAsUse(BrushFrameKey key) {
    final movie = _movieCels.remove(key)!;
    return _movieCels[key] = movie;
  }

  // --- Cooling (hot → cold) -------------------------------------------

  /// The cooling passes: one at a time, and another once one ends while
  /// the budget is still exceeded — work stored while it ran, or that it
  /// could not cool yet.
  late final _cooling = OnePassAtATime(
    due: () => !_coolingStoodDown && _nextToCool() != null,
    pass: _coolAPass,
  );

  /// The hot cel the cooling takes next — the least recently used — or null
  /// where it has none to take: the budget holds, or what is left of the hot
  /// cels is none of its.
  ///
  /// The most recently used never is — the one being painted must not thrash
  /// even if it alone exceeds the budget. 🚨NOR ONE A CANVAS STANDS ON, once
  /// it is kept ([_mayLeave]): past the budget it is parked as any other, and
  /// the rest its park asks for lets its bytes go. ↩️It was cooled till
  /// 2026-12-20, and what a frame holds from drawing to drawing is what was
  /// used longest ago: hot no more, its slots were a full pool's to let go
  /// (`TilesStoodOn`), and a stroke's next step read the whole cel again on
  /// the thread that draws. 🔬The Surface, S5_BA cut 352 at the lowest
  /// allowance: 7 strokes of 18 held one frame 51 to 77 ms so, and none at
  /// the allowance it comes with (card
  /// a-stroke-stalls-a-tenth-of-a-second-at-the-lowest-allowance).
  BrushFrameKey? _nextToCool() {
    if (_hotWeights.bytes <= hotCelByteBudget) {
      return null;
    }
    final stood = _stoodOn();
    for (final key in _bakedSurfaces.keys.take(_bakedSurfaces.length - 1)) {
      if (_kept(key) == null || !stood.contains(key)) {
        return key;
      }
    }
    return null;
  }

  /// Whether the hot cel [key] may go from here: kept, and no canvas stands
  /// on it now — what a park is asked again once it is made, the canvas free
  /// to have come to the cel meanwhile.
  bool _mayLeave(BrushFrameKey key) =>
      _kept(key) != null && !_stoodOn().contains(key);

  /// Completes when no cooling pass is running (tests).
  Future<void> drainCooling() => _cooling.settled();

  /// Set when a pass could not park a cel — refused, or thrown — and
  /// cleared by anything that could plausibly change the answer — a new
  /// edit, a project swap.
  ///
  /// ⛔Without it the next pass is an infinite loop: the pass stands down
  /// BECAUSE the budget is still exceeded, which is the very condition the
  /// next one is begun on. A pass that throws before its first wait (a
  /// cel's read back from the engine, flip lane ⓓ) spun it on microtasks
  /// and starved the screen.
  bool _coolingStoodDown = false;

  void _scheduleCooling() => unawaited(_cooling.ask());

  Future<bool> _coolAPass() async {
    try {
      await _coolLoop();
    } on Object {
      _coolingStoodDown = true;
      rethrow;
    }
    return true;
  }

  /// [surface]'s blob pressed to park ([blobPressedOnAWorker]), or null
  /// where the engine will not give it back: no one waits on a cooling pass
  /// to be told, so that ends the pass as a refused park ends it, the cel
  /// still hot (저장's review of the flip lane, 11-09).
  Future<AnicelCelBlob?> _pressedToPark(
    BrushFrameKey key,
    BitmapSurface surface,
  ) async {
    try {
      return await blobPressedOnAWorker(key, surface);
    } on GpuReadFailed {
      return null;
    }
  }

  /// Lets go of the hot cel [key], one kept — in the saved file, or
  /// parked in the run's room: clean of those bytes, as an edit ends
  /// them ([_letTheKeptGo]) —, for nothing: what keeps it has its exact
  /// bytes. One a use took as its shell ([_usedAsItsShell]) is the
  /// looks' shell again: what the engine holds of it stays for the next
  /// of either.
  void _coolTheKept(BrushFrameKey key) {
    final cooled = _bakedSurfaces.remove(key);
    _hotWeights.letGo(key);
    _displayCaches.remove(key);
    // ⛔Not one with bytes here — handed where the room held none
    // ([_hand]): a shell is kept outside every budget because it holds
    // none. ⛔Nor one the engine let a slot of go while it was hot: that
    // was told then ([_shellLost]), and it is told once.
    if (cooled != null &&
        (_keptBytes[key]?.tiles.isNotEmpty ?? false) &&
        cooled.keptTileBytes == 0 &&
        _celShells.isWhole(cooled)) {
      _shells[key] = (ref: _kept(key)!.ref, shell: cooled);
    }
  }

  /// Cools LRU hot cels until the budget holds, one at a time: snapshot
  /// bytes on the main isolate, COMPRESS in a background isolate, then
  /// commit the swap ONLY if the cel's surface is still the identical
  /// object (a donation in between wins and the stale blob is dropped).
  ///
  /// 🚨★★★**THIS IS WHERE A CEL'S CODEC IS DECIDED — not at save time.**
  /// A save passes a cold blob through byte-for-byte, so whatever this
  /// wrote is what the .anicel gets. Two consequences worth knowing:
  ///
  /// • The isolate finds the engine's compressor by its code asset, as the
  ///   main isolate does. If it could not, every cel would cool wrong and
  ///   only a test would say so — `the_cooling_path_is_zstd_test` holds a
  ///   background isolate's cooled cel to zstd. ↩️Until the connection round
  ///   (connection-round-checklist H) it re-probed for the C engine, and a
  ///   miss there cooled every cel to deflate in silence.
  /// • A「save at maximum compression」cannot be a flag on the save: the
  ///   cold and file-ref tiers hand over bytes that were compressed here,
  ///   minutes earlier, at zstd's one level (native/compress's `compress`).
  /// Which goes next is [_nextToCool]'s.
  ///
  /// ⛔Not the shared LRU (board every-bounded-cache-is-one-lru — decided
  /// on storyboard-thumbnails-let-go-by-the-one-order, 2026-10-16): the
  /// same order, a different walk. A cel is let go of only once its park
  /// has said yes, after an await, and a refusal stands the whole pass
  /// down — a cache that lets go the moment it is over its limit cannot
  /// keep that order. A third cache of this shape is when to share one.
  Future<void> _coolLoop() async {
    for (var key = _nextToCool(); key != null; key = _nextToCool()) {
      // 🚨★★★**PARK IT BEFORE LETTING GO OF IT.** These bytes are
      // UNSAVED — the archive does not hold them — so the order here is
      // the difference between over budget and a lost drawing. The old
      // shape could not fail (the blob went into a map), and it dropped
      // the hot surface first; a write can fail, so the drop happens
      // only once the park has answered yes: the cel is KEPT from there,
      // and let go as any kept cel is, for nothing.
      // ⛔Park BEFORE letting go — see [_storeCold] for why a refusal
      // ends the whole pass rather than skipping one cel.
      if (_kept(key) == null && !await _park(key)) {
        return;
      }
      // Not one a donation came to while it was pressed: that one is
      // hot, unkept, and last in the line.
      if (_mayLeave(key)) {
        _coolTheKept(key);
      }
    }
  }

  /// The hot cel [key] parked in the run's room as it is — hot still,
  /// and kept from there ([_storeCold]): its blob pressed on a worker
  /// ([blobPressedOnAWorker]) and written ONLY if the cel's surface is
  /// still the identical object, kept nowhere (a donation in between
  /// wins, and a save's adoption, and the stale blob is dropped). One
  /// park of a cel at a time, whoever asks — the cooling, the parking
  /// behind ([parkBehind]) — joined by the other.
  ///
  /// False where it would not park — the engine would not give its
  /// tiles back ([_pressedToPark]), the room refused ([_storeCold])
  /// — and the passes stand down ([_coolingStoodDown]), the cel hot.
  Future<bool> _park(BrushFrameKey key) => _parks.join(key, () async {
    final surface = _bakedSurfaces[key]!;
    // 🎯The park path's shape, and DELIBERATELY the same one: these
    // two were matched on purpose (fixing one alone would make it a
    // copy of the other), so they moved together. One copy of the
    // payload instead of four — see [pressedBlobOnAWorker].
    final blob = await _pressedToPark(key, surface);
    if (blob == null) {
      _coolingStoodDown = true;
      return false;
    }
    if (_parksAsPressed(key, surface) &&
        !await _storeCold(key, blob, pressed: surface)) {
      _coolingStoodDown = true;
      return false;
    }
    return true;
  });

  final InFlight<BrushFrameKey, bool> _parks = InFlight();

  /// The park of [key], a cel a save's snapshot took hot
  /// ([bakedSnapshotForSave]) — joined where one is under way, begun where
  /// the parking behind would press it anyway ([parkBehind]: a lane runs;
  /// [_parkedBehind]) — held for that save till it calls the letting go
  /// ([holdParksForSave]). Null, and nothing held, where no park in the
  /// room is the picture the save took — the cel edited since
  /// ([_editedSince]), the room refused, none would press it — and the
  /// save presses it itself.
  ///
  /// A park kept is the cel's last picture: a picture stored over it lets
  /// it go ([_letTheKeptGo]), and one stored while it was pressed is not
  /// kept ([_parksAsPressed]). So one with no edit since the snapshot is
  /// the snapshot's.
  ///
  /// ⚠️Begun only while a lane runs: a park no one else would make is the
  /// room's write and the save's read of it again, past the press the save
  /// makes straight into its file — the cel drawn on and saved, the
  /// everyday save.
  ///
  /// 🔬ONE PRESS A CEL. A save pressed each hot cel it wrote, and the
  /// parking behind ([parkBehind]) the same unsaved cels, by the same
  /// road, each not knowing of the other — what a park pressed of a cel
  /// the save had adopted was let go. ↩️🔬A TVPaint project of 258 MB,
  /// 393 cels, saved the moment it opened (Surface, no window,
  /// 2026-12-04): the save 23.5 s; its parks let settle first, 15.1 s,
  /// and the save then 0.58 s.
  Future<({AnicelCelFileRef ref, void Function() letGo})?> parkedForSave(
    BrushFrameKey key, {
    required Map<BrushFrameKey, int> dirtyTicksAtSnapshot,
  }) async {
    key = _canonicalize(key);
    if (_editedSince(key, dirtyTicksAtSnapshot)) {
      return null;
    }
    if (_kept(key) == null) {
      final Future<bool> parked;
      if (_parks.isRunning(key)) {
        parked = _park(key);
      } else if (_parkingLanes.isNotEmpty && _waitsToBeParked(key)) {
        // A lane's park, its bytes let go as a lane lets them. No lane runs
        // once a room refused, either ([parkBehind]).
        parked = _parkedBehind(key);
      } else {
        return null;
      }
      // A picture stored while it was pressed is not kept
      // ([_parksAsPressed]), and none lands between the park's end and this
      // answer: a picture is stored from an event, the answer is a
      // microtask of the end.
      if (!await parked) {
        return null;
      }
    }
    if (!_parkIsThere(key)) {
      return null;
    }
    final park = _coldCels[key]!;
    return (ref: park, letGo: holdParksForSave([park]));
  }

  /// Whether [key] was edited after the save whose snapshot marked
  /// [dirtyTicksAtSnapshot] began ([bakedSnapshotForSave]).
  bool _editedSince(
    BrushFrameKey key,
    Map<BrushFrameKey, int> dirtyTicksAtSnapshot,
  ) => (_dirtySinceSave[key] ?? 0) > (dirtyTicksAtSnapshot[key] ?? 0);

  /// Whether [key]'s park is under way ([_park]) — a probe.
  @visibleForTesting
  bool isBeingParked(BrushFrameKey key) =>
      _parks.isRunning(_canonicalize(key));

  // --- Parking behind (an unsaved cel's home in the room, made ahead) ---

  /// 🚨THE UNSAVED CELS ARE PARKED BEHIND — pressed and written to the
  /// run's room several at once ([parksAtOnce]), at no budget's asking
  /// — and kept from there as a cel the saved file keeps is. One a
  /// canvas stands on stays hot, its bytes here till the rest its park
  /// asks for lays its tiles on the engine
  /// ([letGoOfBytesTheEngineHolds]); of the others, one the engine
  /// holds every tile of is its shell for the looks, any other cold
  /// ([_coolTheKept]), and neither holds a byte here. Asked as an
  /// import lands a cel (`landImportedCel`).
  ///
  /// 🗣️유저 2026-11-21 04:28 on Q6 (card
  /// cel-originals-are-held-twice-in-ram-and-on-the-gpu), 「disk 임시
  /// 방에 미리 내려 둔다 — 형식 불문」: 「아무튼 들여올때 바로가
  /// 낫지않나싶은데. 들여오기 길어지는건 거기서 개선해서 줄인다던가.
  /// 디스크없으면 vram, 없으면 ram인건 이해했어. 그 방식대로 문제없고.
  /// 아무튼 사본이나 ram에있는걸 최대한 없애고싶어서」. ↩️Till then an
  /// imported cel was the RAM's alone till a save, parked only past
  /// the hot budget and one after another: 🔬a line-art .tvpp of 220
  /// cels on a canvas of 7751×4396 held 1,543 MiB here once opened, and
  /// 110 MiB parked (main PC, no window, 2026-11-21).
  ///
  /// The law of every park holds ([_park]): written before a byte is
  /// let go, and a refusal stands the passes down with the cel hot — a
  /// room with no place leaves its cels the RAM's.
  ///
  /// ↩️TILL 2026-11-21 THE CELS A CANVAS STOOD ON WERE LEFT UNPARKED,
  /// 「the pen's」 (🔢브러시/렌더링's of that morning, 6e0ab445c — no
  /// rule of the user's, whose word above is of every cel an import
  /// lands): the RAM's alone till the canvas had moved on and this was
  /// asked again, or the budget asked. 🔬The .tvpp above, as it rests
  /// once opened (main PC, no window, 2026-11-21; two runs before, three
  /// after): the 15 cels its canvas stood on, 172.6 MiB here → 0.0, for
  /// 12.6 MiB more in the room (97.8 → 110.4). ⚠️Not shown to bring the
  /// process's RAM down: 1,038–1,147 MiB before, 921–1,106 after, run
  /// to run. A pen that comes down on a parked cel waits for no read —
  /// what kept the cel is held on ahead as it goes down ([holdOnAhead])
  /// —, and an edit that lands while a cel is pressed wins over its
  /// park ([_park]).
  void parkBehind() {
    _landings += 1;
    _beginParkingLanes(parksAtOnce);
  }

  /// How many cels have landed to be parked behind ([parkBehind]) — a
  /// lane reads whether any came while it pressed one ([_parkALane]).
  int _landings = 0;

  /// Lanes of the parking behind begun, up to [lanes], for the cels that
  /// wait.
  void _beginParkingLanes(int lanes) {
    // ⛔Not passes one at a time ([OnePassAtATime]): cels come one by
    // one, and a pass's lanes that found none waiting as it began would
    // have ended — one lane left for all that came after. A lane is
    // begun for each cel that waits while one is free.
    while (_parkingLanes.length < lanes &&
        !_coolingStoodDown &&
        _nextToPark() != null) {
      late final Future<void> lane;
      lane = _parkALane().whenComplete(() {
        _parkingLanes.remove(lane);
      });
      _parkingLanes.add(lane);
    }
  }

  /// How many cels are parked behind at once while an import lands them
  /// ([parkBehind]): each is a worker's, and the screen's isolate hands it
  /// its tiles a batch at a time ([pressedBlobOnAWorker]).
  ///
  /// 🔬TWO, measured 2026-11-21 (main PC, no window, nothing else in
  /// the machine's line; a line-art .tvpp of 220 cels on 7751×4396,
  /// each count twice or more): opened in 17.9 s with no parking behind
  /// · one lane 18.8–19.1 s, its last cel parked 4.6 s after it opened
  /// · two 19.8 s, every cel parked as it opened · three 20.2–20.4 s ·
  /// four 20.4–20.6 s · eight 20.6 s. Past two a lane only takes turns
  /// the import's own workers would have had. What it buys: 1,543 MiB
  /// of cels here as it opened → 173 MiB (the 15 its canvas stood on),
  /// 98 MiB in the room — ↩️and those 15 are parked with the rest from
  /// that evening: 0 MiB here once it rests, 110 MiB in the room
  /// ([parkBehind]).
  /// ⚠️One file, one machine: a tablet's count is not measured.
  static int parksAtOnce = workersFor(
    Platform.numberOfProcessors,
    ceiling: 2,
  );

  /// How many cels are parked behind at once once none lands while one
  /// is pressed ([_parkALane]) — the import that handed them done, its
  /// workers free, which [parksAtOnce]'s two were kept from.
  ///
  /// 🔬FOUR, measured 2026-12-10 (F-679, Surface Pro 11, `flutter test`,
  /// real workers; 84 TGA pictures of 1920×1080 imported as one run four
  /// at once): the parking left once the import ended took 2.25–2.34 s at
  /// two lanes · 1.39–1.46 at four · 1.22 at six · 1.53 at seven, and the
  /// import its 3.6–4.2 s at every count. A save the moment the import
  /// ended waited 2.5 s at two, 1.56–1.88 at four. 🔬In the app (same
  /// pictures, profile, bac7f60b9): import 3.8 s, a save at once 2.53 s,
  /// one two seconds later 0.05 s — the parking's backlog: before the
  /// import ran four at once (38d64a78e) it took 10.3 s and the parking
  /// kept up, a save at once 0.05 s. Widened once none lands, as here:
  /// import 3.57–3.59 s, what it left parked in 1.42–1.46 s, a save at once
  /// 1.54–1.57 s (`flutter test`); in the app (78ace32af) import 3.70–3.95
  /// s, a save at once 1.33–1.52 s where bac7f60b9's took 2.40–2.53.
  /// ⚠️What is left is the presses: 84 for 84 cels whether the save waits
  /// or comes at once (no cel pressed twice — [parkedForSave] joins), 66
  /// of them after the import ended.
  static int parksOnceNoneLands = workersFor(
    Platform.numberOfProcessors,
    ceiling: 4,
  );

  /// The lanes of the parking behind under way, [parksAtOnce] at the
  /// most while cels land, [parksOnceNoneLands] once none does.
  final Set<Future<void>> _parkingLanes = {};

  /// Completes when no lane of the parking behind is under way — with
  /// the error of one that threw, as the cooling's passes do.
  Future<void> _parkingSettled() async {
    while (_parkingLanes.isNotEmpty) {
      await Future.wait([..._parkingLanes]);
    }
  }

  /// One lane: a cel parked after another, till none waits. The first
  /// is in its hand before this returns ([_park]), so the next lane
  /// begun takes another.
  Future<void> _parkALane() async {
    try {
      while (!_coolingStoodDown) {
        final key = _nextToPark();
        final landings = _landings;
        if (key == null || !await _parkedBehind(key)) {
          return;
        }
        // While an import lands its cels, two lanes ([parksAtOnce]); once
        // none came while this one pressed, its workers are the parking's
        // ([parksOnceNoneLands]). ⚠️A lane begun so goes on while a cel
        // waits — a next import's too, if it lands before they are done.
        if (_landings == landings) {
          _beginParkingLanes(parksOnceNoneLands);
        }
      }
    } on Object {
      // As a cooling pass that threw ([_coolAPass]): nothing about the
      // next cel is more likely to go.
      _coolingStoodDown = true;
      rethrow;
    }
  }

  /// [key] parked behind ([_park]) — false where it would not park.
  Future<bool> _parkedBehind(BrushFrameKey key) async {
    if (!await _park(key)) {
      return false;
    }
    // Kept from here. One a canvas stands on keeps its bytes till the rest
    // its park asked for ([_aRestLetsItsBytesGo]); of another none stay:
    // its shell where the engine holds its tiles, which the cooling leaves
    // the looks.
    if (_mayLeave(key)) {
      _becomesItsShell(key);
      _coolTheKept(key);
    }
    return true;
  }

  /// The hot cel that waits longest to be parked behind
  /// ([_waitsToBeParked]).
  BrushFrameKey? _nextToPark() {
    for (final key in _bakedSurfaces.keys) {
      if (_waitsToBeParked(key)) {
        return key;
      }
    }
    return null;
  }

  /// Whether [key] waits to be parked behind: hot, unsaved — kept nowhere
  /// — and in no park's hand.
  bool _waitsToBeParked(BrushFrameKey key) =>
      _bakedSurfaces.containsKey(key) &&
      _kept(key) == null &&
      !_parks.isRunning(key);

  /// Completes when no background tiering pass is running (tests): the
  /// cooling, the parking behind ([parkBehind]), and the writes of what
  /// an edit holds on ([_heldReadBehind]).
  ///
  /// 🪦This used to add 「the scratch-disk spill is gone — the saved
  /// .anicel itself is the disk tier」, which was true while an unsaved
  /// cel had nowhere to go but RAM. Cooling IS a spill again, into the
  /// run's 이사대기 room; what stays true is the half that reason rested
  /// on — ⛔nothing is ever written beside the project file.
  Future<void> drainTiering() async {
    await drainCooling();
    await _parkingSettled();
    while (_heldOnTheWay.isNotEmpty) {
      await Future.wait([for (final each in _heldOnTheWay.values) each.landed]);
    }
  }

  /// [picture] stored under [key] as a COPY of the cel [source]
  /// ([storeBakedSurface]), with what is told of it — and when it is the
  /// very surface [source] holds, the preview [source] is drawn from is the
  /// copy's too. Any other surface (a copy taken before the source was drawn
  /// over, one laid to another canvas) is only stored, and so is one whose
  /// source has no key here (null).
  ///
  /// ↩️What was told of it was asked of [source] as this store has it, till
  /// 2026-12-27: a picture that is not what was saved, pasted from another
  /// project or another cut, was told of nowhere, and the save then wrote it
  /// as one that is (검증/서피스, card
  /// a-copy-of-a-drawing-whose-data-changed-is-told-nowhere).
  ///
  /// 🚨F-275 (유저 2026-10-08): 「링크독립하면 싱크어태치 그림 사라지길래
  /// 해결안된건가 했는데 다른 레이어 이동하니 화면에 정상표시」 — 링크 독립
  /// hands a block a cel of its own and its attach row a mirror of it, the
  /// same pixels under new keys, and the rows went blank on the frame after
  /// it until an asynchronous build came back with what they had shown —
  /// 🔬0 of 7225 pixels on that frame, in
  /// `an_unlinked_cel_keeps_its_attach_on_screen_test`.
  void storeCopiedPicture(
    BrushFrameKey key,
    CopiedPicture picture, {
    required BrushFrameKey? source,
  }) {
    storeBakedSurface(key, picture.surface);
    // A revision of its own ([_nextRevision]): a cel copied onto twice held
    // another picture at the one it starts from.
    final to = _canonicalize(key);
    _update(to, _markCacheDirty);
    _sayNotAsSaved(to, picture.notAsSaved);
    final from = source == null ? null : _canonicalize(source);
    if (from == null || !identical(_bakedSurfaces[from], picture.surface)) {
      return;
    }
    // The preview a cel is drawn from is the copy's too, as a rekey carries
    // it ([_rehome]): the frame a screen shows while its picture is laid
    // draws a cel only once its preview is prepared, and the copy had none
    // for a frame — F-275 again, under the frame's one picture
    // (one-picture-per-frame ②-3, 2026-10-25). ↩️The pictures made of the
    // source were handed on to the copy too, through listeners the image
    // cache and the editing stack held, until no row's picture was kept
    // (②-5b-1).
    final preview = _displayCaches[from];
    if (preview != null && preview.isValid) {
      _displayCaches[to] = BrushFrameDisplayCache(
        frameKey: to,
        previewSurface: preview.previewSurface,
        sourceRevision: _stateOf(to).sourceRevision,
      );
    }
  }

  /// The picture the cel [from] shows made the cel [to]'s, at [canvasSize]
  /// — a copy minted beside its source taking what its source shows NOW,
  /// in the tier the source keeps it in.
  ///
  /// 🗣️Card `store-copies-a-kept-cel-without-thawing` (유저 2026-11-04,
  /// timeline-copy-thaws-every-cel-Q1 「저장 레인이 ①」): a timeline copy
  /// read every cel it copied as a use — each one kept in the saved file or
  /// parked in the room thawed hot, and the copy took the thawed picture —
  /// and FU rose to 3000MB.
  ///
  /// · Hot: the surface itself ([storeCopiedPicture]) — the tiles are shared.
  /// · Kept at [canvasSize]: the bytes as they are kept, which the save
  ///   writes under the copy's own name — the very ref, a stretch of the
  ///   saved file or a parked file alike, nothing read and nothing written:
  ///   a parked file goes once no cel keeps it ([_dropCold]).
  ///   ↩️Until 2026-11-14 a parked one was parked again for the copy — one
  ///   cel, one file, when a parked file went with its cel — read and
  ///   written on the UI thread: 🔬3 ms a cel on the Surface, for small
  ///   ones (card
  ///   `a-kept-cel-copied-to-another-canvas-size-is-rewritten-on-the-ui-thread`).
  /// · Kept at another size: read for this copy alone, laid to
  ///   [canvasSize] and parked — never hot.
  /// · Nothing kept, or bytes that will not read right now: nothing, as a
  ///   read of it answers nothing.
  ///
  /// ⚠️A room that refuses the park leaves the copy hot: over budget is a
  /// number, and losing the drawing is not ([_storeCold]).
  ///
  /// [canvasSize] left out: the size the source is kept at — a sheet's
  /// handwriting, whose surface is the sheet's whatever the cut's canvas
  /// (card store-copies-a-kept-cel-without-thawing: the sheets' copies are
  /// the same 「key A → key B」, a third copy of it).
  ///
  /// What [to] held steps aside first ([CelsLaid]) — of a source that shows
  /// nothing too, whose copy shows nothing.
  CelsLaid copyCel(
    BrushFrameKey from,
    BrushFrameKey to, {
    CanvasSize? canvasSize,
  }) {
    final source = _canonicalize(from);
    final key = _canonicalize(to);
    final laid = CelsLaid._(this);
    if (key == source) {
      return laid;
    }
    _layOn(key, laid);
    _copy(source, key, canvasSize: canvasSize);
    return laid;
  }

  /// [copyCel]'s own half: the picture of [source] made [key]'s, which
  /// holds none. False where its bytes would not read, and [key] still
  /// holds none.
  bool _copy(
    BrushFrameKey source,
    BrushFrameKey key, {
    required CanvasSize? canvasSize,
  }) {
    final hot = _bakedSurfaces[source];
    if (hot != null) {
      final copy = (surface: hot, notAsSaved: isNotAsSaved(source))
          .laidOn(canvasSize ?? hot.canvasSize);
      storeCopiedPicture(key, copy, source: source);
      return true;
    }
    final kept = _kept(source);
    if (kept == null) {
      return true;
    }
    final size = canvasSize ?? kept.ref.canvasSize;
    if (kept.ref.canvasSize == size) {
      _keepCopy(key, kept);
      _sayNotAsSaved(key, isNotAsSaved(source));
      return true;
    }
    // ⚠️Laid HERE, on the UI thread, and no step works it out ahead: 🔬card
    // `a-kept-cel-copied-to-another-canvas-size-is-rewritten-on-the-ui-thread`
    // (저장 11-14) read every door that copies, and none copies onto a
    // canvas of another size — a copy stays in its cut, goes to the cut's
    // own copy, or parts a link whose cuts a resize keeps at one size
    // (`cutsOnOnePaper`). One that MOVES does: a panel dragged into a cut
    // of another paper ([carryCels]), a cel or a few under one hand. Kept at
    // its source's size it would show EMPTY and be lost to the first stroke
    // (the D5 loss); 🔬~23 ms a cel of 2436×1524.
    final laid = _takeKeptOrNull(
      source,
      (blob) => (
        cel: remakeKeptCel(
          key,
          blob,
          laidOn(size, reach: _pasteboardReach),
          parkAt: ScratchCelFiles.newPath(),
        ),
      ),
    );
    switch (laid?.cel) {
      case (blob: final copy, path: final path?, was: _):
        _keepCopy(
          key,
          (ref: _parkedRef(path, copy), keptIn: CelKeptIn.runsRoom),
        );
      case (blob: final copy, path: null, was: _):
        storeBakedSurface(key, copy.toSurface());
      case null:
        return false;
    }
    _sayNotAsSaved(key, isNotAsSaved(source));
    return true;
  }

  /// [key] keeping, from now on, only [kept] — its source's own bytes, or
  /// the copy's — a picture new to its key, and unsaved.
  void _keepCopy(
    BrushFrameKey key,
    ({AnicelCelFileRef ref, CelKeptIn keptIn}) kept,
  ) {
    _hotWeights.letGo(key);
    _bakedSurfaces.remove(key);
    _letTheFileRefGo(key);
    if (kept.keptIn == CelKeptIn.runsRoom) {
      // Kept BEFORE what the key kept is let go: it can be the very file.
      _keepCold(key, kept.ref);
    } else {
      _dropCold(key);
      _fileCels[key] = kept.ref;
    }
    _update(key, _markCacheDirty);
    _markDirty(key);
    _noteCelContent(key);
  }

  /// Re-homes stored drawings under new keys, AS GIVEN — the cut-scoped ops
  /// that manage canonical storage directly (a cut deleted, a cut made
  /// 겸용). Content is untouched, so the display cache travels along and
  /// stays valid. An empty cel moves too: the key it goes to shows nothing.
  CelsLaid rekeyFrames(List<(BrushFrameKey from, BrushFrameKey to)> pairs) =>
      _rehome(pairs);

  /// Carries cels from one ROW to another (a block moved across rows,
  /// R10-④b): [rowPairs] are the keys the rows ask with. The pixels are
  /// re-homed where those keys resolve — a 겸용 row is a window onto its
  /// group's canonical cel ([setLinkResolver]).
  ///
  /// 🚨F-413 (유저 2026-10-19): 「겸용컷일때 프레임블록 드래그해서
  /// 다른행으로 이동시키면 그림이 사라짐」 — the carry re-homed the rows'
  /// keys as given: in a cut its group is not canonical in, the row's key
  /// held nothing to move, and the row it landed on resolved to an empty
  /// cel.
  ///
  /// [paperOf] says the paper of the cut a cel lands in, where the rows are
  /// of other cuts: a cel at another size than its cut's shows as an empty
  /// one. ↩️The canvas laid it so, as it came to that cut from one of
  /// another size — and from one of its own size, never (2026-12-31).
  CelsLaid carryCels(
    List<(BrushFrameKey from, BrushFrameKey to)> rowPairs, {
    CanvasSize? Function(BrushFrameKey cel)? paperOf,
  }) => _rehome([
    for (final (from, to) in rowPairs) (_canonicalize(from), _canonicalize(to)),
  ], paperOf: paperOf);

  /// Each of [pairs] moved, in order, once: two rows of a link group are one
  /// cel, and the second time it would move nothing onto itself.
  CelsLaid _rehome(
    List<(BrushFrameKey from, BrushFrameKey to)> pairs, {
    CanvasSize? Function(BrushFrameKey cel)? paperOf,
  }) {
    final laid = CelsLaid._(this);
    for (final (from, to) in {...pairs}) {
      if (from == to) {
        continue;
      }
      _layOn(to, laid);
      final paper = paperOf?.call(to);
      if (paper == null ||
          _laidAt(from) == paper ||
          !_copy(from, to, canvasSize: paper)) {
        _move(from, to);
        laid._steps.add((from: from, to: to));
      } else {
        // Laid on another paper, what lies past its wall is cut: the picture
        // it was steps aside, for the undo.
        _layOn(from, laid);
      }
    }
    return laid;
  }

  /// The size of what is held of [key]'s picture — null where none is.
  CanvasSize? _laidAt(BrushFrameKey key) =>
      _bakedSurfaces[key]?.canvasSize ?? _kept(key)?.ref.canvasSize;

  /// Each cel of [shown] made to show what the first of its list that shows
  /// anything does — nothing where none of them does —, all of them at once:
  /// every one is read as it stood before. Keys AS KEPT, as
  /// [celKeysOfCut] says them: the sheets' handwriting going on to the
  /// papers its cuts read now (`sheetsHandedOn`).
  CelsLaid celsHandedOn(Map<BrushFrameKey, List<BrushFrameKey>> shown) {
    final laid = CelsLaid._(this);
    final from = {
      for (final MapEntry(key: cel, value: of) in shown.entries)
        cel: of.where(_showsSomething).firstOrNull,
    }..removeWhere((cel, source) => cel == source);
    final stepped = {for (final cel in from.keys) cel: _layOn(cel, laid)};
    for (final MapEntry(key: cel, value: source) in from.entries) {
      if (source != null) {
        _copy(stepped[source] ?? source, cel, canvasSize: null);
      }
    }
    return laid;
  }

  /// Readies [cels] for a picture each, laid by a door that is not this
  /// store's own (`MoveCelPicturesCommand`): what each held steps aside.
  CelsLaid setAside(Iterable<BrushFrameKey> cels) {
    final laid = CelsLaid._(this);
    for (final cel in cels) {
      _layOn(_canonicalize(cel), laid);
    }
    return laid;
  }

  /// [key] holding nothing, ready for what [laid] lays on it: the picture it
  /// held under a key of its own that no row names, which it answers — null
  /// where it held none.
  ///
  /// ↩️Where it held none, the preview of that — an empty cel gets one by
  /// being looked at — was left there, and a cel moved in that had none yet
  /// was drawn from it: empty (상담 2026-12-31).
  BrushFrameKey? _layOn(BrushFrameKey key, CelsLaid laid) {
    BrushFrameKey? aside;
    if (_bakedSurfaces.containsKey(key) || _kept(key) != null) {
      aside = CelsLaid._asideOf(key);
      _move(key, aside);
      laid._steps.add((from: key, to: aside));
    } else {
      _displayCaches.remove(key);
    }
    laid._steps.add((from: null, to: key));
    return aside;
  }

  /// [key] holding nothing, what was laid on it let go of — at a revision
  /// of its own where it is at one. ⛔None is made for it: a cel whose
  /// picture went home left no state, and one made here said the store
  /// knew a cel no step had asked it for. And one that holds nothing is not
  /// marked unsaved: a cel that keeps no picture was copied nothing.
  void _emptied(BrushFrameKey key) {
    if (_bakedSurfaces.containsKey(key) || _kept(key) != null) {
      _removeBaked(key);
    }
    _sayNotAsSaved(key, false);
    if (_frames.containsKey(key)) {
      _update(key, _markCacheDirty);
    }
  }

  /// All that is kept of the cel [from] made [to]'s, which holds nothing.
  void _move(BrushFrameKey from, BrushFrameKey to) {
    // A content new to [to]'s key: a revision of its own ([_nextRevision]).
    _rememberHome(from);
    _keysAsSaved.moved(from, to);
    final state = _frames.remove(from);
    final revision = state == null ? null : _nextRevision();
    if (state != null) {
      _leave(state.sourceRevision);
      _put(to, state.copyWithKey(to).copyWith(sourceRevision: revision));
    }
    // 🚨F-313 (유저 2026-10-08: 「다른행이동하면 일시적으로 빈 블록으로
    // 만드는 로직 있는거같은데 싹 삭제하고 법 통일. 항상 보여야함」): the
    // preview a cel is drawn from travels with it, so the frame it lands
    // on draws it while its picture is laid — 🔬0 of 32 columns on that
    // frame where a cel's pictures stayed under the key the move left, in
    // `a_cel_carried_onto_another_row_shows_on_the_frame_it_lands_test`.
    // ↩️The image cache's and the editing stack's pictures of it were
    // told the move through listeners too, until no row's picture was
    // kept (one-picture-per-frame ②-5b-1).
    final cache = _displayCaches.remove(from);
    if (cache != null) {
      _displayCaches[to] = cache.copyWith(sourceRevision: revision);
    }
    // The baked truth travels with the cel (R19) — either tier.
    final baked = _bakedSurfaces.remove(from);
    if (baked != null) {
      _bakedSurfaces[to] = baked;
      _hotWeights.move(from, to);
    }
    final kept = _keptMoves(from, to);
    _sayNotAsSaved(to, _notAsSaved.remove(from));
    if (baked != null || kept) {
      // The saved file still labels these bytes with the OLD key, so
      // both cels are save-relevant: [from]'s entry must vanish and
      // [to] must be rewritten under its own key (the saver re-keys
      // moved blobs/refs — pixels are identical, only the label
      // changes, so reads through a moved ref stay valid meanwhile).
      // ⚠️Unless [to] is home again ([_homes]): the label is its own.
      _markDirty(from);
      _markDirtyUnlessHome(to);
    }
    // R27 #13, rekey edition: the move crosses the empty ↔ has-picture
    // line at BOTH ends ([from] always empties; [to] usually gains its
    // first content), and nothing else tells the timeline's content
    // tint to look again — a rekey was a silent tier move whose tiles
    // kept answering for the old world. No-ops when nothing crossed.
    _noteCelContent(from);
    _noteCelContent(to);
  }

  /// D5 (R7): adopts [canvasSize] for every cel of [cutId] AND applies
  /// the resize anchor's ([dx], [dy]) content offset in the SAME blit —
  /// the resize command's one-pass raster adoption
  /// ([translateBitmapSurface] already takes the target canvas and clips
  /// against ITS pasteboard). dx=dy=0 (top-left anchor) is the plain
  /// crop/extend ([resizeBakedSurfaces] — hot cels keep their tiles,
  /// cold/file cels stay cold).
  ///
  /// The COMMAND completes the adoption for its target and every 겸용
  /// sibling, so no state the widget half used to depend on (active cut,
  /// live selection, a mounted canvas host) can leave a cel behind at
  /// the old size — a mismatched cel displayed as EMPTY and turned into
  /// permanent loss on the first stroke (the D5 picture loss). R19:
  /// anchors produce whole-pixel offsets; the resize command's reference
  /// snapshot covers the exact undo.
  void adoptCutCanvasSize({
    required CutId cutId,
    required CanvasSize canvasSize,
    double dx = 0,
    double dy = 0,
  }) {
    if (dx == 0 && dy == 0) {
      resizeBakedSurfaces(canvasSize, cutId: cutId);
      return;
    }
    final move = (canvasSize: canvasSize, dx: dx.round(), dy: dy.round());
    _remakeCelsOf(cutId, (key, surface) => _moved(key, surface, move));
  }

  /// I-180: adopts each cel of [cutId] as [fitOf] fits it — the resize
  /// command's raster half for a fit, as [adoptCutCanvasSize] is for an
  /// anchor. A fit that moves by whole pixels alone is that move
  /// ([wholePixelMoveOf] — a reference's file, laid 1:1); every other was
  /// laid AHEAD ([fitCutCelsAhead]), and is taken here.
  ///
  /// 🚨A fit's pixels are laid on the engine, which answers later, and this
  /// step is synchronous — so a fit not laid ahead from this very picture
  /// THROWS, before any cel of the cut is touched: the command stands it
  /// behind the wait window, which lays it first (the first run and every
  /// redo, [WorksAheadCommand]). ⛔A fallback that lays it some other way
  /// here would be a second lay of the same picture.
  void adoptCutCanvasFit({
    required CutId cutId,
    required CelFit Function(BrushFrameKey key) fitOf,
  }) {
    requireFittedAhead([cutId], fitOf);
    _remakeCelsOf(cutId, (key, surface) {
      if (wholePixelMoveOf(fitOf(key)) case final move?) {
        return _moved(key, surface, move);
      }
      return _fittedAhead.remove(key)!.fitted;
    });
  }

  /// Throws unless every cel of [cutIds] that [fitOf] does not move by whole
  /// pixels was fitted ahead ([fitCutCelsAhead]) by that fit, from the
  /// picture it is — what [adoptCutCanvasFit] takes, asked before a step
  /// writes anything.
  void requireFittedAhead(
    Iterable<CutId> cutIds,
    CelFit Function(BrushFrameKey key) fitOf,
  ) {
    for (final key in [for (final cutId in cutIds) ..._celsShownIn(cutId)]) {
      final fit = fitOf(key);
      if (wholePixelMoveOf(fit) != null) {
        continue;
      }
      final answer = _fittedAhead[key];
      // Equal, not only the same: a cel let cool since and read again is
      // the picture its fit was laid from.
      if (answer == null ||
          answer.fit != fit ||
          answer.from != bakedSurfaceOrNull(key)) {
        throw StateError('$key was not fitted ahead from the picture it is');
      }
    }
  }

  /// Each cel of [cutId] made anew by [remake] and kept hot in its place —
  /// the one walk a resize's raster half takes, by an anchor or a fit.
  void _remakeCelsOf(
    CutId cutId,
    BitmapSurface Function(BrushFrameKey key, BitmapSurface surface) remake,
  ) {
    var edited = false;
    for (final key in _celsShownIn(cutId)) {
      // Cold cels of the cut materialize first (cut-scoped = bounded); one
      // that would not read stops the walk, named ([CelUnreadableNow]).
      final from = bakedSurfaceOrNone(key)!;
      // Before the remake reads it: a shell's bytes come at once, not a
      // tile at a time from the engine.
      _letTheKeptGo(key);
      _storeHot(key, remake(key, from));
      _markDirty(key);
      // Per-cel signature bump WITHOUT the per-cel global notify: the
      // global signal fires as often as the user draws and its
      // listeners are honed for single strokes — N cels × N listener
      // walks was part of D3's freeze. One bump covers the lot (the
      // [_clearAllTiers] precedent).
      _update(_canonicalize(key), _markCacheDirty);
      edited = true;
      // An offset can carry every line off the canvas.
      _recordCelContent(key);
    }
    if (edited) {
      _announcePixels();
    }
    _announceCrossings();
    _scheduleCooling();
  }

  /// [surface] — [key]'s — as [move] leaves it: worked out AHEAD
  /// ([moveCutCelsAhead]) when it was worked out from these very pixels,
  /// else here.
  BitmapSurface _moved(
    BrushFrameKey key,
    BitmapSurface surface,
    CelMove move,
  ) {
    final answers = _movedAhead[move];
    if (answers == null) {
      _movedAhead.clear();
    }
    final answer = answers?.remove(key);
    if (answer != null && identical(answer.from, surface)) {
      return answer.moved;
    }
    celsMovedHere += 1;
    return movedBy(surface, move);
  }

  /// How many cels [adoptCutCanvasSize] has moved here, on this isolate —
  /// none whose move was worked out ahead and taken ([moveCutCelsAhead]).
  @visibleForTesting
  int celsMovedHere = 0;

  /// What [adoptCutCanvasSize] will make of [cutIds]' cels, worked out
  /// AHEAD on the machine's workers ([moveCelInWorker], in [celThawTurns])
  /// — each kept one thawed as a read here thaws it and kept hot, and every
  /// one moved by [move] as the resize moves it — while a wait window is up,
  /// which hears through [report] how much is done, from 0 to 1. The thaw is
  /// ahead even where the move is not: the resize's undo holds every cel it
  /// touched, and reading them is what took the time.
  ///
  /// 🔬Card `a-canvas-resize-rewrites-kept-cels-on-the-ui-thread` (S5_BA
  /// saved and opened again — 127 cels of 2436×1524, `flutter test`,
  /// 2026-10-22): the thaw took 1.9 s on the UI thread, and a move of the
  /// picture — any anchor but the top left — 2.4 s more.
  ///
  /// ★Each answer is held with the very surface it was worked out from and
  /// taken only for it ([_moved]): a cel made hot, drawn on or kept anew
  /// since is moved there as it always was. ⛔So an answer can go stale, and
  /// never wrong. A hot cel is moved on a worker that reads its blocks where
  /// they lie ([moveHotCelInWorker]); a move of whole tiles, nothing to move
  /// among them, is thawed alone ([moveCelInWorker]) and a hot cel left be.
  Future<void> moveCutCelsAhead(
    Iterable<CutId> cutIds,
    CelMove move, {
    void Function(double done)? report,
  }) async {
    final keys = [for (final cutId in cutIds) ..._celsShownIn(cutId)];
    // One answer a cel, the last worked out: what an earlier round made of
    // it, by whatever move, is no step's to take now.
    for (final held in _movedAhead.values) {
      keys.forEach(held.remove);
    }
    final answers = _movedAhead.putIfAbsent(move, () => {});
    var done = 0;
    await Future.wait([
      for (final key in keys)
        _moveOnAWorker(key, move, answers).whenComplete(() {
          done += 1;
          report?.call(done / keys.length);
        }),
    ]);
  }

  /// [key]'s kept cel thawed and moved by [move] on a worker
  /// ([moveCelInWorker]): kept hot here, and its move held in [answers] —
  /// or, hot already, moved there alone ([_moveHotOnAWorker]).
  Future<void> _moveOnAWorker(
    BrushFrameKey key,
    CelMove move,
    Map<BrushFrameKey, _MovedCel> answers,
  ) async {
    final hot = _bakedSurfaces[key];
    if (hot != null) {
      return _moveHotOnAWorker(key, hot, move, answers);
    }
    BitmapSurface? moved;
    final from = await _thawOnAWorker(key, () => _kept(key)?.ref, (
      kept,
    ) async {
      final reach = _pasteboardReach;
      final laid = await moveCelInWorker(
        key,
        kept,
        reach: reach,
        move: move,
      );
      final laidMoved = laid.moved;
      moved = laidMoved == null ? null : _adoptedBehind(laidMoved, reach);
      return _adoptedBehind(laid.was, reach);
    });
    final worked = moved;
    if (from != null && worked != null) {
      answers[key] = (from: from, moved: worked);
    }
  }

  /// [key]'s hot [surface] moved by [move] on a worker that reads its blocks
  /// where they lie ([moveHotCelInWorker]); the move held in [answers]. None
  /// for a move of whole tiles: [_moved] renames the very tiles where it is
  /// taken.
  Future<void> _moveHotOnAWorker(
    BrushFrameKey key,
    BitmapSurface surface,
    CelMove move,
    Map<BrushFrameKey, _MovedCel> answers,
  ) async {
    final tileSize = surface.tileSize;
    if (movesWholeTiles(dx: move.dx, dy: move.dy, tileSize: tileSize)) {
      return;
    }
    final worked = await _remadeOnAWorker(
      surface,
      () => moveHotCelInWorker(key, surface, move: move),
    );
    final moved = worked?.made;
    if (worked != null && moved != null) {
      answers[key] = (from: worked.from, moved: moved);
    }
  }

  /// [surface] — a hot cel's — made anew on a worker that reads its blocks
  /// where they lie ([remake]), in [celThawTurns]: [made] null where the
  /// remake leaves the picture as it is. Null as a whole where the worker
  /// failed: the step makes it as it always did.
  Future<_RemadeCel?> _remadeOnAWorker(
    BitmapSurface surface,
    Future<BitmapSurface?> Function() remake,
  ) => celThawTurns.run(() async {
    try {
      final made = await remake();
      // [surface] is held to here, past the worker that read its blocks.
      return (from: surface, made: made);
    } on Object {
      return null;
    }
  });

  /// What [moveCutCelsAhead] worked out, by the move it was worked out for
  /// — each answer until its step takes it, a move none was worked out for
  /// asks ([_moved]), or the store is laid in anew.
  ///
  /// 🗣️F-624 (유저 2026-11-19): ONE step resizes every cut a range covers,
  /// each by the move its own size asks — so it is worked out a move at a
  /// time, and each is held till the step comes. ↩️One move was held, the
  /// next replacing it: of a range, the step took only the last cut's.
  final Map<CelMove, Map<BrushFrameKey, _MovedCel>> _movedAhead = {};

  /// What [adoptCutCanvasFit] will make of [cutIds]' cels: each as [fitOf]
  /// fits it, laid by [lay] (`celFitted`, which lays on the engine and lives
  /// where the store's own lays cannot be imported from) while a wait window
  /// is up, which hears through [report] how much is done, from 0 to 1. A
  /// fit by whole pixels alone is worked out as a move is
  /// ([moveCutCelsAhead]).
  ///
  /// Each cel is thawed first, as [thawAhead] thaws it, and laid from the
  /// picture it is; a lay that fails throws, so the step it was for is not
  /// taken ([adoptCutCanvasFit] throws without one).
  Future<void> fitCutCelsAhead(
    Iterable<CutId> cutIds,
    CelFit Function(BrushFrameKey key) fitOf, {
    required Future<BitmapSurface> Function(BitmapSurface cel, CelFit fit)
    lay,
    void Function(double done)? report,
  }) async {
    final keys = [for (final cutId in cutIds) ..._celsShownIn(cutId)];
    for (final key in keys) {
      _fittedAhead.remove(key);
      for (final held in _movedAhead.values) {
        held.remove(key);
      }
    }
    var done = 0;
    await Future.wait([
      for (final key in keys)
        _fitAhead(key, fitOf(key), lay).whenComplete(() {
          done += 1;
          report?.call(done / keys.length);
        }),
    ]);
  }

  Future<void> _fitAhead(
    BrushFrameKey key,
    CelFit fit,
    Future<BitmapSurface> Function(BitmapSurface cel, CelFit fit) lay,
  ) async {
    if (wholePixelMoveOf(fit) case final move?) {
      return _moveOnAWorker(
        key,
        move,
        _movedAhead.putIfAbsent(move, () => {}),
      );
    }
    if (!_bakedSurfaces.containsKey(key)) {
      await _thawing.join(
        key,
        () => _thawOnAWorker(key, () => _kept(key)?.ref, _layThawed),
      );
    }
    final from = bakedSurfaceOrNull(key);
    if (from == null) {
      return;
    }
    final fitted = await celThawTurns.run(() => lay(from, fit));
    _fittedAhead[key] = (from: from, fit: fit, fitted: _behind(fitted));
  }

  /// What [fitCutCelsAhead] laid, each until its step takes it or the
  /// store is laid in anew — with the fit it was laid by and the picture it
  /// was laid [from].
  final Map<BrushFrameKey, ({BitmapSurface from, CelFit fit, BitmapSurface fitted})>
  _fittedAhead = {};

  /// [key] as [moveCutCelsAhead] worked out its move, while it is held.
  @visibleForTesting
  BitmapSurface? movedAheadOf(BrushFrameKey key) {
    final canonical = _canonicalize(key);
    for (final answers in _movedAhead.values) {
      if (answers[canonical] case final answer?) {
        return answer.moved;
      }
    }
    return null;
  }

  /// The pool files each cel's photos name, by cel — every cel that has
  /// any (I-97): what the media pool asks of a sheet's ink (사용 중 · 제거 ·
  /// 다시 연결 · 열 때 옮기기).
  ///
  /// Off the picture for a hot cel and off the ref for one whose bytes are
  /// in a file, so asking decodes nothing. A cel in two tiers at once — a
  /// clean promoted cel, hot AND file-backed — is the same bytes in both:
  /// an edit lets go of the ref ([storeBakedSurface]).
  Map<BrushFrameKey, List<String>> get celPhotoPathsByKey {
    final named = <BrushFrameKey, List<String>>{
      for (final MapEntry(:key, value: surface) in _bakedSurfaces.entries)
        if (surface.photos.isNotEmpty) key: celPhotoPaths(surface.photos),
    };
    for (final refs in [_coldCels, _fileCels]) {
      for (final MapEntry(:key, value: ref) in refs.entries) {
        if (ref.photoPaths.isNotEmpty) {
          named.putIfAbsent(key, () => ref.photoPaths);
        }
      }
    }
    return named;
  }

  /// Whether no cel is kept here, in any tier.
  bool get keepsNone =>
      _bakedSurfaces.isEmpty && _coldCels.isEmpty && _fileCels.isEmpty;

  /// The keys the cels of [cutId] are kept under, AS KEPT: none resolved
  /// through the link table ([setLinkResolver]), none materialized. What a
  /// carry of a cut's own cels walks — its keys are what it moves, and the
  /// table may already name another cut the canonical (a 동기컷's sheets
  /// going back to a cut an undo restores, I-150-Q3).
  List<BrushFrameKey> celKeysOfCut(CutId cutId) => <BrushFrameKey>{
    // A set: a clean promoted cel is hot AND file-backed at once.
    for (final key in _bakedSurfaces.keys)
      if (key.cutId == cutId) key,
    for (final key in _coldCels.keys)
      if (key.cutId == cutId) key,
    for (final key in _fileCels.keys)
      if (key.cutId == cutId) key,
  }.toList();

  /// The cels of [cutId] a resize of it makes anew: those of
  /// [celKeysOfCut] that are read where they are kept.
  ///
  /// 🚨A CEL THAT GAVE WAY TO ITS NAMESAKE as its cut was made a 겸용 one
  /// waits under the key it had for the undo of that, and the link table
  /// answers the key with the namesake's row. ↩️A resize read it through the
  /// table, found no picture and threw: such a cut took no other canvas
  /// size, 1.0.1's either (2026-12-31, card
  /// a-linked-cut-takes-no-other-canvas-size). It keeps the size it was at —
  /// the undo that shows it again comes after the resize's own.
  List<BrushFrameKey> _celsShownIn(CutId cutId) => [
    for (final key in celKeysOfCut(cutId))
      if (_isReadWhereItIs(key)) key,
  ];

  bool _isReadWhereItIs(BrushFrameKey key) => _canonicalize(key) == key;

  /// Adopts a new canvas size for [cutId]'s baked surfaces (R19: a resize
  /// is a raster crop/extend — top-left anchored, every tile kept, so
  /// shrinking then growing back restores exactly). Kept cels transform
  /// one at a time through a decode→resize→re-encode round trip and STAY
  /// kept — a 1500-cel project must never materialize whole for a resize.
  ///
  /// R27: STRICTLY cut-scoped. Canvas sizes are PER-CUT, and the old
  /// store-global resize ran on every cut SWITCH between different
  /// sizes — clipping every other-sized cut's cels to the new active
  /// size (954 of 1024 tiles of an 8K fill deleted by one visit to a
  /// default-sized cut; the user's data-loss report). ↩️A sheet's ink
  /// store kept a store-global resize of its own until 2026-11-14 — its
  /// cels are laid on their paper one at a time now, as a brush comes to
  /// them (`BrushFrameEditingCoordinator._laysCelsOnItsCanvas`).
  void resizeBakedSurfaces(CanvasSize canvasSize, {required CutId cutId}) {
    for (final key in _bakedSurfaces.keys.toList()) {
      if (key.cutId != cutId || !_isReadWhereItIs(key)) {
        continue;
      }
      final surface = _bakedSurfaces[key]!;
      if (surface.canvasSize == canvasSize) {
        continue;
      }
      _letTheKeptGo(key);
      _storeHot(key, resizeBitmapSurfaceCanvas(surface, canvasSize));
      _markDirty(key);
      // A crop can take every line with it.
      _recordCelContent(key);
    }
    _announceCrossings();
    _rewriteKeptCels(
      skips: (key, ref) =>
          key.cutId != cutId ||
          ref.canvasSize == canvasSize ||
          !_isReadWhereItIs(key),
      remake: laidOn(canvasSize, reach: _pasteboardReach),
    );
  }

  /// Rewrites every cel whose bytes are kept in a FILE — parked in the
  /// run's room or in the saved project — that [remake] changes: decoded,
  /// remade, re-encoded and re-parked in the room ([remakeKeptCel]).
  /// [skips] answers from the ref alone, before a byte is read; [remake]
  /// answers null for a picture that stays as it is. Returns the pictures
  /// remade as they were, behind the wall [wasBehind] names — none where
  /// it names none.
  ///
  /// 🚨★★★**ONE LOOP, BECAUSE THE TWO WERE THE SAME ALGORITHM.** The
  /// parked half and the project-file half differ in exactly one thing —
  /// how the bytes are read, which is the one door's to know ([_takeKept])
  /// — and everything else (skip, decode, rewrite,
  /// re-encode, park, mark dirty) was written out twice — and then a
  /// third time, when a pasteboard's wall moved (I-109) as a resize does.
  /// ⛔The destination is the same either way: the `.anicel` is read-only
  /// from here, so a rewritten cel is unsaved work and belongs in the room
  /// with the rest of it.
  ///
  /// ⛔A cel that will not read right now is left EXACTLY as it was — ref,
  /// file and all — and told unread ([celsRefusedThisMoment]): it is not a
  /// cel to rewrite into nothing, and the next pass finds it again. ↩️Till
  /// 2026-12-25 only a parked one was; a stretch of the project file that
  /// was refused, or torn, threw out of the middle of the pass, with the
  /// cels before it rewritten and no step holding what they were.
  ///
  /// [ahead] holds what was worked out already, by the ref it was worked
  /// out from ([cutCelsAhead]) — null for a cel left as it is — and a
  /// ref it holds is not read again. [stands] hears each ref the pass
  /// leaves standing: one left as it is, and one kept anew.
  ///
  /// ⚠️**WHAT IS NOT WORKED OUT AHEAD IS WORKED OUT HERE, ON THE UI THREAD —
  /// and only where nothing could wait for it.** 🔬Card
  /// `a-kept-cel-copied-to-another-canvas-size-is-rewritten-on-the-ui-thread`
  /// (저장 11-14, every caller read): a step behind a wait window works its
  /// cels out ahead — the pasteboard's ([cutCelsAhead]) and the canvas
  /// resize's, which thaws them hot before this pass ever sees them
  /// ([moveCutCelsAhead]). What is left comes here:
  /// • an open healing a cel kept at a size its cut no longer has;
  /// • a cel kept anew while the window was up — cooled behind the cut the
  ///   ahead made of it hot — whose ref the ahead does not hold: an answer
  ///   can go stale, and never wrong.
  /// ↩️The canvas host's own resize passed here too, till 2026-12-31
  /// (`BrushFrameEditingCoordinator.adoptCanvasSize`). A sheet's ink
  /// came here too, every kept cel of every cut as its panel built, until
  /// 2026-11-14 — it rewrites none now, and lays a cel on its paper as a
  /// brush comes to it (`BrushFrameEditingCoordinator._laysCelsOnItsCanvas`).
  Map<BrushFrameKey, BitmapSurface> _rewriteKeptCels({
    required bool Function(BrushFrameKey key, AnicelCelFileRef ref) skips,
    required KeptCelRemake remake,
    PasteboardReach? wasBehind,
    Map<AnicelCelFileRef, _KeptCelRewrite?>? ahead,
    void Function(AnicelCelFileRef ref)? stands,
  }) {
    final rewritten = <BrushFrameKey, BitmapSurface>{};
    for (final from in [_coldCels, _fileCels]) {
      for (final key in from.keys.toList()) {
        final ref = from[key]!;
        if (skips(key, ref)) {
          continue;
        }
        final worked = ahead != null && ahead.containsKey(ref)
            ? (rewrite: ahead.remove(ref))
            : _rewriteHere(key, remake, wasBehind: wasBehind);
        if (worked == null) {
          continue;
        }
        final next = worked.rewrite;
        if (next == null) {
          stands?.call(ref);
          continue;
        }
        // 🚨THROUGH THE DOOR, AS AN EDIT GOES ([_letTheKeptGo]): what the
        // cel was kept as is held on for the tiles that wait in it — a
        // shell's the looks keep, a step back's — before the park that
        // replaces it is kept. ↩️Till 2026-11-21 a ref in the saved file
        // was taken out of its map here and no more, a park replaced
        // where it lay, and such a tile read what the cel was remade as
        // (🔬found by reading, a mutant of the door's having led here;
        // no run had shown it).
        // ⚠️Out of its map FIRST: a file-backed cel that stayed in
        // `_fileCels` would claim the saved archive still holds bytes the
        // rewrite just replaced.
        _letTheKeptGo(key);
        _keepCold(key, next.kept);
        stands?.call(next.kept);
        _markDirty(key);
        if (next.was case final was?) {
          rewritten[key] = was;
        }
      }
    }
    return rewritten;
  }

  /// [key]'s kept bytes remade HERE ([remakeKeptCel]): its rewrite — null
  /// for a picture left as it is — or null when they would not read or the
  /// room would not take the remade ones, and the cel waits for the next
  /// pass exactly as it was.
  ({_KeptCelRewrite? rewrite})? _rewriteHere(
    BrushFrameKey key,
    KeptCelRemake remake, {
    PasteboardReach? wasBehind,
  }) {
    final ({RemadeKeptCel? cel})? taken;
    try {
      taken = _takeKept(
        key,
        (blob) => (
          cel: remakeKeptCel(
            key,
            blob,
            remake,
            parkAt: ScratchCelFiles.newPath(),
            wasBehind: wasBehind,
          ),
        ),
      );
    } on CelUnreadableNow catch (unread, stack) {
      CaughtErrors.hear(unread, stack);
      return null;
    }
    if (taken == null) {
      return null;
    }
    final remade = taken.cel;
    if (remade == null) {
      return (rewrite: null);
    }
    final path = remade.path;
    return path == null
        ? null
        : (rewrite: _keptRewrite(path, remade.blob, remade.was, wasBehind));
  }

  /// [blob], parked at [path], as a pass keeps it — with the picture it
  /// [was], laid behind [wasBehind], adopted standing there.
  static _KeptCelRewrite _keptRewrite(
    String path,
    AnicelCelBlob blob,
    AnicelLaidCel? was,
    PasteboardReach? wasBehind,
  ) => (
    kept: _parkedRef(path, blob),
    was: switch ((was, wasBehind)) {
      (final laid?, final behind?) => laidCelSurface(
        laid,
        standsBehind: behind,
      ),
      _ => null,
    },
  );

  /// The HOT surface for [key], or null — NO materialization: cold and
  /// file cels answer null. The resize command's retained-bytes account
  /// reads this to identity-diff its snapshot against the live tiles
  /// without pulling anything hot as a side effect.
  BitmapSurface? hotBakedSurfaceOrNull(BrushFrameKey key) =>
      _bakedSurfaces[_canonicalize(key)];

  /// The cut's baked surfaces by key — cold cels of the cut materialize
  /// (cut-scoped = bounded); surfaces are immutable, so the snapshot is
  /// reference-cheap from there (the anchored-resize command keeps one
  /// for its exact undo). A cel that would not read throws
  /// [CelUnreadableNow] before the snapshot is had — ↩️a null forced till
  /// 2026-12-16, which named nothing.
  Map<BrushFrameKey, BitmapSurface> bakedSurfacesForCut(CutId cutId) {
    return {
      for (final key in _celsShownIn(cutId)) key: bakedSurfaceOrNone(key)!,
    };
  }

  /// Restores a [bakedSurfacesForCut] snapshot (anchored-resize undo):
  /// the cut's baked set becomes exactly the snapshot again.
  ///
  /// 🚨What the cut holds BESIDE the snapshot is a later step's: undone, it
  /// left its picture for its redo. It steps aside, and the redo of the
  /// resize has it stand where it stood ([CelsLaid.takeBack]) — neither a
  /// resize of the cut in between nor a second run of this one is of it.
  /// ↩️It was let go of with the rest: a block copied after a resize came
  /// back empty from two undos and two redos, 1.0.1's too (2026-12-31, card
  /// inner-layers-are-proven-from-every-side ②).
  CelsLaid restoreBakedForCut(
    CutId cutId,
    Map<BrushFrameKey, BitmapSurface> snapshot,
  ) {
    final beside = setAside([
      for (final key in _celsShownIn(cutId))
        if (!snapshot.containsKey(key)) key,
    ]);
    for (final key in _celsShownIn(cutId)) {
      _removeBaked(key);
    }
    for (final entry in snapshot.entries) {
      _letTheKeptGo(entry.key);
      _storeHot(entry.key, entry.value);
      _markDirty(entry.key);
      // The display caches follow the restored truth.
      storeRebuiltDisplayCache(key: entry.key, previewSurface: entry.value);
      // The removal above crossed each drawn cel to empty; this crosses it
      // back, or the detector would remember the cut as blank.
      _recordCelContent(entry.key);
    }
    _announceCrossings();
    _scheduleCooling();
    return beside;
  }

  BrushFrameDisplayCache storeRebuiltDisplayCache({
    required BrushFrameKey key,
    required BitmapSurface previewSurface,
  }) {
    key = _canonicalize(key);
    final state = getOrCreateFrame(key);
    final cache = BrushFrameDisplayCache(
      frameKey: key,
      previewSurface: previewSurface,
      sourceRevision: state.sourceRevision,
      dirty: false,
    );
    // A movie cel's picture already lives in the movie tier; banking a copy
    // per position would hold a whole take here with nothing to let it go.
    if (movieCelOf(key.pictureId.cel) != null) {
      return cache;
    }
    _putDisplayCache(key, cache);
    _put(key, state.copyWith(inactivePreviewDirty: false));
    return cache;
  }

  /// Records a pixel edit on the cel (R19 P3b — commands retired, this
  /// is the ONLY mutation signal): bumps the source revision so playback
  /// image caches invalidate, and dirties the display-cache bookkeeping
  /// until the follow-up donation refreshes it.
  ///
  /// ⚠️It does NOT take the tiles the edit touched, and asking for them
  /// here would be asking twice: the tile-granular answer is what
  /// `BrushFrameCacheInvalidation` carries, and that one has readers. This
  /// used to accept a `dirtyTiles` set and union it into two ledgers
  /// neither of which was ever read — while one call away the same word
  /// meant the opposite (`_invalidateBrushFrame(dirtyTiles: null)` says
  /// 「the whole frame」, and this said 「add nothing」).
  ///
  /// [backTo] is the revision that named the pixels this edit lays back —
  /// an undo giving a cel back the very picture a revision named
  /// ([adoptPasteboardReach]'s answer). The cel is at that revision again,
  /// and every picture made under it answers for it again.
  ///
  /// 🔬F-432 ④ (2026-10-27, Surface Pro 11, the verifier's pasteboard
  /// project): undoing the pasteboard turned off gave its five cels new
  /// revisions, so the frame's picture — the wall's whole 7040×4992 — was
  /// made again from every tile, 0.5–1.1 s on the raster thread, while the
  /// picture of exactly those pixels was still in the store.
  /// ⛔Only for the pixels that revision named: a revision names one
  /// picture of one cel, and a cache under it would show that picture for
  /// any other.
  BrushFrameDrawingState markCelEdited(BrushFrameKey key, {int? backTo}) {
    final next = _update(
      _canonicalize(key),
      (state) => _markCacheDirty(state, revision: backTo),
    );
    // The composite caches this edit just invalidated have no event of
    // their own (they self-validate by signature) — see [celPixelRevision],
    // which names the revision it left ([revisionsLastLeft]).
    _announcePixels();
    return next;
  }

  BrushFrameDrawingState _markCacheDirty(
    BrushFrameDrawingState state, {
    int? revision,
  }) {
    final next = state.copyWith(
      inactivePreviewDirty: true,
      sourceRevision: revision ?? _nextRevision(),
    );
    if (next.sourceRevision != state.sourceRevision) {
      _leave(state.sourceRevision);
    }
    final existing = _displayCaches[state.key];
    if (existing != null) {
      _displayCaches[state.key] = existing.copyWith(
        dirty: true,
        sourceRevision: next.sourceRevision,
      );
    }
    return next;
  }

  /// ⛔[key] is the cel ITSELF, asked of no link: what moves cels among keys
  /// names each as it is kept, while the table says what it said before the
  /// step or what it will after. ↩️A step taken back emptied the key the
  /// cel had gone to — by then a window onto the cel that was home again,
  /// whose preview was thrown away and whose 「not as saved」 was said no
  /// more (상담 2026-12-31).
  BrushFrameDrawingState _update(
    BrushFrameKey key,
    BrushFrameDrawingState Function(BrushFrameDrawingState state) update,
  ) {
    final next = update(_stateOf(key));
    _put(key, next);
    return next;
  }
}

/// A cel whose bytes are IN A FILE: {path, offset, length} plus the canvas
/// geometry, so a size check never touches the disk.
///
/// 🚨★★★**TWO FILES USE THIS SHAPE, AND WHICH MAP HOLDS IT IS WHAT SAYS
/// WHICH.**
/// · `_fileCels` — the SAVED `.anicel` (R22-C). Its STORE'd entry bytes
///   ARE the [AnicelCelBlob], the ref survives a clean promotion, and an
///   incremental save may SKIP the cel because the file already holds it.
/// · `_coldCels` — the run's 이사대기 room. Same shape, opposite meaning:
///   these bytes are UNSAVED, so the next save must write them and the
///   room's own ending is what eventually takes the file.
///
/// ⛔The two are not merged into one map with a flag. 「Where are the
/// bytes」 and 「may the save skip this」 are two questions, and one field
/// answering both is the shape this codebase treats as an invention. The
/// second question already has an owner: `_dirtySinceSave`.
///
/// An append never moves existing entry data, but the in-place compaction
/// does — and moves the refs with it first ([BrushFrameStore.
/// relocateFileRefs]); a whole write re-issues refs. A scratch ref is
/// always at offset 0 — one cel, one file.
class AnicelCelFileRef {
  const AnicelCelFileRef({
    required this.filePath,
    required this.dataOffset,
    required this.length,
    required this.canvasSize,
    required this.tileSize,
    required this.photoPaths,
    required this.showsSomething,
    this.crc32,
  });

  /// The ref to the SAME bytes where they are now — moved to another file
  /// or another offset, everything they say about themselves carried as it
  /// was.
  ///
  /// 🚨★★★ONE door for every move of a ref (a rescue's repoint, a
  /// compaction's relocation, the coordinated swap's new path). Each wrote
  /// the fields out by hand, so a field added here dropped silently out of
  /// all three — the photo index (I-97) would have, 저장 세션 2026-10-15
  /// (`coordinated_project_swap.dart` was the one easy to miss).
  AnicelCelFileRef movedTo({String? filePath, int? dataOffset, int? length}) =>
      AnicelCelFileRef(
        filePath: filePath ?? this.filePath,
        dataOffset: dataOffset ?? this.dataOffset,
        length: length ?? this.length,
        canvasSize: canvasSize,
        tileSize: tileSize,
        photoPaths: photoPaths,
        showsSomething: showsSomething,
        crc32: crc32,
      );

  final String filePath;
  final int dataOffset;
  final int length;
  final CanvasSize canvasSize;
  final int tileSize;

  /// The pool files the cel's photos name, as its head indexes them
  /// (`AnicelCelBlob.photoPaths`, I-97) — what the media pool asks of a cel
  /// it does not decode.
  final List<String> photoPaths;

  /// Whether the picture these bytes hold has anything to show, as its head
  /// says (`AnicelCelBlob.showsSomething`) — what a cel's block asks of a
  /// cel that is not hot ([BrushFrameStore.celHasRenderableContent]).
  final bool showsSomething;

  /// What the bytes counted to when they were saved, as their file's
  /// directory says (`AnicelZipEntry.crc32`) — null for a park in the run's
  /// room, which nothing counted.
  final int? crc32;

  /// Whether [other] names the very bytes this does.
  bool isWhere(AnicelCelFileRef? other) =>
      other?.filePath == filePath && other?.dataOffset == dataOffset;

  /// Whether [bytes], read where this says, are what was saved there.
  ///
  /// 🔬7 µs for a cel of 200 KB (저장 2026-12-25, the Surface), and of the
  /// 517,928 entries of 209 projects at hand none did not match.
  bool holdsWhatWasSaved(Uint8List bytes) =>
      crc32 == null || anicelCrc32(bytes) == crc32;

  /// What this ref keeps of the cel's head ([AnicelCelBlob.head]).
  AnicelCelSummary get head => (
    canvasSize: canvasSize,
    tileSize: tileSize,
    showsSomething: showsSomething,
    photoPaths: photoPaths,
  );
}

/// A cel's picture as a copy takes it, by value
/// ([BrushFrameStore.pictureForACopy]) — and whether it is [notAsSaved]
/// ([BrushFrameStore.isNotAsSaved]): what is told of a picture goes where
/// the picture goes.
typedef CopiedPicture = ({BitmapSurface surface, bool notAsSaved});

/// The pictures one step laid on cels of a store — moved there
/// ([BrushFrameStore.rekeyFrames]) or copied ([BrushFrameStore.copyCel]) —
/// and those that stood there, stepped ASIDE for them: what the step holds
/// for its undo ([takeBack]).
///
/// 🚨★★★**A KEY NO ROW SHOWS CAN HOLD THE UNDO'S PICTURE.** A row unlinked
/// and drawn on, then linked again, keeps what was drawn under its own key;
/// so does a cel deleted, and a cel's layer. Nothing on the screen says so,
/// and the next step that lays a picture there wrote over it. ↩️The move and
/// the copy dropped what stood there and each undo moved its pictures back,
/// or emptied its copies, over nothing: a cut unlinked, drawn on, linked
/// again and unlinked again came back from two undos with that drawing gone
/// — and a linked cut deleted after it, a cel deleted and joined again, a
/// layer deleted and its cel traded, the same (관제 2026-12-31, card
/// a-picture-written-over-is-kept-for-the-undo).
///
/// So a picture is laid on a key that holds none, and nothing here writes
/// over one: what stands there moves to a key of its own first, as any cel
/// moves — hot, parked in the run's room or a stretch of the saved file, as
/// it was kept, with what is told of it — and home again. No row names that
/// key, so a save, a cooling and an open have it as they have the picture of
/// a row deleted (`CelOwners`).
final class CelsLaid {
  CelsLaid._(this._store);

  final BrushFrameStore _store;

  /// What was done, in order: a cel moved, or — from none — a cel readied
  /// for a picture that was laid on it since.
  final List<({BrushFrameKey? from, BrushFrameKey to})> _steps = [];

  /// Every picture laid gone from where it was laid — moved ones home —, and
  /// what stood there standing there again.
  void takeBack() {
    for (final (:from, :to) in _steps.reversed) {
      if (from == null) {
        _store._emptied(to);
      } else {
        _store._move(to, from);
      }
    }
  }

  /// No undo is to take this back: what stepped aside goes.
  void forGood() {
    for (final (from: _, :to) in _steps) {
      if (to.layerId == _aside) {
        _store._emptied(to);
      }
    }
    _steps.clear();
  }

  static const _aside = LayerId('aside');
  static int _asides = 0;

  /// A key for what [cel] held: of no track, cut or row there is, so none
  /// lists it — and no other's of this run, whichever store's cel it is: a
  /// save keeps every store's in one file.
  static BrushFrameKey _asideOf(BrushFrameKey cel) => BrushFrameKey(
    projectId: cel.projectId,
    trackId: const TrackId('aside'),
    cutId: const CutId('aside'),
    layerId: _aside,
    pictureId: PictureId.first(FrameId('aside-${_asides += 1}')),
  );
}

extension LaidOnItsCanvas on CopiedPicture {
  /// The picture at [canvas] — a cel's is its cut's canvas large — and told
  /// of as it was.
  CopiedPicture laidOn(CanvasSize canvas) => (
    surface: resizeBitmapSurfaceCanvas(surface, canvas),
    notAsSaved: notAsSaved,
  );
}

/// A picture a move of the pasteboard's wall cut from a cel, as it was, and
/// the revision that named it ([BrushFrameStore.adoptPasteboardReach]).
typedef WallCut = ({BitmapSurface picture, int revision});

/// A kept cel rewritten: the bytes it is [kept] as now, in the room, and the
/// picture it [was] — what the move that rewrote it hands its undo; null
/// for a pass whose undo keeps none.
typedef _KeptCelRewrite = ({AnicelCelFileRef kept, BitmapSurface? was});

/// What a move of the wall to [reach] makes of the cels, worked out
/// ahead of it ([BrushFrameStore.cutCelsAhead]): the kept ones by the ref
/// each answer was worked out from — null for a cel the wall leaves as it
/// is — and the [hot] ones by cel.
typedef _CutAhead = ({
  PasteboardReach reach,
  Map<AnicelCelFileRef, _KeptCelRewrite?> answers,
  Map<BrushFrameKey, _RemadeCel> hot,
});

/// A hot cel made anew on a worker, with the picture it was made [from]:
/// [made] null where the work left it as it is.
typedef _RemadeCel = ({BitmapSurface from, BitmapSurface? made});

/// A tile a use took kept in the file
/// ([BrushFrameStore._usedAsItsShell]), and where it lies in its cel.
typedef _TakenTile = ({WeakReference<BitmapTile> tile, TileCoord at});

/// The tier a cel's pixels at a canvas size are read from
/// ([BrushFrameStore._tierAt]): a valid display cache, a decoded movie, the
/// hot tier, or its kept bytes — a park in the run's room or its stretch
/// of the saved file. A movie's picture that cannot be had is none of them,
/// and not the nothing of an empty cel ([BrushFrameStore.refuseMovieCel]).
enum _HeldAt { preview, movie, refusedMovie, hot, kept }

/// A cel's kept bytes as the tiles of its shells read them again
/// ([BrushFrameStore._readAgain]): the cel's own, by its [key], while it
/// is the one its cel has ([BrushFrameStore._keptBytesOf]) — and, an
/// edit having ended that, what they were, [held] on in the run's room
/// for the [tiles] of them that wait ([BrushFrameStore._heldOn]). One a
/// shell's tiles are made to read stays theirs: what the cel is kept as
/// after is another's.
final class _KeptBytes {
  _KeptBytes(this.store, this.key);

  /// The store whose cel it is: another's than the tiles' that came to read
  /// it, where a cel was pasted ([BrushFrameStore._letTheClosedLetGo]).
  final BrushFrameStore store;

  /// The cel, by the name it has now: a cel renamed takes it along
  /// ([BrushFrameStore._keptMoves]).
  BrushFrameKey key;

  /// The file of the run's room they are held on in, once an edit ended
  /// what kept them.
  AnicelCelFileRef? held;

  /// What its tiles read from here on in its place, each at its place a
  /// tile of that too ([BrushFrameStore._letGoOfHeldBytes]).
  _KeptBytes? follows;

  /// The tiles written down as reading these — weak, each where it lies.
  final List<_TakenTile> tiles = [];

  /// Whether a tile of [surface] is one of [tiles], where it lies.
  bool waitsIn(BitmapSurface surface) => tiles.any((taken) {
    final tile = taken.tile.target;
    return tile != null && identical(surface.tiles[taken.at], tile);
  });

  /// What a tile made to read this reads now: itself, or the last of
  /// what it [follows].
  _KeptBytes get read {
    var from = this;
    for (var next = follows; next != null; next = from.follows) {
      from = next;
    }
    return from;
  }
}

/// A saved file stretches are on their way out of
/// (`BrushFrameStore._heldReadBehind`), held for them alone from the moment
/// the first was left there till the last has landed.
///
/// 🚨THE VERY FILE, NOT THE ONE OF ITS NAME, and whoever lets go of it
/// meanwhile — its project closed, or saved as another file (저장
/// 2026-12-25, card the-app-halts-for-two-seconds-just-after-the-pen-is-down):
/// outside Windows a sync client may put another under the name, and what
/// is read of that one is wrong and refuses nothing.
final class _FileLeft {
  _FileLeft(this.path) : held = OpenProjectFile.instance.again(path);

  final String path;

  /// Null where the session held none: read by its name then.
  final AppFile? held;

  final Set<Future<void>> landings = {};

  /// [stretch] of it, read here.
  Uint8List read(AnicelCelFileRef stretch) {
    try {
      if (held?.readAtSync(stretch.dataOffset, stretch.length)
          case final bytes? when bytes.length == stretch.length) {
        return bytes;
      }
    } on FileSystemException {
      // A drive that went and came back: by its name, as
      // [OpenProjectFile.readAt] opens it again.
    }
    return ScratchCelFiles.stretchOf(
      stretch.filePath,
      stretch.dataOffset,
      stretch.length,
    );
  }
}

/// [bytes] in a new file of the run's room ([ScratchCelFiles.newPath]),
/// written on a worker ([ScratchFile.writeOnAWorker]): its path, or null
/// where the room refused — a park's (`BrushFrameStore._storeCold`).
Future<String?> _inTheRoom(Uint8List bytes) =>
    ScratchFile.writeOnAWorker(ScratchCelFiles.newPath(), bytes);

/// A cel as a [CelMove] leaves it, with the picture it was worked out [from].
typedef _MovedCel = ({BitmapSurface from, BitmapSurface moved});
