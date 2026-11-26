import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart';
import 'package:anicel/src/services/selection_clip.dart';

import '../helpers/poll_until.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🗣️유저 2026-11-21 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4):
/// 「Q2 대로 끝까지 — 기록이 있는 타일은 RAM 사본을 안 만든다」 — a colour
/// verb's tiles are the engine's alone as it lands them, their record their
/// copy (`CelPassLandsAgain`), and the device that goes then takes them.
/// Each reads as itself all the same once the app stands on another engine:
/// the pass run there again over the tiles it walked, byte for byte what
/// it wrote — a colour, an alpha under a selection, a cut, an undo's
/// recipe, a pass told later. And where no other engine stands to run it
/// on, each reads as the tile it walked.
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

  /// Paint for the passes to rewrite, its bytes here.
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

  /// Every tile of [surface], under [clip] if any.
  CelPixelWalk walkOver(BitmapSurface surface, {SelectionClip? clip}) =>
      (tiles: surface.tiles.keys.toList(), clip: clip);

  /// The tiles [after] holds that [before] does not — what was written.
  Map<TileCoord, BitmapTile> writtenOn(
    BitmapSurface before,
    BitmapSurface after,
  ) => {
    for (final MapEntry(key: coord, value: tile) in after.tiles.entries)
      if (!identical(before.tileAt(coord), tile)) coord: tile,
  };

  Uint8List bytes(List<int> values) => Uint8List.fromList(values);

  /// [run]'s pass run twice: the tiles read while their engine stands —
  /// what was shown — and the ones whose device goes with those the engine
  /// alone holds, read once the app stands on the next engine.
  Future<void> expectRunAgain(
    Future<Map<TileCoord, BitmapTile>> Function() run,
  ) async {
    final shown = {
      for (final MapEntry(:key, :value) in (await run()).entries)
        key: Uint8List.fromList(value.pixels),
    };
    final lost = {
      for (final MapEntry(:key, :value) in (await run()).entries)
        if (value.isOnlyOnEngine) key: value,
    };
    expect(lost, isNotEmpty, reason: '⛔premise: no copy of them is here');
    expect(lost.keys, everyElement(isIn(shown.keys)));
    final ledger = EngineTileLedger.instance;
    expect(
      [for (final tile in lost.values) ledger.madeBy(tile)],
      everyElement(isA<CelPassLandsAgain>()),
      reason: 'each keeps how it is run again',
    );

    theAppsEngineLostAndLetGo();

    for (final MapEntry(key: coord, value: tile) in lost.entries) {
      expect(tile.pixels, shown[coord], reason: 'the tile at $coord');
    }
  }

  test('a colour written over paint is run again as it was written',
      () async {
    await expectRunAgain(() async {
      final base = artwork();
      return writtenOn(
        base,
        overwriteCelPixels(
          surface: base,
          channel: CelPixelChannel.colour,
          walk: walkOver(base),
          value: bytes([200, 30, 90]),
        ).surface,
      );
    });
  });

  test('an alpha written under a selection is run again under it', () async {
    final selection = SelectionClip.outline(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.ellipse(
          left: 60.5,
          top: 30.25,
          right: 300.75,
          bottom: 200.5,
        ),
      ),
    );
    await expectRunAgain(() async {
      final base = artwork();
      return writtenOn(
        base,
        overwriteCelPixels(
          surface: base,
          channel: CelPixelChannel.alpha,
          walk: walkOver(base, clip: selection),
          value: bytes([77]),
        ).surface,
      );
    });
  });

  test('a cut at a threshold is run again', () async {
    await expectRunAgain(() async {
      final base = artwork();
      return writtenOn(
        base,
        overwriteCelPixels(
          surface: base,
          channel: CelPixelChannel.alpha,
          walk: walkOver(base),
          value: bytes([255]),
          threshold: 128,
        ).surface,
      );
    });
  });

  // The undo of a second pass: what it leaves is the first's, which the
  // paint under both is not — a tile that fell back to that paint reads
  // otherwise.
  test('an undo — its recipe over the whole walk — is run again over the '
      'pass it undid, that over the pass before, each run again', () async {
    final base = artwork();
    Map<TileCoord, BitmapTile> undone() {
      final first = overwriteCelPixels(
        surface: base,
        channel: CelPixelChannel.colour,
        walk: walkOver(base),
        value: bytes([10, 220, 140]),
      ).surface;
      final second = overwriteCelPixels(
        surface: first,
        channel: CelPixelChannel.alpha,
        walk: walkOver(first),
        value: bytes([99]),
      );
      expect(second.restore, isNotNull, reason: '⛔premise: a recipe');
      return writtenOn(
        second.surface,
        overwriteCelPixels(
          surface: second.surface,
          channel: CelPixelChannel.alpha,
          walk: walkOver(second.surface),
          restore: second.restore,
        ).surface,
      );
    }

    for (final MapEntry(key: coord, value: tile) in undone().entries) {
      expect(
        tile.pixels,
        isNot(base.tileAt(coord)!.pixels),
        reason: '⛔premise: the undo leaves the first pass at $coord',
      );
    }
    await expectRunAgain(() async => undone());
  });

  test('a colour written once told is run again', () async {
    await expectRunAgain(() async {
      final base = artwork();
      final told = await patiently(
        overwriteCelPixelsOnceTold(
          surface: base,
          channel: CelPixelChannel.colour,
          walk: walkOver(base),
          value: bytes([90, 90, 250]),
        ),
      );
      return writtenOn(base, told.surface);
    });
  });

  // ⚠️Last: the app is let go of the engine it loses only at its end.
  test('its device gone with no other engine to run it on, a pass\'s tile '
      'reads as the tile it walked — not as nothing', () {
    final base = artwork();
    final written = writtenOn(
      base,
      overwriteCelPixels(
        surface: base,
        channel: CelPixelChannel.colour,
        walk: walkOver(base),
        value: bytes([200, 30, 90]),
      ).surface,
    );
    expect(
      written.values.where((tile) => tile.isOnlyOnEngine),
      isNotEmpty,
      reason: '⛔premise: no copy of them is here',
    );

    theAppsEngineLost();
    addTearDown(letTheGoneAppGpuEngineGo);

    for (final MapEntry(key: coord, value: tile) in written.entries) {
      expect(tile.pixels, base.tileAt(coord)!.pixels, reason: 'at $coord');
    }
  });
}
