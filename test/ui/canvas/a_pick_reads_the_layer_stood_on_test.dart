import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_fill_on_a_session.dart';

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): the eyedropper's
/// 「현재 레이어」 is the layer of the cel stood on, through the app's own
/// canvas.
void main() {
  opensTheEnginesScreens();

  testWidgets('🎯the canvas picks off the layer stood on, or off all that '
      'shows', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final row = session.activeLayer!;
    session.repository.replaceLayer(
      layer: rowWithLayersHung(
        row.copyWith(
          frames: drawingRow('x').frames,
          timeline: drawingRow('x').timeline,
        ),
        {
          theCel: CelLayers(
            nodes: const [CelLayer.first, CelLayer(number: 2)],
          ),
        },
      ),
    );
    session.selectFrameIndex(0);
    final cut = session.requireActiveCut;
    for (final (number, rgba) in [
      (1, [255, 0, 0, 255]),
      (2, [0, 0, 255, 255]),
    ]) {
      session.renderCaches.brushFrameStore.storeBakedSurface(
        session.brushFrameKeyForCut(
          cut,
          row.id,
          PictureId.at(theCel, number),
        ),
        aCelFilled(cut.canvasSize, rgba),
      );
    }
    await tester.pumpAndSettle();
    final source =
        tester
                .widget<EditorCanvasArea>(find.byType(EditorCanvasArea).first)
                .eyedropperSource!
            as ValueNotifier<CanvasReadSource>;
    int? picked(CanvasReadSource reads, int on) {
      source.value = reads;
      session.standingCelLayers.pick(row.id, theCel, on);
      final open = tester
          .widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel).first)
          .openColourSampler!;
      return open()(CanvasPoint(x: 3, y: 3), (_, _) => null);
    }

    expect(picked(CanvasReadSource.display, 1), 0xFF0000FF);
    expect(picked(CanvasReadSource.layer, 1), 0xFFFF0000);
    expect(picked(CanvasReadSource.layer, 2), 0xFF0000FF);
  });
}
