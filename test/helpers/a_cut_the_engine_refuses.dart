import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';

/// The paper of a cut whose frame the engine refuses, its device standing:
/// a row of [inkTooFarApart] under [readsAllOfIt] asks one step to run over
/// more tiles than a page of any device holds — 35,000 and more, of 32,767.
/// No memory is asked for: the job is refused as it is planned.
///
/// ⚠️Any one pixel of it reads across half the pasteboard, so that laying it
/// a part at a time asks for it more than four times over.
const CanvasSize refusedCanvas = CanvasSize(width: 8000, height: 8000);

/// Two opaque tiles, at the far corners of a pasteboard three papers wide.
BitmapSurface inkTooFarApart(int tileSize) {
  final far = refusedCanvas.width ~/ tileSize;
  final tile = BitmapTile(
    size: tileSize,
    pixels: Uint8List.fromList([
      for (var at = 0; at < tileSize * tileSize; at += 1)
        ...const [0x30, 0x60, 0x90, 0xFF],
    ]),
  );
  return BitmapSurface(
    canvasSize: refusedCanvas,
    tileSize: tileSize,
    tiles: {
      TileCoord(x: 1 - far, y: 1 - far): tile,
      TileCoord(x: 2 * far - 1, y: 2 * far - 1): tile,
    },
  );
}

/// A wave as high as the slider goes, off to the side: what it draws at any
/// pixel comes from as far as 11,000 away, across and down.
LayerEffect get readsAllOfIt => LayerEffect(
  id: const EffectId('wave'),
  kind: EffectKind.waveWarp,
  parameters: {
    'waveHeight': EffectParameter(value: 32000),
    'waveWidth': EffectParameter(value: 4000),
    'waveDirection': EffectParameter(value: 45),
  },
);
