import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/mesh_shape.dart';
import 'package:anicel/src/models/mesh_surface.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// fx Mesh Warp as the engine lays it: at every place of the paper the colour
/// the picture had where its mesh carried it from.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = fourTilesSide;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() => composite.free());

  // Of each pixel how far across and down it lies.
  final places = aPictureOfFourTiles((x, y) => [x, y, 0, 255]);

  MeshShape carried(List<((int, int), int, CanvasPoint)> handles) => handles
      .fold(
        MeshShape.atRest,
        (shape, handle) => shape.carriedOn(
          handle.$2,
          columns: handle.$1.$1,
          rows: handle.$1.$2,
          by: handle.$3,
        ),
      );

  final meshes = {
    'one handle of a few': carried([
      ((3, 3), 5, CanvasPoint(x: 0.1, y: 0.08)),
    ]),
    'a corner drawn in': carried([
      ((3, 3), 0, CanvasPoint(x: 0.12, y: 0.1)),
    ]),
    'few and many over one another': carried([
      ((2, 2), 4, CanvasPoint(x: -0.1, y: 0.06)),
      ((7, 5), 19, CanvasPoint(x: 0.03, y: 0.03)),
      ((7, 5), 29, CanvasPoint(x: -0.02, y: 0.03)),
    ]),
  };

  for (final MapEntry(key: name, value: mesh) in meshes.entries) {
    test('$name: every place is drawn where it is carried', () async {
      final out = await aRowLaidOnTheEngine(composite, letters, places, [
        fx(EffectKind.meshWarp, const {}, handDrawn: {meshId: mesh}),
      ]);
      final surface = MeshSurface(mesh);
      var seen = 0;
      for (var down = 1; down < 32; down += 1) {
        for (var across = 1; across < 32; across += 1) {
          final (u, v) = (across / 32, down / 32);
          final to = surface.goes(CanvasPoint(x: u, y: v));
          final (x, y) = ((to.x * side).floor(), (to.y * side).floor());
          if (x < 0 || y < 0 || x >= side || y >= side) {
            continue;
          }
          final at = (y * side + x) * 4;
          // What of a pixel its middle lies off that place, by how fast the
          // picture goes there: under one.
          expect(out[at], closeTo(u * side, 1.6), reason: '$u, $v at $x, $y');
          expect(out[at + 1], closeTo(v * side, 1.6), reason: '$u, $v');
          expect(out[at + 3], 255);
          seen += 1;
        }
      }
      expect(seen, greaterThan(850));
    });
  }

  test('how many cells it is held by changes nothing of it', () async {
    Future<List<int>> laid(Map<String, double> lanes) => aRowLaidOnTheEngine(
      composite,
      letters,
      places,
      [
        fx(
          EffectKind.meshWarp,
          lanes,
          handDrawn: {meshId: meshes.values.last},
        ),
      ],
    );
    expect(
      await laid(const {meshRowsId: 2, meshColumnsId: 31}),
      await laid(const {}),
    );
  });

  test('with none of its handles carried it is not there at all', () async {
    final still = await aRowLaidOnTheEngine(composite, letters, places, const []);
    final out = await aRowLaidOnTheEngine(composite, letters, places, [
      fx(EffectKind.meshWarp, const {}),
    ]);
    expect(out, still);
  });
}
