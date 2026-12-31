import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/import/raster_cel_import.dart'
    show bakeCelSurface;
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/the_frame_as_it_stands.dart';

/// 🚨THE ROW A PEN IS ON IS DRAWN BY THE PEN'S PAINTER ONLY WHERE THE
/// PAINTER HOLDS THAT ROW'S OWN CEL (card a-cel-holds-layers-of-its-own;
/// 검증/서피스 2026-12-31): the rows are asked of the session and the
/// painter of the canvas, and for as long as the two stood on different
/// layers of a cel, a stroke laid down again drew the one's picture in the
/// other's place — kept, as the frame's own picture, wherever the stroke
/// had changed.
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 8, height: 8);
  const red = [255, 0, 0, 255];
  const blue = [0, 0, 255, 255];
  const first = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('row'),
    pictureId: PictureId.first(FrameId('cel')),
  );

  /// What the row [row] says it is shows, its stored picture red, under a
  /// painter that holds [held]'s, blue.
  Future<List<int>> shown(
    WidgetTester tester, {
    required BrushFrameKey? row,
    required BrushFrameKey? held,
  }) async {
    final store = BrushFrameStore();
    bakeCelSurface(store, first, aCelFilled(canvasSize, red));
    final screen = GlobalKey();
    await tester.pumpWidget(
      onAScreen(
        screen,
        size: const Size(8, 8),
        under: const Color(0xFFFFFFFF),
        view: TheFrameAsItStands(
          nodes: [
            CompositeLeaf<CanvasStackRow>(
              CanvasActiveLayerRow(opacity: 1, frameKey: row),
            ),
          ],
          imageCache: LayerFrameImageCache(frameStore: store),
          canvasSize: canvasSize,
          viewport: CanvasViewport(),
          activeSurfacePainter: BitmapSurfacePainter(
            surface: aCelFilled(canvasSize, blue),
            showTransparentBackground: false,
            lineage: held?.cel,
          ),
        ),
      ),
    );
    final shot = await shotOf(tester, screen);
    final middle = (shot.rgba.length ~/ 4 ~/ shot.width ~/ 2) * shot.width +
        shot.width ~/ 2;
    return shot.rgba.sublist(middle * 4, middle * 4 + 4);
  }

  testWidgets('🎯the row whose cel the painter holds is drawn by it, and the '
      'row of another layer of that cel by what is stored', (tester) async {
    expect(await shown(tester, row: first, held: first), blue);
    expect(await shown(tester, row: first, held: first.atLayer(2)), red);
  });

  testWidgets('a row that names no cel, and a painter that names none, are '
      'taken as each other\'s', (tester) async {
    expect(await shown(tester, row: null, held: first), blue);
    expect(await shown(tester, row: first, held: null), blue);
  });
}
