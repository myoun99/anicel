import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_fill_on_a_session.dart';
import '../../helpers/a_fill_on_the_engine.dart';
import '../../helpers/a_plugin_that_shifts.dart';
import '../../helpers/fill_pieces.dart';

/// 🗣️lens-blur-sends-every-band-in-one-submit-Q3 b (유저 2026-12-18):
/// 「켠 채 읽는다(화면과 같은 그림)」 — a fill reads a row through the steps
/// its chain runs apart, a plug-in's and a lens blur's, as the row shows:
/// a wall a plug-in moves walls the fill where it shows, not where it is
/// drawn. ↩️Each step was drawn as if off (the session's rule as the fill
/// came to the engine, 2026-11-12).
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 64, height: 8);
  const ink = LayerId('ink');

  testWidgets('a wall a plug-in moves walls a fill where it shows', (
    tester,
  ) async {
    final plugins = await installedShiftingFxPlugin(tester, by: 30);
    await tester.runAsync(() async {
      final session = sessionOfRows(
        [
          drawingRow(
            'ink',
          ).copyWith(effects: [shiftingFxPluginLayerEffect()]),
        ],
        canvasSize: canvasSize,
        // A wall drawn at x = 10, shown 30 to the right of it.
        cels: {
          (ink, theCel): celOfPixels(canvasSize, {
            for (var y = 0; y < canvasSize.height; y += 1)
              (10, y): const [0, 0, 0, 255],
          }),
        },
        standOn: ink,
        fxPlugins: plugins,
      );
      final range = await fillPressedOn(
        session,
        CanvasPoint(x: 20, y: 2),
        options: const FloodFillOptions(expandPx: 0, antiAlias: false),
      );
      final dabs = range?.dabsIn(0xFF3366CC) ?? const [];

      expect(
        piecesAlphaAt(dabs, 5, 2),
        255,
        reason: 'no wall where it is drawn, as it shows',
      );
      expect(piecesAlphaAt(dabs, 40, 2), 0, reason: 'the wall where it shows');
      expect(piecesAlphaAt(dabs, 50, 2), 0, reason: 'past it, walled off');
    });
  });
}
