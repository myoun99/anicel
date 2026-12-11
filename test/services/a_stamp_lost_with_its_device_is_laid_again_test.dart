// The first lift compiles the kernels and the pool's: tens of seconds on a
// machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/services/selection_lift.dart';

import '../helpers/poll_until.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🗣️유저 2026-11-21 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4):
/// 「Q2 대로 끝까지 — 기록이 있는 타일은 RAM 사본을 안 만든다」 — a stamp's
/// tiles are the engine's alone as it lands, their record their copy
/// (`StampLandsAgain`), and the device that goes then takes them. Each
/// reads as itself all the same once the app stands on another engine:
/// the stamp laid there again, over the tile it landed on, byte for byte
/// what it was — a paste's picture, a lift's hole and its float, a fill's
/// pieces, a box cutting ahead, a cel's texts, a stroke's buffer.
///
/// On the app's own engine, which each test loses: the one after it finds
/// the next.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const side = 128;
  const canvas = CanvasSize(width: 384, height: 256);

  /// A tile whose every pixel differs from its neighbours', a few clear.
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

  /// Paint under the stamps, its bytes here: all but one tile of the
  /// canvas.
  BitmapSurface artwork() => BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
    tiles: {
      TileCoord(x: 0, y: 0): tileOf(0),
      TileCoord(x: 1, y: 0): tileOf(3),
      TileCoord(x: 2, y: 0): tileOf(5),
      TileCoord(x: 0, y: 1): tileOf(7),
      TileCoord(x: 1, y: 1): tileOf(11),
    },
  );

  /// A picture [width] × [height] whose bytes are here — a paste's.
  BrushStampImage picture(int width, int height) {
    final rgba = Uint8List(width * height * 4);
    for (var i = 0; i < width * height; i += 1) {
      rgba
        ..[i * 4] = (i * 7) % 256
        ..[i * 4 + 1] = 0x66
        ..[i * 4 + 2] = (i * 3) % 256
        ..[i * 4 + 3] = 64 + i % 192;
    }
    return BrushStampImage(
      id: 'picture-$width-$height',
      width: width,
      height: height,
      rgba: rgba,
    );
  }

  /// [stamp] landing centred at ([x], [y]).
  BrushDab stampAt(
    BrushStampImage stamp,
    double x,
    double y, {
    bool erase = false,
  }) => BrushDab(
    center: CanvasPoint(x: x, y: y),
    color: 0xFFFFFFFF,
    size: (stamp.width > stamp.height ? stamp.width : stamp.height)
        .toDouble(),
    opacity: 0.8,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.square,
    pressure: 1,
    sequence: 0,
    erase: erase,
    stamp: stamp,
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

  /// [dabs] laid on [surface] as a commit lays them, under [selection] if
  /// any.
  BitmapSurface laid(
    BitmapSurface surface,
    List<BrushDab> dabs, {
    SelectionClip? selection,
  }) => materializeBrushDabSequenceOnBitmapSurface(
    surface: surface,
    sequence: BrushDabSequence(dabs),
    selection: selection,
  ).surface;

  /// The tiles [after] holds that [before] does not — what was laid.
  Map<TileCoord, BitmapTile> laidOn(BitmapSurface before, BitmapSurface after) =>
      {
        for (final MapEntry(key: coord, value: tile) in after.tiles.entries)
          if (!identical(before.tileAt(coord), tile)) coord: tile,
      };

  /// [lay]'s stamps laid twice: the ones read while their engine stands —
  /// what was shown — and the ones whose device goes with those the engine
  /// alone holds, read once the app stands on the next engine.
  Future<void> expectLaidAgain(
    Future<Map<TileCoord, BitmapTile>> Function() lay,
  ) async {
    final shown = {
      for (final MapEntry(:key, :value) in (await lay()).entries)
        key: Uint8List.fromList(value.pixels),
    };
    final lost = {
      for (final MapEntry(:key, :value) in (await lay()).entries)
        if (value.isOnlyOnEngine) key: value,
    };
    expect(lost, isNotEmpty, reason: '⛔premise: no copy of them is here');
    expect(lost.keys, everyElement(isIn(shown.keys)));
    final ledger = EngineTileLedger.instance;
    expect(
      [for (final tile in lost.values) ledger.madeBy(tile)],
      everyElement(isA<StampLandsAgain>()),
      reason: 'each keeps how it is laid again',
    );

    theAppsEngineLostAndLetGo();

    for (final MapEntry(key: coord, value: tile) in lost.entries) {
      expect(tile.pixels, shown[coord], reason: 'the tile at $coord');
    }
  }

  test('a picture pasted over paint, across four tiles, is laid again as '
      'it landed', () async {
    final stamp = picture(150, 90);
    await expectLaidAgain(() async {
      final base = artwork();
      return laidOn(base, laid(base, [stampAt(stamp, 130, 120)]));
    });
  });

  // F-627 (🗣️유저 2026-12-01 「RAM에 남는 그림 항목? 아직 뭐가 있는지
  // 확인하고」): what the record keeps here, to lay the picture again.
  test('a picture\'s record holds the picture, by what is here of it', () {
    final stamp = picture(150, 90);
    final base = artwork();
    final tile = laidOn(
      base,
      laid(base, [stampAt(stamp, 130, 120)]),
    ).values.firstWhere((tile) => tile.isOnlyOnEngine);
    final held = <(Object, int)>[];
    EngineTileLedger.instance
        .madeBy(tile)!
        .countHeld((what, bytes) => held.add((what, bytes)));

    expect(held, hasLength(1));
    expect(held.single.$1, same(stamp));
    expect(held.single.$2, 150 * 90 * 4);
  });

  test('a picture laid by the eraser is laid again', () async {
    final stamp = picture(150, 90);
    await expectLaidAgain(() async {
      final base = artwork();
      return laidOn(base, laid(base, [stampAt(stamp, 130, 120, erase: true)]));
    });
  });

  test('a picture cut by a selection is laid again under it', () async {
    final stamp = picture(150, 90);
    final selection = SelectionClip.outline(rect(80, 90, 170, 150));
    await expectLaidAgain(() async {
      final base = artwork();
      return laidOn(
        base,
        laid(base, [stampAt(stamp, 130, 120)], selection: selection),
      );
    });
  });

  test('a lift\'s hole and its float moved over it, neither kept anywhere '
      'but on the engine, are laid again — the float over the hole laid '
      'again', () async {
    await expectLaidAgain(() async {
      final base = artwork();
      final press = buildSelectionLiftDabs(
        region: rect(100, 20, 230, 90),
        surface: base,
        liftId: 'lost',
        options: SelectionMaskOptions.none,
      );
      expect(press, isNotNull, reason: '⛔premise: it takes something');
      final holed = laid(base, [press!.eraseDab]);
      final from = press.stampDab.center;
      return laidOn(
        base,
        laid(holed, [
          press.stampDab.copyWith(
            center: CanvasPoint(x: from.x + 37, y: from.y + 21),
          ),
        ]),
      );
    });
  });

  test('an area\'s fill — its pieces the engine\'s masks — is laid again',
      () async {
    await expectLaidAgain(() async {
      final base = artwork();
      return laidOn(
        base,
        laid(
          base,
          buildRegionFillDabs(
            region: CanvasSelectionRegion.shape(
              CanvasSelectionShape.ellipse(
                left: 60.5,
                top: 30.25,
                right: 300.75,
                bottom: 200.5,
              ),
            ),
            color: 0xFF3366CC,
            opacity: 0.7,
            antiAlias: true,
          ),
        ),
      );
    });
  });

  test('a stamp a box at rest cut ahead, told later, is laid again',
      () async {
    final stamp = picture(150, 90);
    await expectLaidAgain(() async {
      final base = artwork();
      final told = await patiently(
        materializeStampOnceTold(
          surface: base,
          dab: stampAt(stamp, 130, 120),
          unput: () => fail('⛔premise: it is put'),
        ),
      );
      return laidOn(base, told.surface);
    });
  });

  test('a cel\'s text, laid as its frame is, is laid again', () async {
    final stamp = picture(150, 90);
    await expectLaidAgain(() async {
      final base = artwork();
      final unders = {
        for (final coord in [
          TileCoord(x: 0, y: 0),
          TileCoord(x: 1, y: 0),
          TileCoord(x: 0, y: 1),
          TileCoord(x: 1, y: 1),
        ])
          coord: base.tileAt(coord),
      };
      return {
        for (final MapEntry(key: coord, value: tile) in stampLaidOver(
          base,
          (stamp: stamp, left: 55, top: 75),
          unders: unders,
        ).entries)
          if (tile != null && !identical(tile, unders[coord])) coord: tile,
      };
    });
  });

  test('a stroke\'s buffer laid whole is laid again', () async {
    final stroke = picture(150, 90);
    await expectLaidAgain(() async {
      final base = artwork();
      return laidOn(
        base,
        compositeStrokePixelsOntoBitmapSurface(
          surface: base,
          strokePixels: stroke.rgba,
          bounds: DirtyRegion(
            left: 55,
            top: 75,
            rightExclusive: 205,
            bottomExclusive: 165,
          ),
        ).surface,
      );
    });
  });
}
