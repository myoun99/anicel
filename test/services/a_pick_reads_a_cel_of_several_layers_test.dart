import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/canvas_color_sampler.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): what a pick reads
/// of a cel is what it shows — its layers laid together, by their eyes, their
/// order, their strengths, what they clip to and the folders they are in.
void main() {
  const canvas = CanvasSize(width: 8, height: 8);
  const cel = FrameId('cel');

  BitmapSurface filled(List<int> rgba) => BitmapSurface(
    canvasSize: canvas,
    tileSize: defaultCelTileSize,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: defaultCelTileSize,
        pixels: Uint8List.fromList([
          for (var i = 0; i < defaultCelTileSize * defaultCelTileSize; i++)
            ...rgba,
        ]),
      ),
    },
  );
  final red = filled([255, 0, 0, 255]);
  final green = filled([0, 255, 0, 255]);
  final blue = filled([0, 0, 255, 255]);
  final clear = filled([0, 0, 0, 0]);
  final half = filled([0, 0, 0, 128]);

  CelLayer layer(
    int number, {
    double opacity = 1,
    bool shown = true,
    bool clips = false,
    LayerColor? color,
  }) => CelLayer(
    number: number,
    name: '',
    laying: (
      opacity: opacity,
      blendMode: LayerBlendMode.normal,
      isVisible: shown,
      clipsToBelow: clips,
      layerColor: color,
    ),
  );

  /// What a pick reads of a row whose cel holds [nodes], each layer's
  /// picture the one [pictures] has under its number.
  int? picked(
    List<CelLayerNode> nodes,
    Map<int, BitmapSurface> pictures, {
    HeldCels? held,
  }) => sampleCompositeColor(
    cut: Cut(
      id: const CutId('cut'),
      name: 'Cut',
      duration: 1,
      canvasSize: canvas,
      layers: [
        Layer(
          id: const LayerId('row'),
          name: 'row',
          frames: [
            Frame(
              id: cel,
              duration: 1,
              layers: CelLayers(nodes: nodes, made: 9),
            ),
          ],
          timeline: const {0: TimelineExposure.drawing(cel, length: 1)},
        ),
      ],
    ),
    frameIndex: 0,
    surfaceResolver: (_, picture) => pictures[picture.number],
    point: CanvasPoint(x: 3, y: 3),
    held: held,
  );

  test('the top one that shows', () {
    final pictures = {1: red, 2: blue};
    expect(picked([layer(1), layer(2)], pictures), 0xFF0000FF);
    expect(picked([layer(2), layer(1)], pictures), 0xFFFF0000);
    expect(picked([layer(1), layer(2, shown: false)], pictures), 0xFFFF0000);
    expect(picked([layer(1), layer(2)], {1: red, 2: clear}), 0xFFFF0000);
    expect(picked([layer(1), layer(2)], {1: red}), 0xFFFF0000);
  });

  test('one laid at a strength over the one under it', () {
    expect(
      picked([layer(1), layer(2, opacity: 0.2)], {1: red, 2: blue}),
      0xFFCC0033,
    );
  });

  test('a folder at its strength, once', () {
    expect(
      picked(
        [
          layer(1),
          CelFolder(
            name: '',
            laying: (
              opacity: 0.2,
              blendMode: LayerBlendMode.passThrough,
              isVisible: true,
              clipsToBelow: false,
              layerColor: null,
            ),
            nodes: [layer(2), layer(3)],
          ),
        ],
        {1: red, 2: green, 3: blue},
      ),
      0xFFCC0033,
    );
  });

  test('one that clips shows where its base is', () {
    final nodes = [layer(1), layer(2), layer(3, clips: true)];
    expect(picked(nodes, {1: red, 2: clear, 3: blue}), 0xFFFF0000);
    expect(picked(nodes, {1: red, 2: green, 3: blue}), 0xFF0000FF);
    expect(picked(nodes, {1: red, 2: half, 3: blue}), 0xFF7F0080);
  });

  test('🎯one in a layer colour, in it — and a folder\'s over what it holds',
      () {
    const teal = LayerColor(main: 0xFF008080);
    final black = filled([0, 0, 0, 255]);
    CelFolder inTeal(List<CelLayerNode> nodes) => CelFolder(
      name: '',
      laying: (
        opacity: 1,
        blendMode: LayerBlendMode.passThrough,
        isVisible: true,
        clipsToBelow: false,
        layerColor: teal,
      ),
      nodes: nodes,
    );
    expect(
      picked([layer(1), layer(2, color: teal)], {1: red, 2: black}),
      0xFF008080,
    );
    expect(
      picked([layer(1), layer(2, color: teal)], {1: red, 2: half}),
      0xFF7F4040,
    );
    expect(picked([inTeal([layer(1)])], {1: black}), 0xFF008080);
    expect(
      picked([layer(2), inTeal([layer(1)])], {1: clear, 2: green}),
      0xFF00FF00,
    );
  });

  test('none of them drawn: nothing', () {
    expect(picked([layer(1), layer(2)], const {}), isNull);
    expect(picked([layer(1), layer(2)], {1: clear, 2: clear}), isNull);
  });

  test('the one a canvas holds open, as the canvas shows it — and only that '
      'one', () {
    int? holding(int number) => picked(
      [layer(1), layer(2, opacity: 0.2)],
      {1: red, 2: blue},
      held: (_, picture) => picture == PictureId.at(cel, number)
          ? (paper: canvas, shows: true, at: (_, _) => 0x00FF00FF)
          : null,
    );
    expect(holding(1), 0xFF00CC33);
    expect(holding(2), 0xFFCC3300);
  });
}
