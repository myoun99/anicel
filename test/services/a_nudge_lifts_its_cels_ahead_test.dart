import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show debugWaitsHere, gpuTileSide;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/piece_landing.dart';
import 'package:anicel/src/services/selection_lift.dart'
    show debugSelectionLiftsBuilt;
import 'package:anicel/src/services/selection_nudge.dart';

/// 🚨A NUDGE'S CELS ARE LIFTED AHEAD OF ITS STEP, THE GPU NOT WAITED FOR
/// (card the-ui-isolate-still-waits-for-the-gpu-in-places, cell ③): the
/// press lifted every cel it names twice — what the window loses, what
/// comes into it —, the UI's thread waiting for the GPU each time, before
/// there was a step whose work could go ahead of it. What the slide leaves
/// is the pill's own pins
/// (the_selection_pill_nudges_the_picture_inside_the_marquee_test.dart).
void main() {
  // The engine's grid: a lift there is the engine's.
  final tileSize = gpuTileSide;
  final canvasSize = CanvasSize(width: tileSize * 2, height: tileSize * 2);

  BrushFrameKey key(String frameId) => BrushFrameKey(
    projectId: const ProjectId('project'),
    trackId: const TrackId('track'),
    cutId: const CutId('cut'),
    layerId: const LayerId('layer'),
    pictureId: PictureId.first(FrameId(frameId)),
  );

  final cels = [key('frame-a'), key('frame-b'), key('frame-c')];
  const red = [255, 0, 0, 255];
  const blue = [0, 0, 255, 255];
  const nothing = [0, 0, 0, 0];

  /// [cel] holding [dots] alone, each a pixel at its spot.
  void draw(
    BrushFrameEditingCoordinator coordinator,
    BrushFrameKey cel,
    Map<(int, int), List<int>> dots,
  ) {
    final pixels = Uint8List(tileSize * tileSize * 4);
    for (final MapEntry(key: (x, y), value: rgba) in dots.entries) {
      final at = (y * tileSize + x) * 4;
      pixels.setRange(at, at + 4, rgba);
    }
    coordinator.restoreSurfaceSnapshot(
      cel,
      BitmapSurface(
        canvasSize: canvasSize,
        tileSize: tileSize,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(size: tileSize, pixels: pixels),
        },
      ),
    );
  }

  /// Three cels, each red inside the window and blue just left of it.
  BrushFrameEditingCoordinator seeded() {
    final coordinator = BrushFrameEditingCoordinator(
      initialFrameKey: cels.first,
      frameStore: BrushFrameStore(),
      sessionStore: BrushFrameEditSessionStore(
        canvasSize: canvasSize,
        tileSize: tileSize,
      ),
      historyPolicy: const BrushHistoryPolicy(retainedSessionLimit: 4),
    );
    for (final cel in cels) {
      draw(coordinator, cel, {(15, 15): red, (9, 15): blue});
    }
    return coordinator;
  }

  /// The slide a pixel to the right inside [10, 20) × [10, 20), or of every
  /// cel's [whole] picture.
  SelectionNudge nudged(
    BrushFrameEditingCoordinator coordinator, {
    bool whole = false,
  }) => SelectionNudge(
    coordinator: coordinator,
    ground: PieceGround(
      cels: cels,
      placementOf: (_) => null,
      selection: whole
          ? null
          : CanvasSelectionRegion.shape(
              CanvasSelectionShape.rect(
                left: 10,
                top: 10,
                right: 20,
                bottom: 20,
              ),
            ),
    ),
    by: (dx: 1, dy: 0),
  );

  void step(SelectionNudge nudge) {
    for (final landing in nudge.landings()) {
      landing.execute();
    }
  }

  /// Every cel's top-left tile, byte for byte.
  List<List<int>> pixelsOf(BrushFrameEditingCoordinator coordinator) => [
    for (final cel in cels)
      coordinator
          .currentSurfaceOf(cel)
          .tileAt(TileCoord(x: 0, y: 0))!
          .readPixels((_, view) => List<int>.of(view)),
  ];

  List<int> at(List<int> bytes, int x, int y) =>
      bytes.sublist((y * tileSize + x) * 4, (y * tileSize + x) * 4 + 4);

  test('the whole of a cel is lifted once, ahead as where it stands, and '
      'goes as it is', () async {
    for (final ahead in [true, false]) {
      final coordinator = seeded();
      final nudge = nudged(coordinator, whole: true);
      final lifts = debugSelectionLiftsBuilt;
      if (ahead) {
        await nudge.workAhead((_) {});
      }
      step(nudge);
      expect(debugSelectionLiftsBuilt - lifts, cels.length);
      for (final bytes in pixelsOf(coordinator)) {
        expect(
          [for (final x in [9, 10, 15, 16]) at(bytes, x, 15)],
          [
            [0, 0, 0, 0],
            blue,
            [0, 0, 0, 0],
            red,
          ],
        );
      }
    }
  });

  test('🚨every cel is lifted ahead with no wait for the GPU here, and the '
      'step lifts none — and lands what a step with none ahead lands', () async {
    final bare = seeded();
    final waits = debugWaitsHere;
    step(nudged(bare));
    expect(
      debugWaitsHere,
      greaterThan(waits),
      reason: '⛔premise: a cel lifted where it stands waits',
    );

    final coordinator = seeded();
    final nudge = nudged(coordinator);
    final (before, lifts) = (debugWaitsHere, debugSelectionLiftsBuilt);
    final told = <double>[];
    await nudge.workAhead(told.add);
    expect(debugWaitsHere, before, reason: 'a wait for the GPU here');
    expect(debugSelectionLiftsBuilt - lifts, 6, reason: 'two a cel');
    expect(told.last, 1);

    step(nudge);
    expect(debugWaitsHere, before, reason: 'the step waits for none either');
    expect(debugSelectionLiftsBuilt - lifts, 6, reason: 'the step lifts none');

    final slid = pixelsOf(coordinator);
    expect(slid, pixelsOf(bare));
    for (final cel in slid) {
      expect(
        [at(cel, 16, 15), at(cel, 15, 15), at(cel, 10, 15), at(cel, 9, 15)],
        [red, nothing, blue, blue],
      );
    }
  });

  test('a cel drawn on since it was lifted is lifted again by the step', () async {
    final coordinator = seeded();
    final nudge = nudged(coordinator);
    await nudge.workAhead((_) {});
    draw(coordinator, cels[1], {(12, 12): red});
    final lifts = debugSelectionLiftsBuilt;

    step(nudge);

    expect(debugSelectionLiftsBuilt - lifts, 2, reason: 'that cel alone');
    final slid = pixelsOf(coordinator);
    expect([at(slid[1], 13, 12), at(slid[1], 16, 15)], [red, nothing]);
    expect(at(slid[0], 16, 15), red);
  });

  test('a step taken before its work is through lands every cel, and the '
      'work goes no further', () async {
    final coordinator = seeded();
    final nudge = nudged(coordinator);
    final lifts = debugSelectionLiftsBuilt;
    final work = nudge.workAhead((_) {});

    step(nudge);
    await work;

    expect(debugSelectionLiftsBuilt - lifts, 6, reason: 'the step\'s own');
    for (final cel in pixelsOf(coordinator)) {
      expect([at(cel, 16, 15), at(cel, 15, 15)], [red, nothing]);
    }
  });

  test('a cel the slide changes nothing of lands nothing, ahead or not', () async {
    final coordinator = seeded();
    draw(coordinator, cels[1], {(30, 30): red});
    expect(nudged(coordinator).landings(), hasLength(2));
    final nudge = nudged(coordinator);
    await nudge.workAhead((_) {});
    expect(nudge.landings(), hasLength(2));
  });
}
