import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/text/cel_text_float.dart';

import '../../helpers/a_resample_shown.dart';

/// 🚨THE SCREEN STOOD AGAIN IN A CONTEXT MADE ANEW (board
/// the-screen-stands-again-but-the-apps-own-pictures-do-not, 검증
/// 2026-11-26): a picture of what the hand holds — a float's resample, a
/// text's landing, a stroke's tiles — made before draws empty after, and
/// is made again the next time a canvas asks for it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void standAgain() => LostScreen.debugStandAgain((
    reason: 0x300E,
    seenAt: DateTime(2026, 11, 26, 9, 15),
    by: ScreenGoneBy.engine,
  ));

  final region = DirtyRegion(
    left: 2,
    top: 3,
    rightExclusive: 6,
    bottomExclusive: 7,
  );
  Uint8List bytes() => Uint8List(4 * 4 * 4)..fillRange(0, 64, 0x80);

  test('a float\'s resample is pictured again', () {
    addTearDown(LostScreen.debugForget);
    final shown = resampleShownOn(region, bytes());
    final before = shown.picture;
    expect(shown.picture, same(before), reason: 'premise: made once');

    standAgain();

    expect(shown.picture, isNot(same(before)));
  });

  test('a text\'s landing is pictured again, from the bytes it keeps', () {
    addTearDown(LostScreen.debugForget);
    final landing = CelTextLanding.of(region, bytes());
    final before = landing.picture;
    expect(landing.picture, same(before), reason: 'premise: made once');

    standAgain();

    expect(landing.picture, isNot(same(before)));
    landing.letGo();
  });

  test('a stroke\'s tiles are pictured again from their tiles, and pen-up '
      'hands the cel the new picture', () {
    addTearDown(LostScreen.debugForget);
    const tileSize = defaultCelTileSize;
    final model = ActiveStrokeOverlayModel(tileSize: tileSize)
      ..preBlendBase = BitmapSurface(
        canvasSize: const CanvasSize(width: tileSize, height: tileSize),
        tileSize: tileSize,
      );
    addTearDown(model.dispose);
    final at = TileCoord(x: 0, y: 0);
    final tile = BitmapTile.blank(size: tileSize);
    model.showResultTiles([PromotedStrokeTile(at, tile, 1)]);
    final before = model.tileImages[at]!;
    expect(model.tileImages[at], same(before), reason: 'premise: made once');

    standAgain();

    final again = model.tileImages[at];
    expect(again, isNot(same(before)));
    expect(
      model.takeTileImageAt(at, revision: 1, landing: tile),
      same(again),
      reason: 'the picture the screen showed after it stood',
    );
  });

  test('pen-up after a stand with nothing read since hands the cel no '
      'picture — it pictures its tile itself', () {
    addTearDown(LostScreen.debugForget);
    const tileSize = defaultCelTileSize;
    final model = ActiveStrokeOverlayModel(tileSize: tileSize)
      ..preBlendBase = BitmapSurface(
        canvasSize: const CanvasSize(width: tileSize, height: tileSize),
        tileSize: tileSize,
      );
    addTearDown(model.dispose);
    final at = TileCoord(x: 0, y: 0);
    final tile = BitmapTile.blank(size: tileSize);
    model.showResultTiles([PromotedStrokeTile(at, tile, 1)]);
    expect(model.tileImages[at], isNotNull, reason: 'premise: pictured');

    standAgain();

    expect(
      model.takeTileImageAt(at, revision: 1, landing: tile),
      isNull,
      reason: 'the one it had was made in the context that went',
    );
  });
}
