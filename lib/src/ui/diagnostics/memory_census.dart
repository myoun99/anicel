import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:gpu_engine/gpu_engine.dart'
    show
        GpuFloods,
        GpuMask,
        GpuPluginMade,
        GpuReadout,
        GpuSheets,
        GpuStampPicture,
        GpuVideoMemory;

import '../../native/app_gpu_engine.dart';
import '../../native/engine_selection_masks.dart';
import '../../native/engine_strokes.dart';
import '../../native/engine_tile_ledger.dart';
import '../../native/native_scratch.dart';
import '../../native/qa_memory.dart';
import '../../native/screen_texture.dart';
import '../../services/brush_tip_stamp_cache.dart';
import '../../services/cut_piece_slot.dart';
import '../../services/last_stroke_slot.dart';
import '../brush/brush_stroke_preview_cache.dart';
import '../canvas/bitmap_tile_image_cache.dart';
import '../editor_session_manager.dart';
import '../playback/frame_picture_view.dart' show LiveCelScreen;
import '../text/word_bake.dart';
import '../timeline/timeline_grid_shapes.dart' show TimelineGridShapes;
import '../timeline/timeline_grid_tile_store.dart';
import '../widgets/static_raster.dart';
import '../widgets/still_raster.dart';

/// ONE line of the memory readout: what a thing is, in the user's words,
/// and what it costs right now.
@immutable
class MemoryCensusItem {
  const MemoryCensusItem({
    required this.id,
    required this.bytes,
    this.detail,
  }) : parts = const [];

  /// A row that is the sum of [parts] — its bytes their sum, so the two
  /// cannot disagree.
  MemoryCensusItem.ofParts({
    required this.id,
    required this.parts,
    this.detail,
  }) : bytes = parts.fold(0, (sum, part) => sum + part.bytes);

  /// Stable key for the label lookup — never shown raw.
  final String id;

  final int bytes;

  /// A second number the row shows inside the first (bytes that cannot be
  /// evicted while playback holds them). Null when the item has none — a
  /// row that has one says it at zero too.
  final int? detail;

  /// The holders the row adds up, each by name — the debug window shows
  /// them under the row (card one-debug-window-shows-everything: 「every
  /// sum shows its parts」); the memory tab shows the row alone, the shape
  /// the user chose. None where the row is one holder.
  final List<MemoryCensusPart> parts;
}

/// One holder of a [MemoryCensusItem.parts], named in the debug window's
/// own words (not translated — the window is the developer's).
typedef MemoryCensusPart = ({String name, int bytes});

/// 🚨★★★WHAT THE APP IS HOLDING, counted in ONE place.
///
/// 유저 2026-08-28: 「이 앱이 쓰는 메모리의 총합. 그리고 추가적으로 거기서
/// 어떤항목이 얼만큼 차지하는지도 보여주고」 — and, when asked whether the
/// OS number and ours are the same: 「os합이랑 우리가 쓰는 합이랑 다르다면
/// os합 보여주고 우리가쓰는 합 보여주고 그 합 안에서 항목 나눠서 보여줌」.
///
/// **They are different, and cannot be made the same.** [footprintBytes]
/// is the whole process as the OS counts it; [trackedBytes] is what this
/// app can enumerate. The gap is not a leak and not an error; it is
/// everything we did not write. So the panel shows both, and breaks items
/// out inside OURS, which is the branch 유저 chose.
///
/// 🆕유저 2026-09-10: 「같은수로 하고싶은데 다른 멀티플랫폼도 같아지는건가?」
/// — the big number is now the SAME number that OS's own task manager
/// puts next to the app, and it is that on every platform. See
/// [footprintBytes].
///
/// ⛔ONE CENSUS. Preferences ▸ System already prints a memory line, and the
/// new Memory tab prints more of the same numbers. Two counters would
/// disagree the first time either learned about a cache — which is exactly
/// how [SheetInkController]'s two copies drifted. Both read this.
///
/// ⛔THIS LIVES IN `ui/`, not `services/`, on purpose: it reads
/// [StaticRaster.censusBytes] and the playback caches, which are UI-layer
/// objects, and the dependency direction forbids `services` importing
/// `ui/`. Counting UI memory is a UI concern.
@immutable
class MemoryCensus {
  const MemoryCensus({
    required this.footprintBytes,
    required this.items,
    required this.gpuMemoryIsRam,
    required this.videoMemory,
    this.videoItems = const [],
    this.availableBytes,
    this.deviceBytes,
    this.mappings,
  });

  /// What the OS says this PROCESS is holding — the SAME number that OS's
  /// own task manager shows next to the app.
  ///
  /// 🎯ONE QUESTION ON EVERY PLATFORM: the bytes that belong to this
  /// process alone and come back when it exits. Windows private working
  /// set (작업 관리자 ▸ 메모리), Apple `phys_footprint` (활성 상태 보기 ▸
  /// 메모리, and the number jetsam reads), Linux/Android `Private_Clean +
  /// Private_Dirty`. ⚠️They are NOT comparable between systems — each is
  /// its own system's answer — and that is exactly the point: whatever the
  /// user is looking at, this matches it.
  ///
  /// ⛔NOT `ProcessInfo.currentRss` any more, and the note that used to
  /// stand here — "the native engine answers only on Apple" — is what
  /// changed: `qa_process_footprint_bytes` answers everywhere now.
  /// RSS is `WorkingSet64`, which counts pages SHARED with other
  /// processes: the DLLs and the mapped typefaces. Measured here
  /// 2026-09-10, idle release: 194.8MB RSS against 139.3MB private, and
  /// the 55.5MB gap is shared pages — not a leak, and not ours.
  ///
  /// ⚠️RSS remains the fallback, and only where the platform will not say —
  /// ↩️a run with no native engine at all, until the connection round moved
  /// the question into the engine that ships with the app.
  final int footprintBytes;

  /// Whose [footprintBytes] is, mapping by mapping, as the OS accounts it:
  /// the mappings that hold the most, each with its MiB, and how long the
  /// engine's read took (`QaMemory.mappings`) — null where the platform
  /// keeps no such account, and till the engine's first read lands.
  final String? mappings;

  /// How much more the OS will let this process take, where the platform
  /// says. Null where it will not — the number refuses to guess, and the
  /// device's free RAM is a different question.
  final int? availableBytes;

  /// The device's RAM, or null where the platform will not say — the
  /// memory tab's widest tier.
  final int? deviceBytes;

  /// The enumerable holdings, largest first.
  final List<MemoryCensusItem> items;

  /// Whether what the GPU holds for this process is part of
  /// [footprintBytes] ([texturesAreInTheRamFigure]): its pictures among the
  /// [items], and the memory tab one column — the RAM, the GPU's too.
  final bool gpuMemoryIsRam;

  /// The holdings in the GPU's own memory, largest first: the pictures
  /// [items] leaves out where [gpuMemoryIsRam] is false — the memory tab's
  /// VRAM column. None where the GPU shares the RAM.
  ///
  /// 🗣️유저 2026-11-16 (vram-in-use-shown-in-the-memory-tab-Q3): 「칸마다
  /// 내역」 — and still never in [footprintBytes] or [items] (F-226-Q1).
  final List<MemoryCensusItem> videoItems;

  /// What this process holds in the GPU's local memory, the budget the OS
  /// gives it there and all the adapter's own memory, where the OS says
  /// them (`GpuEngine.videoMemory`) — null where it says no use, or the app
  /// has opened no engine.
  ///
  /// 🗣️유저 2026-11-12 (vram-in-use-shown-in-the-memory-tab-Q1): 「RAM 과
  /// 따로, VRAM 한 줄 — 쓰는 양 / 예산」. ⛔BESIDE [footprintBytes], never
  /// added to it or to [items] (F-226-Q1).
  final ({int used, int? budget, int? total})? videoMemory;

  /// The sum of what we can account for. Always less than [footprintBytes].
  int get trackedBytes => _sum(items);

  /// The sum of [videoItems].
  int get videoTrackedBytes => _sum(videoItems);

  /// What of [videoMemory]'s use no row of [videoItems] names — the
  /// framework's own pictures, the driver's, the engine's work buffers —
  /// null where the OS says no use.
  int? get videoUntrackedBytes {
    final used = videoMemory?.used;
    if (used == null) {
      return null;
    }
    final rest = used - videoTrackedBytes;
    return rest < 0 ? 0 : rest;
  }

  static int _sum(List<MemoryCensusItem> items) {
    var total = 0;
    for (final item in items) {
      total += item.bytes;
    }
    return total;
  }

  /// Everything private to this process that is not one of our caches: the
  /// Dart heap, Skia's and the engine's allocations, the AOT snapshot's
  /// writable pages. Named rather than left as arithmetic, because a
  /// reader who sees only the gap assumes a leak.
  ///
  /// ⛔The BINARY and the TYPEFACES used to be listed here and no longer
  /// belong: [footprintBytes] counts private pages, and a mapped DLL or a
  /// mapped .ttf is neither private nor charged to us (measured here
  /// 2026-09-10: 293MB of images and 82MB of mapped files, none of it in
  /// the number the user reads).
  int get untrackedBytes {
    final rest = footprintBytes - trackedBytes;
    return rest < 0 ? 0 : rest;
  }
}

/// Whether what the GPU holds for this process — the pictures every
/// `ui.Image` row counts: tile pictures, layer images, playback frames,
/// panel rasters, viewer pages, thumbnails, the framework's image cache —
/// is part of the OS's number for its RAM ([MemoryCensus.footprintBytes]),
/// [gpu] being what the OS says of the app's engine's adapter
/// ([appGpuVideoMemory]).
///
/// 🗣️F-226-Q1 (유저 2026-09-30): 「애초에 gpu에 들어가는 메모리를 셀
/// 필요가 있나? … GPU에 들어가는 메모리는 계산에서 싹 빼고 RAM만
/// 집계」. So a texture row is counted only where it IS RAM: on Apple the
/// GPU shares the RAM and `phys_footprint` bills its pictures to the process
/// (the iPhone's tile pictures sat in the gap until they had a row,
/// C-ipad-crash); on Windows they live apart — measured on an RTX 4080,
/// 1,769MB private beside 859MB of dedicated GPU memory, the census adding
/// the pictures to RAM and reading 3,132MB 「known」 inside 1,737MB. ⚠️Android
/// and Linux are not measured: their number is private pages, which the
/// GPU driver's memory is billed apart from, so they go with a Windows
/// GPU of its own.
///
/// 🗣️census-counts-integrated-gpu-textures-as-ram-Q1 (유저 2026-11-07):
/// 「연결 라운드에서 — 엔진이 알려 주는 GPU 종류로 가른다」 — a Windows GPU
/// that shares the RAM keeps its pictures there, and the private working
/// set bills them: on the Surface Pro 11 (2026-11-15, a big cut, onion
/// skins on) the 4.3~6.4GB the census could not name was the GPU's
/// textures, rising with the OS's shared GPU memory while the dedicated
/// stayed 0.
///
/// ⛔The CEILINGS stay whatever this answers (`CacheBudgetLine`): a GPU's
/// memory runs out too, and the allowance still moves them.
///
/// 🗣️Where they are not RAM they are the memory tab's VRAM column
/// ([MemoryCensus.videoItems]; 유저 2026-11-16, vram-in-use-shown-in-the-
/// memory-tab-Q3) — Android's and Linux's too, whose OS says nothing of the
/// GPU's memory: the column stands with its OS figures 「—」 (Q4).
bool texturesAreInTheRamFigure(GpuVideoMemory? gpu) =>
    switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      TargetPlatform.windows => gpu?.integrated ?? false,
      TargetPlatform.android ||
      TargetPlatform.fuchsia ||
      TargetPlatform.linux => false,
    };

/// Takes the census. Cheap — every number below is a counter the holder
/// already maintains, so this is addition, not measurement.
///
/// 🚨EVERY OPEN PROJECT (I-7). The app is holding what all of its tabs hold,
/// so a project's rows are the SUM over [sessions] — the tab on screen and
/// the ones behind it — and what the app holds once for all of them (the
/// held stroke, the cut piece, the engine) is counted once. A census of the
/// tab on screen alone would put every other tab's drawings in
/// `untrackedBytes`, which the panel reads out as the engine's.
MemoryCensus collectMemoryCensus(Iterable<EditorSessionManager> sessions) {
  int sum(int Function(EditorSessionManager session) bytesOf) =>
      sessions.fold(0, (total, session) => total + bytesOf(session));
  final gpu = appGpuVideoMemory;
  final textures = texturesAreInTheRamFigure(gpu);
  final ram = <MemoryCensusItem>[
    MemoryCensusItem.ofParts(
      id: 'drawings',
      parts: [
        (
          name: 'hot cels',
          bytes: sum(
            (session) => session.renderCaches.brushFrameStore.hotBakedBytes,
          ),
        ),
        // ⛔NOT `coldBakedBytes` (2026-09-11): a cooled cel is written to
        // the run's 이사대기 room and only a file ref stays in memory —
        // those are bytes on DISK. Counted here, 「ours」 swelled and the
        // engine's share shrank by exactly as much.
        // 🚨LIFTED PIXELS COUNT, and were missing until 2026-09-10. A
        // move or a transform holds the pixels it picked up — up to a
        // whole canvas — in the SAME store, and the readout said
        // nothing about them: mid-transform the panel showed less
        // memory than the app was holding, and the difference read as
        // engine overhead.
        //
        // ⛔Folded into `drawings` rather than given a row: it is the
        // same store holding the same user's artwork, it is zero the
        // moment the tool lets go, and a row of its own would need a
        // fifth string in five languages to say "usually nothing".
        (
          name: 'lifted pixels',
          bytes: sum(
            (session) =>
                session.renderCaches.brushFrameStore.reclaimableViewBytes,
          ),
        ),
        (name: 'held beside', bytes: _heldBesideTheStoresBytes(sessions)),
        (name: 'records', bytes: _recordsHoldBytes(sessions)),
      ],
    ),
    MemoryCensusItem(
      id: 'sheetInk',
      bytes: sum(
        (session) =>
            // Resident only, like the drawings row above.
            session.renderCaches.sheetInkStores.fold(
              0,
              (sum, store) => sum + store.hotBakedBytes,
            ),
      ),
    ),
    MemoryCensusItem.ofParts(
      id: 'undo',
      parts: [
        (
          name: 'history',
          bytes: sum((session) => session.historyManager.retainedBytes),
        ),
        // 확정's held stroke (confirm-button): a past edit kept to be laid
          // down again, which is what this row counts. Folded in rather than
          // given a row, for the reason `drawings` gives above. The app's,
        // so once ([CutPieceSlot.allPieceBytes]).
        (name: 'held stroke', bytes: LastStrokeSlot.allStrokeBytes),
      ],
    ),
    MemoryCensusItem.ofParts(
      id: 'brushTips',
      parts: [
        (name: 'tips', bytes: BrushTipStampCache.instance.residentBytes),
        // The cut tool's HELD piece is the stamp's tip (유저: 「잘라내기 할
          // 때마다 가지고 있는 찍기 팁 교체야」), so it rides this row — the
          // app's one slot, counted once. 🆕I-14: a cut from the media
        // viewer holds its source at full size.
        (name: 'cut piece', bytes: CutPieceSlot.allPieceBytes),
      ],
    ),
    // 🚨THE DRAWING ENGINE'S OWN MEMORY, which is nobody's picture: the
    // grow-only scratch sized by the largest call so far. Resident, and
    // read as engine overhead until C-ipad-crash (2026-09-11).
    // ↩️A row of tile blocks parked for reuse stood before it till
    // 2026-11-21 (`enginePool` — 유저 on cel-originals Q7: 「타일풀은
    // 아예 없애는걸로 가자」): a freed block waits nowhere now
    // (`TileBlocks`).
    MemoryCensusItem(id: 'engineScratch', bytes: NativeScratch.liveBytes),
    // 🚨WHAT THE GPU HOLDS IN THE RAM, where its own memory is apart: the
    // non-local segments' use (`GpuEngine.videoMemory`) — the buffers the
    // CPU writes the GPU's work into and reads it back from. The OS bills
    // it to the process's RAM: on the RTX 4080 (2026-11-16) 512MB of upload
    // buffers written moved the non-local use and the private working set
    // by 512MB each, and 512MB of textures moved the local use alone.
    // 🗣️관제 2026-11-07 (census-counts-integrated-gpu-textures-as-ram): ONE
    // LAW, 「그림이 지금 어느 메모리에 있나」 — the GPU's memory in the RAM is
    // RAM, a GPU that shares it and one whose memory ran over alike. ⚠️What
    // the OS moves out past the budget (F-569: dedicated 4.9 → 2.4GB, the
    // working set 1.3 → 3.8GB) is not measured to land in this use.
    if (!textures)
      MemoryCensusItem(id: 'gpuInSystem', bytes: gpu?.inSystem ?? 0),
    // A movie kept as a reference, decoded where it is shown. Its pictures
    // live in the cel store and are paid from the drawings' hot budget —
    // but they are not the user's artwork, so not that row: a take warmed
    // for playback would read as drawings grown by hundreds of megabytes.
    MemoryCensusItem(
      id: 'moviePictures',
      bytes: sum(
        (session) => session.renderCaches.brushFrameStore.movieCelBytes,
      ),
    ),
    // The movies open for reading — their decoders' own buffers, as the
    // allowance's movie line counts them (`MovieCelHydrator.openBytes`:
    // measured for a full-HD movie, by its size past it). Counted, not read
    // from the decoder, which tells no one; without the row they were the
    // rest's, and the line a ceiling nobody could see (유저 12-10,
    // a-session-opens-at-most-eight-movies-Q2 = 1).
    MemoryCensusItem(
      id: 'movieDecoders',
      bytes: sum((session) => session.movieCels.openBytes),
    ),
  ];
  // THE PICTURES — what the GPU holds for the app: the RAM's rows where its
  // memory is the RAM's ([texturesAreInTheRamFigure]), the VRAM's where it
  // is apart (🗣️유저 2026-11-16, vram-in-use-shown-in-the-memory-tab-Q3:
  // 「칸마다 내역」).
  final cels = EngineTileLedger.appPoolParts;
  final pictures = <MemoryCensusItem>[
    // The frames' pictures every screen shows (one-picture-per-frame),
    // the ones on screen in its detail — and the pictures of the nodes
    // they are drawn of, held for a stroke's patches and a walk's next frame.
    // And what the engine keeps made for the next one: its pictures lie
    // in slots of a pool's pages, and the slots a picture let go stay
    // on the GPU till the pages are given back
    // (engine-pictures-keep-to-pool-pages) — the app's, so once.
    // And a cel drawn on live on a screen of its own — a sheet's ink
    // window's (`LiveCelScreen`) —, which no store keeps: the app's, so
    // once.
    // And the tiles pictures hold that none of them weighs: pictures made
    // of the same hold one tile, weighed by the one that made it (F-610,
    // 유저 2026-11-18 「같은 타일은 한 벌만」), and by none once that one is
    // let go — the engine's count, so once.
    MemoryCensusItem.ofParts(
      id: 'framePictures',
      parts: [
        (
          name: 'frames made',
          bytes: sum(
            (session) => session.renderCaches.framePictureStore.madeBytes,
          ),
        ),
        (
          name: 'playback held',
          bytes: sum((session) => session.playbackRig.framePictures.heldBytes),
        ),
        (name: 'idle slots', bytes: EnginePictures.idlePictureBytes),
        (name: 'unowned tiles', bytes: EnginePictures.unownedPictureBytes),
        (name: 'live cel screen', bytes: LiveCelScreen.keptBytes),
      ],
      detail: sum(
        (session) => session.renderCaches.framePictureStore.pinnedBytes,
      ),
    ),
    // 🚨THE CANVAS'S OWN PICTURES, which a phone keeps as GPU textures:
    // every decoded tile, alive as long as its tile is — the picture on
    // screen and, through the tiles it keeps, the undo history's. The
    // share had no row and read as engine overhead (C-ipad-crash,
    // 2026-09-11). A picture a screen draws reduced carries its mip chain,
    // a third more, and is counted with it (`pictureBytesOf`). ↩️From 4c
    // (2026-09-16) the row also held the LEVEL TILES — the same pictures
    // halved for a zoomed-out screen — until one-picture-per-frame ②-5b-2.
    // The engine's slots of the same tiles ride it (screen-on-the-engine
    // c4): its pool's pages, each whole, and the page it made ahead of the
    // store that needs it (2026-11-15) — what the pictures become, under
    // the same line. So do the masks a canvas verb keeps there — a
    // selection's, which its clip holds (2026-11-14), a held fill's — and
    // the bit planes a selection is folded in, kept for the next fold. So
    // does what a plug-in's step made, kept on the cel it ran over
    // (관제 2026-11-11, (2) ⓒ): its tiles are the pool's since 2026-11-15
    // (a-plugin-step-goes-through-the-cpu-and-back) — ↩️a row of its own
    // till then, `pluginSteps`, a picture in the app's memory. And what a
    // lens blur's step made, held on the engine as it made it — twice a
    // tile's bytes a pixel where it is unrounded (🗣️lens-blur-sends-every-
    // band-in-one-submit-Q2 a, 유저 2026-12-18: 「메모리 2배」) — the
    // engine's count, so once.
    MemoryCensusItem.ofParts(
      id: 'tileImages',
      parts: [
        (name: 'bitmap tiles', bytes: BitmapTileImageCache.liveImageBytes),
        (name: 'cel pages', bytes: cels.pages),
        (name: 'folded pages', bytes: cels.folded),
        (name: 'page made ahead', bytes: cels.ahead),
        (name: 'strokes', bytes: EngineStrokes.idleStrokeBytes),
        (name: 'blurs', bytes: EngineStrokes.blurBytes),
        (name: 'stamps', bytes: GpuStampPicture.liveBytes),
        (name: 'masks', bytes: GpuMask.liveBytes),
        (name: 'selection planes', bytes: EngineSelectionMasks.keptPlaneBytes),
        // 🔬A read's buffer and a fill's pictures, each one press's or one
        // read's — counted by the engine and read by nothing here till the
        // debug window's list of what nothing showed (관제 2026-11-24,
        // one-debug-window-shows-everything): they lay in the rest.
        (name: 'readouts', bytes: GpuReadout.liveBytes),
        (name: 'fills', bytes: GpuFloods.liveBytes),
        (name: 'steps held', bytes: GpuPluginMade.liveBytes),
      ],
    ),
    // 🚨THE ONE HOLDER THAT IS NOT OURS AT ALL. Flutter's own image cache
    // is allowed 100 MiB and 1000 entries by default and nothing in this
    // app ever set either — so the readout could not say whether it held
    // nothing or a tenth of a gigabyte. It answers now, and
    // [AnicelBinding] gives it a ceiling that suits an app which decodes
    // its own pixels.
    //
    // ⚠️A source scan cannot find this one: the ratchet reads `lib/`, and
    // this counter lives in the framework. It is here because someone
    // looked, which is the argument for looking.
    MemoryCensusItem(
      id: 'imageCache',
      bytes: PaintingBinding.instance.imageCache.currentSizeBytes,
    ),
    MemoryCensusItem.ofParts(
      id: 'panelRasters',
      parts: [
        (name: 'panel rasters', bytes: StaticRaster.censusBytes),
        // A dock region's still image (2026-09-25) is the same kind of
          // holding: a panel region kept as a raster while nothing changes.
          //
          // ↩️So was a layer stack view's display buffer, PUSHED here from
          // its widget State (2026-09-10) — the whole chain a derived
          // buffer pinned, not one image: counting one until 2026-09-12
          // left the canvases it missed in 「엔진·폰트·프레임워크」 as 10GB
          // nothing would own. Nothing keeps one since a frame became one
        // picture (one-picture-per-frame ②-5a, 2026-10-25).
        (name: 'still rasters', bytes: StillRaster.censusBytes),
      ],
    ),
    // Pushed by the mounted viewers rather than read off a holder the
    // session owns — see [RenderCaches.viewerRasterBytesByViewer].
    MemoryCensusItem(
      id: 'viewerPages',
      bytes: sum((session) => session.renderCaches.viewerRasterBytes),
    ),
    // Pushed by the workspace, whose State owns the store — see
    // [RenderCaches.storyboardThumbnailBytes].
    MemoryCensusItem(
      id: 'storyboardThumbnails',
      bytes: sum((session) => session.renderCaches.storyboardThumbnailBytes),
    ),
    // Pushed by the workspace too — see [RenderCaches.sheetImageBytes].
    MemoryCensusItem(
      id: 'sheetImages',
      bytes: sum((session) => session.renderCaches.sheetImageBytes),
    ),
    // 🚨THE PICTURES A SCREEN BAKES ONCE AND DRAWS FROM AFTER, the app's
    // and so counted once: a word narrowed under the legible size, a
    // preset's stroke in the brush list, a span of a timeline row — each
    // store bounded by how many, up to 512, 512 and 768 of them. They read
    // as engine overhead until 2026-10-17 (card
    // census-misses-bake-once-images): no field of theirs had the shape the
    // census ratchet looked for. ↩️And the plates of the letters a picture
    // holds — a cel number's, a name tag's — while the app rastered them
    // (cel-number-letters-drawn-as-vectors, 2026-11-07), until the engine's
    // letters made them, in its tiles (the-flutter-fx-chain-is-a-second-chain).
    MemoryCensusItem(id: 'textImages', bytes: BakedWords.instance.imageBytes),
    MemoryCensusItem(
      id: 'strokePreviews',
      bytes: BrushStrokePreviewCache.instance.sampleBytes,
    ),
    MemoryCensusItem.ofParts(
      id: 'timelineTiles',
      parts: [
        (
          name: 'grid tiles',
          bytes: TimelineGridTileStore.instance.tileImageBytes,
        ),
        // What the frame grids show those tiles through, a texture a
          // grid (`TimelineGridScreenHost`, 관제 2026-11-09 08:07 E①). Folded
          // in for the reason `drawings` gives above; the canvas's own
        // view, when it takes one, is no timeline's and needs a row.
        (name: 'screen textures', bytes: ScreenTexture.liveBytes),
        // And what they are drawn from, kept between their frames: the
        // composite of what each shows, at its world's pixels.
        (name: 'screen sheets', bytes: GpuSheets.liveBytes),
        // And what the batch that draws them keeps between frames: the
        // words' atlas, the planes, the waves' unders — and the records
        // its lays put on the screens.
        (name: 'grid batch', bytes: AppGpuGridBatch.keptGridBytes),
        // And the pictures of what a frame draws itself of them, kept to be
        // laid again — a grip's, a cold span's stand-in.
        (name: 'drawn shapes', bytes: TimelineGridShapes.keptShapeBytes),
      ],
    ),
  ];
  int largestFirst(MemoryCensusItem a, MemoryCensusItem b) =>
      b.bytes.compareTo(a.bytes);

  return MemoryCensus(
    // ⛔The PLATFORM's own answer, not the Dart VM's RSS — see
    // [MemoryCensus.footprintBytes] for why they differ and which one the
    // user is looking at. `ProcessInfo.currentRss` stands in only where the
    // platform will not say.
    footprintBytes: QaMemory.processFootprintOrRssBytes,
    availableBytes: QaMemory.availableMemoryBytes,
    deviceBytes: QaMemory.physicalMemoryBytes,
    mappings: QaMemory.mappings,
    items: [...ram, if (textures) ...pictures]..sort(largestFirst),
    videoItems: textures ? const [] : (pictures..sort(largestFirst)),
    gpuMemoryIsRam: textures,
    videoMemory: switch (gpu?.used) {
      final used? => (used: used, budget: gpu?.budget, total: gpu?.total),
      null => null,
    },
  );
}

/// The pictures the app's clipboard holds ON ITS OWN — the tiles of its
/// copies that no open project's store holds hot — for the drawings row.
///
/// 🔎clipboard-held-pictures-uncounted (2026-09-26): a copy holds its cels'
/// pictures BY VALUE (F-161; a layer copy since I-7), and while its source
/// stands untouched it shares every tile with it — structural sharing, so
/// counting the copy whole would bill one picture twice. Drawn over or cut
/// away, the source lets go and the copy alone keeps those tiles; they fell
/// to `untrackedBytes`, which the panel reads out as the engine's.
///
/// ⚠️A tile ONCE, however many holders reach it: the app's one clipboard
/// is every session's, and both of its boards may hold one picture. Folded
/// into `drawings`, the lifted pixels' reason: the same user's artwork, and
/// a row of its own would be a string in five languages for what is
/// usually nothing.
///
/// 🚨AND THE CELS THE FRAMES MADE AHEAD LOOK AT (card
/// `one-cut-of-fnk02-holds-nine-gigabytes`, 저장 11-15 19:25: 「그 동안의
/// 무게를 누가 세는가」): a look thaws a cel beside the store and holds it for
/// the frames being made (`FramePictures.celsLookedAtAhead`) — a few
/// frames' cels while a cut's pictures fill, none once the walk rests. Not
/// counted, the drawings row fell as those cels stopped standing hot and the
/// process held this much more than every row said. The same tiles, the
/// same rule: one a store holds hot is that store's. ↩️Since 2026-12-03
/// (D′, card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-
/// file) a look's thaw stored on the engine is its shell, the blocks given
/// back: the tile pool weighs it, and its tiles hold no byte here. What
/// this counts of a look is what the engine had no room for.
int _heldBesideTheStoresBytes(Iterable<EditorSessionManager> sessions) {
  final hot = Set<Object>.identity();
  for (final session in sessions) {
    session.renderCaches.brushFrameStore.addHotTilesTo(hot);
  }
  final counted = Set<Object>.identity();
  var bytes = 0;
  for (final session in sessions) {
    // What 픽셀 복사's pieces (I-55) hold beside their cels' tiles, which
    // are weighed with the other boards' pictures below.
    if (counted.add(session.appClipboard)) {
      bytes += session.appClipboard.pixels.heldBytes;
    }
    for (final picture in [
      ...session.appClipboard.heldPictures,
      ...session.playbackRig.framePictures.celsLookedAtAhead,
    ]) {
      for (final tile in picture.tiles.values) {
        if (!hot.contains(tile) && counted.add(tile)) {
          bytes += tile.ownBytes;
        }
      }
    }
  }
  return bytes;
}

/// What the records of the landings whose tiles the engine alone holds
/// keep here, to make them again should its device go
/// ([EngineTileLedger.recordsHold]): a stamp's picture, a stroke's dabs, a
/// vector layer's strokes as the file stores them.
///
/// 🗣️유저 2026-12-01 (F-627): 「RAM에 남는 그림 항목? 아직 뭐가 있는지
/// 확인하고」 — and they were on no row: 🗣️유저 2026-11-21 had a record
/// stand for those tiles in place of their copies (cel-originals-are-held-
/// twice-in-ram-and-on-the-gpu-Q4), and what it holds fell to
/// `untrackedBytes`. Folded into `drawings`, the lifted pixels' reason.
///
/// ⚠️A picture another row counts is that row's, however many records lay
/// it: the held stroke's, the cut piece, 픽셀 복사's board.
int _recordsHoldBytes(Iterable<EditorSessionManager> sessions) {
  final ledger = EngineTileLedger.opened;
  if (ledger == null) {
    return 0;
  }
  final counted = Set<Object>.identity()
    ..addAll(LastStrokeSlot.allStamps)
    ..addAll(CutPieceSlot.allPieces);
  for (final session in sessions) {
    counted.addAll([
      for (final piece in {...?session.appClipboard.pixels.clip?.pieces})
        piece.image,
    ]);
  }
  return ledger.recordsHold(counted);
}
