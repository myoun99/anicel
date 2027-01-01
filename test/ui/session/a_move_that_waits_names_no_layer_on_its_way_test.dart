import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_canvas_whose_frame_is_told.dart';
import '../../helpers/a_move_lands.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_tree_goes_first.dart';

/// A cel only gone over on the way is not come to
/// (`StandingCelLayers.passing`) — asked of the moves that WAIT for their
/// pictures (`StandsWithItsPicture`), whose row and frame land together and
/// which land on the way to a newer one: the cel gone over named the layer
/// the one gone to was then stood on by, where the two share no name.
void main() {
  opensTheEnginesScreens();
  const rowA = LayerId('A');
  const rowB = LayerId('B');

  Frame cel(String id, List<String> names) => Frame(
    id: FrameId(id),
    duration: 1,
    layers: CelLayers(
      nodes: [
        for (final (at, name) in names.indexed)
          CelLayer(number: at + 1, name: name),
      ],
    ),
  );

  Layer row(LayerId id, List<Frame> cels) => Layer(
    id: id,
    name: id.value,
    frames: cels,
    timeline: {
      for (final (at, cel) in cels.indexed)
        at: TimelineExposure.drawing(cel.id, length: 1),
    },
  );

  /// The editor on the lines of row A's first cel, every cel painted and no
  /// picture of a frame kept — [solo] up on A where asked.
  Future<EditorSessionManager> up(
    WidgetTester tester, {
    required bool solo,
  }) async {
    openTestWindow(tester, const Size(1700, 900));
    theTreesScreensGo(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          initialProject: Project(
            id: const ProjectId('p'),
            name: 'Rows',
            createdAt: DateTime.utc(2027),
            tracks: [
              Track(
                id: const TrackId('t'),
                name: 'Video',
                cuts: [
                  Cut(
                    id: const CutId('c'),
                    name: '1',
                    duration: 6,
                    canvasSize: defaultCutCanvasSize,
                    layers: [
                      row(rowA, [
                        cel('a-0', ['lines', 'paint']),
                        cel('a-1', ['sky']),
                        cel('a-2', ['lines', 'paint']),
                      ]),
                      row(rowB, [
                        cel('b-0', ['sky']),
                        cel('b-1', ['sky']),
                        cel('b-2', ['lines', 'paint']),
                      ]),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final s = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    s.selectLayer(rowA);
    s.selectFrameIndex(0);
    await theMoveLands(tester, s);
    final coordinator = s.pixelEditing.coordinator!;
    for (final layer in s.requireActiveCut.layers) {
      for (final (at, frame) in layer.frames.indexed) {
        final key = s.brushFrameKeyForCut(
          s.requireActiveCut,
          layer.id,
          PictureId.first(frame.id),
        );
        final base = coordinator.currentSurfaceOf(key);
        coordinator.restoreSurfaceSnapshot(
          key,
          base.putTiles([
            (
              coord: TileCoord(x: at + (layer.id == rowA ? 0 : 3), y: 1),
              tile: BitmapTile(
                size: base.tileSize,
                pixels: Uint8List(base.tileSize * base.tileSize * 4)
                  ..fillRange(0, base.tileSize * base.tileSize * 4, 255),
              ),
            ),
          ]),
        );
      }
    }
    if (solo) {
      s.visibilitySolo.toggleLayerVisibilitySolo();
    }
    s.celLayers.standOn(const LayerId('a'), const FrameId('a-0'), 1);
    await settleAsync(tester, () => pictureIsThere(s, 0));
    await tester.pumpAndSettle();
    s.playbackRig.framePictures.store.letGoUnpinnedWhere((_) => true);
    return s;
  }

  PictureId drawnInto(EditorSessionManager s) =>
      s.editingCanvas.activeBrushEditorSelection!.pictureId;

  testWidgets('🎯the cel a row shows under the old frame, where the row waits '
      'with the frame it is pressed at', (tester) async {
    final s = await up(tester, solo: true);
    s.standOnRow(const LayerRowAddress(rowB), frameIndex: 2);
    expect(
      (s.standsWithItsPicture.waitsFor.value, s.activeLayerId),
      (2, rowA),
      reason: '⛔premise: it waits',
    );
    await theMoveLands(tester, s);
    expect((s.activeLayerId, s.currentFrameIndex), (rowB, 2));
    expect(drawnInto(s), PictureId.at(const FrameId('b-2'), 1));
  });

  testWidgets('🎯the frame shown on the way to a newer one', (tester) async {
    final s = await up(tester, solo: false);
    final screen = aCanvasToldOf(s)..drawnAhead = [];
    s.selectFrameIndex(1);
    await settleAsync(tester, () => screen.drawnAhead!.isNotEmpty);
    s.selectFrameIndex(2);
    screen.drawnAhead!.single.whole.complete();
    await settleAsync(tester, () => s.currentFrameIndex == 1);
    expect(
      (s.currentFrameIndex, s.standsWithItsPicture.waitsFor.value),
      (1, 2),
      reason: '⛔premise: it lands on the way',
    );
    await settleAsync(tester, () => screen.drawnAhead!.length == 2);
    screen.drawnAhead!.last.whole.complete();
    await theMoveLands(tester, s);
    expect(s.currentFrameIndex, 2);
    expect(drawnInto(s), PictureId.at(const FrameId('a-2'), 1));
  });
}
