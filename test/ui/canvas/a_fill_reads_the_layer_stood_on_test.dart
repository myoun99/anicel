import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_fill_on_a_session.dart';
import '../../helpers/a_fill_on_the_engine.dart';
import '../../helpers/fill_pieces.dart';

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): in a cel of
/// several layers the fill's 「현재 레이어」 is the one stood on, as Clip
/// Studio's is — and 「보이는 것 전부」 still all that shows.
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 8, height: 8);
  const ink = LayerId('ink');
  const black = [0, 0, 0, 255];

  test('🎯a box drawn on one layer holds a fill that reads it, and not one '
      'that reads the other', () async {
    final session = sessionOfRows(
      [
        rowWithLayersHung(drawingRow('ink'), {
          theCel: CelLayers(
            nodes: const [CelLayer.first, CelLayer(number: 2)],
          ),
        }),
      ],
      canvasSize: canvasSize,
      cels: {
        (ink, theCel): celOfPixels(canvasSize, {
          for (var x = 2; x <= 5; x += 1) ...{(x, 2): black, (x, 5): black},
          for (var y = 3; y <= 4; y += 1) ...{(2, y): black, (5, y): black},
        }),
      },
      standOn: ink,
    );
    Future<(int, int)> filled(CanvasReadSource source, int on) async {
      session.standingCelLayers.pick(ink, theCel, on);
      final range = await fillPressedOn(
        session,
        CanvasPoint(x: 3, y: 3),
        options: FloodFillOptions(
          expandPx: 0,
          antiAlias: false,
          source: source,
        ),
      );
      final box = piecesBox(range?.dabsIn(0xFF3366CC) ?? const []);
      return (box.width, box.height);
    }

    expect(await filled(CanvasReadSource.layer, 1), (2, 2));
    expect(await filled(CanvasReadSource.layer, 2), (8, 8));
    expect(await filled(CanvasReadSource.display, 2), (2, 2));
  });
}
