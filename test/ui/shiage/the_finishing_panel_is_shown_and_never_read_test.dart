import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/shiage/shiage_view.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_fill_on_a_session.dart';
import '../../helpers/a_fill_on_the_engine.dart';
import '../../helpers/fill_pieces.dart';

/// 🗣️I-213 (유저 2026-12-10, 「시아게 기능용 패널」): what the finishing panel
/// shows the canvas as rides the page a screen shows a frame on — its paper
/// (② 「캔버스 용지색 간단 전환」) and its look of the rows (① 「그림을 한
/// 색으로」) — and nothing that reads the picture reads it: the project keeps
/// its paper, and a fill the rows' own colours.
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 8, height: 8);
  const ink = LayerId('ink');
  const paint = LayerId('paint');
  const exact = FloodFillOptions(expandPx: 0, antiAlias: false);

  /// The canvas's left half red and its right half green, on [ink]; an
  /// empty [paint] row over it.
  EditorSessionManager halves({LayerId standOn = ink}) => sessionOfRows(
    [drawingRow('ink'), drawingRow('paint')],
    canvasSize: canvasSize,
    cels: {
      (ink, theCel): celOfPixels(canvasSize, {
        for (var y = 0; y < 8; y += 1)
          for (var x = 0; x < 8; x += 1)
            (x, y): x < 4 ? const [255, 0, 0, 255] : const [0, 255, 0, 255],
      }),
    },
    standOn: standOn,
  );

  DemandedPicture shownBy(EditorSessionManager session) => (
    cut: session.requireActiveCut,
    frameIndex: 0,
    paintPaper: true,
    ghosts: FrameGhosts.none,
  );

  test('a fill reads the rows\' own colours, the drawing shown in one '
      'colour', () async {
    final session = halves();
    session.shiageView.value = const ShiageView(
      oneColour: true,
      source: CanvasReadSource.display,
    );
    expect(
      session.playbackRig.framePictures.pageOf(shownBy(session)).look,
      isNotNull,
      reason: 'the canvas shows the one colour',
    );

    final dabs =
        (await fillPressedOn(
          session,
          CanvasPoint(x: 1, y: 1),
          options: exact.copyWith(source: CanvasReadSource.display),
        ))?.dabsIn(0xFF3366CC) ??
        const [];
    final box = piecesBox(dabs);

    expect((box.width, box.height), (4, 8), reason: 'the red half alone');
  });

  test('the paper the canvas shows is the panel\'s, the project\'s kept', () {
    final session = halves();
    final held = session.repository.requireProject().background;
    ProjectBackground shown() =>
        session.playbackRig.framePictures.pageOf(shownBy(session))
            .paperBackground;

    expect(shown(), held);

    session.shiageView.value = const ShiageView(
      paper: true,
      paperArgb: 0xFF404040,
    );

    expect(shown(), const ProjectBackground.color(0xFF404040));
    expect(session.repository.requireProject().background, held);
    expect(session.projectSettings.shownPlanes.paper, held);
    expect(session.playbackRig.paperShown, shown());
  });

  test('looking at the layer stood on, standing on another is another '
      'page', () {
    final session = halves();
    session.shiageView.value = const ShiageView(oneColour: true);
    final onInk = session.playbackRig.framePictures.pageOf(shownBy(session));

    session.selectLayer(paint);

    expect(
      session.playbackRig.framePictures.pageOf(shownBy(session)),
      isNot(onInk),
    );
  });
}
