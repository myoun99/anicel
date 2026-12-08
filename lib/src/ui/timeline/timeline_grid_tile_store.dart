import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../../core/keyed_notices.dart';
import '../../core/once_a_microtask.dart';
import '../../core/press_aftermath.dart';
import '../../models/frame.dart' show InbetweenMark;
import '../../models/layer.dart';
import '../../models/layer_cells_agreement.dart';
import '../../models/layer_id.dart';
import '../../models/rgba_image_bytes.dart';
import '../../native/app_gpu_engine.dart';
import '../../native/engine_faces.dart';
import '../../native/engine_wave_peaks.dart';
import '../layout/device_grid.dart';
import '../text/word_bake.dart';
import '../text/word_condensation.dart';
import '../quiet_turns.dart';
import 'axis_turn.dart' show endAlong, offsetAlong, sizeAlong, startAlong;
import 'head_ring.dart' show HeadRingOps;
import 'inbetween_mark_painter.dart' show InbetweenMarkOps;
import 'timeline_frame_window.dart';
import 'timeline_grid_shapes.dart' show timelineTileBoxOnTheGrid;
import '../text/laid_out_glyph.dart';
import 'timeline_grid_tile_ops.dart';
import 'timeline_grid_tile_picture.dart';
import 'timeline_tile_raster_source.dart';
import 'timeline_exposure_comma_drag_handle.dart'
    show blockEdgeGripRightAngle, writeBlockEdgeGrip;
import '../../core/bake_once_lru.dart';
import '../../core/lru.dart';
import '../../services/playback/let_go_wanted_latest.dart';

/// The drawing rows' SUBSTRATE tile store (UI-R18 O7 T2, R18-T).
///
/// A row's cells — its paper and the frame lines on it
/// ([TimelineTileRasterSource.substrateIn]), plus the ink over them —
/// are drawn ONCE per (row, span, look) on the app's GPU engine
/// ([GpuGridBatch]) into a picture that stays there
/// ([TimelineGridTilePicture]); the row painter then lays one per span on
/// its grid's screen (`TimelineGridScreenSlot.laying`) instead of 2-3 canvas
/// calls per cell.
///
/// ⚠️ The ink is IN the tile. The emitter writes the substrate and then
/// the foreground — the in-between marks inline, glyph text through the
/// batch's A8 atlas (T3), a ghost's aside (F-446) — into one op stream, and
/// `_paint` skips its Dart foreground pass for any span a tile covers. This
/// doc used to say the opposite ("foreground ink stays the painter's Dart
/// pass on top"),
/// which was true of the tile's first shape and has misled at least one
/// reader into costing a text-layering round wrongly; the
/// stale-while-revalidate note below is the honest description, naming the
/// two technologies it chooses between as "baked A8 glyphs ↔ TextPainter".
///
/// The classic Dart pass is the FALLBACK, for spans with no usable tile.
///
/// Contracts:
/// - Tiles are TRANSPARENT (drawn over clear), so a tile laid
///   composites pixel-true over any panel background.
/// - The tile grid rides the SHARED window policy
///   ([timelineFrameWindowSpanFor]): tile i covers cells
///   [i*span, (i+1)*span) — scrolling reuses tiles bucket by bucket.
/// - Keys carry the full LOOK identity (layer object identity — layers
///   are immutable, an edit is a new instance — extents, the paper's
///   ground, the block-frame-lines switch and the fps, scheme, DPR): any
///   mismatch re-rasters, so edits invalidate exactly like `shouldRepaint`.
/// - NO open engine ([appGpuEngineOpen] — not yet, or never: a test that
///   opens none) = the store stands down entirely ([tileFor] returns null
///   and requests nothing): rows keep the classic Dart paint.
/// - The engine LET GO, its device gone ([letTheGoneAppGpuEngineGo],
///   🗣️gpu-canonical-store-Q11) = every tile goes with it ([clear]) and is
///   drawn again on the next: a device lays nothing of another's.
class TimelineGridTileStore {
  // For as long as the store is: the app's lifetime.
  TimelineGridTileStore._() {
    StandsOnTheAppsEngine(letGo: clear).start();
    AppGpuGridBatch.picturesLost.addListener(_letTheLostGo);
  }

  static final TimelineGridTileStore instance = TimelineGridTileStore._();

  /// Bumped when a tile lands, whichever row it is — in the paint that
  /// bakes it or off-frame — a count for tests to wait on. ⛔No painter
  /// listens to it: a row repaints on ITS OWN landings ([noticesFor]).
  ///
  /// 🚨I-22 ③: every row painter used to merge this into its repaint, so ONE
  /// landing repainted EVERY row — and a row with cold spans repaints the
  /// classic way. A zoom past the stale tiles' reach leaves every visible
  /// span cold at once (~480 at 0.8px/frame over 24 rows), so the ~50
  /// frames after it each repainted all 24 rows by hand (p50 84ms, debug).
  @visibleForTesting
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// The rows shown now, each with the listeners of the painters that show
  /// it: they come as those painters are attached and go as they are
  /// detached ([noticesFor]), so a row nothing shows is not here — nor who
  /// last asked for it ([_askedBy]).
  late final KeyedNotices<String> _shown = KeyedNotices(
    unheard: _askedBy.remove,
  );

  /// Whether [row] is shown now and [painter] paints the live state — the
  /// only rows the store asks anything for of its own accord: a warm-up,
  /// or a request its queue once turned away.
  bool _showsLive(String row, TimelineTileRasterSource painter) =>
      _shown.isHeard(row) && _answersLive(painter);

  /// Whether [painter]'s resolvers still describe its rows: always, for a
  /// source that follows no live cut; for one that does, while its world
  /// is the live one ([_liveGeneration]).
  bool _answersLive(TimelineTileRasterSource painter) =>
      !painter.followsTheLiveCut ||
      painter.substrateGeneration == _liveGeneration;

  /// The rows the queue turned a request of away, each with the latest one
  /// it turned away — see [_revisitStarved].
  final LinkedHashMap<String, _TileRequest> _starved =
      LinkedHashMap<String, _TileRequest>();

  /// How many tiles it comes back to keeping ([_letGoWantedLatest]): dozens
  /// of rows × the whole scroll neighborhood before it lets any go. A tile
  /// is a span wide ([timelineFrameWindowSpanFor]): 🔬S5 cut 352 (68 rows ×
  /// 36 frames) at 1.5 held 267 (the timeline) · 426 (the X-sheet) tiles of
  /// ~100 KB after a lap at 512px — at 96px it was past this, 804 · 811
  /// tiles of 28 KB (11-07).
  ///
  /// 🗣️a-live-dock-frame-costs-a-whole-draw-Q6 (유저 2026-11-07, a: 「512 로
  /// 넓히고 타일은 장수 상한 그대로」): a count, not bytes. ↩️A byte cap at
  /// what the 96px tiles held at most (~23 MB at 1.5) keeps ~220 tiles of
  /// 512px — fewer than the X-sheet's lap took, so it would bake again while
  /// playing. The cost: up to ~82 MB at 1.5 · ~146 MB at 2 on a huge cut.
  static const int capacity = 768;

  /// How many tiles it comes back to keeping: [capacity] — lowered by a test
  /// that lands a few past it, where 769 would be as many real rasters.
  /// ⚠️TEST ONLY.
  @visibleForTesting
  int debugCapacity = capacity;

  /// The tiles, each with when it was last asked for — bounded by how
  /// many ([debugCapacity]), let go by the order a playhead's caches let go
  /// by ([_letGoWantedLatest]), and weighed for [tileImageBytes].
  ///
  /// 🚨A RUN READS THESE TILES IN ITS OWN ORDER, so they are let go by it
  /// (card playback-draws-frames-the-film-did-not-change-in, 2026-10-24).
  /// They were an `Lru`, whose own doc turns away a cache a playhead reads:
  /// a loop shows every page again, and the page used longest ago is the
  /// next one it shows. 🔬A cut whose lap held 793 tiles over these 768
  /// (13 rows × 61 spans, the user's project, Windows profile): of 431 and
  /// 508 shown landings two runs had, 309 and 182 were tiles let go and
  /// asked for again — and every shown span left cold kept the next pages'
  /// warm-up from starting ([_startWarming]).
  final Map<String, _Kept> _entries = <String, _Kept>{};

  /// [_entries] by row, each row's by the frame its spans start on — what
  /// [_standInFor] walks over a span's frames. Kept beside [_entries] where
  /// a tile is kept and where it is let go, and nowhere else.
  final Map<String, SplayTreeMap<int, _Kept>> _keptByRow =
      <String, SplayTreeMap<int, _Kept>>{};

  /// What [_entries]' pictures weigh together.
  int _heldBytes = 0;

  /// One tick each time a tile is asked for — the recency that orders
  /// tiles wanted alike.
  int _clock = 0;

  /// What the tiles' pictures weigh resident, for the memory census.
  int get tileImageBytes => _heldBytes;

  /// The spans asked for and not rastered yet, the latest ask last — past
  /// 32 the oldest ask is turned away into [_starved]. The order a bounded
  /// cache lets go by, and so the one that keeps it.
  late final Lru<String, _TileRequest> _pending = Lru(
    limit: () => 32,
    letGo: (_, turnedAway) => _starved[turnedAway.row] = turnedAway,
  );

  /// 🗣️THE SPANS A ZOOM LEFT STRETCHED WAIT FOR IT TO STOP (유저 2026-10-30,
  /// zoom-step-lays-out-five-times-the-07-25-count-Q1: 「줌이 멈출 때까지
  /// 늘린 옛 타일만 보여 준다」): shown, each its old tile scaled, and rastered
  /// at the new cell extent once the zoom has stood still for
  /// [zoomSettles] — once, however many steps it took within the
  /// band a tile stretches across ([_standInFor]); a step past it rasters
  /// then, as before.
  ///
  /// ↩️Each step queued every shown span at its own extent, and the drain
  /// rastered them in the frames after it: 🔬~145 tiles a step on S5_BA's
  /// cut 352 (64 rows, profile, 10-30), ~41ms of UI thread a step, so a
  /// held zoom key stuttered — and the next step threw them away.
  /// 🔬Held key, steps 33ms apart (3 rounds of 4 in · 8 out · 4 in, same
  /// cut, 10-30): tiles landed 5,085 → 3,178, frames past 33ms 37 → 28,
  /// p99 84 → 53ms; on a loaded machine 2,190 → 1,436, p99 509 → 198ms.
  final LinkedHashMap<String, _TileRequest> _stretched =
      LinkedHashMap<String, _TileRequest>();

  /// The rows a zoom is under way in, each with the cell extent its latest
  /// stretched span was asked at — a row's own, as the timeline's and the
  /// storyboard's run along one axis at two zooms.
  final Map<String, double> _zooming = <String, double>{};

  /// Whether a zoom is under way in any row: what it stretched waits for it
  /// to stop ([zoomSettles]) — and a grid's screen shows its frame up
  /// stretched, laying nothing, till then (`TimelineGridScreenHost`).
  bool get zoomUnderWay => _zooming.isNotEmpty;

  /// What ends the zoom [zoomSettles] after its latest step.
  Timer? _zoomStops;

  /// The cell extent each row last stood still at. A stretched span asked
  /// for at it is no step of a zoom — a row asking again after the zoom
  /// stopped, before its tile landed — and is queued as any other.
  final Map<String, double> _stoodAt = <String, double>{};

  /// How long a zoom stands still before what it stretched is rastered —
  /// the user's example, 「예: 0.15초」.
  static const Duration zoomSettles = Duration(milliseconds: 150);

  /// How the stop is timed, [zoomSettles] after the zoom's latest step:
  /// [Timer.new], or a timer a test fires by hand. ⚠️TEST ONLY.
  ///
  /// ↩️A test stretched the wait instead (`debugZoomSettles`, two seconds
  /// or an hour) and stepped on a real clock, 0.2–1 s short of the stop — a
  /// margin a loaded machine could outlast (타임라인/콘티 리뷰 2026-11-09 C).
  @visibleForTesting
  Timer Function(Duration, void Function()) debugZoomTimer = Timer.new;

  /// The latest painter each row's paint asked through, with the device
  /// pixel ratio it asked at — whom a warm-up asks for its next page
  /// ([warmTheNextPage]).
  final Map<String, ({TimelineTileRasterSource painter, double ratio})>
  _askedBy = <String, ({TimelineTileRasterSource painter, double ratio})>{};

  /// The next pages' spans, rastered while no shown span waits — at most as
  /// many a warm-up as the run asked for ([warmTheNextPage]).
  final LinkedHashMap<String, _TileRequest> _warming =
      LinkedHashMap<String, _TileRequest>();

  /// The spans past the edges of the rows' windows ([warmAhead]): rastered
  /// as the next pages' are, but every one of them, by whichever warm-up
  /// runs.
  ///
  /// ⛔Not in [_warming]: a run asks for its pages a few spans each frame
  /// it changes its film frame in, and nothing asks at rest — a paint's
  /// spans there, held to that count, waited for a run that never came.
  final LinkedHashMap<String, _TileRequest> _ahead =
      LinkedHashMap<String, _TileRequest>();

  /// The keys a warm-up has in flight, and of those the ones a paint asked
  /// for meanwhile — whose landing tells the row, as a shown one's does.
  final Set<String> _warmInFlight = <String>{};
  final Set<String> _askedWhileWarm = <String>{};

  /// The keys a drain has taken off the queue and not landed yet.
  final Set<String> _inFlight = <String>{};

  /// The keys of [_inFlight] a paint baked meanwhile ([_landNow]) — from an
  /// ask newer than the drain's, so the drain's raster lands nothing.
  final Set<String> _overtaken = <String>{};

  /// Bumped by [clear]: what a drain begun before it was doing reaches
  /// nothing after it — its key is free at once, it counts as no drain,
  /// and its pixels land nowhere.
  ///
  /// 🚨A widget test's clock is fake, so a raster that awaits a real upload
  /// never lands in it: without the fence its key stayed in [_inFlight]
  /// into every later test of the file, and nothing there could ask for it
  /// again (found by `layer_timeline_grid_test`, where the order the tiles
  /// were baked in changed with it).
  int _epoch = 0;

  /// The drains running: from the moment one takes a request off the queue
  /// until its upload lands (or is discarded). With [_pending] this is the
  /// store's whole notion of "busy".
  ///
  /// ⚠️A COUNT, not a flag: a request made while a drain is suspended in a
  /// raster schedules another drain beside it, and the first to finish used
  /// to clear the flag while the other still had a raster in flight — idle
  /// by this word, busy in fact.
  int _drainsRunning = 0;

  /// Whether anything is queued or in flight. ⚠️TEST ONLY — the quiescence
  /// signal for tests that wait on tiles: waiting for SILENCE (no landing
  /// for N ms) misreads a slow drain on a loaded machine as a finished one,
  /// which is how `timeline_viewport_resize_test` went red in bulk runs and
  /// green alone (2026-09-03). Idle is the store's word, not a timer's.
  @visibleForTesting
  bool get debugBusy =>
      _drainsRunning > 0 ||
      _pending.isNotEmpty ||
      _warmAsked.asked ||
      _stretched.isNotEmpty;

  /// How many rows [_keptByRow] holds tiles of — not one whose every tile
  /// was let go. ⚠️TEST ONLY.
  @visibleForTesting
  int get debugRowsKept => _keptByRow.length;

  /// The substrate generation the LIVE paints carry — the newest
  /// [TimelineTileRasterSource.substrateGeneration] a [tileFor] call has
  /// seen of a source that follows the live cut
  /// ([TimelineTileRasterSource.followsTheLiveCut]). Paints only happen for
  /// the live state, so the last generation such a paint carried IS the
  /// live one; no host wiring, no setter to race.
  ///
  /// 🚨#29 프레임 블록 회색 깜빡임: a request captures the painter, but the
  /// painter's resolvers answer FROM THE LIVE SESSION at drain time
  /// (`celHasContentForLayer` reads `activeCutOrNull`). The drain is
  /// serial, up to 32 deep, with real async hops between rasters — so a
  /// cut switch mid-queue made every remaining request bake the OLD
  /// cut's rows against the NEW cut's answers: a miss, painted grey,
  /// stored, and served again later as a perfectly valid hit. A drained
  /// request whose generation is no longer live is DEAD, not stale —
  /// rastering it would consult resolvers that no longer describe its
  /// rows.
  String _liveGeneration = '';

  /// Lets go of every tile — a project closing (F-505: its tiles keep its
  /// session through the resolvers they were baked against), the engine
  /// they were drawn on let go, and tests.
  void clear() {
    for (final kept in _entries.values) {
      kept.entry.picture.letGo();
    }
    _entries.clear();
    _keptByRow.clear();
    _heldBytes = 0;
    _pending.clear();
    _starved.clear();
    _inFlight.clear();
    _overtaken.clear();
    _warming.clear();
    _ahead.clear();
    _warmInFlight.clear();
    _askedWhileWarm.clear();
    _warmSpan.micros = 0;
    _drainsRunning = 0;
    _stretched.clear();
    _zooming.clear();
    _stoodAt.clear();
    _epoch += 1;
  }

  /// What a painter of the row of [layerId] along [axis], in the world
  /// [substrateGeneration], listens to for its tiles: a landing of one of
  /// THAT row's tiles, never another row's.
  Listenable noticesFor({
    required String substrateGeneration,
    required LayerId layerId,
    required Axis axis,
  }) => _shown.of(_rowKey(substrateGeneration, layerId, axis));

  static String _rowKey(String generation, LayerId layerId, Axis axis) =>
      '$generation|${layerId.value}:${axis.index}';

  /// The substrate tile for [painter]'s span starting at [spanStartIndex]:
  /// the one it holds where that shows the span, one baked in this call
  /// where the span's look or content moved or nothing stands in for it —
  /// or a stand-in while a word it sets is waited for ([_glyphNow]), scaled
  /// while a zoom is under way and until its raster lands, and null where
  /// nothing stands in and the engine cannot answer this frame (the
  /// classic paint covers it). What is not baked here is scheduled off the
  /// paint phase — what a zoom stretched, once it stops.
  TimelineGridTilePicture? tileFor({
    required TimelineTileRasterSource painter,
    required int spanStartIndex,
    required int spanEndIndexExclusive,
    required double devicePixelRatio,
  }) {
    if (appGpuEngineOpen.value == null) {
      return null;
    }
    if (painter.followsTheLiveCut) {
      _liveGeneration = painter.substrateGeneration;
    }
    // 🚨The generation is IN the key, not only compared later: the key is
    // deliberately the layer's ID (an edited layer is a NEW instance that
    // must find its old tile and show it stale while re-rastering), and
    // the same ID legitimately exists in other cuts — old files written
    // before PR #1070 even carry duplicate ids across cuts. Without the
    // generation, cut B's row was served cut A's pixels whenever the
    // geometry happened to match, which after a mid-drain poisoning is
    // exactly how a grey block went from "flicker" to "stays".
    final row = _rowKey(
      painter.substrateGeneration,
      painter.layer.id,
      painter.axis,
    );
    final asked = _TileRequest(
      row: row,
      painter: painter,
      spanStartIndex: spanStartIndex,
      spanEndIndexExclusive: spanEndIndexExclusive,
      devicePixelRatio: devicePixelRatio,
    );
    final key = asked.key;
    _askedBy[row] = (painter: painter, ratio: devicePixelRatio);
    // What a moved span is told by is what it bakes: its substrate and its
    // ink, each read once. ↩️The bake read both again (🔬the ink 48–57µs a
    // span, the substrate 39–72µs, debug, asked outside a paint — 11-15;
    // inside a paint's one pass, which reads each cell once anyway, the two
    // reads were within the noise between runs).
    final read = _SpanRead(this, asked);
    final entry = _touched(key);
    if (entry != null && entry.showsNow(read)) {
      return entry.picture;
    }
    // 🚨F-314 (유저 2026-10-08: 「코마 바꿀때 +나 N이나 코마텍스트 이런 위젯이랑
    // 블록이랑 위치 어긋나는 프레임 1프레임정도 … 1프레임도 위치 안어긋나게」):
    // A SPAN WHOSE LOOK OR CONTENT MOVED IS BAKED IN THE PAINT THAT ASKS.
    // The row's chrome follows an edit in the frame it lands in, so a tile
    // that came a frame later showed the block a step behind its own grips:
    // 🔬every one of a drag's steps did (8 of 8 — comma, +, a move, a move
    // to another row; Surface, 10-25), each tile ~0.3ms of ops and ~70µs of
    // raster through the door's picture (`pictureOf`, the C raster's before
    // grid-on-the-engine ⑤), ~1.5 tiles a step.
    // 🗣️a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-Q1 (유저
    // 2026-11-14 「(다) 차가운 구간도 이 프레임에 엔진으로」): A SPAN NOTHING
    // STANDS IN FOR IS BAKED THERE TOO, not painted on a canvas beside the
    // tiles. 🔬Q2 (라), 11-15: the 136 spans of a cut shaped as S5_BA's 352
    // baked in one frame at 1.4–2.1× the canvas pass's recording (debug) —
    // 15× while each tile took a trip and a submit of its own.
    // 🗣️Q3 · Q4 (유저 2026-11-15 「(다) 글자도 엔진이 그 자리에서 굽는다」): A WORD
    // NEVER SEEN BEFORE IS BAKED THERE AS WELL, by the engine
    // ([_bakedOnEngine]). ↩️It was the one wait left: Flutter rastered it and
    // the bake read it back, which a paint cannot wait for. What is waited
    // for now is the engine's faces, read once a process, and a word that is
    // not the engine's to set ([bakeWordOnEngine]).
    final stale = entry != null && entry.hasTheGeometryOf(asked) ? entry : null;
    final standIn = stale == null ? _standInFor(asked) : null;
    if (standIn == null) {
      final baked = _landNow(read);
      if (baked != null) {
        return baked;
      }
    }
    // Cold or stale: schedule ONE raster per key (the newest look wins —
    // a stale in-flight request re-checks at drain time). The queue is
    // CAPPED (UI-R20 #4): a scrollbar teleport requests dozens of spans
    // per frame and most are passed before their raster would land —
    // dropping the OLDEST keeps the drain working on what is actually
    // on screen now. A row it turns away is not forgotten, though
    // ([_revisitStarved]).
    //
    // 🚨A tile being rastered is NOT asked for again ([_inFlight]): a row
    // repaints on each of its landings, and every repaint asked afresh for
    // the tiles still in flight — each ask a second raster, each landing
    // another repaint. Measured in the pin: 900 rasters of 19 tiles, 450
    // drains beside each other. Its landing repaints the row, which asks
    // then if the look moved meanwhile.
    // A span a warm-up still holds becomes a shown one's to raster first; one
    // a warm-up has in flight tells this row when it lands. One a zoom under
    // way stretched waits for it to stop ([_stretched]).
    if (!_inFlight.contains(key)) {
      _warming.remove(key);
      _ahead.remove(key);
      if (standIn != null && _stoodAt[row] != painter.frameCellExtent) {
        _waitForTheZoom(key, asked);
      } else {
        _enqueue(key, asked);
      }
    } else if (_warmInFlight.contains(key)) {
      _askedWhileWarm.add(key);
    }
    // Stale-while-revalidate (UI-R20 #6, widened for R26 #27): WHATEVER
    // went stale — a look flip or a content edit (a new layer instance) —
    // keep showing the stale tile while the fresh raster lands, as long as
    // the GEOMETRY still matches (a mis-sized tile would stretch).
    // Dropping to the classic pass instead swaps text rendering
    // technologies for a frame (baked A8 glyphs ↔ TextPainter), which
    // reads as every glyph momentarily thinning/thickening.
    //
    // R9 #16: this used to fire on EVERY host rebuild, because the
    // resolver closures are method tear-offs and [_TileEntry.matches]
    // compared them with `identical` — which is false for two tear-offs of
    // the same method. That is fixed at the comparison, so the stale path
    // now runs only when something genuinely changed, and it stays as the
    // graceful landing for those cases. The drain rasters the NEWEST look
    // within a frame or two, so content lags one beat at most.
    // ↩️F-314: that beat was the frame the user saw the block part from its
    // grips in — the span is baked above now, and the stale tile stands in
    // only while a word it sets is waited for ([_glyphNow]).
    // ⛔Both stale arms demand the GENERATION even though the key already
    // carries it: stale-while-revalidate exists precisely for "same row,
    // new instance", and without this term it is also "same id, other
    // cut" — the alias that turned a mid-drain grey from a flicker into
    // a resident.
    if (stale != null) {
      PressAftermath.heard(PressHeard.stale);
      return stale.picture;
    }
    return switch (standIn) {
      [final only]
          when only.spanStartIndex == spanStartIndex &&
              only.entry.spanEndIndexExclusive == spanEndIndexExclusive =>
        _shownStandingIn(only.entry.picture),
      _ => null,
    };
  }

  /// [picture], another span's, shown standing in for the one asked —
  /// heard after a press ([PressAftermath]).
  static TimelineGridTilePicture _shownStandingIn(
    TimelineGridTilePicture picture,
  ) {
    PressAftermath.heard(PressHeard.standIn);
    return picture;
  }

  /// The tiles [painter]'s row keeps over its span's frames, edge to edge,
  /// which stand in for the span, scaled, while it is rastered
  /// ([_standInFor]) — each with the frames it holds — or null where they
  /// leave a frame of it bare. Asks for nothing: what [tileFor] answered
  /// null for, the paint lays from these — heard after a press
  /// ([PressAftermath]).
  List<TileStandIn>? standInFor({
    required TimelineTileRasterSource painter,
    required int spanStartIndex,
    required int spanEndIndexExclusive,
    required double devicePixelRatio,
  }) {
    final parts = _standInFor(
      _TileRequest(
        row: _rowKey(painter.substrateGeneration, painter.layer.id, painter.axis),
        painter: painter,
        spanStartIndex: spanStartIndex,
        spanEndIndexExclusive: spanEndIndexExclusive,
        devicePixelRatio: devicePixelRatio,
      ),
    );
    if (parts == null) {
      return null;
    }
    PressAftermath.heard(PressHeard.standIn);
    return [
      for (final kept in parts)
        (
          picture: kept.entry.picture,
          spanStartIndex: kept.spanStartIndex,
          spanEndIndexExclusive: kept.entry.spanEndIndexExclusive,
        ),
    ];
  }

  /// The tile [painter]'s row keeps for the span from [spanStartIndex] to
  /// [spanEndIndexExclusive], where it shows that span as it is now — what
  /// the row lays where a turn will stand it, laid ahead
  /// (`TimelineGridScreenHost.layTheNextPageAhead`) — or null: none kept,
  /// or one of another look. Bakes nothing and asks for nothing.
  TimelineGridTilePicture? keptTileFor({
    required TimelineTileRasterSource painter,
    required int spanStartIndex,
    required int spanEndIndexExclusive,
    required double devicePixelRatio,
  }) {
    if (appGpuEngineOpen.value == null) {
      return null;
    }
    final asked = _TileRequest(
      row: _rowKey(painter.substrateGeneration, painter.layer.id, painter.axis),
      painter: painter,
      spanStartIndex: spanStartIndex,
      spanEndIndexExclusive: spanEndIndexExclusive,
      devicePixelRatio: devicePixelRatio,
    );
    final entry = _entries[asked.key]?.entry;
    return entry != null && entry.showsNow(_SpanRead(this, asked))
        ? entry.picture
        : null;
  }

  /// What may stand in for [asked], scaled: the tiles its row keeps over
  /// its frames, edge to edge, each baked as [asked] but for the cell
  /// extent, which a zoom moved by no more than twice — null where they
  /// leave a frame of it bare.
  ///
  /// R27 #10: a ZOOM step changes the geometry of every visible tile at
  /// once, and dropping all of them to the classic Dart pass is what
  /// made zooming crawl. A tile holds the SAME frames either way and
  /// the painter draws it into a `dst` rect built from the CURRENT
  /// geometry — so the stale raster simply scales, the way every pro
  /// timeline shows a stretched last frame while the real one renders.
  /// Bounded so an extreme jump (a 10× slider throw) still takes the
  /// crisp path rather than showing mush.
  ///
  /// ↩️2026-11-08: THE TILES OVER ITS FRAMES, not the one at its key. A
  /// span is 512 px of cells ([timelineFrameWindowMinSpanPx]), so under
  /// cells narrower than 128 px every step cuts the row into other spans
  /// than it kept, and the one tile asked for by the span's own start and
  /// end was never there: 🔬on S5's cut 352 the steps went crisp at once
  /// and the old picture was not seen (검증/서피스 11-08 02:04, card
  /// zoom-step-lays-out-five-times-the-07-25-count) — and 24 px to 20 px
  /// laid neither of the two tiles kept
  /// (`a_zoom_bakes_its_tiles_once_it_stops_test`).
  List<_Kept>? _standInFor(_TileRequest asked) {
    final kept = _keptByRow[asked.row];
    if (kept == null) {
      return null;
    }
    final parts = <_Kept>[];
    var frame = asked.spanStartIndex;
    while (frame < asked.spanEndIndexExclusive) {
      final from = kept.lastKeyBefore(frame + 1);
      final part = from == null ? null : kept[from]!;
      if (part == null ||
          part.entry.spanEndIndexExclusive <= frame ||
          !_stretchesTo(part.entry, asked)) {
        return null;
      }
      parts.add(part);
      frame = part.entry.spanEndIndexExclusive;
    }
    return parts;
  }

  /// Whether [entry] was baked as [asked] is asked but for the cell extent,
  /// which moved by no more than twice.
  static bool _stretchesTo(_TileEntry entry, _TileRequest asked) {
    final painter = asked.painter;
    return entry.substrateGeneration == painter.substrateGeneration &&
        entry.devicePixelRatio == asked.devicePixelRatio &&
        entry.crossAxisExtent == painter.crossAxisExtent &&
        standsStretched(entry.frameCellExtent, painter.frameCellExtent);
  }

  /// Holds [asked] — a span the zoom stretched — until the zoom stops; a
  /// step at a new extent of its row puts the stop off again.
  void _waitForTheZoom(String key, _TileRequest asked) {
    _pending.take(key);
    _stretched[key] = asked;
    final extent = asked.painter.frameCellExtent;
    if (_zooming[asked.row] == extent) {
      return;
    }
    _zooming[asked.row] = extent;
    _zoomStops?.cancel();
    _zoomStops = debugZoomTimer(zoomSettles, _zoomStopped);
  }

  /// The zoom stood still: each row it ran in stands at the extent its
  /// paint last asked at — a step back to a tile's own extent asks a tile
  /// it shows — and what it stretched is rastered there. What a step asked
  /// at another extent is let go, a raster for nothing: of the stretched,
  /// and of the spans past the windows' edges ([warmAhead]).
  /// ⛔Not of the next pages' ([_warming]): a run's warm-up is playback's
  /// to order (card playback-draws-frames-the-film-did-not-change-in,
  /// 브러시/렌더링 10-24), and this card did not take it up.
  void _zoomStopped() {
    for (final MapEntry(key: row, value: extent) in _zooming.entries) {
      _stoodAt[row] = _askedBy[row]?.painter.frameCellExtent ?? extent;
    }
    bool passed(_TileRequest request) =>
        _zooming.containsKey(request.row) &&
        request.painter.frameCellExtent != _stoodAt[request.row];
    _ahead.removeWhere((_, request) => passed(request));
    final waited = [..._stretched.entries];
    _stretched.clear();
    for (final MapEntry(:key, value: request) in waited) {
      if (!passed(request)) {
        _enqueue(key, request);
      }
    }
    _zooming.clear();
    _startWarming();
  }

  /// Bakes [asked]'s span in this call and keeps it — the picture the paint
  /// asking draws — or null while a word it sets is waited for ([_glyphNow]).
  /// What was asked for it before is answered by it, and a raster of it in
  /// flight lands nothing ([_overtaken]). It bakes what the ask [read].
  TimelineGridTilePicture? _landNow(_SpanRead read) {
    final rastered = _rasterNow(read);
    if (rastered == null) {
      return null;
    }
    final asked = read.request;
    final key = asked.key;
    _pending.take(key);
    _warming.remove(key);
    _ahead.remove(key);
    if (_inFlight.contains(key)) {
      _overtaken.add(key);
    }
    _keep(key, asked, _entryOf(asked, rastered));
    revision.value += 1;
    return rastered.picture;
  }

  /// The tile at [key], made the newest in the cache: a span asked for —
  /// shown, or warmed to be — is one about to be shown.
  _TileEntry? _touched(String key) {
    final kept = _entries[key];
    if (kept == null) {
      return null;
    }
    kept.lastUsed = ++_clock;
    return kept.entry;
  }

  /// Keeps [landed] at [key] for [request], disposing the tile it replaces,
  /// and lets go of the ones wanted latest while more than [debugCapacity]
  /// are kept — the one that landed, the newest, only where it is wanted
  /// after every other.
  void _keep(String key, _TileRequest request, _TileEntry landed) {
    final replaced = _entries.remove(key);
    if (replaced != null) {
      _heldBytes -= replaced.bytes;
      replaced.entry.picture.letGo();
    }
    final kept = _Kept(
      landed,
      row: request.row,
      spanStartIndex: request.spanStartIndex,
      lastUsed: ++_clock,
    );
    _entries[key] = kept;
    final row = _keptByRow.putIfAbsent(request.row, SplayTreeMap.new);
    row[request.spanStartIndex] = kept;
    _heldBytes += kept.bytes;
    _letGoWantedLatest();
  }

  /// Lets go of tiles, the one wanted latest first, until [debugCapacity]
  /// are kept: by [letGoWantedLatest], the one order playback's caches let
  /// go by — the least recently asked for first among tiles wanted alike,
  /// as an `Lru` would, which is every tile wherever nothing plays.
  ///
  /// 🚨ASKED ONCE A SIXTEENTH PAST [debugCapacity], NOT AT EVERY LANDING
  /// (I-22): the order weighs and sorts every tile kept, to let one go, and
  /// a strip scrolled past what is kept lands a dozen tiles a notch. ↩️Asked
  /// at each, a landing took the frame's turn: at 24px a frame in debug, 24
  /// rows, a frame began 18.5 ms late at the median and 52.8 at p95 (0.8 and
  /// 4.3 now), and a wheel's 40 notches drew 35 frames, not 55. ⛔Past it and
  /// not short of it: a lap that just outgrew [capacity] keeps every tile it
  /// shows (the 793 of the doc on [_entries]).
  void _letGoWantedLatest() {
    if (_entries.length <= debugCapacity + debugCapacity ~/ 16) {
      return;
    }
    final shownBy = <String, _RowShows>{};
    letGoWantedLatest<MapEntry<String, _Kept>>(
      entries: [..._entries.entries],
      heldBytes: _entries.length,
      maxBytes: debugCapacity,
      wantedAt: (entry) => _wantedAt(entry.value, shownBy),
      lastUsed: (entry) => entry.value.lastUsed,
      bytesOf: (_) => 1,
      letGo: _forget,
    );
  }

  /// Lets go of the tiles whose pictures a flush drew nothing into
  /// ([AppGpuGridBatch.picturesLost]): a row that laid one paints again
  /// (`_GridScreen._picturesLost`), and bakes it anew.
  ///
  /// 🚨A TILE DRAWN WRONG IS NEVER KEPT AS BAKED (브러시/렌더링 2026-12-08
  /// 19:02 ⓒ): the batch's trips wait for no turn of the engine's thread
  /// (card a-grid-screen-present-blocks-the-ui-thread), and a flush that
  /// fails is told after its tiles are kept — kept, a tile drawn wrong is
  /// handed again, and stands in for its neighbours, till it is baked
  /// again for another reason.
  void _letTheLostGo() {
    final lost = [
      for (final kept in _entries.entries)
        if (kept.value.entry.picture.picture.isLost) kept,
    ];
    lost.forEach(_forget);
  }

  /// Lets go of [kept], as its row holds it too.
  void _forget(MapEntry<String, _Kept> kept) {
    _entries.remove(kept.key);
    final row = _keptByRow[kept.value.row];
    row?.remove(kept.value.spanStartIndex);
    if (row != null && row.isEmpty) {
      _keptByRow.remove(kept.value.row);
    }
    _heldBytes -= kept.value.bytes;
    kept.value.entry.picture.letGo();
  }

  /// How many steps on [kept] is next shown: none while a row on screen
  /// shows its span ([TimelineTileRasterSource.tileSpans]), as many as the
  /// playing run takes to show the span's first frame
  /// ([TimelineTileRasterSource.stepsUntilShown]) — and null, wanted by no
  /// step, for a tile of a row nothing shows, or wherever nothing plays.
  /// [shownBy] holds each row's answers for one letting go.
  int? _wantedAt(_Kept kept, Map<String, _RowShows> shownBy) {
    final asked = _shown.isHeard(kept.row) ? _askedBy[kept.row] : null;
    if (asked == null) {
      return null;
    }
    final (:shown, :stepsUntilShown) = shownBy.putIfAbsent(
      kept.row,
      () => (
        shown: asked.painter.tileSpans.shown,
        stepsUntilShown: asked.painter.stepsUntilShown,
      ),
    );
    final start = kept.spanStartIndex;
    final end = kept.entry.spanEndIndexExclusive;
    for (final (from, to) in shown) {
      if (start < to && from < end) {
        return 0;
      }
    }
    return stepsUntilShown?.call(start);
  }

  void _enqueue(String key, _TileRequest request) {
    _pending.keep(key, request);
    _drainAsked.ask();
  }

  /// Off the paint phase; microtasks run before the next frame, so a tile
  /// can land within a frame or two.
  late final _drainAsked = OnceAMicrotask(() => unawaited(_drain()));

  /// How far a stale tile may be stretched before the classic pass is the
  /// better answer — a picture drawn at the cell extent [from] stands
  /// stretched at [to]: a tile here, and a grid's screen's frame up
  /// (`TimelineGridScreenHost`), by this one band.
  static bool standsStretched(double from, double to) {
    if (from <= 0 || to <= 0) {
      return false;
    }
    final ratio = to / from;
    return ratio >= 0.5 && ratio <= 2.0;
  }

  Future<void> _drain() async {
    final engine = appGpuEngineOpen.value;
    if (engine == null) {
      _pending.clear();
      return;
    }
    final epoch = _epoch;
    _drainsRunning += 1;
    try {
      while (_pending.isNotEmpty) {
        final request = _pending.take(_pending.keys.first)!;
        if (!await _rasterAndLand(engine, request, epoch, warm: false)) {
          return;
        }
      }
      _revisitStarved();
    } finally {
      if (epoch == _epoch) {
        _drainsRunning -= 1;
        // What is on the screen is rastered; what is past it goes on. The
        // next pages wait for the run to ask again.
        _startWarming();
      }
    }
  }

  /// Rasters [request] and lands its tile — false when a [clear] fenced the
  /// drain off while it was in flight.
  ///
  /// A shown span's landing tells its row, which repaints with it. A warm
  /// one's tells nobody — the row does not show the span yet, and a repaint
  /// of a row for a tile it does not show is a frame drawn for nothing —
  /// unless a paint asked for it while it was in flight ([_askedWhileWarm]).
  Future<bool> _rasterAndLand(
    GpuEngine engine,
    _TileRequest request,
    int epoch, {
    required bool warm,
  }) async {
    final key = request.key;
    // A dead-generation request is discarded, not rastered: its painter's
    // resolvers answer from the live session, which no longer describes its
    // rows. ⛔This check and the resolver reads are one synchronous block —
    // `_raster` emits the substrate and collects the glyph cells before its
    // first await — so nothing can change the session between the check and
    // the answers it guards.
    if (!_answersLive(request.painter)) {
      return true;
    }
    _inFlight.add(key);
    if (warm) {
      _warmInFlight.add(key);
    }
    final _Rastered? rastered;
    try {
      rastered = await _raster(engine, request, epoch);
    } finally {
      if (epoch == _epoch) {
        _inFlight.remove(key);
        _warmInFlight.remove(key);
      }
    }
    if (epoch != _epoch) {
      rastered?.picture.letGo();
      return false;
    }
    if (_overtaken.remove(key)) {
      _askedWhileWarm.remove(key);
      rastered?.picture.letGo();
      return true;
    }
    if (rastered == null) {
      return true;
    }
    _keep(key, request, _entryOf(request, rastered));
    revision.value += 1;
    if (!warm || _askedWhileWarm.remove(key)) {
      // A row whose tile lands asks again for itself when it repaints —
      // coming back to it could only find an older painter.
      _starved.remove(request.row);
      _shown.notice([request.row]);
    }
    return true;
  }

  /// The tile [rastered] makes of [request]: the look its painter states,
  /// and what the raster read.
  static _TileEntry _entryOf(_TileRequest request, _Rastered rastered) {
    final painter = request.painter;
    final emitted = rastered.emitted;
    return _TileEntry(
      substrateGeneration: painter.substrateGeneration,
      layer: painter.layer,
      coverageIdentity: painter.coverageIdentity,
      frameCellExtent: painter.frameCellExtent,
      crossAxisExtent: painter.crossAxisExtent,
      colorScheme: painter.colorScheme,
      exposureStateForLayer: painter.exposureStateForLayer,
      celForLayer: painter.celForLayer,
      celHasContentForLayer: painter.celHasContentForLayer,
      // ⛔The revision the RASTER sampled, never a live read. `_raster`
      // suspends between its content reads and this landing (the glyph A8
      // bake, the ImmutableBuffer upload are real awaits), so a crossing
      // that bumps the revision inside that window would give pixels of
      // revision N a stamp of N+1 — and `showsNow` trusts the NUMBER, so
      // the poisoned tile was served as fresh forever (the LRU survives cut
      // trips and the 'projectId:cutId' string is reproduced exactly on
      // return; only the NEXT bump healed it).
      celContentRevision: emitted.celContentRevision,
      substrate: emitted.substrate,
      baseTextStyle: painter.baseTextStyle,
      spanEndIndexExclusive: request.spanEndIndexExclusive,
      devicePixelRatio: request.devicePixelRatio,
      paperGround: painter.paperGround,
      blockFrameLines: painter.blockFrameLines,
      blockPictures: painter.blockPictures,
      unnamedMark: painter.unnamedMark,
      framesPerSecond: painter.framesPerSecond,
      shown: painter.shown,
      picture: rastered.picture,
      ink: emitted.ink,
      waves: emitted.waves,
      gripOps: emitted.gripOps,
    );
  }

  /// 🚨A RUN'S NEXT PAGE IS BAKED WHILE IT PLAYS THE PAGE BEFORE (유저
  /// 2026-10-11: 「144hz든 몇이든 확실하게 근본/구조적으로 해결하도록」).
  ///
  /// A page turn used to bring every row's next spans under the window at
  /// once, cold: 🔬40-odd tiles and their words rastered, baked and
  /// uploaded in the frames right after the turn (profile, 144Hz, a cut of
  /// 132 frames, first loop) — the raster thread held 20–35ms, the UI
  /// thread long enough that the clock's next look came a refresh late, and
  /// a film frame shown seven refreshes long beside one five long at every
  /// turn. Asked for here instead, a few spans at a time, after each frame a
  /// clock's look changed what it shows — and rastered, baked and uploaded
  /// only in the quiet between that frame's raster and the next held one
  /// ([QuietTurns]): a first attempt that began them straight after the
  /// frame had their uploads running beside its raster, which they slowed
  /// past its vblank.
  ///
  /// [tiles] at most a call, and none while any raster is under way: the
  /// surfaces that turn their pages in one frame start one warm-up between
  /// them, and what is on the screen is rastered first ([tileFor] takes a
  /// span over from here), and what is past it next ([warmAhead]).
  ///
  /// Where the turn stands an axis is asked of its owner once a call, and
  /// every row it lays cuts its spans from that one answer
  /// ([TimelineTileRasterSource.nextPage]) — the run's end it reads is the
  /// cut's drawn length, worked out again at each asking.
  void warmTheNextPage({int tiles = 6}) {
    if (appGpuEngineOpen.value == null) {
      return;
    }
    final pages = <TimelineNextPage? Function(), TimelineNextPage?>{};
    for (final MapEntry(key: row, value: (:painter, :ratio))
        in _askedBy.entries) {
      final ask = painter.nextPage;
      if (ask == null || !_showsLive(row, painter)) {
        continue;
      }
      final page = pages.putIfAbsent(ask, ask);
      if (page == null) {
        continue;
      }
      for (final (start, end) in painter.tileSpansOfThePage(page)) {
        _warm(
          _warming,
          _TileRequest(
            row: row,
            painter: painter,
            spanStartIndex: start,
            spanEndIndexExclusive: end,
            devicePixelRatio: ratio,
          ),
        );
      }
    }
    _startWarming(pageTiles: tiles);
  }

  /// The span past either edge of [painter]'s window, asked for so a
  /// scroll — or a page turn — finds it warm: rastered as the next page is
  /// ([warmTheNextPage]), once no shown span waits and in the quiet between
  /// held frames, and its landing repaints nothing. Every such span is
  /// rastered by the next warm-up that runs, a run's or not ([_ahead]).
  ///
  /// ↩️It was asked for as a shown span ([tileFor]): rastered at once,
  /// beside whatever frame was under way, and its landing repainted a row
  /// that does not show it. 🔬A playing timeline's turn brings every row
  /// one such span — the first of the page after the new one — so every
  /// row repainted a few frames after every turn, and the dock's still
  /// region read each row as moving and was taken again when they stopped
  /// (10-12, cut 302 at 144Hz: about two images a page).
  void warmAhead({
    required TimelineTileRasterSource painter,
    required int spanStartIndex,
    required int spanEndIndexExclusive,
    required double devicePixelRatio,
  }) {
    if (appGpuEngineOpen.value == null) {
      return;
    }
    _warm(
      _ahead,
      _TileRequest(
        row: _rowKey(
          painter.substrateGeneration,
          painter.layer.id,
          painter.axis,
        ),
        painter: painter,
        spanStartIndex: spanStartIndex,
        spanEndIndexExclusive: spanEndIndexExclusive,
        devicePixelRatio: devicePixelRatio,
      ),
    );
    if (_ahead.isNotEmpty) {
      _warmAsked.ask();
    }
  }

  /// Off the paint phase, as a shown span's drain is ([_enqueue]).
  late final _warmAsked = OnceAMicrotask(_startWarming);

  /// Queues [request] in [queue] unless a tile shows its span already or
  /// it is on its way. One the next page's warm-up holds moves to [_ahead]
  /// when a paint asks for it there.
  void _warm(
    LinkedHashMap<String, _TileRequest> queue,
    _TileRequest request,
  ) {
    final key = request.key;
    if (_inFlight.contains(key) ||
        _pending.containsKey(key) ||
        _stretched.containsKey(key) ||
        _ahead.containsKey(key) ||
        queue.containsKey(key)) {
      return;
    }
    final entry = _touched(key);
    if (entry != null && entry.showsNow(_SpanRead(this, request))) {
      return;
    }
    _warming.remove(key);
    queue[key] = request;
  }

  /// Starts a warm-up when no raster is under way and it has something to
  /// warm — what is on the screen is rastered first.
  void _startWarming({int pageTiles = 0}) {
    final engine = appGpuEngineOpen.value;
    if (engine != null &&
        _drainsRunning == 0 &&
        _warmQueue(pageTiles) != null) {
      unawaited(_drainWarm(engine, pageTiles));
    }
  }

  /// Where a warm-up takes its next span from: past the windows' edges
  /// while any is left there, then the next pages' while it has [pageTiles]
  /// of them left to take — and nowhere while a shown span waits, for its
  /// raster or for the zoom that stretched it to stop ([_stretched]).
  LinkedHashMap<String, _TileRequest>? _warmQueue(int pageTiles) {
    if (_pending.isNotEmpty || _stretched.isNotEmpty) {
      return null;
    }
    if (_ahead.isNotEmpty) {
      return _ahead;
    }
    return pageTiles > 0 && _warming.isNotEmpty ? _warming : null;
  }

  Future<void> _drainWarm(GpuEngine engine, int pageTiles) async {
    final epoch = _epoch;
    _drainsRunning += 1;
    var pagesLeft = pageTiles;
    try {
      while (_warmQueue(pagesLeft) != null) {
        // 🚨A WARM SPAN IS RASTERED, BAKED AND UPLOADED IN THE QUIET
        // BETWEEN TWO HELD FRAMES ([QuietTurns]): turned away — no room, or
        // a [clear] came while it waited — the warm-up goes on after the
        // next held frame, which asks again ([warmTheNextPage]). With
        // nothing held there is no quiet to keep, and a warm span is taken
        // in the same turn as the call that asked for it, as it always was.
        final turn = await quietTurns.inThisQuiet(
          _warmSpan,
          gone: () => epoch != _epoch,
        );
        if (turn == null) {
          return;
        }
        var landed = false;
        try {
          final queue = _warmQueue(pagesLeft);
          if (queue == null) {
            return;
          }
          if (identical(queue, _warming)) {
            pagesLeft -= 1;
          }
          final request = queue.remove(queue.keys.first)!;
          landed = await _rasterAndLand(engine, request, epoch, warm: true);
          if (!landed) {
            return;
          }
        } finally {
          // The next span is asked for once the GPU is done with this one:
          // turns are first come, first served, and a job that asked
          // meanwhile goes before it.
          await (landed ? turn.landed() : turn.gaveUp());
        }
      }
    } finally {
      if (epoch == _epoch) {
        _drainsRunning -= 1;
      }
    }
  }

  /// Where a warm-up takes its turns in the quiet between held frames.
  @visibleForTesting
  QuietTurns quietTurns = QuietTurns.instance;

  /// How long a warm span took from its raster to its landing, at the most
  /// of late — what one more has to fit in before the quiet ends.
  final QuietSpan _warmSpan = QuietSpan();

  /// Once the queue has run dry, asks again for the first row it turned
  /// away that is still shown — through the latest request it turned away,
  /// for the spans that row's painter shows NOW
  /// ([TimelineTileRasterSource.tileSpans]), not the ones it was showing.
  ///
  /// Every landing used to repaint every row, and those repaints asked again
  /// for whatever the cap had dropped. A landing repaints its own row now,
  /// and a row whose every request was turned away has none coming — so
  /// without this it kept the classic paint until something else repainted
  /// it (and then paid the classic pass again).
  ///
  /// One row at a time, and never by repainting it: a painter that is
  /// shown but not being painted (an offstage tab) would never ask.
  void _revisitStarved() {
    while (_starved.isNotEmpty) {
      final row = _starved.keys.first;
      final request = _starved.remove(row)!;
      final painter = request.painter;
      if (!_showsLive(row, painter)) {
        continue;
      }
      final (:shown, :ahead) = painter.tileSpans;
      final landings = revision.value;
      for (final (start, end) in shown) {
        tileFor(
          painter: painter,
          spanStartIndex: start,
          spanEndIndexExclusive: end,
          devicePixelRatio: request.devicePixelRatio,
        );
      }
      // A span the ask bakes in itself lands there ([_landNow]) — with no
      // paint under way to draw it, so the row hears of it.
      if (revision.value != landings) {
        _shown.notice([row]);
      }
      for (final (start, end) in ahead) {
        _warm(
          _ahead,
          _TileRequest(
            row: row,
            painter: painter,
            spanStartIndex: start,
            spanEndIndexExclusive: end,
            devicePixelRatio: request.devicePixelRatio,
          ),
        );
      }
      if (_pending.isNotEmpty) {
        return;
      }
    }
  }

  // --- Glyph A8 bake cache (T3) ---------------------------------------
  //
  // Foreground glyphs bake ONCE per (text, shape-style, DPR) into an A8
  // coverage bitmap (white text rendered off-screen, alpha extracted);
  // tiles blit them through the op stream's GLYPH op, tinted with the
  // painter's exact ink per cell.

  static const int _glyphCapacity = 1024;
  BakeOnceLru<String, BakedWordCoverage?> _glyphs = _wordBakes();

  static BakeOnceLru<String, BakedWordCoverage?> _wordBakes() =>
      BakeOnceLru<String, BakedWordCoverage?>(capacity: _glyphCapacity);

  /// Every word bake forgotten — landed and in flight — as a new process
  /// would have none. ⛔Not [clear]'s to do: a project closing calls that,
  /// and the next project sets the same words.
  ///
  /// 🚨ONE PER PROCESS, as the tiles are and the words a screen bakes
  /// ([BakedWords.forgetEveryBake], which this is the second of — a
  /// third is [BakeOnceLru]'s to hold): a word a test baked stood baked in
  /// every later test of the process, where a span that was to WAIT for
  /// its word was baked in its ask — 🔬11-23 (board
  /// bundled-files-find-stores-left-behind): a file naming its cel as the
  /// file run before it had found a cold store's premise false, green
  /// alone. A test ends with none (`flutter_test_config.dart`).
  @visibleForTesting
  void debugForgetEveryWord() => _glyphs = _wordBakes();

  /// ⚠️The narrowing is part of the glyph (B, 유저 2026-09-24): a word that
  /// runs past its block is baked narrow, and [wordCondensation] quantises
  /// the factor so the distinct bakes stay few. So is the spacing its letter
  /// gaps gave way to first (F-234-Q1, [wordTightening] — quarter pixels).
  static String _glyphKey(String text, TextStyle style, _GlyphBake at) =>
      '$text|${style.fontSize}|${style.fontWeight}|${style.fontStyle}|'
      '${style.fontFamily}|${style.letterSpacing}|${at.tightening}|'
      '${at.dpr}|${at.fit.x}|${at.fit.y}';

  /// [cell]'s word as Flutter's raster is handed it: laid out white
  /// whatever the cell's ink, so every ink shares one layout
  /// ([laidOutGlyph] keys on the colour) and its coverage is its ink's
  /// whole.
  static TextPainter _laidOut(_TileGlyph cell) => laidOutGlyph(
    cell.text,
    cell.style.copyWith(color: const Color(0xFFFFFFFF)),
    tightening: cell.bake.tightening,
  );

  /// [cell]'s word as its span set it — the painter the span's own
  /// emission laid it by ([TimelineTileRasterSource.cellWordSetFor]),
  /// which the cache still holds: what the engine's bake reads, where each
  /// letter stands and no ink, so a word never seen is laid out once in
  /// the paint that shows it. ↩️It read [_laidOut]'s, which no emission
  /// had laid — a second layout of every such word, in the paint (🔬a
  /// layout 50–100 µs of the ~330–470 a new name cost a frame, the test
  /// VM, 2026-11-15).
  static TextPainter _asSet(_TileGlyph cell) =>
      laidOutGlyph(cell.text, cell.style, tightening: cell.bake.tightening);

  // COVERAGE bake: the letters' ink alone — the GLYPH op multiplies the
  // per-cell ink's alpha by it. Rasterised big and shrunk where it is
  // small, by the engine ([bakeWordOnEngine]) or by Flutter
  // ([bakeWordCoverage], the bake a screen draws a narrowed word from too,
  // F-224) — one average either way.
  //
  // ⛔AND THE ATLAS STAYS 1:1. The GLYPH op blits without a scale
  // parameter, so the shrink and the narrowing happen in the bake, before
  // upload; the native ABI is untouched.

  /// Bakes [cell]'s word on the engine and keeps it, within the call —
  /// false for a word that is not the engine's to set
  /// ([bakeWordOnEngine]): Flutter's, whose raster is waited for
  /// ([_bakedByFlutter]). Asked once the engine's faces are read.
  ///
  /// 🗣️a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-Q3 · Q4
  /// (유저 2026-11-15: 「(다) 글자도 엔진이 그 자리에서 굽는다」): the wait
  /// for a word never seen before is what this takes away.
  bool _bakedOnEngine(_TileGlyph cell) {
    final BakedWordCoverage? baked;
    try {
      baked = bakeWordOnEngine(
        _asSet(cell),
        fit: cell.bake.fit,
        dpr: cell.bake.dpr,
        fontSize: cell.style.fontSize,
      );
    } on UnsupportedError {
      return false;
    }
    _glyphs.keep(cell.key, baked);
    debugWordsBakedOnTheEngine += 1;
    return true;
  }

  /// Test seam: how many words the engine has baked ([_bakedOnEngine]).
  @visibleForTesting
  int debugWordsBakedOnTheEngine = 0;

  /// [cell]'s word baked from Flutter's raster, read back — once, however
  /// many ask while it is.
  ///
  /// 🗣️THIS SECOND ROAD IS THE PERSON'S CHOICE
  /// (a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-Q5, 유저
  /// 2026-11-15: 「(가) 그런 단어만 지금처럼 Flutter 로 굽는다」): a word
  /// with a letter no bundled face has — an emoji, a script the three
  /// lack — shows as it did, set by Flutter in a face of the machine's,
  /// where the engine would set that letter as an empty box. ⛔So it is
  /// no leftover of the bake the engine took over ([_bakedOnEngine]) to
  /// tidy away: a tile's word has two roads, and such a word alone still
  /// waits the first time it is seen.
  Future<BakedWordCoverage?> _bakedByFlutter(_TileGlyph cell) =>
      _glyphs.ensure(
        cell.key,
        () => bakeWordCoverage(
          _laidOut(cell),
          fit: cell.bake.fit,
          dpr: cell.bake.dpr,
          fontSize: cell.style.fontSize,
        ),
      );

  /// [cell]'s bake as it stands — made here where the engine can make it
  /// — or null while it is waited for: the engine's faces not yet read, or
  /// a word of Flutter's whose raster has not landed.
  ({BakedWordCoverage? glyph})? _glyphNow(_TileGlyph cell) {
    if (!_glyphs.isDone(cell.key) &&
        !(EngineFaces.areRead && _bakedOnEngine(cell))) {
      return null;
    }
    return (glyph: _glyphs.peek(cell.key));
  }

  /// Rasters the request and returns the picture TOGETHER WITH the content
  /// revision the raster's answers described and the substrate it laid
  /// down — both sampled in the same synchronous block as the substrate
  /// emit, so pixels, stamp and substrate can never disagree. Null when a
  /// [clear] since its drain began ([epoch]) fenced it off while its words
  /// were baked.
  Future<_Rastered?> _raster(
    GpuEngine engine,
    _TileRequest request,
    int epoch,
  ) async {
    final emitted = _emit(_SpanRead(this, request));
    if (emitted == null) {
      return null;
    }
    final words = await _bakedWords(emitted.ink.glyphs);
    // The fence a clear puts round a raster out (`_rasterAndLand`) is asked
    // here too, where its one wait ends: a raster fenced off while a word
    // was first baked drew a tile nobody keeps on the engine, and reached
    // the hook of the drain asked after the clear — on a machine whose
    // words bake slowly, a test's raster reached the next test's
    // (round-1091-builds-all-stop-at-their-checks, 11-16: two of the Mac's
    // engine tests).
    if (epoch != _epoch) {
      return null;
    }
    if (debugBeforeDrawing case final wait?) {
      await wait();
    }
    // Let go while its words were baked: the pass kept by now is the next
    // engine's, and draws nothing on this one — nor is it compiled here,
    // on the thread the app's frames are built on.
    if (!identical(engine, appGpuEngineOpen.value)) {
      return null;
    }
    final picture = _drawn(request, emitted, words);
    return picture == null ? null : (picture: picture, emitted: emitted);
  }

  /// What a raster off the paint waits on before it draws: a test counts
  /// them by it, or holds one in flight. ↩️It was the upload such a raster
  /// awaited (test/helpers/awaited_uploads.dart); one drawn on the engine
  /// awaits none.
  @visibleForTesting
  Future<void> Function()? debugBeforeDrawing;

  /// [_raster] within the call — or null while a word the span sets is
  /// waited for ([_glyphNow]).
  _Rastered? _rasterNow(_SpanRead read) {
    final emitted = _emit(read);
    if (emitted == null) {
      return null;
    }
    final words = _bakedWordsNow(emitted.ink.glyphs);
    if (words == null) {
      return null;
    }
    final picture = _drawn(read.request, emitted, words);
    return picture == null ? null : (picture: picture, emitted: emitted);
  }

  /// The [read] span laid as ops up to its words ([_setWords]) — its
  /// tile's size, and the revision, the substrate and the ink the ops
  /// describe — or null for a span with no pixels. ⛔Synchronous, every
  /// answer of it read in one block — what the ask read too, in the block
  /// it emits in.
  _Emitted? _emit(_SpanRead read) {
    final request = read.request;
    final painter = request.painter;
    final dpr = request.devicePixelRatio;
    final spanCells = request.spanEndIndexExclusive - request.spanStartIndex;
    if (spanCells <= 0) {
      return null;
    }
    final horizontal = painter.axis == Axis.horizontal;
    // The span's cells as the painter lays them — the frame axis' one law,
    // so a tile is exactly as long as the cells it holds at any zoom.
    final first = painter.cellRectFor(request.spanStartIndex);
    final last = painter.cellRectFor(request.spanEndIndexExclusive - 1);
    final spanExtent =
        endAlong(painter.axis, last) - startAlong(painter.axis, first);
    final width = (spanExtent * dpr).ceil();
    final height = (painter.crossAxisExtent * dpr).ceil();
    if (width <= 0 || height <= 0) {
      return null;
    }
    final tileWidth = horizontal ? width : height;
    final tileHeight = horizontal ? height : width;

    final writer = TimelineGridTileOpWriter();
    // Sampled HERE — the substrate emit below reads every content answer
    // (`celHasContentForLayer` per cell) in this same synchronous block,
    // and nothing can bump the revision inside one block. This value is
    // what the pixels actually describe; the drain stamps it verbatim.
    final sampledCelContentRevision = painter.celContentRevision;
    // ONE pass over the span's cells for the paper and the ink both — every
    // cell the two ask for is resolved once, as in a paint.
    final (:substrate, :ink) = painter.readInOnePass(
      () => (substrate: read.substrate, ink: read.ink),
    );
    timelineGridEmitSubstrate(
      writer,
      substrate,
      painter: painter,
      spanStartIndex: request.spanStartIndex,
      devicePixelRatio: dpr,
    );
    writer.append(ink.ops);
    return (
      writer: writer,
      tileWidth: tileWidth,
      tileHeight: tileHeight,
      drawn: sizeAlong(
        painter.axis,
        along: spanExtent * dpr,
        across: painter.crossAxisExtent * dpr,
      ),
      celContentRevision: sampledCelContentRevision,
      substrate: substrate,
      ink: ink,
      waves: painter.wavesIn(
        request.spanStartIndex,
        request.spanEndIndexExclusive,
        dpr,
      ),
      gripOps: _gripOps(
        request,
        painter.gripsIn(request.spanStartIndex, request.spanEndIndexExclusive),
      ),
    );
  }

  /// [emitted]'s span with [words] set over it ([_setWords]) and its
  /// sounds' waves over them, a tile of the frame's batch: drawn as the
  /// batch is flushed ([GpuGridBatch]) — or null where the engine holds no
  /// such tile, a side past its device or a word past its atlas: the row
  /// draws that span itself, as it draws one with no tile yet. A pass that
  /// refuses its stream refuses the batch, there: the writer's fault.
  ///
  /// ↩️A tile was drawn on a trip and a submit of its own, a pass's refusal
  /// asserted here and the tile let go of
  /// (a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-Q2, 유저
  /// 2026-11-15 「(라)」).
  TimelineGridTilePicture? _drawn(
    _TileRequest request,
    _Emitted emitted,
    Map<String, BakedWordCoverage> words,
  ) {
    final writer = emitted.writer;
    final batch = appGpuGridKernels.kept.batch;
    final lettered = _setWords(
      emitted.ink.glyphs,
      words,
      devicePixelRatio: request.devicePixelRatio,
      placed: batch.lettersAt,
    );
    if (lettered == null) {
      return null;
    }
    final picture = batch.picture(emitted.tileWidth, emitted.tileHeight);
    if (picture == null) {
      return null;
    }
    batch.draw(
      picture,
      (writer
            ..append(lettered)
            ..append(emitted.gripOps))
          .build(),
    );
    for (final (:peaks, :view) in emitted.waves) {
      batch.wave(picture, EngineWavePeaks.of(peaks), view);
    }
    return TimelineGridTilePicture(picture, drawn: emitted.drawn);
  }

  /// The ops of [grips] over [request]'s span, after its words: each in the
  /// tile's device pixels, its right angle in the corner its edge names
  /// ([blockEdgeGripRightAngle]), its round end's bleed one device pixel —
  /// as the chrome drew it over the tiles before (F-604,
  /// [TimelineTileRasterSource.gripsIn]).
  ///
  /// What a tile is asked against ([_TileEntry.gripOps]): the grips in its
  /// own pixels, as its ink is ([_TileEntry.ink]). ⛔Not their boxes on the
  /// row — the row's cells stand where its window has moved them, and a
  /// window that moved under a tile would have baked every tile again.
  static Int32List _gripOps(
    _TileRequest request,
    List<TimelineRowGrip> grips,
  ) {
    final writer = TimelineGridTileOpWriter();
    final painter = request.painter;
    final pixels = (
      origin: timelineSpanOrigin(painter, request.spanStartIndex),
      devicePixelRatio: request.devicePixelRatio,
    );
    for (final grip in grips) {
      writeBlockEdgeGrip(writer, grip, axis: painter.axis, pixels: pixels);
    }
    return writer.build();
  }

  /// The ink [request]'s span bakes over its substrate: the ops of its
  /// marks, and the words it sets — what a raster writes, and what a tile
  /// it holds is asked against ([_TileEntry.showsNow]).
  _TileInk _inkOf(_TileRequest request) {
    debugInksWritten += 1;
    final painter = request.painter;
    return painter.readInOnePass(() {
      final writer = TimelineGridTileOpWriter();
      final glyphs = _emitForeground(
        writer,
        painter: painter,
        spanStartIndex: request.spanStartIndex,
        spanEndIndexExclusive: request.spanEndIndexExclusive,
        devicePixelRatio: request.devicePixelRatio,
      );
      return (ops: writer.build(), glyphs: glyphs);
    });
  }

  /// How many times a span's ink was written ([_inkOf]) — once an ask, a
  /// test counts.
  @visibleForTesting
  int debugInksWritten = 0;

  /// The op stream [_emitForeground] writes for a span — what a tile bakes
  /// over its substrate, its words where a fresh atlas places them
  /// ([GpuGridShelves]), none where it has no room for them — readable
  /// without a native engine.
  @visibleForTesting
  Future<Int32List> debugForegroundOps({
    required TimelineTileRasterSource painter,
    required int spanStartIndex,
    required int spanEndIndexExclusive,
    required double devicePixelRatio,
  }) async {
    final ink = _inkOf(
      _TileRequest(
        row: _rowKey(painter.substrateGeneration, painter.layer.id, painter.axis),
        painter: painter,
        spanStartIndex: spanStartIndex,
        spanEndIndexExclusive: spanEndIndexExclusive,
        devicePixelRatio: devicePixelRatio,
      ),
    );
    final writer = TimelineGridTileOpWriter()..append(ink.ops);
    final lettered = _setWords(
      ink.glyphs,
      await _bakedWords(ink.glyphs),
      devicePixelRatio: devicePixelRatio,
      placed: (words) => GpuGridShelves().place(words),
    );
    return (writer..append(lettered ?? Int32List(0))).build();
  }

  /// Emits the span's FOREGROUND ink (T3), a ghost's aside (F-446) — the
  /// in-between marks inline — and answers the words it writes, for
  /// [_setWords] to set through the A8 atlas: geometry and ink probed from
  /// the painter (the substrate's fidelity rule).
  ///
  /// ⛔SYNCHRONOUS, so it can run inside the painter's one pass
  /// ([TimelineTileRasterSource.readInOnePass]) — every answer it reads is
  /// the session's, and a word's first bake after it awaits.
  List<_TileGlyph> _emitForeground(
    TimelineGridTileOpWriter writer, {
    required TimelineTileRasterSource painter,
    required int spanStartIndex,
    required int spanEndIndexExclusive,
    required double devicePixelRatio,
  }) {
    final dpr = devicePixelRatio;
    final axis = painter.axis;
    final toLocal = offsetAlong(
      axis,
      along: -startAlong(axis, painter.cellRectFor(spanStartIndex)),
      across: 0,
    );

    final glyphCells = <_TileGlyph>[];
    // F-96: a word may start before the span and grow into it, so the
    // earlier word that does is baked too — the tile's own edge cuts what
    // lies outside it, the way it cuts a word that grows past the span's end.
    // 🗣️F-446: ↩️the nearest earlier word, whether it reached or not — so a
    // tile showed the same pixels from two layers and baked them apart.
    final lead = painter.bakedWordGrowingInto(spanStartIndex);
    for (final frameIndex in [
      ?lead,
      ...painter.bakedWritingCellsIn(spanStartIndex, spanEndIndexExclusive),
    ]) {
      final model = painter.cellModelAt(frameIndex);
      final mark = model.mark;
      if (mark != null) {
        writer.inbetweenMark(
          mark,
          painter.inbetweenMarkLayoutFor(frameIndex),
          color: painter.foregroundInkFor(model),
          pixels: (
            origin: timelineSpanOrigin(painter, spanStartIndex),
            devicePixelRatio: dpr,
          ),
        );
        continue;
      }
      if (model.glyph.isEmpty) {
        continue;
      }
      final ink = painter.foregroundInkFor(model);
      // Set, laid and narrowed where the classic pass sets it — its letter
      // gaps first ([TimelineTileRasterSource.cellWordSetFor]).
      final style = painter.glyphStyleFor(model);
      final layout = painter.cellWordSetFor(frameIndex, model.glyph, style);
      // Its head ring, where the classic pass draws it (I-185).
      final (ring, box) = (model.ring, layout.ring);
      if (ring != null && box != null) {
        writer.headRing(
          ring,
          box,
          color: ink,
          pixels: (
            origin: timelineSpanOrigin(painter, spanStartIndex),
            devicePixelRatio: dpr,
          ),
        );
      }
      final bake = (
        dpr: dpr,
        fit: layout.fit,
        tightening: layout.tightening,
      );
      glyphCells.add((
        text: model.glyph,
        style: style,
        rgba: timelineGridPackRgba(ink),
        key: _glyphKey(model.glyph, style, bake),
        bake: bake,
        origin: layout.origin + toLocal,
      ));
    }
    // ↩️The holds' lines were baked here as capsules. A hold is a ghost's,
    // and a ghost is the row's to lay over its tiles (F-446).
    return glyphCells;
  }

  /// The [glyphs] [_emitForeground] answered, baked into A8 coverage, each
  /// once — by their keys, a word whose bake made nothing left out: by the
  /// engine once its faces are read, and what is not the engine's to set
  /// by Flutter ([_bakedByFlutter]).
  Future<Map<String, BakedWordCoverage>> _bakedWords(
    List<_TileGlyph> glyphs,
  ) async {
    await EngineFaces.bundled();
    final baked = <String, BakedWordCoverage>{};
    for (final cell in glyphs) {
      if (baked.containsKey(cell.key)) {
        continue;
      }
      final glyph = switch (_glyphNow(cell)) {
        final now? => now.glyph,
        null => await _bakedByFlutter(cell),
      };
      if (glyph != null) {
        baked[cell.key] = glyph;
      }
    }
    return baked;
  }

  /// [_bakedWords] within the call ([_glyphNow]) — null while any of them
  /// is waited for.
  Map<String, BakedWordCoverage>? _bakedWordsNow(List<_TileGlyph> glyphs) {
    final baked = <String, BakedWordCoverage>{};
    for (final cell in glyphs) {
      final now = _glyphNow(cell);
      if (now == null) {
        return null;
      }
      if (now.glyph case final glyph?) {
        baked[cell.key] = glyph;
      }
    }
    return baked;
  }

  /// The GLYPH ops of the [glyphs] [baked] holds, each word read where
  /// [placed] says it lies on the atlas — a word's key is its bake's
  /// ([_glyphKey]), the same bytes wherever it is set — or null where
  /// [placed] has no room for them.
  ///
  /// ↩️A tile's words were stacked on an atlas of its own, handed in with
  /// its stream (a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-
  /// Q2, 유저 2026-11-15 「(라)」).
  static Int32List? _setWords(
    List<_TileGlyph> glyphs,
    Map<String, BakedWordCoverage> baked, {
    required double devicePixelRatio,
    required Map<String, ({int x, int y})>? Function(
      Map<String, GpuGridLetters> words,
    )
    placed,
  }) {
    final dpr = devicePixelRatio;
    final writer = TimelineGridTileOpWriter();
    if (baked.isEmpty) {
      return writer.build();
    }
    final at = placed({
      for (final MapEntry(:key, value: glyph) in baked.entries)
        key: (alpha: glyph.alpha, width: glyph.width, height: glyph.height),
    });
    if (at == null) {
      return null;
    }
    for (final cell in glyphs) {
      final glyph = baked[cell.key];
      if (glyph == null) {
        continue;
      }
      // The bake pads 1 physical px on each side.
      final destX = (cell.origin.dx * dpr).round() - 1;
      final destY = (cell.origin.dy * dpr).round() - 1;
      final (:x, :y) = at[cell.key]!;
      writer.glyph(destX, destY, x, y, glyph.width, glyph.height, cell.rgba);
    }
    return writer.build();
  }
}

class _TileRequest {
  const _TileRequest({
    required this.row,
    required this.painter,
    required this.spanStartIndex,
    required this.spanEndIndexExclusive,
    required this.devicePixelRatio,
  });

  /// The row the tile belongs to — whose painters hear it land.
  final String row;
  final TimelineTileRasterSource painter;
  final int spanStartIndex;
  final int spanEndIndexExclusive;
  final double devicePixelRatio;

  /// The store's key for the tile: the row and the frame its span starts on.
  String get key => keyOf(row, spanStartIndex);

  static String keyOf(String row, int spanStartIndex) => '$row:$spanStartIndex';
}

/// What one ask reads of [request]'s span — its substrate and its ink —
/// each where it is first wanted, and once: by the tile kept there, to tell
/// whether it still shows them ([_TileEntry.showsNow]), and by the bake it
/// makes of them ([TimelineGridTileStore._emit]).
final class _SpanRead {
  _SpanRead(this._store, this.request);

  final TimelineGridTileStore _store;
  final _TileRequest request;

  /// The paper, lines and rings the span bakes its ink over, as its painter
  /// answers them ([TimelineTileRasterSource.substrateIn]).
  late final TimelineRowSubstrate substrate = request.painter.substrateIn(
    request.spanStartIndex,
    request.spanEndIndexExclusive,
  );
  late final _TileInk ink = _store._inkOf(request);
}

/// A word a tile writes: its text and type, its ink, its bake key, how far it
/// is narrowed, and where it lands in the tile (logical px from the span's
/// start).
/// A kept tile that stands in for part of a span while the span is rastered
/// ([TimelineGridTileStore.standInFor]), with the frames it holds.
typedef TileStandIn = ({
  TimelineGridTilePicture picture,
  int spanStartIndex,
  int spanEndIndexExclusive,
});

typedef _TileGlyph = ({
  String text,
  TextStyle style,
  int rgba,
  String key,
  _GlyphBake bake,
  Offset origin,
});

/// How a word's glyph is baked: at the device pixel ratio, narrowed by its
/// fit, and set as tight as its letter gaps gave way (F-234-Q1).
typedef _GlyphBake = ({double dpr, WordFit fit, double tightening});

/// A span as a raster lays it before it sets a word
/// ([TimelineGridTileStore._emit]): the op stream, the tile's size, the
/// revision, the substrate and the ink the ops describe — read in one
/// synchronous block —, and the sounds' waves drawn over them.
typedef _Emitted = ({
  TimelineGridTileOpWriter writer,
  int tileWidth,
  int tileHeight,
  Size drawn,
  int celContentRevision,
  TimelineRowSubstrate substrate,
  _TileInk ink,
  List<TimelineTileWave> waves,
  Int32List gripOps,
});

/// What a raster hands its landing: the picture, and what it shows.
typedef _Rastered = ({TimelineGridTilePicture picture, _Emitted emitted});

/// The ink a tile bakes over its substrate ([TimelineGridTileStore._inkOf]):
/// the ops its marks write, and the words it sets.
typedef _TileInk = ({Int32List ops, List<_TileGlyph> glyphs});

/// What a row's latest painter answers for one letting go
/// ([TimelineGridTileStore._wantedAt]): the spans it shows now, and how many
/// steps on a playing run shows a frame of it.
typedef _RowShows = ({
  List<(int, int)> shown,
  int? Function(int frame)? stepsUntilShown,
});

/// A tile the store keeps, with the row and the frame its span starts on —
/// what its key names — and when a paint or a warm-up last asked for it.
class _Kept {
  _Kept(
    this.entry, {
    required this.row,
    required this.spanStartIndex,
    required this.lastUsed,
  }) : bytes = estimatedImageBytes(entry.picture.width, entry.picture.height);

  final _TileEntry entry;
  final String row;
  final int spanStartIndex;
  final int bytes;
  int lastUsed;
}

class _TileEntry {
  _TileEntry({
    required this.substrateGeneration,
    required this.layer,
    required this.coverageIdentity,
    required this.frameCellExtent,
    required this.crossAxisExtent,
    required this.colorScheme,
    required this.exposureStateForLayer,
    required this.celForLayer,
    required this.celHasContentForLayer,
    required this.celContentRevision,
    required this.substrate,
    required this.baseTextStyle,
    required this.spanEndIndexExclusive,
    required this.devicePixelRatio,
    required this.paperGround,
    required this.blockFrameLines,
    required this.blockPictures,
    required this.unnamedMark,
    required this.framesPerSecond,
    required this.shown,
    required this.picture,
    required this.ink,
    required this.waves,
    required this.gripOps,
  });

  /// #29: the (project, cut) world this tile's resolvers answered from.
  /// Redundant with the key today — and REQUIRED here anyway, so that if
  /// the key ever loses its generation segment the stale arms below still
  /// refuse to serve one cut's pixels to another. A silent regression is
  /// the one failure mode a cache is not allowed to have.
  final String substrateGeneration;

  /// The layer the tile shows: the one it was baked from, or a later one
  /// that bakes this span the same ([showsNow]), which it takes on.
  Layer layer;

  /// ㉘: what the row's coverage follows when it is not the layer — a
  /// camera row's keys live on `cut.camera`, so a tile baked before a key
  /// was added kept matching forever and served the old picture back.
  final Object? coverageIdentity;

  final double frameCellExtent;
  final double crossAxisExtent;
  final Object colorScheme;
  final Object exposureStateForLayer;
  final Object? celForLayer;
  final Object? celHasContentForLayer;

  /// The RESOLVER above answers per cell, so its identity says nothing
  /// about whether a cel just gained pixels — a fresh stroke left this
  /// tile "matching" and serving the old grey back. The revision is the
  /// content's own version — the value `_raster` SAMPLED alongside its
  /// content reads, never a live read at store time (a crossing landing
  /// mid-raster would stamp pre-crossing pixels as post-crossing and
  /// [showsNow] would serve them fresh forever).
  ///
  /// It moves only in [showsNow], to a newer revision whose substrate
  /// it finds this tile's own, read in one synchronous block.
  int celContentRevision;

  /// The paper and lines `_raster` laid down — read in the same block as
  /// [celContentRevision]. Every pixel the content answers can reach is in
  /// here, or moves with it: the ink over it asks the content only through
  /// its block's state, and an empty block's grey words come with its
  /// ground for paper (I-129) — never a word changed on a paper that did
  /// not.
  final TimelineRowSubstrate substrate;

  final TextStyle baseTextStyle;
  final int spanEndIndexExclusive;
  final double devicePixelRatio;

  /// I-44: what the unworked paper was pre-blended onto.
  final Color? paperGround;

  /// Whether the frame lines crossed the paper, and the fps that made a
  /// second boundary's line the strongest. I-44 took both out of the key
  /// when it took the lines off the blocks; the user's switch (2026-09-24)
  /// can put the lines back, and a flip of it must re-bake — a stale tile
  /// would otherwise keep the other look until an unrelated bump.
  final bool blockFrameLines;
  final bool blockPictures;
  final int framesPerSecond;

  /// The mark a drawing with no name wore — the user's pick (F-489), which
  /// moves no layer, so a pick anew must re-bake as the frame lines' flip
  /// does.
  final InbetweenMark unnamedMark;

  /// Whether the row was shown — a folder's flip hides its rows without
  /// making a new layer of any of them, so it is no fact of the layer's
  /// (I-129).
  final bool shown;

  final TimelineGridTilePicture picture;

  /// The ink `_raster` baked over [substrate] — read in the same pass.
  final _TileInk ink;

  /// The sounds' waves `_raster` drew over [ink]
  /// ([TimelineTileRasterSource.wavesIn]).
  final List<TimelineTileWave> waves;

  /// The ops of the grips `_raster` drew after [ink]'s words, in the inks
  /// they wore ([TimelineTileRasterSource.gripsIn],
  /// [TimelineGridTileStore._gripOps]).
  final Int32List gripOps;

  /// Whether this tile shows [asked]'s span as the row is now. Asked
  /// alike by every asker: a span shown, past the window or a page away.
  ///
  /// The look it was rastered for shows itself. Where what it was baked
  /// FROM moved — the cels' revision, or the layer within the tile's reach
  /// ([_showsSameCellsAs]) — it still shows the row when the span would
  /// bake the same now, and it takes the new revision and layer instead of
  /// a raster. [inkNow] is the span's ink as it would bake now; it is asked
  /// only when the layer moved, for what the content answers move in the
  /// ink moves the paper with it ([substrate]).
  ///
  /// 🚨THE REVISION IS ONE NUMBER FOR THE WHOLE TIMELINE (F-166). It bumps
  /// when the pen goes down or up and on every committed stroke, so every
  /// visible tile of every row went stale three times a stroke and the
  /// drain re-rastered them all — at pen-down, the moment the stroke needs
  /// the thread most — while only the cel under the pen could have
  /// changed. The revision can say THAT something moved, not WHERE; the
  /// substrate can: it is every pixel the content answers reach
  /// ([substrate]). Same look, same substrate ⇒ the same pixels.
  ///
  /// 🚨F-446 (유저 2026-10-23: 「엔드라인 드래그로 조절하는게 레이어가
  /// 많아질수록 렉이 심함」): an end-line step makes a new layer of every row
  /// whose last run ends in a ghost — every row of a TVPaint cut — and the
  /// agreement answers from where that ghost STARTS, so every span from
  /// there on was baked again at every step: 🔬~54 tiles a step on S5_BA's
  /// cut 352 (70 rows), the step's raster doubled and three more frames a
  /// step for their landings. Asked what it would bake, only the span the
  /// ghost's end moved through baked anything new (🔬705 tiles in the 40
  /// steps that had baked 2,169) — and since a ghost's ink is the row's to
  /// lay over its tiles ([TimelineTileRasterSource.bakedWritingCellsIn]),
  /// none does.
  bool showsNow(_SpanRead read) {
    final asked = read.request;
    final painter = asked.painter;
    final end = asked.spanEndIndexExclusive;
    if (!_sameLook(painter, end, asked.devicePixelRatio)) {
      return false;
    }
    // The waves are the look's too, asked of the span: a row's sounds move
    // where none of its layer does — a file's peaks arrive.
    final wavesNow = painter.wavesIn(
      asked.spanStartIndex,
      end,
      asked.devicePixelRatio,
    );
    if (!listEquals(waves, wavesNow)) {
      return false;
    }
    // And the grips, asked of the span as the waves are: the pointer coming
    // to rest on one moves no layer (F-604).
    final gripsNow = TimelineGridTileStore._gripOps(
      asked,
      painter.gripsIn(asked.spanStartIndex, end),
    );
    if (!listEquals(gripOps, gripsNow)) {
      return false;
    }
    final sameCells = _showsSameCellsAs(painter.layer);
    if (sameCells && celContentRevision == painter.celContentRevision) {
      return true;
    }
    if (!_sameSubstrate(substrate, read.substrate) ||
        !sameCells && !_sameInk(ink, read.ink)) {
      return false;
    }
    // ⛔MUTANT SURVIVES (F-446, 2026-10-23): keeping the old layer reddens
    // nothing — the next ask then measures from it and bakes the same. It
    // is taken so the next ask parts from the newest layer, where a drag's
    // next step parts least.
    layer = painter.layer;
    celContentRevision = painter.celContentRevision;
    return true;
  }

  /// Whether this tile is drawn where [asked]'s span is, at its size — the
  /// same world, cells and device pixel ratio, whatever else of the look or
  /// the content moved.
  bool hasTheGeometryOf(_TileRequest asked) {
    final painter = asked.painter;
    return substrateGeneration == painter.substrateGeneration &&
        frameCellExtent == painter.frameCellExtent &&
        crossAxisExtent == painter.crossAxisExtent &&
        spanEndIndexExclusive == asked.spanEndIndexExclusive &&
        devicePixelRatio == asked.devicePixelRatio;
  }

  static bool _sameSubstrate(TimelineRowSubstrate a, TimelineRowSubstrate b) =>
      listEquals(a.paper, b.paper) &&
      listEquals(a.lines, b.lines) &&
      listEquals(a.rings, b.rings);

  static bool _sameInk(_TileInk a, _TileInk b) =>
      listEquals(a.ops, b.ops) && listEquals(a.glyphs, b.glyphs);

  /// Every fact of the look but the two a tile can outlive ([showsNow]):
  /// the layer and the cels' revision.
  bool _sameLook(
    TimelineTileRasterSource painter,
    int spanEndIndexExclusive,
    double devicePixelRatio,
  ) {
    // The cut's LENGTH is deliberately absent: it is not baked into these
    // tiles any more (the out-of-cut wash became its own overlay), so a
    // cut-length drag re-rasters nothing.
    return substrateGeneration == painter.substrateGeneration &&
        coverageIdentity == painter.coverageIdentity &&
        frameCellExtent == painter.frameCellExtent &&
        crossAxisExtent == painter.crossAxisExtent &&
        // `==`, NOT `identical`, for R9 #16's reason below: a panel opened
        // again reads a scheme of the same colours as a NEW instance, and
        // 🔬every tile it had went stale — the timeline tab baked ~84 again
        // at every opening, the storyboard ~42 (10-24,
        // frame-panels-build-in-one-frame).
        colorScheme == painter.colorScheme &&
        // R9 #16: `==`, NOT `identical`. A host hands these in as instance
        // method tear-offs (`_session.exposureStateForLayer`), and Dart
        // makes a FRESH closure object for each tear-off — measured:
        // `identical(s.f, s.f)` is false while `s.f == s.f` is true, and
        // tear-offs of different receivers are correctly unequal. So
        // `identical` here answered "no" on every rebuild, every tile went
        // stale, and up to 32 of them re-rastered one await at a time with
        // a repaint each: the ~100ms lag between the [+] tap and the cel
        // appearing. `==` asks the question we actually mean — is this the
        // same function? — without weakening the contract.
        exposureStateForLayer == painter.exposureStateForLayer &&
        celForLayer == painter.celForLayer &&
        celHasContentForLayer == painter.celHasContentForLayer &&
        baseTextStyle == painter.baseTextStyle &&
        paperGround == painter.paperGround &&
        blockFrameLines == painter.blockFrameLines &&
        blockPictures == painter.blockPictures &&
        unnamedMark == painter.unnamedMark &&
        framesPerSecond == painter.framesPerSecond &&
        shown == painter.shown &&
        this.spanEndIndexExclusive == spanEndIndexExclusive &&
        this.devicePixelRatio == devicePixelRatio;
  }

  /// Whether [next] shows the cells this tile was baked from: the same
  /// instance, or a new one that agrees with it through the tile's reach
  /// ([firstCellThatMayDiffer]).
  ///
  /// 🚨F-244 (유저 2026-09-30: 「블록 코마 늘리거나 관련 동작들 … 무거운
  /// 컷일수록 심해짐」): a comma drag makes a new layer at every step, and
  /// on the instance alone every visible span of the row — and of its
  /// attach mirror — was baked again at every step: 40 tiles a step on FU
  /// 301, the last landing 25–57ms after it, the row showing the step
  /// before meanwhile. Only the spans from the dragged block on show
  /// anything new.
  ///
  /// The reach is the span's own cells and the one after it — its last
  /// paper asks that cell whether it joins, and a frame line at the span's
  /// end stands on it. What a cell reads beyond itself (its neighbours, its
  /// block's word) the agreement answers for; what it reads from outside
  /// its layer is the look's other facts (the camera row's track is
  /// [coverageIdentity], the cels' pixels [celContentRevision]).
  bool _showsSameCellsAs(Layer next) {
    if (identical(layer, next)) {
      return true;
    }
    // Every span of the row asks it of the same two instances, and the
    // agreement keeps the pair asked last.
    final differs = firstCellThatMayDiffer(layer, next);
    return differs == null || spanEndIndexExclusive < differs;
  }
}

/// Emits the SUBSTRATE op stream for [painter]'s cells in
/// [spanStartIndex, spanEndIndexExclusive): the paper and the frame lines
/// across it — asked of the painter itself
/// ([TimelineTileRasterSource.substrateIn]), so the tile look can never
/// drift from the classic paint's. Coordinates are tile-local physical
/// pixels (row coords minus the span origin, times DPR). The foreground
/// (words, marks) is written after it ([TimelineGridTileStore._inkOf]).
Int32List timelineGridSubstrateOps({
  required TimelineTileRasterSource painter,
  required int spanStartIndex,
  required int spanEndIndexExclusive,
  required double devicePixelRatio,
}) {
  final writer = TimelineGridTileOpWriter();
  timelineGridEmitSubstrate(
    writer,
    painter.substrateIn(spanStartIndex, spanEndIndexExclusive),
    painter: painter,
    spanStartIndex: spanStartIndex,
    devicePixelRatio: devicePixelRatio,
  );
  return writer.build();
}

/// Where the pixels of a tile of [painter]'s span from [spanStartIndex] are
/// counted from, on the row: the span's first cell, across the row from
/// its side.
Offset timelineSpanOrigin(
  TimelineTileRasterSource painter,
  int spanStartIndex,
) => offsetAlong(
  painter.axis,
  along: startAlong(painter.axis, painter.cellRectFor(spanStartIndex)),
  across: 0,
);

/// The writer-append form of [timelineGridSubstrateOps], of the [substrate]
/// [painter] answered for the span from [spanStartIndex] — the store reads
/// it once an ask, keeps it beside the tile, and appends the foreground
/// pass (T3) to the same stream.
void timelineGridEmitSubstrate(
  TimelineGridTileOpWriter writer,
  TimelineRowSubstrate substrate, {
  required TimelineTileRasterSource painter,
  required int spanStartIndex,
  required double devicePixelRatio,
}) {
  final toLocal = -timelineSpanOrigin(painter, spanStartIndex);
  final grid = DeviceGrid(devicePixelRatio);
  // 🚨D43-2 재개 (유저 2026-08-22: 「아직도 레이어행에만 그리드 없거든?」)
  // taught this: the emitter is a SECOND reader of the painter's contract,
  // and the painter's own tests stay green when it drops an answer. So it
  // decides nothing — every box, corner and colour below is asked of the
  // painter.
  for (final piece in substrate.paper) {
    final local = timelineTileBoxOnTheGrid(
      piece.rect.shift(toLocal),
      grid,
      axis: painter.axis,
      cellExtent: painter.frameCellExtent,
    );
    final corner = _cornerOf(piece.radius);
    // ⚡One field op a piece: the engine's pass asks every op at every
    // pixel of the tile, so a piece split into more ops costs more.
    // ↩️It was split into corner pieces and boxes while the C rastered the
    // tiles, whose cost was the field's square root at every pixel of the
    // paper (block frame lines, 09-24); the split's Dart field was a copy
    // of the pass's own, an alpha apart on the engine (grid-on-the-engine
    // ⑥).
    writer.rrectFill(
      local.left * devicePixelRatio,
      local.top * devicePixelRatio,
      local.width * devicePixelRatio,
      local.height * devicePixelRatio,
      corner.radius * devicePixelRatio,
      corner.mask,
      timelineGridPackRgba(piece.color),
    );
  }
  for (final line in substrate.lines) {
    final local = line.rect.shift(toLocal);
    writer.rrectFill(
      local.left * devicePixelRatio,
      local.top * devicePixelRatio,
      local.width * devicePixelRatio,
      local.height * devicePixelRatio,
      0,
      0,
      timelineGridPackRgba(line.color),
    );
  }
  for (final ring in substrate.rings) {
    _emitRing(writer, ring.rect.shift(toLocal), ring, devicePixelRatio);
  }
}


/// [ring] as tile ops, laid over [local] — its rect, tile-local.
void _emitRing(
  TimelineGridTileOpWriter writer,
  Rect local,
  TimelineRowRing ring,
  double devicePixelRatio,
) {
  final corner = _cornerOf(ring.radius);
  final open = ring.open;
  writer.rrectRing(
    (
      x: local.left * devicePixelRatio,
      y: local.top * devicePixelRatio,
      width: local.width * devicePixelRatio,
      height: local.height * devicePixelRatio,
      radius: corner.radius * devicePixelRatio,
      cornerMask: corner.mask,
    ),
    lineWidth: ring.width * devicePixelRatio,
    openMask:
        (open.left ? TimelineGridTileOp.sideLeft : 0) |
        (open.top ? TimelineGridTileOp.sideTop : 0) |
        (open.right ? TimelineGridTileOp.sideRight : 0) |
        (open.bottom ? TimelineGridTileOp.sideBottom : 0),
    rgba: timelineGridPackRgba(ring.color),
  );
}

/// A piece's corners as the op stream states them. Every rounded corner
/// wears the one block corner law (`timelineCellBorderRadius`), so one
/// radius and a corner MASK capture it exactly.
({double radius, int mask}) _cornerOf(BorderRadius? radius) {
  if (radius == null) {
    return (radius: 0, mask: 0);
  }
  var mask = 0;
  var value = 0.0;
  for (final (corner, bit) in [
    (radius.topLeft, TimelineGridTileOp.cornerTopLeft),
    (radius.topRight, TimelineGridTileOp.cornerTopRight),
    (radius.bottomLeft, TimelineGridTileOp.cornerBottomLeft),
    (radius.bottomRight, TimelineGridTileOp.cornerBottomRight),
  ]) {
    if (corner.x > 0) {
      mask |= bit;
      value = corner.x;
    }
  }
  return (radius: value, mask: mask);
}
