@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/app_gpu_settings.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_number_letters.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/native/gpu_fx_plugin.dart';

import '../helpers/a_plugin_steps_input.dart';
import '../helpers/fx_plugin_file.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🗣️유저 2026-11-21 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4):
/// 「최대한 사본안만드는게 중요」, by Q2's 「잃으면 다시 그린다」 — a picture
/// the engine made whole (`EngineTileLedger.landWhole`) — the letters'
/// plate, a plug-in's step — has no copy taken at rest: its maker makes it
/// again on the next engine. Read all the same once its device is gone, it
/// reads as what it landed on: nothing.
void main() {
  // The letters read their faces from the bundle.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('on a ledger of the test\'s own', () {
    late GpuEngine engine;
    late EngineTileLedger ledger;

    setUp(() {
      engine = GpuEngine.onFirstAdapter();
      ledger = EngineTileLedger(engine);
    });
    // ⚠️The ledger's pool is not freed with its test: a tile collected
    // after it lets its slot go there (the ledger's finalizer).
    tearDown(() => engine.close());

    test('🚨a rest copies no tile of a picture made whole — one with no '
        'record beside it, it does — and lost with its device, each reads '
        'as what it landed on', () async {
      final whole = ledger
          .landWhole((x0: 0, y0: 0, columns: 2, rows: 1), by: tilesOf(7))
          .values
          .toList();
      final stroke = landedOn(ledger, [null], 3).single;

      while (await ledger.copyHereABatch()) {}

      expect(stroke.isOnlyOnEngine, isFalse, reason: '⛔premise: it rested');
      expect(
        [for (final tile in whole) tile.isOnlyOnEngine],
        [true, true],
        reason: 'a copy of what its maker makes again',
      );
      engine.debugLose();

      expect(stroke.pixels, everyElement(3));
      for (final tile in whole) {
        expect(tile.pixels, everyElement(0), reason: 'it landed on none');
      }
    });
  });

  group('on the app\'s engine', () {
    late GpuComposite composite;
    late EngineLetters letters;

    setUpAll(() async {
      composite = GpuComposite(appGpuEngine);
      letters = await EngineLetters.open(composite);
    });
    tearDownAll(() => composite.free());
    setUp(AppGpu.debugReset);
    tearDown(AppGpu.debugReset);

    /// Whether a rest left every one of [tiles] the engine's alone.
    Future<List<bool>> eachOnlyOnEngineOnceRested(
      Iterable<BitmapTile> tiles,
    ) async {
      while (await EngineTileLedger.instance.copyHereABatch()) {}
      return [for (final tile in tiles) tile.isOnlyOnEngine];
    }

    test('🚨a cel number\'s plate: a rest copies none of its tiles', () async {
      final plate = letters.celNumberPlate(
        CelNumberLetters(
          text: 'A12',
          color: 0xFF203040,
          center: CanvasPoint(x: 120, y: 60),
          scale: CanvasPoint(x: 1, y: 1),
        ),
        BitmapSurface(
          canvasSize: const CanvasSize(width: 256, height: 128),
          tileSize: gpuTileSide,
          tiles: const {},
        ),
      );
      expect(plate.tiles, isNotEmpty, reason: 'LIVENESS: its letters cover');

      expect(
        await eachOnlyOnEngineOnceRested(plate.tiles.values),
        everyElement(isTrue),
      );
    });

    test('🚨a plug-in\'s step: a rest copies none of the tiles it made',
        () async {
      final (:plugin, :refusal) = GpuFxPlugin.open(
        fxPluginFixture('invert'),
        fxPluginDescriptionOf('a.invert'),
        cut: true,
      );
      expect(refusal, isNull);
      addTearDown(plugin!.close);
      final side = gpuTileSide;
      final made = (await plugin.render(
        input: aPluginStepsInput(
          composite,
          letters,
          BitmapSurface(
            canvasSize: CanvasSize(width: side, height: side),
            tileSize: side,
            tiles: {
              TileCoord(x: 0, y: 0): BitmapTile(
                size: side,
                pixels: Uint8List(side * side * 4)
                  ..fillRange(0, side * side * 4, 200),
              ),
            },
          ),
        ),
        values: Float64List(0),
        moment: (frameIndex: 0, time: 0, frameRate: 24, scale: 1),
      ))!;
      expect(made.tiles, isNotEmpty, reason: 'LIVENESS: it drew');

      expect(
        await eachOnlyOnEngineOnceRested(made.tiles.values),
        everyElement(isTrue),
      );
    });
  });
}
