import 'dart:async';
import 'dart:typed_data';


import 'package:anicel/src/models/layer_tile_cache_key.dart';


import '../core/dev_profile.dart';
import '../models/placed_tile.dart';
import '../models/bitmap_surface.dart';
import '../models/brush_bitmap_materialization_history_entry.dart';
import '../models/brush_blend_mode.dart';
import '../models/brush_dab.dart';
import '../models/brush_dab_sequence.dart';
import '../models/brush_stroke_commit_outcome.dart';
import '../models/canvas_size.dart';
import '../models/cut_id.dart';
import '../models/canvas_surface_state.dart';
import '../models/dirty_region.dart';
import '../models/brush_edit_session_state.dart';
import '../models/brush_frame_cache_invalidation.dart';
import '../models/brush_frame_key.dart';
import '../models/brush_history_policy.dart';
import '../models/dirty_tile_set.dart';
import 'bitmap_surface_brush_commit.dart';
import 'bitmap_surface_geometry.dart';
import 'brush_edit_session_state_operations.dart';
import 'brush_frame_edit_session_store.dart';
import 'brush_frame_store.dart';
import 'cache_invalidation_executor.dart';
import 'persistence/anicel_file_service.dart';
import 'selection_clip.dart';

/// The brush editing spine (R19 P3b): sessions hold the CURRENT surface
/// only. Undo/redo live at the app level as pre/post SURFACE REFERENCES
/// (immutable tile maps — a snapshot is free), restored through
/// [restoreSurfaceSnapshot]. No command bookkeeping, no replay: the
/// raster is the truth end to end.
class BrushFrameEditingCoordinator {
  BrushFrameEditingCoordinator({
    required BrushFrameKey initialFrameKey,
    required this.frameStore,
    required this.sessionStore,
    required this.historyPolicy,
  }) : _activeFrameKey = initialFrameKey,
       _laysCelsOnItsCanvas = false {
    _answerToTheStoresAddress();
  }

  /// A coordinator over a sheet's ink [store] — the conte's, the
  /// envelope's or the timesheet's — editing at [canvasSize], first
  /// standing on [initialFrameKey]: what a sheet's panel writes through
  /// (`inkCoordinatorSynced`), and what the media pool writes a sheet's
  /// photos through when no panel may be open (`SheetPhotoEdits`, I-97).
  BrushFrameEditingCoordinator.overInk({
    required BrushFrameStore store,
    required CanvasSize canvasSize,
    required BrushFrameKey initialFrameKey,
  }) : frameStore = store,
       sessionStore = BrushFrameEditSessionStore(canvasSize: canvasSize),
       historyPolicy = const BrushHistoryPolicy(),
       _activeFrameKey = initialFrameKey,
       _laysCelsOnItsCanvas = true {
    _answerToTheStoresAddress();
  }

  /// ★ONE RESOLVER, TWO STORES. The frame store folds every single-cel
  /// operation onto the physical cel; a session is state ABOUT that cel,
  /// so it answers to the same address or the two drift apart. Wired
  /// HERE because this is the one object holding both — the session
  /// store never grows a resolver of its own to keep in step. The
  /// pasteboard's reach (I-109) is read through the same way.
  void _answerToTheStoresAddress() => sessionStore
    ..setLinkResolver(frameStore.canonicalKeyOf)
    ..setPasteboardReachSource(() => frameStore.pasteboardReach);

  final BrushFrameStore frameStore;
  final BrushFrameEditSessionStore sessionStore;
  final BrushHistoryPolicy historyPolicy;
  BrushFrameKey _activeFrameKey;

  /// Whether a cel kept at another size is laid on this coordinator's
  /// canvas when a session seeds from it — a sheet's ink ([overInk]),
  /// whose cels stand on the one paper the plane shows — or is no cel a
  /// session can stand on, a drawing's, whose cels keep their cut's own
  /// size (R27, [resizeCanvas]).
  ///
  /// 🗣️A paper's size moves no pixel of its ink: the writing stays where it
  /// was written (F-252, 유저 2026-10-01 「잉크는 용지에 귀속됨 … 내용물이
  /// 뭐가 바뀌던 독립적」), and every printer lays it from the top-left at
  /// its own scale (`SheetInkPlacement.rasterRect`). The size says only how
  /// far a brush's canvas reaches, so only the cel a brush comes to is
  /// laid on it — top-left anchored, every tile behind the wall kept.
  ///
  /// ↩️A plane's new size was laid on EVERY cel of its store as its panel
  /// built (`resizeCanvasAllCuts`): R27 (2026-07-15) kept that for the
  /// timesheet ink because its cuts shared one page. 11-05 gave each cut a
  /// paper of its own (its sheet kind; an XDTS sheet as wide as its
  /// columns), and every visit to a cut on another paper then unpacked,
  /// laid and packed again every kept cel of every cut on the UI thread
  /// (13–32 ms a cel, 저장 2026-11-14) — and left every other cut's ink
  /// on the paper last shown, its export cropped to it.
  final bool _laysCelsOnItsCanvas;

  BrushFrameKey get activeFrameKey => _activeFrameKey;

  /// A stroke goes up over the active cel: what its landing will need
  /// of the store is on its way before the pen lifts
  /// ([BrushFrameStore.holdOnAhead]).
  void aStrokeGoesUp() => unawaited(frameStore.holdOnAhead(_activeFrameKey));

  /// The active cel's session as a screen shows it ([_shownSessionOf]).
  BrushEditSessionState get activeSessionState =>
      _shownSessionOf(_activeFrameKey);

  /// [key]'s cel's pixels as a screen shows them ([_shownSessionOf]) —
  /// ⛔never an edit's pre-image: an edit asks [currentSurfaceOf], which
  /// refuses.
  BitmapSurface shownSurfaceOf(BrushFrameKey key) =>
      _shownSessionOf(key).canvasState.currentSurface;

  /// [key]'s session as a screen shows it — a session of nothing while its
  /// picture would not read ([CelUnreadableNow]), kept for no cel and read
  /// again at the next asking. An edit of it refuses ([_sessionFor]).
  BrushEditSessionState _shownSessionOf(BrushFrameKey key) {
    try {
      return _sessionFor(key);
    } on CelUnreadableNow {
      return _unread.shownMeanwhile();
    }
  }

  late final _unread = _CelsThatWouldNotRead(sessionStore);

  /// Why an edit of [key]'s cel would be refused this moment — its picture
  /// would not read: why, and which file kept it ([CelUnreadableNow]) — or
  /// null where one can begin. Asked as an edit begins, so it is refused
  /// before anything of it shows (card an-edit-can-start-from-an-empty-cel-
  /// when-its-room-file-misses-a-read, 관제: 「빈 셀로 시작하지 않고, 편집을
  /// 거절하고 알립니다」).
  ///
  /// 🚨Of a session that stands too: what it stands on is read where the
  /// engine let its slots go ([BrushFrameStore.whyItWouldNotReadNow]), the
  /// read its stroke would make. ↩️Till 12-18 a cel shown before stood
  /// read, and its stroke read the tiles the engine had let go mid-way —
  /// the stroke gone with no window (검증/서피스 12-18 16:24).
  CelUnreadableNow? whyAnEditOfItIsRefused(BrushFrameKey key) {
    try {
      return frameStore.whyItWouldNotReadNow(
        key,
        _sessionFor(key).canvasState.currentSurface,
      );
    } on CelUnreadableNow catch (unread) {
      return unread;
    }
  }

  /// The cel's CURRENT pixels — the pre-image capture point for
  /// surface-snapshot undo entries.
  BitmapSurface currentSurfaceOf(BrushFrameKey key) =>
      _sessionFor(key).canvasState.currentSurface;

  void selectFrame(BrushFrameKey key) {
    frameStore.getOrCreateFrame(key);
    _unread.seededIfItReads(() => _sessionFor(key));
    _activeFrameKey = key;
    // Session-count budget (R13): sessions are thin now (current surface
    // only, shared with the baked truth), but unbounded growth is still
    // bookkeeping for nothing — evicted cels reseed from baked in O(1).
    sessionStore.evictBeyondRetainLimit(
      retainLimit: historyPolicy.retainedSessionLimit,
      protect: key,
    );
  }

  /// Adopts a new editing canvas size.
  ///
  /// Session surfaces and display caches are derived at the old size, so
  /// they are dropped and reseeded from the resized baked truth (R19: a
  /// resize is a raster crop/extend — pixels untouched).
  ///
  /// R27: the baked resize is STRICTLY scoped to [cutId]'s cels. Canvas
  /// sizes are per-cut, and this also runs on cut SWITCHES between
  /// different-sized cuts — the old store-global resize clipped every
  /// OTHER cut's cels to the newly active size (the 8K fill data-loss
  /// report). On a switch, the target cut's cels already sit at its
  /// size, so the scoped resize degenerates to pure adoption.
  void resizeCanvas(CanvasSize canvasSize, {required CutId cutId}) =>
      _adopt(
        canvasSize,
        cels: () => frameStore.resizeBakedSurfaces(canvasSize, cutId: cutId),
      );

  /// Adopts [canvasSize] WITHOUT touching any baked cel — the cut-switch
  /// path when the new cut has no editable cels to scope a resize to, and
  /// every sheet's ink plane, whose cels are laid on the canvas one at a
  /// time as sessions seed from them ([_laysCelsOnItsCanvas]).
  void adoptCanvasSize(CanvasSize canvasSize) => _adopt(canvasSize);

  /// [canvasSize] taken by the sessions, with what [cels] does to the
  /// baked cels before the active one is seeded at it.
  void _adopt(CanvasSize canvasSize, {void Function()? cels}) {
    if (canvasSize == sessionStore.canvasSize) {
      return;
    }
    sessionStore.resizeCanvas(canvasSize);
    frameStore.clearDisplayCaches();
    cels?.call();
    _unread.seededIfItReads(() => _seedSession(_activeFrameKey));
  }

  BrushEditSessionState _sessionFor(BrushFrameKey key) {
    final session = sessionStore.sessionOrNull(key);
    if (session == null || _storeMovedPast(key, session)) {
      return _seedSession(key);
    }
    return session;
  }

  /// 🚨★★★A SESSION FOLLOWS THE STORE, NOT THE COORDINATOR THAT SEEDED IT.
  ///
  /// Every write this coordinator makes donates its surface as the store's
  /// truth, so its own sessions and the store never part. A SECOND
  /// coordinator over the same store — a conte picture drawing a cel the
  /// canvas also stands on — writes the store without touching this one's
  /// sessions, and a session left on the old pixels is a stroke of theirs
  /// the next commit here paints over: the split the session store's link
  /// resolver closed for two ROWS (2026-09-12), said of two coordinators.
  ///
  /// ⚠️A null baked surface is 「empty」 only when the store holds the cel
  /// in no other tier: a cold cel whose read failed this moment answers
  /// null too, and reseeding blank from that is the loss the store's own
  /// read forbids.
  ///
  /// A blank is the store's only behind the store's wall: one made before
  /// the pasteboard moved (I-109) would let a first stroke past it.
  bool _storeMovedPast(BrushFrameKey key, BrushEditSessionState session) {
    final current = session.canvasState.currentSurface;
    final baked = frameStore.bakedSurfaceOrNull(key);
    if (baked != null) {
      return !identical(baked, current);
    }
    if (current.holdsNothing) {
      return current.pasteboardReach != frameStore.pasteboardReach;
    }
    return !frameStore.isCelCold(key) && !frameStore.isCelFileBacked(key);
  }

  /// Seeds the frame's session from the baked raster truth — O(1) and
  /// byte-exact (donations keep baked current across every mutation).
  /// A never-drawn cel seeds blank. The seed re-donates so the display
  /// cache is fresh whenever a session exists (e.g. right after a resize
  /// cleared every old-size cache) — and a cel laid on the canvas as it
  /// seeds ([_laysCelsOnItsCanvas]) is the store's truth at that size.
  ///
  /// 🚨★★★A CEL WHOSE PICTURE WOULD NOT READ IS SEEDED BY NOTHING
  /// ([BrushFrameStore.bakedSurfaceOrNone] throws [CelUnreadableNow], and
  /// no session is kept): seeded blank, its first edit was committed over
  /// nothing and the picture written away — 🔬read in the code 12-16 (card
  /// an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read,
  /// 관제: 「빈 셀로 시작하지 않고, 편집을 거절하고 알립니다」). [_unread]
  /// holds it till a seed reads it.
  BrushEditSessionState _seedSession(BrushFrameKey key) {
    final BitmapSurface? baked;
    try {
      baked = frameStore.bakedSurfaceOrNone(key);
    } on CelUnreadableNow catch (unread) {
      _unread.missed(frameStore.canonicalKeyOf(key), unread);
      rethrow;
    }
    _unread.read(frameStore.canonicalKeyOf(key));
    if (baked == null) {
      return sessionStore.reset(key);
    }
    final seeded = _sessionAfresh(key, baked);
    _donateSessionSurfaceToDisplayCache(key, seeded);
    return seeded;
  }

  /// [key]'s session begun again on [surface]: no edit before it, nothing
  /// of the one it had kept — what a seed ([_seedSession]), a restore
  /// ([restoreSurfaceSnapshot]) and a told tidy ([takeToldTidied]) each
  /// make of it. ↩️Each wrote the reset and the update itself till the
  /// third (2026-11-24, ③-1).
  ///
  /// 🚨A CEL STANDS ON ITS OWN CUT'S PAPER, whatever one the canvas is at —
  /// but where this coordinator lays its cels on the canvas
  /// ([_laysCelsOnItsCanvas]). The canvas follows the cut with the frame its
  /// host is built in, and two undos can come before that frame: the second
  /// is of a cel of the other cut. ↩️Such a cel read as an EMPTY one, and a
  /// picture put back on it was not taken: a trade of two pictures undone
  /// there lost both, and a stroke's undo left the stroke (2026-12-31, card
  /// inner-layers-are-proven-from-every-side ② — 1.0.1's too).
  BrushEditSessionState _sessionAfresh(
    BrushFrameKey key,
    BitmapSurface surface,
  ) => sessionStore.update(
    key,
    sessionStore.reset(key).copyWith(
      canvasState: CanvasSurfaceState(
        currentSurface: _laysCelsOnItsCanvas
            ? resizeBitmapSurfaceCanvas(surface, sessionStore.canvasSize)
            : surface,
      ),
    ),
  );

  /// Donates the session's post-edit surface to the store's display cache.
  ///
  /// The commit fast path already produced the exact post-stroke pixels
  /// (byte-identical across the three blend routes — the parity suites pin
  /// live == commit == reference), and [BitmapSurface] is an immutable tile
  /// map, so sharing it is a free snapshot. Downstream consumers (playback
  /// layer images, storyboard thumbnails, camera preview) read it instead
  /// of ever re-deriving pixels.
  void _donateSessionSurfaceToDisplayCache(
    BrushFrameKey key,
    BrushEditSessionState sessionState,
  ) {
    final surface = sessionState.canvasState.currentSurface;
    frameStore.storeRebuiltDisplayCache(key: key, previewSurface: surface);
    // R19 bake-only: the donation IS the bake — every commit and every
    // snapshot restore lands the exact pixels as the cel's raster truth
    // (immutable surface, shared instance, no copy).
    frameStore.storeBakedSurface(key, surface);
  }

  /// The active cel's surface AS IF [dabs] had been committed — and nothing
  /// is committed.
  ///
  /// 🚨★★★**THE HOLE A FLOATING SELECTION SHOWS IS THIS, NOT AN EDIT**
  /// (유저 2026-09-17: 「원본은 남기되, 일시적으로 구멍 픽셀 잘라내고 플로트
  /// 띄운단거지? … 그 방식대로 구조/근본적으로 작업 가자」). A move session
  /// used to commit its erase into the cel the moment the pixels were
  /// lifted, and every piece of machinery around it — the pre-lift snapshot,
  /// the lift anchors, the store's budget exception, the revert path —
  /// existed to undo that. The session shows THIS instead: the same pixels
  /// the erase would have produced, held by the session and thrown away
  /// with it. The document is not touched until the move is confirmed.
  ///
  /// ⛔**IT GOES THROUGH THE COMMIT'S OWN FUNCTION, and that is the point.**
  /// The bytes have to equal what the confirm will land — 유저's absolute
  /// condition for this round was 「조작 전/중/후가 빈 프레임 존재안하고 눈에
  /// 보이는 결과가 달라지지 않는 것」. Deriving them a second way is how two
  /// paths start disagreeing at the mask's edge; this is the same
  /// materialize [commitSourceStroke] runs ([landingOfSourceStroke]), minus
  /// the three things that make a commit a commit — the store update, the
  /// edited mark, and the donation to the display caches.
  ///
  /// Returns null when the dabs change nothing, which is the same answer
  /// [commitSourceStroke] gives a no-op stroke.
  /// ⚠️[key] names the cel to derive AGAINST, and defaults to the one being
  /// edited. It is not a second door — the same materialize runs either way
  /// — but a cel the panel is not standing on has a session of its own, and
  /// deriving against the active one would answer with the wrong picture.
  ///
  /// 🚨F-116-b needs it: a transform confirmed over a frame range moves
  /// every cel in the range, and each one takes the same displacement
  /// applied to ITS OWN pixels.
  BitmapSurface? deriveSurfaceWith(
    List<BrushDab> dabs, {
    BrushBlendMode blendMode = BrushBlendMode.color,
    BrushFrameKey? key,
    SelectionClip? selection,
  }) => landingOfSourceStroke(
    sourceDabs: dabs,
    key: key,
    blendMode: blendMode,
    selection: selection,
  )?.afterSurface;

  /// [deriveSurfaceWith] of a run of [stamps] in the colour blend — a lift's
  /// erase, a confirm's landing — with no wait for the GPU
  /// ([materializeStampsOnceTold]): the hole a box at rest derives ahead of
  /// the press, the landing a confirm works out ahead of its step, of
  /// [key]'s cel as it stands now, under [selection] where there is one.
  /// [unput] is called where the tiles of the surface answered were not
  /// put after all: the surface is forgotten there.
  ///
  /// ⚠️It does not go through the commit's own function, and its bytes are
  /// still what the confirm lands — [deriveSurfaceWith]'s condition. A run
  /// of stamps in the colour blend at full strength reaches the commit's
  /// materialize as it came
  /// (`brushCommitResultForBrushDabSequenceOnBitmapSurface`), and
  /// [materializeStampsOnceTold] is that materialize by the engine's other
  /// door, held to it tile for tile
  /// (a_stamp_laid_once_told_is_the_stamp_laid_waited_test.dart).
  Future<BitmapSurface?> deriveSurfaceOnceTold(
    List<BrushDab> stamps, {
    BrushFrameKey? key,
    SelectionClip? selection,
    required void Function() unput,
  }) async {
    final made = await materializeStampsOnceTold(
      surface: currentSurfaceOf(key ?? _activeFrameKey),
      dabs: stamps,
      selection: selection,
      unput: unput,
    );
    return made.hasChanges ? made.surface : null;
  }

  /// Commits a finished stroke into the active cel's surface and returns
  /// its surface transition — the caller's undo payload (R19 P3b).
  ///
  /// Returns `null` when the stroke changed no pixels: a no-op stroke
  /// must create no undo entry.
  BrushStrokeCommitOutcome? commitSourceStroke({
    required List<BrushDab> sourceDabs,
    CacheInvalidationSink? cacheInvalidationSink,
    Uint8List? prerasterizedStrokePixels,
    DirtyRegion? prerasterizedStrokeBounds,
    BrushBlendMode blendMode = BrushBlendMode.color,
    double strokeOpacity = 1,
    BitmapSurface? promotedBase,
    List<PlacedTile>? promotedTiles,
    SelectionClip? selection,
  }) {
    final landing = landingOfSourceStroke(
      sourceDabs: sourceDabs,
      prerasterizedStrokePixels: prerasterizedStrokePixels,
      prerasterizedStrokeBounds: prerasterizedStrokeBounds,
      blendMode: blendMode,
      strokeOpacity: strokeOpacity,
      promotedBase: promotedBase,
      promotedTiles: promotedTiles,
      selection: selection,
    );
    return landing == null
        ? null
        : installSourceStroke(
            landing,
            cacheInvalidationSink: cacheInvalidationSink,
          );
  }

  /// A finished stroke on [key]'s cel — the active one by default — as
  /// [commitSourceStroke] lands it, worked out and written nowhere: null
  /// when it changes no pixels. [installSourceStroke] makes it the cel's.
  ///
  /// 🗣️F-666 (관제 2026-12-08 ②): a no-op stroke must create no undo
  /// entry, and that is known before its step is made — the step is made
  /// of this (`BrushStrokeHistoryCommand.of`), as a sheet photo's step is
  /// made of what it changes (`SheetPhotoEdits._stepOn`). ↩️Till then the
  /// step committed at its first execute and stood on the stack inert: a
  /// Ctrl+Z that did nothing, and the redo line gone for it.
  BrushStrokeLanding? landingOfSourceStroke({
    required List<BrushDab> sourceDabs,
    BrushFrameKey? key,
    Uint8List? prerasterizedStrokePixels,
    DirtyRegion? prerasterizedStrokeBounds,
    BrushBlendMode blendMode = BrushBlendMode.color,
    double strokeOpacity = 1,
    BitmapSurface? promotedBase,
    List<PlacedTile>? promotedTiles,
    SelectionClip? selection,
  }) {
    if (sourceDabs.isEmpty) {
      throw ArgumentError.value(sourceDabs, 'sourceDabs', 'must not be empty');
    }
    final target = key ?? _activeFrameKey;
    final before = _sessionFor(target);
    final result = labProbe(
      'commit.materialize',
      () => commitBrushDabSequenceToBrushEditSessionState(
        sessionState: before,
        sequence: BrushDabSequence(sourceDabs, strokeOpacity),
        layerId: target.layerId,
        pictureId: target.pictureId,
        prerasterizedStrokePixels: prerasterizedStrokePixels,
        prerasterizedStrokeBounds: prerasterizedStrokeBounds,
        blendMode: blendMode,
        promotedBase: promotedBase,
        promotedTiles: promotedTiles,
        selection: selection,
      ),
    );
    final entry = result.historyEntry;
    if (entry == null) {
      return null;
    }
    return BrushStrokeLanding._(
      target,
      before.canvasState.currentSurface,
      sessionStateFromCommitResult(result),
      entry,
    );
  }

  /// Makes [landing] its cel's pixels — what makes a commit a commit: the
  /// session's picture, the invalidations, the edited mark and the
  /// donation to the display caches — and returns its surface transition.
  BrushStrokeCommitOutcome installSourceStroke(
    BrushStrokeLanding landing, {
    CacheInvalidationSink? cacheInvalidationSink,
  }) {
    final key = landing.key;
    assert(
      identical(
        sessionStore.sessionOrNull(key)?.canvasState.currentSurface,
        landing.preSurface,
      ),
      'a landing is installed on the picture it was worked out on',
    );
    final entry = landing._entry;
    final landed = landing._landed;
    executeCacheInvalidationPlan(
      plan: entry.cacheInvalidationPlan,
      sink: cacheInvalidationSink ?? _NoopCacheInvalidationSink(),
    );
    sessionStore.update(key, landed);
    labProbe('commit.markEdited', () => frameStore.markCelEdited(key));
    labProbe(
      'commit.donate',
      () => _donateSessionSurfaceToDisplayCache(key, landed),
    );
    labProbe(
      'commit.invalidate',
      () => _invalidateBrushFrame(
        cacheInvalidationSink,
        key,
        dirtyTiles: entry.dirtyTiles,
      ),
    );
    return BrushStrokeCommitOutcome(
      preSurface: landing.preSurface,
      postSurface: landing.afterSurface,
      dirtyTiles: entry.dirtyTiles,
    );
  }

  /// THE undo/redo primitive (R19 P3b): makes [surface] the cel's current
  /// pixels — session, baked truth, display cache and downstream caches
  /// all follow. Undo restores an entry's pre-surface, redo its
  /// post-surface; both are plain references, so this is O(changed tiles)
  /// in GC terms and O(1) in copies.
  ///
  /// A surface captured at a different canvas size is refused (debug
  /// assert, release no-op): the LIFO history order means a
  /// ResizeCutCanvasCommand always unwinds first, so this only trips on a
  /// programming error.
  void restoreSurfaceSnapshot(
    BrushFrameKey key,
    BitmapSurface surface, {
    CacheInvalidationSink? cacheInvalidationSink,
  }) {
    refuseAWriteTo(key);
    _restore(key, _sessionAfresh(key, surface), cacheInvalidationSink);
  }

  /// Throws [CelUnreadableNow] where [restoreSurfaceSnapshot] would refuse
  /// [key]: a cel seeded of a picture that would not read, shown as
  /// nothing meanwhile — a step asks it before it writes any cel
  /// (`ReadsCelsFirst`).
  void refuseAWriteTo(BrushFrameKey key) =>
      _unread.refuseAWriteTo(frameStore.canonicalKeyOf(key), asked: key);

  /// [state] made [key]'s cel as it stands — the session, the baked truth
  /// and its display cache — and the cel's tiles put through the one door
  /// ([_invalidateBrushFrame]): an edit of it.
  void _restore(
    BrushFrameKey key,
    BrushEditSessionState state,
    CacheInvalidationSink? cacheInvalidationSink,
  ) {
    frameStore.markCelEdited(key);
    _donateSessionSurfaceToDisplayCache(key, state);
    _invalidateBrushFrame(cacheInvalidationSink, key);
  }

  /// [picture] — [key]'s cel as it stands — once the tiles pen-up handed it
  /// are told what they are ([toldTidied]): the same pixels, held by what
  /// the cel held before the stroke or by nothing, made the cel's current
  /// pixels as [restoreSurfaceSnapshot] makes one — the session, the baked
  /// truth and its display cache, and the tiles it put through the one door
  /// ([_invalidateBrushFrame]). Returns what it put.
  ///
  /// ⛔NOT an edit: the cel is not marked edited, and no history step is
  /// made of it. 🗣️관제 2026-11-24 (card the-start-of-every-stroke-stalls-
  /// on-the-galaxy-tab ③-1 ㉠): asked only by the step whose after
  /// [picture] is, while no other step holds it (`TidiesOnceTold`) — a
  /// picture taken where somebody else still held [picture] would leave the
  /// handed tiles in that holder alone, where no bill sees them.
  ///
  /// Null, and the cel left as it is, where [picture] is its baked truth no
  /// longer ([BrushFrameStore.takeSamePicture] — a session follows the
  /// store, [_storeMovedPast]), or no tile of it was told either.
  BitmapSurface? takeToldTidied(
    BrushFrameKey key,
    BitmapSurface picture, {
    CacheInvalidationSink? cacheInvalidationSink,
  }) {
    final tidied = toldTidied(picture);
    if (tidied == null ||
        !frameStore.takeSamePicture(key, picture, tidied.surface)) {
      return null;
    }
    _sessionAfresh(key, tidied.surface);
    _invalidateBrushFrame(
      cacheInvalidationSink,
      key,
      dirtyTiles: tidied.tiles,
    );
    return tidied.surface;
  }

  /// 🚨★★★THE ONE DOOR EVERY SURFACE REPLACEMENT LEAVES THROUGH. Both
  /// funnels above end here, for a stroke, a lift's erase, a landing, an
  /// undo, a redo and a pixel verb alike — and for every verb written
  /// after this comment.
  void _invalidateBrushFrame(
    CacheInvalidationSink? sink,
    BrushFrameKey key, {
    DirtyTileSet? dirtyTiles,
  }) {
    (sink ?? _NoopCacheInvalidationSink()).invalidateBrushFrame(
      BrushFrameCacheInvalidation(
        frameKey: key,
        dirtyTiles: dirtyTiles,
        wholeFrame: dirtyTiles == null || dirtyTiles.isEmpty,
      ),
    );
  }
}

/// The hand's doors on a cel whose picture would not read
/// ([CelUnreadableNow]), one for each button of its window (-Q2): read it
/// again, take what the project file last saved of it, or begin it again
/// on nothing — 🗣️유저 (card an-edit-can-start-from-an-empty-cel-when-its-
/// room-file-misses-a-read, -Q2), each an edit of the cel from then on.
extension CelThatWouldNotReadDoors on BrushFrameEditingCoordinator {
  /// Whether the canvas's cel can take a picture of [size] brought from
  /// elsewhere: one at the canvas's size, or of any where this coordinator
  /// lays its cels on the canvas ([_laysCelsOnItsCanvas]).
  bool _standsAt(CanvasSize size) =>
      _laysCelsOnItsCanvas || size == sessionStore.canvasSize;

  /// 다시 읽기 (-Q2): [key]'s cel whose picture would not read
  /// ([CelUnreadableNow]) read again — tried as a file held this moment is
  /// ([BrushFrameStore.readAgain]) — and its session seeded of what it
  /// read: true once it reads, an edit of it then starting from its
  /// picture; false where it still would not, nothing of it changed.
  ///
  /// ⛔A session that stands on what the store holds is left as it is
  /// ([_sessionFor]): the app reads a cel again by itself within two
  /// seconds (`UnreadCelsReadAgain`), and one stepped to and drawn on
  /// meanwhile had its session begun anew under the hand, the steps it
  /// kept to undo by dropped (read in the code, 12-19).
  Future<bool> readAgain(
    BrushFrameKey key, {
    CacheInvalidationSink? cacheInvalidationSink,
  }) async {
    if (!await frameStore.readAgain(key)) {
      return false;
    }
    try {
      _sessionFor(key);
    } on CelUnreadableNow {
      return false;
    }
    _invalidateBrushFrame(cacheInvalidationSink, key);
    return true;
  }

  /// The cel [key] as the project file at [projectFile] last saved it, for
  /// 마지막 저장 판 불러오기 (-Q2): its entry and head
  /// ([AnicelFileService.lastSavedOf]), by the key it was saved by
  /// ([BrushFrameStore.keyAsSavedOf]). Null where the file holds none of it,
  /// would not be read, or holds it at a size no session here stands on
  /// ([_standsAt]): no last saved picture to take.
  Future<LastSavedCel?> lastSaved(
    BrushFrameKey key, {
    required String projectFile,
  }) async {
    final saved = await AnicelFileService.lastSavedOf(
      filePath: projectFile,
      key: frameStore.keyAsSavedOf(key),
      names: frameStore.namesIn(projectFile),
    );
    return saved != null && _standsAt(saved.ref.canvasSize) ? saved : null;
  }

  /// 마지막 저장 판 불러오기 (-Q2): [key]'s cel whose picture would not read
  /// ([CelUnreadableNow]) made [saved] — the cel as the project file last
  /// saved it ([lastSaved]) — read and thawed off this thread
  /// ([BrushFrameStore.lastSavedPicture]), laid at the canvas's size as a
  /// seed lays a cel ([_seedSession]) and put as a restore puts a picture
  /// ([restoreSurfaceSnapshot]): true once it is the cel's, an edit of it
  /// then starting from that picture; false where it would not read,
  /// nothing of the cel changed.
  ///
  /// 🗣️유저 (card an-edit-can-start-from-an-empty-cel-when-its-room-file-
  /// misses-a-read, -Q2): as 초기화, 「되돌리기로 안 돌아옴」 — no history
  /// step is made of it.
  ///
  /// ⛔Not kept as the file's stretch, clean: an edit, which the next save
  /// writes. A ref taken while a save ran could name an entry that save
  /// took out of the file — the hazard of a cel that comes home
  /// (`BrushFrameStore._homes`) — and a picture in hand names none.
  Future<bool> takeLastSaved(
    BrushFrameKey key,
    LastSavedCel saved, {
    CacheInvalidationSink? cacheInvalidationSink,
  }) async {
    final read = await frameStore.lastSavedPicture(saved);
    if (read == null || !_standsAt(read.picture.canvasSize)) {
      return false;
    }
    _takenAs(
      key,
      _sessionAfresh(key, read.picture),
      cacheInvalidationSink,
    );
    if (!read.asSaved) {
      frameStore.tellNotAsSaved(key);
    }
    return true;
  }

  /// 기록에서 되살리기 (-Q4 a): [key]'s cel whose picture would not read
  /// made [picture] — what its steps last left of it, held in RAM
  /// (`HistoryManager.heldPictureOf`) — put as a restore puts one: true
  /// once it is the cel's, an edit of it then starting from that picture
  /// and its steps standing, as the cel is again what they left; false
  /// where it is not of the size the cel stands at, nothing changed.
  /// 🗣️유저 (an-edit-can-start-from-an-empty-cel-when-its-room-file-
  /// misses-a-read-Q4, 12-18): 「기록에서 되살리기 버튼」.
  bool takeHeldPicture(
    BrushFrameKey key,
    BitmapSurface picture, {
    CacheInvalidationSink? cacheInvalidationSink,
  }) {
    if (!_standsAt(picture.canvasSize)) {
      return false;
    }
    _takenAs(key, _sessionAfresh(key, picture), cacheInvalidationSink);
    return true;
  }

  /// 그대로 쓰기 (a-torn-picture-in-the-project-file-stops-every-save-Q1,
  /// 유저 2026-12-25): [key]'s picture, not what was saved
  /// (`BrushFrameStore.isNotAsSaved`), made the cel's own as it reads — an
  /// edit, so the next save writes it anew and the file says of it what it
  /// is. False where it would not read this moment, nothing changed.
  ///
  /// ⚠️Stored as another surface over the same tiles: the very one it shows
  /// is no news to the store (`BrushFrameStore.storeBakedSurface`), and the
  /// file would keep telling of it.
  bool takeAsItReads(
    BrushFrameKey key, {
    CacheInvalidationSink? cacheInvalidationSink,
  }) {
    final BitmapSurface? shown;
    try {
      shown = frameStore.bakedSurfaceOrNone(key);
    } on CelUnreadableNow {
      return false;
    }
    return shown != null &&
        takeHeldPicture(
          key,
          shown.putTiles(const []),
          cacheInvalidationSink: cacheInvalidationSink,
        );
  }

  /// 초기화 (-Q2): [key]'s cel begun again on nothing — the picture it kept
  /// let go, its session and its baked truth blank, an edit of it from
  /// then on starting from nothing.
  ///
  /// 🗣️유저 (card an-edit-can-start-from-an-empty-cel-when-its-room-file-
  /// misses-a-read, -Q2): its button says 「되돌리기로 안 돌아옴」 — no
  /// history step is made of it, and no undo brings the picture back: its
  /// window lets the cel's steps go with it (`HistoryManager.cutStepsOf`,
  /// -Q4 a).
  void startBlank(
    BrushFrameKey key, {
    CacheInvalidationSink? cacheInvalidationSink,
  }) => _takenAs(key, sessionStore.reset(key), cacheInvalidationSink);

  /// [key]'s cel whose picture would not read made [state] — read from
  /// then on, an edit of it starting from what [state] shows: what each way
  /// of its window but 다시 읽기 makes of it. ↩️Each of the three wrote the
  /// two lines itself.
  void _takenAs(
    BrushFrameKey key,
    BrushEditSessionState state,
    CacheInvalidationSink? cacheInvalidationSink,
  ) {
    _unread.read(frameStore.canonicalKeyOf(key));
    frameStore.settleAsItIs(key);
    _restore(key, state, cacheInvalidationSink);
  }
}

/// A finished stroke as it lands on a cel, worked out and written nowhere
/// ([BrushFrameEditingCoordinator.landingOfSourceStroke]) — made the cel's
/// by [BrushFrameEditingCoordinator.installSourceStroke].
final class BrushStrokeLanding {
  BrushStrokeLanding._(this.key, this.preSurface, this._landed, this._entry);

  /// The cel it lands on.
  final BrushFrameKey key;

  /// The cel's picture it was worked out on.
  final BitmapSurface preSurface;

  final BrushEditSessionState _landed;
  final BrushBitmapMaterializationHistoryEntry _entry;

  /// The cel's picture once it has landed.
  BitmapSurface get afterSurface => _landed.canvasState.currentSurface;
}

/// A coordinator's cels whose picture would not read the last time a
/// session was seeded of them, and why and from where — written to by no picture
/// (`BrushFrameEditingCoordinator.restoreSurfaceSnapshot`): one worked out
/// of what they were shown as meanwhile is worked out of nothing.
final class _CelsThatWouldNotRead {
  _CelsThatWouldNotRead(this._sessions);

  final BrushFrameEditSessionStore _sessions;
  final Map<BrushFrameKey, CelUnreadableNow> _missed = {};

  /// What such a cel is shown as ([shownMeanwhile]): one, so a screen that
  /// keeps what it drew by its surface draws it once.
  BrushEditSessionState? _shown;

  /// [cel] seeded of a picture that would not read, as [unread] said.
  void missed(BrushFrameKey cel, CelUnreadableNow unread) =>
      _missed[cel] = unread;

  /// [cel] seeded of what it holds.
  void read(BrushFrameKey cel) => _missed.remove(cel);

  /// [seed] where a seed goes along with another step — a frame chosen, a
  /// canvas adopted — which goes on whether or not the cel's picture reads:
  /// one that would not this moment ([CelUnreadableNow]) is left with no
  /// session, seeded by its next asking.
  void seededIfItReads(void Function() seed) {
    try {
      seed();
    } on CelUnreadableNow {
      // Read again by its next asking.
    }
  }

  /// Throws [CelUnreadableNow] for [asked] where [cel] is one.
  void refuseAWriteTo(BrushFrameKey cel, {required BrushFrameKey asked}) {
    if (_missed[cel] case final unread?) {
      throw unread.askedAs(asked);
    }
  }

  /// A session of nothing at the canvas's size, kept for no cel — the one
  /// shown till the canvas changes size.
  BrushEditSessionState shownMeanwhile() {
    final shown = _shown;
    return shown != null &&
            shown.canvasState.currentSurface.canvasSize == _sessions.canvasSize
        ? shown
        : _shown = _sessions.keptByNone();
  }
}

class _NoopCacheInvalidationSink implements CacheInvalidationSink {
  @override
  void invalidateBrushFrame(BrushFrameCacheInvalidation invalidation) {}

  @override
  void invalidateLayerTile(LayerTileCacheKey key) {}
}
