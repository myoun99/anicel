import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_picture.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';

import '../../helpers/painted_glyph_boxes.dart';
import '../../helpers/tiles_laid.dart';
import 'tile_store_idle.dart';
import 'timeline_frame_geometry_probe.dart';

/// 🗣️F-658-Q3 (유저 2026-12-08 「칸마다 진짜 그림을 빠르게 — 구조로」): EVERY
/// STEP OF A ZOOM IS BAKED IN THE PAINT THAT ASKS, at the cell extent it
/// stands at — no tile of another extent stands in, scaled, and nothing
/// waits for the zoom to stop.
///
/// ↩️zoom-step-lays-out-five-times-the-07-25-count-Q1 (유저 2026-10-30
/// 「줌이 멈출 때까지 늘린 옛 타일만 보여 준다」): a step showed the row's kept
/// tiles scaled within twice their extent and rastered the span 0.15 s after
/// the zoom stood still (this file's `a_zoom_bakes_its_tiles_once_it_stops`
/// before). Q3 kept it till the true cells came fast; they came faster than
/// it (`TimelineGridTileStore.tileFor` has the numbers).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(openAppGpuEngine);

  final store = TimelineGridTileStore.instance;
  var landings = 0;
  void landed() => landings += 1;

  TimelineCellExposureState stateFor(Layer layer, int frameIndex) {
    if (layer.timeline[frameIndex]?.isDrawing ?? false) {
      return TimelineCellExposureState.drawingStart;
    }
    if (coveringDrawingBlockAt(layer.timeline, frameIndex) != null) {
      return TimelineCellExposureState.held;
    }
    return TimelineCellExposureState.uncovered;
  }

  final layer = Layer(
    id: const LayerId('layer-a'),
    name: 'A',
    frames: [Frame(id: const FrameId('f1'), duration: 1)],
    timeline: {0: const TimelineExposure.drawing(FrameId('f1'), length: 2)},
  );

  TimelineRowCellsPainter at(double extent) => TimelineRowCellsPainter(
    layer: layer,
    geometry: testFrameGeometry(
      frameCellExtent: extent,
      frameEndIndexExclusive: 40,
    ),
    crossAxisExtent: 28,
    exposureStateForLayer: stateFor,
    colorScheme: const ColorScheme.dark(),
    baseTextStyle: const TextStyle(fontSize: 11),
    tileStore: store,
  );

  /// The tile of the span from 0 four cells long, its cells [extent].
  TimelineGridTilePicture? ask(double extent) => store.tileFor(
    painter: at(extent),
    spanStartIndex: 0,
    spanEndIndexExclusive: 4,
    devicePixelRatio: 2.0,
  );

  const extents = [24.0, 20.0, 16.0, 14.0, 12.0, 10.0, 24.0];

  // ⛔전제: every word this file sets, baked once — a word never seen is the
  // one wait a span's ask has left, which the tests below would otherwise
  // meet in whichever of them runs first.
  setUpAll(() async {
    for (final extent in extents.toSet()) {
      final painter = at(extent);
      for (final (spans, ratio) in [
        (painter.tileSpans.shown, painter.devicePixelRatio),
        (const [(0, 4)], 2.0),
      ]) {
        for (final (start, end) in spans) {
          store.tileFor(
            painter: painter,
            spanStartIndex: start,
            spanEndIndexExclusive: end,
            devicePixelRatio: ratio,
          );
        }
      }
      await tileStoreIdle(store);
      store.clear();
    }
  });

  setUp(() {
    store.clear();
    store.revision.addListener(landed);
    landings = 0;
  });

  tearDown(() {
    store.revision.removeListener(landed);
    store.clear();
  });

  test('each step is baked in its ask at the extent it stands at — within '
      'twice the last tile\'s extent as past it — and nothing waits', () async {
    TimelineGridTilePicture? last;
    for (final extent in extents) {
      final before = landings;
      final tile = ask(extent);
      expect(tile, isNotNull, reason: 'at $extent px: baked in the ask');
      expect(tile!.width, 4 * extent * 2, reason: 'at $extent px');
      expect(tile, isNot(same(last)), reason: 'at $extent px: no stand-in');
      expect(landings, before + 1, reason: 'at $extent px: one bake');
      last = tile;
    }
    expect(store.debugBusy, isFalse, reason: 'nothing queued for a stop');
  });

  test('🚨a step that cuts the row into other spans lays each of them baked '
      'there, none of the tiles it kept', () async {
    expect(
      at(20).tileSpans.shown,
      isNot(at(24).tileSpans.shown),
      reason: '⛔전제: the step cuts the row into other spans',
    );
    final kept = tilesLaidBy(
      () => at(24).paint(PaintedGlyphBoxes(), const Size(40 * 24, 28)),
    );
    expect(
      kept,
      hasLength(at(24).tileSpans.shown.length),
      reason: '⛔전제: every span is tiled',
    );
    final before = landings;

    final step = tilesLaidBy(
      () => at(20).paint(PaintedGlyphBoxes(), const Size(40 * 20, 28)),
    );
    expect(
      step.map((draw) => draw.picture).toSet().intersection(
        kept.map((draw) => draw.picture).toSet(),
      ),
      isEmpty,
      reason: 'none of the tiles kept at 24 px',
    );
    expect(
      [for (final draw in step) draw.from],
      [for (final draw in step) Offset.zero & draw.picture.drawn],
      reason: 'each tile whole, its own span\'s',
    );
    expect(
      [for (final draw in step) (draw.onto.left, draw.onto.right)],
      [
        for (final (start, end) in at(20).tileSpans.shown)
          (start * 20.0, end * 20.0),
      ],
      reason: 'over the frames of its span at 20 px, edge to edge',
    );
    expect(
      landings - before,
      at(20).tileSpans.shown.length,
      reason: 'each span baked in the paint',
    );
    expect(store.debugBusy, isFalse, reason: 'nothing queued for a stop');
  });
}
