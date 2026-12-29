// The first lift compiles the kernels and the pool's: tens of seconds on a
// machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart'
    show PromotedStrokeTile;
import 'package:anicel/src/services/brush_fill_promotion.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/services/selection_lift.dart';

import '../helpers/poll_until.dart';
import '../helpers/surface_rgba_in_place.dart';

/// 🚨A PIECE LAID ONCE TOLD IS THE PIECE LAID WAITED: the stamp's ghost and
/// a dragged area lay their pieces with no wait for the GPU
/// (`promoteFillDabOnceTold` — 🗣️the-stamp-cursor-rebuilds-on-every-hover-
/// move-Q1 = a, 유저 2026-12-10), and a click lands them waited
/// (`promoteFillDabs`): what showed is what lands, byte for byte, in every
/// blend's road — the materialize's (보통 · 지우개) and a mode's own — and
/// under a marquee's softness.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const side = 128;
  const canvas = CanvasSize(width: 512, height: 512);
  const layerId = LayerId('row');
  const frameId = FrameId('cel');

  BitmapTile tileOf(int seed) {
    final bytes = Uint8List(side * side * 4);
    for (var i = 0; i < side * side; i += 1) {
      final o = i * 4;
      if ((i + seed) % 5 == 0) {
        continue;
      }
      bytes
        ..[o] = (i * 31 + seed) % 256
        ..[o + 1] = (i * 17) % 256
        ..[o + 2] = (i * 13 + 5) % 256
        ..[o + 3] = (i * 7 + seed) % 256;
    }
    return BitmapTile(size: side, pixels: bytes);
  }

  BitmapSurface artwork() => BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
    tiles: {
      TileCoord(x: 0, y: 0): tileOf(0),
      TileCoord(x: 1, y: 0): tileOf(3),
      TileCoord(x: 0, y: 1): tileOf(7),
    },
  );

  CanvasSelectionRegion rect(int left, int top, int right, int bottom) =>
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(
          left: left.toDouble(),
          top: top.toDouble(),
          right: right.toDouble(),
          bottom: bottom.toDouble(),
        ),
      );

  BitmapSurface put(BitmapSurface on, List<PromotedStrokeTile> tiles) =>
      on.putMaterializedTiles([
        for (final tile in tiles) (coord: tile.coord, tile: tile.tile),
      ]);

  /// How many pixels of [got] differ from [from]'s — failing at the first
  /// where it parts from [want].
  int changedAs(
    BitmapSurface got,
    BitmapSurface want, {
    required BitmapSurface from,
  }) {
    var changed = 0;
    for (var y = -10; y < 270; y += 1) {
      for (var x = -10; x < 270; x += 1) {
        final has = surfaceRgbaInPlace(got, x, y);
        final wants = surfaceRgbaInPlace(want, x, y);
        if (has != wants) {
          fail(
            '$x,$y: told ${has?.toRadixString(16)} where the waited one has '
            '${wants?.toRadixString(16)}',
          );
        }
        if (has != surfaceRgbaInPlace(from, x, y)) {
          changed += 1;
        }
      }
    }
    return changed;
  }

  /// A piece of the artwork, moved off where it was lifted — over the
  /// artwork, across tile edges.
  BrushDab piece(BitmapSurface surface) {
    final lift = buildSelectionLiftDabs(
      region: rect(20, 20, 150, 90),
      surface: surface,
      liftId: 'piece',
    )!;
    return lift.stampDab.copyWith(
      center: CanvasPoint(
        x: lift.stampDab.center.x + 37,
        y: lift.stampDab.center.y + 51,
      ),
    );
  }

  var unput = 0;
  setUp(() => unput = 0);

  Future<void> sameEitherWay(
    BrushBlendMode blend, {
    SelectionClip? selection,
  }) async {
    final surface = artwork();
    final dab = piece(surface).underBlend(blend);
    final waited = promoteFillDabs(
      surface: surface,
      dabs: [dab],
      blendMode: blend,
      selection: selection,
      layerId: layerId,
      pictureId: const PictureId.first(frameId),
    );
    final told = await patiently(
      promoteFillDabOnceTold(
        (
          surface: surface,
          dab: dab,
          blendMode: blend,
          selection: selection,
        ),
        unput: () => unput += 1,
      ),
    );
    expect(
      [for (final tile in told) tile.coord],
      [for (final tile in waited) tile.coord],
    );
    expect(
      changedAs(put(surface, told), put(surface, waited), from: surface),
      isNonZero,
      reason: '⛔premise: the piece lays something',
    );
    await patiently(appGpuEngine.done());
    expect(unput, 0, reason: 'every tile told was put');
  }

  for (final blend in [
    BrushBlendMode.color,
    BrushBlendMode.erase,
    BrushBlendMode.behind,
    BrushBlendMode.multiply,
  ]) {
    test('${blend.name}: a piece laid once told is the piece laid waited', () {
      expect(
        blend.blendsTheWholeStroke,
        blend != BrushBlendMode.color && blend != BrushBlendMode.erase,
        reason: '⛔premise: both roads are walked',
      );
      return sameEitherWay(blend);
    });
  }

  test('under a feathered marquee too, in both roads', () async {
    final surface = artwork();
    final within = SelectionClip.of(
      rect(90, 80, 170, 150),
      wall: surface.pasteboard,
      options: const SelectionMaskOptions(featherPx: 3),
    );
    await sameEitherWay(BrushBlendMode.color, selection: within);
    await sameEitherWay(BrushBlendMode.multiply, selection: within);
  });

  test('a piece that lays nothing is nothing, told as waited', () async {
    final surface = artwork();
    final within = SelectionClip.of(
      rect(400, 400, 430, 430),
      wall: surface.pasteboard,
      options: SelectionMaskOptions.none,
    );
    final dab = piece(surface);
    for (final blend in [BrushBlendMode.color, BrushBlendMode.multiply]) {
      expect(
        promoteFillDabs(
          surface: surface,
          dabs: [dab],
          blendMode: blend,
          selection: within,
          layerId: layerId,
          pictureId: const PictureId.first(frameId),
        ),
        isEmpty,
        reason: '⛔premise',
      );
      expect(
        await patiently(
          promoteFillDabOnceTold(
            (
              surface: surface,
              dab: dab,
              blendMode: blend,
              selection: within,
            ),
            unput: () => unput += 1,
          ),
        ),
        isEmpty,
      );
    }
  });
}
