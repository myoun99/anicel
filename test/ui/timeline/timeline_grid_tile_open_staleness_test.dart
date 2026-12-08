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

import 'package:flutter/foundation.dart' show ValueNotifier, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/timeline/timeline_cel_content_source.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';

import '../../helpers/poll_until.dart';
import '../../helpers/tiles_drawn_off_the_paint.dart';
import 'timeline_frame_geometry_probe.dart';

/// The OPEN-STALENESS residency law (device report 2026-08-17: old-format
/// file opened, some rows' block bodies dark/short from the first frame; a
/// cut switch away and back did NOT repair; activating the layer did).
///
/// #1076 closed the CROSS-GENERATION TOCTOU: a request whose (project,
/// cut) generation died before the drain is discarded un-rastered. That
/// discard is airtight for the CHECK — and it was not, until this round,
/// for the revision STAMP. `_drain` used to store the entry with a LIVE
/// read of `painter.celContentRevision` AFTER `await _raster(...)`, while
/// the content answers were sampled synchronously at raster START (the
/// substrate emit). The raster suspends between the two — the glyph A8
/// bake's `toByteData` and the `ImmutableBuffer` upload are real awaits —
/// so a `celHasContentForLayer` crossing whose bump landed inside that
/// window produced a tile whose PIXELS describe revision N under a STAMP
/// of N+1. `_TileEntry.matches` compares the NUMBER, so the poisoned tile
/// was served as fresh forever: the LRU survives cut trips (capacity 768,
/// `clear()` is test-only) and the generation token is the pure string
/// 'projectId:cutId', reproduced exactly on return. Only the NEXT bump
/// (first pen-down, any later crossing) healed it — the device's
/// "activating the layer fixes it".
///
/// THE LAW THIS PINS: the entry is stamped with the revision `_raster`
/// SAMPLED in the same synchronous block as its content reads — pixels
/// and stamp can never disagree. A crossing that straddles the raster
/// costs exactly one bake, in the ask that next finds the tile stale
/// (↩️it was a stale-while-revalidate beat until F-314 baked such a span
/// in the ask), and then the resident tile is honest: no revalidation
/// storm, and a cut trip serves it back with no repair needed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(openAppGpuEngine);

  TimelineCellExposureState stateFor(Layer layer, int frameIndex) {
    if (layer.timeline[frameIndex]?.isDrawing ?? false) {
      return TimelineCellExposureState.drawingStart;
    }
    if (coveringDrawingBlockAt(layer.timeline, frameIndex) != null) {
      return TimelineCellExposureState.held;
    }
    return TimelineCellExposureState.uncovered;
  }

  // One drawing block covering cells 0..7 — the probed span sits inside one
  // hold, and asks the content question of its first cell, then of the
  // stretch after it (I-22: a row asks a stretch once, not every cell).
  Layer blockLayer({String id = 'layer-a'}) => Layer(
    id: LayerId(id),
    name: 'A',
    frames: [Frame(id: const FrameId('f1'), duration: 1)],
    timeline: {0: const TimelineExposure.drawing(FrameId('f1'), length: 8)},
  );

  setUp(TimelineGridTileStore.instance.clear);

  tearDown(TimelineGridTileStore.instance.clear);

  test('a crossing that lands inside the raster window stamps the SAMPLED '
      'revision: the straddled tile is baked again once, in the ask that '
      'finds it stale, against live answers, and never resident-poisoned '
      '(a cut trip needs no repair)', () async {
    final store = TimelineGridTileStore.instance;
    final drawnOff = countTilesDrawnOffThePaint(store);
    var landings = 0;
    store.revision.addListener(() => landings += 1);
    Future<void> waitForLandings(int n) async {
      final landed = await pollUntil(
        () => landings >= n,
        beat: const Duration(milliseconds: 5),
      );
      if (!landed) {
        fail('timed out waiting for tile landing #$n (have $landings)');
      }
    }

    // The content source, wired the way timeline_tab_host wires the
    // session's: a fact resolver plus the revision that bumps whenever
    // the fact can have changed. `hasContent` starts FALSE — the state a
    // file-backed cel shows any consumer that asks before its
    // registration/crossing lands.
    var hasContent = false;
    var flipAtFrame = -1;
    final revision = ValueNotifier<int>(0);
    final celContent = TimelineCelContentSource(
      hasContent: (layer, frameIndex) {
        if (frameIndex == flipAtFrame && !hasContent) {
          // The crossing lands while the drain is INSIDE `_raster`:
          // cell 0 of the span already answered "empty" into the op
          // stream, and the store bumps its revision exactly as
          // BrushFrameStore._noteCelContent does. The entry stamp is
          // read only after the raster's awaits, so it will carry the
          // POST-crossing value over the PRE-crossing pixels.
          hasContent = true;
          revision.value += 1;
        }
        return hasContent;
      },
      cannotRead: (_, _) => false,
      revision: CelContentRevision.everyRow(revision),
    );

    /// [layer]'s row in the (project, cut) [world].
    TimelineRowCellsPainter painterIn(String world, Layer layer) =>
        TimelineRowCellsPainter(
          layer: layer,
          geometry: testFrameGeometry(
            frameCellExtent: 24,
            frameEndIndexExclusive: 40,
          ),
          crossAxisExtent: 28,
          exposureStateForLayer: stateFor,
          celContent: celContent,
          colorScheme: const ColorScheme.dark(),
          baseTextStyle: const TextStyle(fontSize: 11),
          tileStore: store,
          substrateGeneration: world,
        );
    final layerA = blockLayer();
    final painterA = painterIn('p:cut-a', layerA);

    // A warm-up rasters only for the live world, which is the one a paint
    // last asked in: cut A's — the span beside the probed one, baked in its
    // ask, and not counted. By a painter of its own: the span beside asks
    // the probed span's stretch too, and a row asks what a cel holds once —
    // asked by the probed row's painter, no crossing could land in the
    // raster.
    store.tileFor(
      painter: painterIn('p:cut-a', layerA),
      spanStartIndex: 4,
      spanEndIndexExclusive: 8,
      devicePixelRatio: 1.0,
    );
    landings = 0;

    flipAtFrame = 1; // the stretch after the first cell of [0, 4)
    // Warmed: a raster off the paint, whose awaits a crossing lands among —
    // a paint bakes a cold span in its ask, with none.
    store.warmAhead(
      painter: painterA,
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );
    await waitForLandings(1);
    expect(
      revision.value,
      1,
      reason: 'sanity: the crossing really landed inside the raster',
    );

    expect(drawnOff(), 1, reason: 'premise: the drain drew it');
    // The straddled tile as an ask from the world its stamp names sees it:
    // a fresh hit, which reads no answer.
    revision.value = 0;
    final straddled = store.tileFor(
      painter: painterA,
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );
    revision.value = 1;
    expect(landings, 1, reason: 'premise: served, not baked');
    final staleBytes = straddled!.picture.read();

    // The tile's pixels describe revision 0 (cells 0..2 baked with the
    // empty-cel tint) and — the fix — its stamp says so too: `_raster`
    // returned the revision it sampled beside its content reads and
    // `_drain` stamped that. `matches()` now fails against the live
    // revision 1, so this ask finds the tile STALE and bakes the span
    // against live answers in itself (F-314). Pre-fix this was the
    // poisoning: a live stamp read after the raster's awaits said revision
    // 1 over revision-0 pixels, the ask was a perfectly FRESH hit, and the
    // straddled pixels stayed resident.
    final healed = store.tileFor(
      painter: painterA,
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );
    expect(
      landings,
      2,
      reason: 'the ask found the straddled tile stale and baked it again',
    );
    expect(healed, isNotNull);
    expect(drawnOff(), 1, reason: 'drawn in the ask, none off the paint');
    final healedBytes = healed!.picture.read();
    // The pixels really were different worlds: the straddled tile
    // carried the empty block (its hollow look, I-129) over cells
    // 0..2, the healed one carries the full paper. This is the assertion
    // that pins "the resident tile was WRONG", not merely "old".
    expect(
      listEquals(staleBytes, healedBytes),
      isFalse,
      reason:
          'the straddled tile\'s pixels described the pre-crossing world '
          '(empty-cel tint), the healed tile the post-crossing one',
    );

    // And the honest stamp is QUIESCENT: the healed entry carries the
    // revision its raster sampled (1, unchanged since), so serving it is
    // a fresh hit — no revalidation storm.
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(
      landings,
      2,
      reason:
          'exactly one repair: the sampled stamp matches the live '
          'revision, so nothing keeps re-rastering',
    );

    // ---- the cut trip (device observation was "navigating to another
    // cut and back does NOT repair" — with the honest stamp there is
    // nothing left TO repair, and the trip schedules nothing) ------------
    final painterB = painterIn('p:cut-b', blockLayer(id: 'layer-b'));
    store.tileFor(
      painter: painterB,
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );
    await waitForLandings(3);

    final backHome = store.tileFor(
      painter: painterA,
      spanStartIndex: 0,
      spanEndIndexExclusive: 4,
      devicePixelRatio: 1.0,
    );
    expect(
      identical(backHome, healed),
      isTrue,
      reason:
          'returning serves the honest resident tile as a valid hit — '
          'the LRU survived the trip and the pure-string generation is '
          'reproduced exactly, which is only safe now that pixels and '
          'stamp cannot disagree',
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(landings, 3, reason: 'the trip needed no repair');
  });
}
