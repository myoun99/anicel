/// 🚨THE 30-SECOND DEFAULT IS NOT THIS FILE'S BOUND (2026-09-16).
///
/// These cases raster tiles for real and wait for the landing off-frame.
/// Alone they are slow but green; under load — another lane gating on the
/// same machine — they cross the test package's DEFAULT 30s and die with a
/// bare `TimeoutException` that says nothing about what was being waited
/// for. Three landings lost a cycle to that in one evening (i22a, f95,
/// f101), each time with the product perfectly green on the re-run.
///
/// ⛔This is not 「상한을 올려 숨긴다」. The default was never chosen for a
/// rasterising test; the real bound is stated here, and the COST itself —
/// 4m27s for three cases, measured — stays open as its own round
/// (`tile-count-timeout-under-load`).
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/press_aftermath.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_tile_raster_source.dart'
    show filmSubstrateGeneration;

import '../../helpers/a_word_that_waits.dart';
import '../../helpers/poll_until.dart';
import 'timeline_frame_geometry_probe.dart';
import '../../helpers/cel_of.dart' show celNamed;

/// 🚨#29 프레임 블록 회색 깜빡임 — THE SUBSTRATE GENERATION.
///
/// A tile request captures the painter, but the painter's resolvers answer
/// from the LIVE session at drain time. The drain is serial, up to 32 deep,
/// with real async hops between rasters — so a cut switch mid-queue baked
/// the old cut's rows against the new cut's answers: a drawing shown grey,
/// stored, and served again later as a perfectly valid cache hit. And the
/// tile key carried no cut at all, so a same-id row in another cut (old
/// files written before PR #1070 carry those) could be handed this cut's
/// pixels whenever the geometry happened to match.
///
/// The generation token closes both: dead-generation requests are
/// discarded un-rastered, the generation joins the key, and — the belt —
/// the entry itself refuses to answer across generations even if the key
/// ever loses its generation segment.
///
/// ⛔The belt is load-bearing on purpose: the third test pins that
/// stale-while-revalidate WITHIN a generation still serves the old tile
/// (R26 #27 — a content edit is a new Layer instance that must find its
/// old tile), which is exactly why "different instance" alone can never
/// be the cross-generation guard.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(openAppGpuEngine);
  readTheEnginesFacesFirst();

  /// [name] as a word its tile waits for: Flutter's to raster, never baked.
  String waits(String name) => '$name$aLetterNoBundledFaceHas';

  TimelineCellExposureState stateFor(Layer layer, int frameIndex) {
    if (layer.timeline[frameIndex]?.isDrawing ?? false) {
      return TimelineCellExposureState.drawingStart;
    }
    if (coveringDrawingBlockAt(layer.timeline, frameIndex) != null) {
      return TimelineCellExposureState.held;
    }
    return TimelineCellExposureState.uncovered;
  }

  Layer blockLayer({String id = 'layer-a'}) => Layer(
    id: LayerId(id),
    name: 'A',
    frames: [Frame(id: const FrameId('f1'), duration: 1)],
    timeline: {0: const TimelineExposure.drawing(FrameId('f1'), length: 2)},
  );

  TimelineRowCellsPainter painterFor(
    Layer layer, {
    required String generation,
    TimelineGridTileStore? store,
    bool followsTheLiveCut = true,
    String? celName,
  }) {
    return TimelineRowCellsPainter(
      layer: layer,
      geometry: testFrameGeometry(
        frameCellExtent: 24,
        frameEndIndexExclusive: 40,
      ),
      crossAxisExtent: 28,
      exposureStateForLayer: stateFor,
      celForLayer: celName == null ? null : (_, _) => celNamed(celName),
      colorScheme: const ColorScheme.dark(),
      baseTextStyle: const TextStyle(fontSize: 11),
      tileStore: store,
      substrateGeneration: generation,
      followsTheLiveCut: followsTheLiveCut,
    );
  }

  setUp(TimelineGridTileStore.instance.clear);

  tearDown(TimelineGridTileStore.instance.clear);

  test('a request whose generation died before the drain is discarded — '
      'rastering it would consult resolvers that no longer describe its '
      'rows', () async {
    final store = TimelineGridTileStore.instance;
    var landings = 0;
    store.revision.addListener(() => landings += 1);

    // The gesture: cut A's row asks for a tile — queued, its word one that
    // is waited for (a paint bakes what it can in its ask, and a paint is
    // the live state's)...
    expect(
      store.tileFor(
        painter: painterFor(
          blockLayer(),
          generation: 'p:cut-a',
          store: store,
          celName: waits('cut-a'),
        ),
        spanStartIndex: 0,
        spanEndIndexExclusive: 4,
        devicePixelRatio: 1.0,
      ),
      isNull,
      reason: '⛔premise: its word is waited for, so the ask is queued',
    );
    // ...and the user switches cuts before the drain reaches it. The next
    // paint carries the new generation — that IS the liveness signal.
    final painterB = painterFor(
      blockLayer(id: 'layer-b'),
      generation: 'p:cut-b',
      store: store,
      celName: waits('cut-b'),
    );
    expect(
      store.tileFor(
        painter: painterB,
        spanStartIndex: 0,
        spanEndIndexExclusive: 4,
        devicePixelRatio: 1.0,
      ),
      isNull,
    );

    await pollUntil(() => landings > 0);
    // Let the drain finish whatever else it would do.
    await Future<void>.delayed(const Duration(milliseconds: 25));

    expect(
      landings,
      1,
      reason: 'exactly one tile landed — the dead-generation request was '
          'discarded, not rastered',
    );
    expect(
      store.tileFor(
        painter: painterB,
        spanStartIndex: 0,
        spanEndIndexExclusive: 4,
        devicePixelRatio: 1.0,
      ),
      isNotNull,
      reason: 'the live generation landed normally',
    );
    // Asked for nothing: an ask is a paint's, and would bake cut A's row as
    // the live one's.
    expect(
      store.debugRowsKept,
      1,
      reason: 'nothing was stored for the dead generation',
    );
  });

  test('a same-id row in another generation is never served this '
      'generation\'s pixels — old files carry duplicate ids across cuts', () async {
    final store = TimelineGridTileStore.instance;
    var landings = 0;
    store.revision.addListener(() => landings += 1);

    final cutA = painterFor(
      blockLayer(),
      generation: 'p:cut-a',
      store: store,
    );
    store.tileFor(
      painter: cutA,
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );
    await pollUntil(() => landings > 0);
    expect(
      store.tileFor(
        painter: cutA,
        spanStartIndex: 0,
        spanEndIndexExclusive: 4,
        devicePixelRatio: 1.0,
      ),
      isNotNull,
      reason: 'sanity: cut A owns its tile',
    );

    // Same LayerId, DIFFERENT Layer instance, different content, same
    // geometry and DPR — cut B's row in a pre-PR-#1070 file. Every
    // geometry term the stale arms compare matches; only the generation
    // says these are different worlds.
    final cutB = painterFor(
      Layer(
        id: const LayerId('layer-a'),
        name: 'A in cut B',
        frames: const [],
        timeline: const {},
      ),
      generation: 'p:cut-b',
      store: store,
    );
    final aTile = store.tileFor(
      painter: cutA,
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );
    expect(
      store.tileFor(
        painter: cutB,
        spanStartIndex: 0,
        spanEndIndexExclusive: 4,
        devicePixelRatio: 1.0,
      ),
      isNot(same(aTile)),
      reason: 'cut B must go cold rather than wear cut A\'s pixels — '
          'this is the arm that turned a mid-drain grey into a resident',
    );
  });

  test('stale-while-revalidate WITHIN a generation still serves the old '
      'tile — a content edit is a new instance that must find it (R26 #27)',
      () async {
    final store = TimelineGridTileStore.instance;
    var landings = 0;
    store.revision.addListener(() => landings += 1);

    store.tileFor(
      painter: painterFor(
        blockLayer(),
        generation: 'p:cut-a',
        store: store,
      ),
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );
    await pollUntil(() => landings > 0);

    // The same row after an edit: new instance, same id, same generation,
    // same geometry. The stale arm exists exactly for this frame.
    final edited = painterFor(
      blockLayer(),
      generation: 'p:cut-a',
      store: store,
    );
    expect(
      store.tileFor(
        painter: edited,
        spanStartIndex: 0,
        spanEndIndexExclusive: 4,
        devicePixelRatio: 1.0,
      ),
      isNotNull,
      reason: 'the generation guard must not break stale-while-revalidate '
          'inside one world — dropping to the classic pass here swaps '
          'glyph technologies for a frame',
    );
  });

  group('a row that follows no live cut — the storyboard\'s conte row, '
      'laid over the film (frame-panels-build-in-one-frame)', () {
    // 🚨EVERY ASK HERE WAITS IN THE QUEUE, AND SAYS SO (2026-11-15,
    // 검증/서피스: both pins stood green with the law taken out of the
    // store). The law is the DRAIN's — it rasters a request that waited or
    // lets it go — and a span is baked in the paint that asks wherever its
    // words are baked already (F-314; …beside-its-tiles-Q1 「(다)」). The
    // pins asked a span whose words the tests above had baked, so nothing
    // waited and nothing could die; and they read the answer with another
    // ask, which bakes it. A name Flutter rasters ([waits]) that no test
    // before it set is a word waited for — the one wait a paint has left,
    // since the engine bakes every word it can set in the ask (Q3 · Q4,
    // 11-15) — and what was kept is read without asking
    // ([TimelineGridTileStore.standInFor]).
    TimelineRowCellsPainter conteRow(
      TimelineGridTileStore store, {
      required String celName,
    }) => painterFor(
      blockLayer(id: 'conte'),
      generation: filmSubstrateGeneration,
      store: store,
      followsTheLiveCut: false,
      celName: celName,
    );

    void expectQueued(
      TimelineGridTileStore store,
      TimelineRowCellsPainter painter,
    ) => expect(
      store.tileFor(
        painter: painter,
        spanStartIndex: 0,
        spanEndIndexExclusive: 4,
        devicePixelRatio: 1.0,
      ),
      isNull,
      reason: '⛔premise: its word is waited for, so the ask waits for the '
          'drain — an ask baked in the call says nothing of the law',
    );

    Object? keptOf(
      TimelineGridTileStore store,
      TimelineRowCellsPainter painter,
    ) => store.standInFor(
      painter: painter,
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );

    test('keeps its request when a timeline row paints after it — its '
        'resolvers describe its rows whatever cut is live', () async {
      final store = TimelineGridTileStore.instance;
      var landings = 0;
      store.revision.addListener(() => landings += 1);

      // Both panels shown: the conte row asks, then a timeline row does.
      final film = conteRow(store, celName: waits('conte-first'));
      final timelineRow = painterFor(
        blockLayer(),
        generation: 'p:cut-a',
        store: store,
        celName: waits('timeline-second'),
      );
      expectQueued(store, film);
      expectQueued(store, timelineRow);

      // The drain is one serial walk: idle after a landing, it has done
      // with both requests.
      await pollUntil(() => landings > 0 && !store.debugBusy);
      PressAftermath.debugMicros = () => 0;
      PressAftermath.pressed();
      addTearDown(() {
        PressAftermath.debugMicros = null;
        PressAftermath.forget();
      });
      expect(
        keptOf(store, film),
        isNotNull,
        reason: '↩️the one live world was the timeline\'s, and the conte '
            'row\'s request died as a dead generation\'s',
      );
      expect(
        PressAftermath.lines()[1],
        startsWith(' +0 stand-in  '),
        reason: 'H121: the tiles a paint lays standing in are heard after a '
            'press',
      );
      expect(keptOf(store, timelineRow), isNotNull);
    });

    test('never takes the live world from the timeline — a timeline row\'s '
        'request survives the conte row painting after it', () async {
      final store = TimelineGridTileStore.instance;
      var landings = 0;
      store.revision.addListener(() => landings += 1);

      final timelineRow = painterFor(
        blockLayer(),
        generation: 'p:cut-a',
        store: store,
        celName: waits('timeline-first'),
      );
      final film = conteRow(store, celName: waits('conte-second'));
      expectQueued(store, timelineRow);
      expectQueued(store, film);

      // The drain is one serial walk: idle after a landing, it has done
      // with both requests.
      await pollUntil(() => landings > 0 && !store.debugBusy);
      expect(
        keptOf(store, timelineRow),
        isNotNull,
        reason: 'the conte row\'s world is no cut\'s: had its paint made it '
            'the live one, every timeline row\'s request would die',
      );
      expect(keptOf(store, film), isNotNull);
    });
  });
}
