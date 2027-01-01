// Every pixel this session is holding on to, and the one signal that
// makes a held pixel wrong: the cel stores an archive persists, the two
// playback render caches built on top of them, the invalidation hub the
// commands publish on, and the debounce that restarts warming once per
// edit burst.
//
// Its own object since round 8 (G2, 2026-09-07). They are ONE object
// because they are one lifetime and one chain: a brush edit invalidates
// the layer image, the layer image invalidates the composite, and the
// composite is what the warmer refills. Splitting them would put the
// chain's three links in three places and give the invalidation listener
// nowhere to live.
//
// ⛔What is NOT here is the session's REACTION to a settled burst —
// which cut to warm, around which frame. That reads
// the standing row, the timeline controller and the storyboard order, so
// it stays with the session and arrives here as the [ChangeSink] verb it
// always was. Keeping it out is also what keeps this acyclic: the
// playback rig reaches IN here for the composite cache, so if the caches
// reached back out for the warmer neither could be built.

import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../services/cel_layers_laid.dart' show celLayersShown;
import '../../services/flutter_test_run.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_cache_invalidation.dart';
import '../../models/brush_frame_key.dart';
import '../../models/conte/conte_ink_keys.dart';
import '../../models/cut.dart';
import '../../models/cut_sync_alignment.dart' show syncedSheetInkKey;
import '../../models/envelope/cut_envelope_ink_keys.dart';
import '../../models/cel_pictures.dart' show celLayersOf;
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timesheet_ink_keys.dart';
import '../../models/viewer_ink_keys.dart';
import '../../services/bitmap_surface_geometry.dart'
    show bitmapSurfaceContentBounds;
import '../../services/brush_frame_store.dart';
import '../../services/cel_text_laying.dart';
import '../../services/cut_frame_composite_plan.dart'
    show resolveExposedFrameAt;
import '../../services/playback/editor_cache_invalidation_hub.dart';
import '../../native/app_gpu_engine.dart' show StandsOnTheAppsEngine;
import '../../native/engine_frame_tools.dart';
import '../playback/engine_frame_picture_store.dart';
import '../playback/layer_frame_image_cache.dart';
import '../playback/stacked_frame_picture.dart' show FramePictureKey;
import 'session_roles.dart';
import 'cache_budgets.dart';

/// The session's cel stores, the playback render caches over them, and
/// the invalidation path that keeps the two honest.
class RenderCaches {
  RenderCaches({
    required ProjectAccess project,
    required ChangeSink changes,
    required bool Function() sessionDisposed,
    required void Function() onEditActivity,
  }) : _project = project,
       _changes = changes,
       _sessionDisposed = sessionDisposed,
       _onEditActivity = onEditActivity;

  final ProjectAccess _project;
  final ChangeSink _changes;

  /// Whether the session has been disposed — a plain flag, so it comes as
  /// the question.
  final bool Function() _sessionDisposed;

  /// What an edit owes the warmer BEFORE anything is re-rendered: yield.
  /// A callback rather than the rig itself — the rig holds this object
  /// (its scheduler makes [layerFrameImageCache]'s images), and two
  /// objects that name each other cannot be built at all.
  final void Function() _onEditActivity;

  /// App-level brush stroke store shared with the canvas host, so commands
  /// (e.g. anchored canvas resize) can transform stroke data.
  ///
  /// The link resolver reads the CURRENT project's registry on every
  /// resolve (L1) — link edits need no event plumbing to reach the store.
  late final BrushFrameStore brushFrameStore = BrushFrameStore()
    ..setLinkResolver(
      (key) =>
          _project.repository.currentProject?.linkRegistry.canonicalCelKey(
            key,
          ) ??
          key,
    );

  /// The row whose cels' pictures [row] of [cut] shows, by the link table
  /// [brushFrameStore] resolves its keys by: its link group's first, or
  /// itself.
  Object pictureHomeOf(Cut cut, LayerId row) =>
      _project.repository.currentProject?.linkRegistry
          .groupOf(cutId: cut.id, layerId: row)
          ?.canonical
          .layerId ??
      row;

  /// Sets the cel stores' hot budgets from [budgets]: the drawings' own,
  /// and the sheet-ink stores' ONE share, split evenly
  /// ([CacheBudgets.sheetInk]). The session calls it; a store no session
  /// set keeps the desktop-class default, as an unknown device does.
  ///
  /// ...and KEEPS them: each store cools what its new budget no longer
  /// holds ([BrushFrameStore.coolToBudget]) — the playback cache's
  /// `enforce` said of the cels. A budget that moved and waited for the
  /// next cel to arrive was never kept by a project tab sent behind (I-7),
  /// which gets no next cel.
  void applyCacheBudgets(CacheBudgets budgets) {
    brushFrameStore.hotCelByteBudget = budgets.drawings;
    final stores = sheetInkStores;
    for (final store in stores) {
      store.hotCelByteBudget = budgets.sheetInk ~/ stores.length;
    }
    for (final store in celStores) {
      store.coolToBudget();
    }
  }

  /// Page-raster bytes each mounted media viewer is holding, by viewer id.
  ///
  /// 🚨**PUSHED, where every other census number is PULLED.** The census
  /// is deliberately addition rather than measurement — it reads counters
  /// the holder already keeps — and it can do that because the session
  /// owns those holders. It does not own these: the viewer's pages live in
  /// a widget State that mounts and unmounts as tabs open and rails fold,
  /// and there are two of them. So the viewers write here instead, and
  /// clear their entry when they go.
  ///
  /// ⛔Without this the panel that answers「어떤항목이 얼만큼」 was silent
  /// about a cache that can hold a quarter of a gigabyte per viewer — the
  /// gap would land in `untrackedBytes` and read as engine overhead.
  final Map<String, int> viewerRasterBytesByViewer = <String, int>{};

  /// 🪦`stackBufferBytes` held what each LAYER STACK VIEW's display buffer
  /// and its static-composite bake kept, pushed by view — one map since the
  /// track stack was about to be a third pusher (2026-10-10) — until
  /// nothing kept either (one-picture-per-frame ②-5a, 2026-10-25): a
  /// frame's picture is the store's (`FramePictureStore`).

  /// What the storyboard's and the conte's thumbnails hold — every panel
  /// picture, and every cel picture a big row shows (I-187), still inside
  /// their one budget (one viewer's share of this device).
  ///
  /// 🚨PUSHED, for the reason above it: the store lives in the workspace's
  /// State, which the session does not own. Until 2026-09-11 nothing
  /// counted it at all — no budget and no census row, and a panel looked
  /// at once stayed resident until the workspace closed.
  int storyboardThumbnailBytes = 0;

  /// What the sheets' media images hold — the logos, the cover pictures,
  /// the photos on the sheets' ink (I-97) — within one viewer's share of
  /// this device (`SheetImageCache`).
  ///
  /// PUSHED, as the thumbnails are: the cache lives in the workspace.
  int sheetImageBytes = 0;

  /// What the media viewers hold between them.
  int get viewerRasterBytes {
    var total = 0;
    for (final bytes in viewerRasterBytesByViewer.values) {
      total += bytes;
    }
    return total;
  }

  /// The conte sheet ink's cel store (R5) — SESSION-owned so the .anicel
  /// archive can persist it (the second cel namespace), while the ink
  /// controller (workspace UI) keeps the coordinator. Its
  /// keys carry each storyboard block's own handwriting id
  /// (`ExposureMemo.inkId`): entries no block names any more are pruned at
  /// LOAD (never at save — a deleted block's ink must survive its own
  /// undo), so "ink dies with the block" lands at the session boundary.
  late final BrushFrameStore conteInkRowStore = BrushFrameStore()
    ..setLinkResolver(_onSyncedSheets);

  /// The cut envelope's ink store — SESSION-owned for the same reason: the
  /// archive persists it, the workspace's controller owns the coordinator.
  /// Its keys carry the OWNER cut's id, so an entry whose cut is gone is
  /// pruned at LOAD exactly like a conte row's — a 동기컷's, its sync's
  /// canonical ([_onSyncedSheets]).
  late final BrushFrameStore envelopeInkStore = BrushFrameStore()
    ..setLinkResolver(_onSyncedSheets);

  /// The timesheet's ink store — SESSION-owned like the conte's and the
  /// envelope's (유저 2026-09-26: 「다 통일해줘. 기능은 어차피 생길수있어」):
  /// the ink was the one sheet's that no save carried. The keys carry the
  /// cut's id, so an entry whose cut is gone is pruned at LOAD, the
  /// envelope's unit.
  late final BrushFrameStore timesheetInkStore = BrushFrameStore()
    ..setLinkResolver(_onSyncedSheets);

  /// A 동기컷's sheets are one paper ([syncedSheetInkKey]): the conte's,
  /// the timesheet's and the envelope's handwriting resolve to the sync's
  /// canonical cut, read
  /// off the CURRENT project's table on every resolve, as the drawings'
  /// link resolver reads it.
  BrushFrameKey _onSyncedSheets(BrushFrameKey key) => switch (_project
      .repository
      .currentProject
      ?.linkRegistry) {
    final registry? => syncedSheetInkKey(registry, key),
    null => key,
  };

  /// The viewers' ink store (I-114) — SESSION-owned like the sheets'. Its
  /// keys carry the carry of the file written on ([viewerInkPageKey]), so
  /// an entry whose carry the pool no longer holds is pruned at LOAD.
  final BrushFrameStore viewerInkStore = BrushFrameStore();

  /// Every sheet's ink stores — the ONE list a whole-session walk reads:
  /// the budgets, memory pressure, the census, a save, an open, a reset.
  ///
  /// ⛔Six walks each wrote the stores out by hand; a sheet whose ink came
  /// later would have been saved by some of them and budgeted by others.
  List<BrushFrameStore> get sheetInkStores => [
    conteInkRowStore,
    envelopeInkStore,
    timesheetInkStore,
    viewerInkStore,
  ];

  /// Every store a cel ref can live in — the drawings, then
  /// [sheetInkStores], the order every writer lists them in.
  List<BrushFrameStore> get celStores => [brushFrameStore, ...sheetInkStores];

  /// The store a sheet-ink [key] lives in — by its namespace — or null for
  /// a drawing's key.
  BrushFrameStore? sheetInkStoreFor(BrushFrameKey key) {
    // Every conte key, even the paper plane an older file kept: it is
    // sheet ink and never a drawing, and the load drops what names no block.
    if (isConteInkKey(key)) {
      return conteInkRowStore;
    }
    if (isTimesheetInkKey(key)) {
      return timesheetInkStore;
    }
    if (isViewerInkKey(key)) {
      return viewerInkStore;
    }
    return isEnvelopeInkKey(key) ? envelopeInkStore : null;
  }

  /// The store [key]'s picture lives in: its sheet's ink store
  /// ([sheetInkStoreFor]), or the drawings' for a drawing's key — what a
  /// picture that would not read is read again from.
  BrushFrameStore storeOf(BrushFrameKey key) =>
      sheetInkStoreFor(key) ?? brushFrameStore;

  /// Production sink for brush edit invalidations; playback caches and the
  /// prerender scheduler listen here. A change is told at every key its cel
  /// is shown at, read off the CURRENT project's registry on every change,
  /// as [brushFrameStore]'s link resolver is.
  late final EditorCacheInvalidationHub cacheInvalidationHub =
      EditorCacheInvalidationHub(
        sharing: (key) =>
            _project.repository.currentProject?.linkRegistry.celKeysSharing(
              key,
            ) ??
            [key],
      );

  /// The drawable artwork of one picture of a row's cel in the active cut;
  /// `null` when nothing is drawn. This is the production
  /// [PictureSurfaceResolver], for the eyedropper's sample. The store's
  /// display cache is consumed when valid (the editing coordinator donates the session surface on every
  /// commit/undo/redo); a cold rebuild replays the frame's paint commands
  /// ONCE and stores the result back as the new display cache — repeated
  /// tool taps must not replay the whole stroke history per tap (R11-②③).
  ///
  /// The cel is keyed the one way the project keys it
  /// ([ProjectAccess.brushFrameKeyForCut]) — this read built its key by
  /// hand from the SELECTED track, the old name for the active cut's track
  /// (the audit's twentieth family, 2026-09-29).
  BitmapSurface? brushSurfaceOf(Layer layer, PictureId picture) =>
      switch (_project.activeCutOrNull) {
        null => null, // Gap state: no cut, no artwork.
        final cut => celSurfaceIn(cut, layer.id, picture),
      };

  /// The picture [picture] of row [row] of [cut] as the store holds it —
  /// any cut's.
  BitmapSurface? celSurfaceIn(Cut cut, LayerId row, PictureId picture) {
    // R19 P3b: the baked raster is the truth — the resolver is a plain
    // reference read (valid display cache first, else baked). No replay
    // exists anymore.
    return brushFrameStore.currentSurfaceWithoutReplay(
      _project.brushFrameKeyForCut(cut, row, picture),
      canvasSize: cut.canvasSize,
    );
  }

  /// [layer]'s tight INK bounds at [frameIndex], in the layer's own
  /// artwork coordinates — what the canvas transform box frames (R5 #10:
  /// "레이어 그림의 바운드에 걸리는게 알기쉬울거같기도하고? 그렇게하자").
  /// Null while the row shows nothing there, or the cel is blank.
  ///
  /// Kept for the surface INSTANCE, and that is not an optimisation but
  /// the condition of calling it at all: the scan reads every tile of the
  /// cel, and the box is framed from `build`. `BitmapSurface` is immutable
  /// with structural tile sharing, so identity is an exact key — a changed
  /// cel is always a new instance. The selection layer's own box learned
  /// this the hard way (`bitmap_surface_geometry.dart`'s note).
  ({int left, int top, int rightExclusive, int bottomExclusive})?
  layerContentBoundsAt(Layer layer, int frameIndex) {
    final frame = resolveExposedFrameAt(layer, frameIndex);
    return switch ((_project.activeCutOrNull, frame)) {
      (final cut?, final frame?) => celContentBounds(cut, layer.id, frame.id),
      _ => null,
    };
  }

  /// [layerContentBoundsAt] of [cut]'s cel [cel] of [row] — what a merge
  /// reads of every cut it reaches to see a picture cut at the wall
  /// (I-78-Q19).
  ({int left, int top, int rightExclusive, int bottomExclusive})?
  celContentBounds(Cut cut, LayerId row, FrameId cel) {
    // The LAYER's picture — its texts with it: the box this frames moves
    // the whole row, and a text is part of what the row shows (유저
    // 2026-10-06: 「셀의 그림이랑 정확히 동일」). ⚠️The transform TOOL's own box
    // frames the drawing alone — it never takes a text (「변형도구로 잡히지도
    // 아무 영향도 없음」) — and does not ask here.
    //
    // Of a cel of several layers it is the box round every one that shows.
    final boxes = [
      for (final number in celLayersShown(celLayersOf(cut, row, cel)))
        if (celSurfaceIn(cut, row, PictureId.at(cel, number))
            case final drawn?)
          ?_inkBoxOf(celSurfaceWithTextsLaid(drawn)),
    ];
    return boxes.isEmpty
        ? null
        : boxes.reduce(
            (a, b) => (
              left: math.min(a.left, b.left),
              top: math.min(a.top, b.top),
              rightExclusive: math.max(a.rightExclusive, b.rightExclusive),
              bottomExclusive: math.max(a.bottomExclusive, b.bottomExclusive),
            ),
          );
  }

  static ({int left, int top, int rightExclusive, int bottomExclusive})?
  _inkBoxOf(BitmapSurface surface) =>
      (_inkBoxes[surface] ??= (box: bitmapSurfaceContentBounds(surface))).box;

  static final Expando<
    ({({int left, int top, int rightExclusive, int bottomExclusive})? box})
  >
  _inkBoxes = Expando('ink boxes of the pictures');

  // --- Playback render cache stack (all non-notifying; see plan R2-R4) -----

  late final LayerFrameImageCache layerFrameImageCache = LayerFrameImageCache(
    frameStore: brushFrameStore,
  );

  /// Every frame's one picture a screen shows a run from — keyed by what it
  /// shows ([FramePictureKey]), so an edit asks for another picture and
  /// none needs telling ([FramePictures]).
  late final EngineFramePictureStore<FramePictureKey> framePictureStore =
      EngineFramePictureStore(
        tools: () => appEngineFrameTools,
        openAlready: () => appEngineFrameToolsOpen,
      );

  /// A5 — the trailing edge of an edit burst, so the warming queue
  /// restarts ONCE per burst instead of once per dab commit. Only the
  /// RESTART is deferred: the cache invalidations and the yield signal
  /// stay synchronous, because a stale composite must be unservable the
  /// instant the stroke lands. The window costs nothing in production —
  /// warming cannot start until [PlaybackPrerenderScheduler.idleDelay]
  /// of quiet anyway, so any window under that only merges restarts it
  /// never delays.
  Timer? _warmDebounce;

  static final Duration _warmDebounceWindow =
      underFlutterTest
      // Tests: next-turn, mirroring the scheduler's zero idleDelay — a
      // pending 200ms timer at teardown trips the binding's timer
      // invariant before the session's tearDown dispose runs. Zero still
      // debounces: a synchronous burst re-arms one timer and fires once.
      ? Duration.zero
      : const Duration(milliseconds: 200);

  void _onBrushFrameInvalidated(BrushFrameCacheInvalidation invalidation) {
    // Warming yields to the edit and then re-renders the dirty frames.
    _onEditActivity();
    _warmDebounce?.cancel();
    _warmDebounce = Timer(_warmDebounceWindow, () {
      _warmDebounce = null;
      // ⚠️Mutating this guard away leaves every suite green (measured
      // 2026-09-07): [dispose] cancels the pending timer first, so no
      // route reaches here after teardown. Belt to that brace — kept
      // because the cancel and this check answer the same question from
      // two sides and the cheap one is here.
      if (_sessionDisposed()) {
        return;
      }
      _changes.warmActiveCut();
    });
  }

  /// Whether a history change starts the walk over ([framesMoved]) — the
  /// app's way, and a test's that asks. ⛔Off by itself under a test's clock:
  /// the quiet a walk waits for is nothing there
  /// ([PlaybackPrerenderScheduler.idleDelay]), so it would run ahead of the
  /// frame a change is on its way to — 28 tests at the last of their
  /// commands, a walk's turn still pending, and two pins of a picture that
  /// is moved found it laid anew.
  @visibleForTesting
  static bool walkFollowsHistory = !underFlutterTest;

  /// What the frames show moved: warming yields to the edit, what it was
  /// making goes with the walk it was made for ([FramePictureStore.lay]),
  /// and it starts over from the playhead once the command is done — a
  /// command's history comes before the session has stood up after it.
  ///
  /// 🗣️F-529 (유저 2026-11-01): 「어차피 화면 모든 프레임 바뀌니까 허용하고
  /// 굽던거 버리고 다시굽는게 맞지않을까」 — every change that goes through
  /// history, so the eye and the opacity too. 🔬S5_BA cut 353: told only of
  /// its cels, a walk at rest stayed at rest with the bar emptied (4 s
  /// watched, until a seek), and one on its way went on from where it stood
  /// with the 43 frames behind it stale, where the frame on screen was laid
  /// before it looked.
  ///
  /// ⛔Not [_warmDebounce]: commands do not come a dab at a time, and a timer
  /// left by the last command of a test outlives its turn.
  void framesMoved() {
    _onEditActivity();
    if (!walkFollowsHistory) {
      return;
    }
    scheduleMicrotask(() {
      if (!_sessionDisposed()) {
        _changes.warmActiveCut();
      }
    });
  }

  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
  /// 않고 새 장치를 열어 사본으로 되살린다」 — what a gone device took of the
  /// cels is recorded by each cel store as the app lets it go
  /// ([BrushFrameStore.recordWhatWentWithTheDevice]).
  late final StandsOnTheAppsEngine _onTheEngine = StandsOnTheAppsEngine(
    letGo: () {
      for (final store in celStores) {
        store.recordWhatWentWithTheDevice();
      }
    },
  );

  /// Listening starts with the session: a command that lands before this
  /// leaves a stale composite servable.
  void attach() {
    cacheInvalidationHub.addBrushFrameListener(_onBrushFrameInvalidated);
    _onTheEngine.start();
  }

  /// ⚠️The ORDER is the one the session's `dispose` used to spell: the
  /// listener comes off the hub and the pending restart is cancelled
  /// BEFORE the caches it would have refilled go down.
  void dispose() {
    _onTheEngine.stop();
    _warmDebounce?.cancel();
    cacheInvalidationHub.removeBrushFrameListener(_onBrushFrameInvalidated);
    layerFrameImageCache.dispose();
    framePictureStore.dispose();
  }
}
