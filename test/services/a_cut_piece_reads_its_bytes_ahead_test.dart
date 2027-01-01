// The first lift compiles the kernels and the pool's: tens of seconds on a
// machine this busy.
@Timeout(Duration(minutes: 5))
library;

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart'
    show GpuStampPicture, debugWaitsHere;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_stamp_pictures.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/cut_piece_lift.dart';
import 'package:anicel/src/services/cut_piece_slot.dart';
import 'package:anicel/src/ui/brush/cut_piece_preview.dart';

import '../helpers/poll_until.dart';
import '../helpers/settle_async.dart';
import '../helpers/surface_rgba_in_place.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🚨A CUT PIECE IS READ WITH NO WAIT FOR ITS BYTES (card
/// whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas ③, 브러시/렌더링
/// 2026-12-10): what the cut tool's hand holds keeps the picture the
/// engine took, and its bytes are told after
/// (`EngineStampPictures.readAhead`) — held then, and the cel it was taken
/// off no longer. ↩️They were read back at the press, waited for: 🔬68–192
/// ms of a copy's 105–244 on the desktop's VM.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const side = 128;

  BitmapTile tileOf(int seed) {
    final bytes = Uint8List(side * side * 4);
    for (var i = 0; i < side * side; i += 1) {
      bytes
        ..[i * 4] = (i * 31 + seed) % 256
        ..[i * 4 + 1] = (i * 17) % 256
        ..[i * 4 + 2] = seed
        ..[i * 4 + 3] = 255;
    }
    return BitmapTile(size: side, pixels: bytes);
  }

  BitmapSurface artwork() => BitmapSurface(
    canvasSize: const CanvasSize(width: 512, height: 512),
    tileSize: side,
    tiles: {
      TileCoord(x: 0, y: 0): tileOf(3),
      TileCoord(x: 1, y: 0): tileOf(9),
    },
  );

  final outline = CanvasSelectionRegion.shape(
    CanvasSelectionShape.rect(left: 100, top: 20, right: 180, bottom: 60),
  );

  /// [surface]'s piece under the outline, as a cut leaves it: in the hand.
  CutPiece cut(BitmapSurface surface) {
    final hand = CutPieceSlot();
    addTearDown(hand.dispose);
    hand.hold(readCutPiece(region: outline, surface: surface)!.piece);
    return hand.piece!;
  }

  /// Whether [rgba] is the surface's under [piece]'s box where the cut's
  /// rectangle covers it, and clear past it.
  void expectTheSurfaces(
    Uint8List rgba,
    CutPiece piece,
    BitmapSurface surface,
  ) {
    final (width, height) = (piece.image.width, piece.image.height);
    expect((width, height), (81, 41), reason: '⛔premise: the box');
    var wrong = 0;
    for (var y = 0; y < height; y += 1) {
      for (var x = 0; x < width; x += 1) {
        final at = (y * width + x) * 4;
        final got =
            rgba[at] << 24 | rgba[at + 1] << 16 | rgba[at + 2] << 8 |
            rgba[at + 3];
        final (atX, atY) = (piece.originLeft + x, piece.originTop + y);
        final inside = atX >= 100 && atX < 180 && atY >= 20 && atY < 60;
        if (got != (inside ? surfaceRgbaInPlace(surface, atX, atY) : 0)) {
          wrong += 1;
        }
      }
    }
    expect(wrong, 0, reason: 'pixels other than the surface\'s');
  }

  test('a picture\'s pixels told are its waited ones, with no wait for the '
      'GPU here', () async {
    final rgba = Uint8List.fromList([
      for (var at = 0; at < 6 * 4; at += 1) at * 11 + 3,
    ]);
    final picture = GpuStampPicture(appGpuEngine, rgba, 3, 2);
    final waits = debugWaitsHere;

    final told = await patiently(picture.toldPixels());

    expect(debugWaitsHere, waits, reason: 'a wait for the GPU here');
    expect(told, rgba);
    expect(told, picture.pixels(), reason: 'the waited read\'s');
  });

  test('🚨a cut piece holds the picture the engine took, its bytes read '
      'back nowhere at the cut — told after, and held then, the cel no '
      'longer', () async {
    final surface = artwork();
    final readBack = EngineStampPictures.debugReadBack;

    final piece = cut(surface);
    final image = piece.image;

    expect(EngineStampPictures.debugReadBack, readBack, reason: 'read back');
    expect(EngineStampPictures.debugHolds(image), isTrue);
    expect(image.bytesHere, 0, reason: 'not told yet');
    expect(EngineStampPictures.debugMakesAgain(image), isTrue);

    expect(await pollUntil(() => image.bytesHere > 0), isTrue);

    expect(
      EngineStampPictures.debugMakesAgain(image),
      isFalse,
      reason: 'made again off its cel: it holds the cel\'s tiles',
    );
    expectTheSurfaces(image.rgba, piece, surface);
    expect(EngineStampPictures.debugReadBack, readBack, reason: 'read back');
  });

  // Card places-that-act-on-one-of-several-picked: a copy goes out to the
  // other programs off the tiles it holds.
  test('the bytes of a piece that holds none are told, no wait for them '
      'here, and it is left as it was — no byte and no picture of it '
      'kept', () async {
    final surface = artwork();
    final piece = readCutPiece(region: outline, surface: surface)!.piece;
    EngineStampPictures.letGo(piece.image);
    final readBack = EngineStampPictures.debugReadBack;

    final told = await patiently(
      EngineStampPictures.rgbaOnceTold(piece.image),
    );

    expectTheSurfaces(told, piece, surface);
    expect(EngineStampPictures.debugReadBack, readBack, reason: 'read back');
    expect(piece.image.bytesHere, 0);
    expect(EngineStampPictures.debugHolds(piece.image), isFalse);
  });

  // 🗣️card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas ③: what the
  // lift took, told — a copy's press waits for neither.
  test('a piece read ahead is the piece read where it stands, waited for — '
      'and none where the outline takes nothing', () async {
    final surface = artwork();
    final ahead = (await patiently(
      readCutPieceAhead(region: outline, surface: surface),
    ))!.piece;
    final waited = cut(surface);
    expect(
      (ahead.originLeft, ahead.originTop, ahead.image.width),
      (waited.originLeft, waited.originTop, waited.image.width),
    );
    expect(ahead.image.rgba, waited.image.rgba);

    final clearUnder = Uint8List(side * side * 4)..[3] = 255;
    final clear = BitmapSurface(
      canvasSize: const CanvasSize(width: 512, height: 512),
      tileSize: side,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: clearUnder),
      },
    );
    expect(
      await patiently(readCutPieceAhead(region: outline, surface: clear)),
      isNull,
    );
    expect(
      readCutPiece(region: outline, surface: clear),
      isNull,
      reason: '⛔CONTROL: nor does the waited read take any',
    );
  });

  test('told, it is handed up on the next engine from the bytes it holds',
      () async {
    final surface = artwork();
    final piece = cut(surface);
    final image = piece.image;
    expect(await pollUntil(() => image.bytesHere > 0), isTrue);
    final handedUp = EngineStampPictures.debugHandedUp;

    theAppsEngineLostAndLetGo();

    expectTheSurfaces(EngineStampPictures.of(image).pixels(), piece, surface);
    expect(EngineStampPictures.debugHandedUp, handedUp + 1);
  });

  testWidgets('the cut tool\'s preview draws a piece from the bytes told, '
      'read back nowhere — not at the press that cut it', (tester) async {
    final piece = cut(artwork());
    final readBack = EngineStampPictures.debugReadBack;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 96,
            height: 64,
            child: CutPiecePreview(piece: piece),
          ),
        ),
      ),
    );

    expect(EngineStampPictures.debugReadBack, readBack, reason: 'read back');
    expect(
      await settleAsync(tester, () => piece.image.bytesHere > 0),
      isTrue,
    );
    expect(EngineStampPictures.debugReadBack, readBack, reason: 'read back');
  });

  test('a lift the engine refuses as it is told is taken the waited way, '
      'which says why — not a piece of nothing', () async {
    final surface = artwork();
    appGpuEngine.debugLose();
    addTearDown(letTheGoneAppGpuEngineGo);

    await expectLater(
      patiently(readCutPieceAhead(region: outline, surface: surface)),
      throwsA(anything),
    );
  });
}
