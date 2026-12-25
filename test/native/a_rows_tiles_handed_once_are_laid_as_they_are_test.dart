import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/composite_tree_plan.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🚨A ROW'S TILES HANDED TO THE ENGINE ONCE ARE LAID AS THE ROW IS NOW
/// (card a-stroke-trails-three-times-tvpaints; 관제 2026-12-24: 「행의 눈 ·
/// 불투명도 · 합성 · fx · 프레임 바뀜마다 처음부터 짠 그림과 화소가
/// 같은지를 … 무작위로 바꾸며 둘을 견주는 것 하나면 넓게 덮는다」): a stack
/// of rows changed at random — a tile drawn, taken away or landed, a row's
/// tiles as they were before, its eye, its strength, its blend, its blur —
/// while its pool lets slots go, gives them to others and folds what lies in
/// them, laid at each turn off one ledger that keeps what it handed over and
/// off one of the turn's own that was handed nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final side = gpuTileSide;
  const columns = 3;
  const down = 2;
  final canvas = CanvasSize(width: columns * side, height: down * side);
  final places = [
    for (var y = 0; y < down; y += 1)
      for (var x = 0; x < columns; x += 1) (x, y),
  ];
  late GpuComposite composite;
  late EngineLetters letters;
  late GpuFold fold;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
    fold = GpuFold(appGpuEngine);
  });
  tearDownAll(() {
    fold.free();
    composite.free();
  });

  for (final seed in [1, 2, 3]) {
    test('a stack changed at random is laid as one handed over anew '
        '(seed $seed)', () async {
      final random = math.Random(seed);
      final ledger = EngineTileLedger(
        appGpuEngine,
        // A page of eight tiles, and no budget past what a call holds: each
        // store of a turn lets slots go, and gives them to others.
        byteBudget: 0,
        roomBatch: 4,
        debugTilesAPage: 8,
        foldKernels: () => fold,
      );
      addTearDown(ledger.free);
      final stack = [for (var at = 0; at < 5; at += 1) _Row(canvas)];
      final before = {for (final row in stack) row: <BitmapSurface>[]};
      final made = GpuTileSet.debugMade;
      var laid = 0;
      for (var turn = 0; turn < 60; turn += 1) {
        for (var change = random.nextInt(3); change >= 0; change -= 1) {
          final row = stack[random.nextInt(stack.length)];
          final had = before[row]!;
          final (x, y) = places[random.nextInt(places.length)];
          final at = TileCoord(x: x, y: y);
          final tile = _tileOf(random);
          switch (random.nextInt(9)) {
            case 0 || 1:
              had.add(row.surface);
              row.surface = row.surface.withRebuiltTiles({at: tile});
            case 2:
              had.add(row.surface);
              row.surface = row.surface.withRebuiltTiles({
                at: landedOn(ledger, [null], random.nextInt(256)).single,
              });
            case 3 when row.surface.tiles.containsKey(at):
              had.add(row.surface);
              row.surface = BitmapSurface(
                canvasSize: canvas,
                tileSize: side,
                tiles: {...row.surface.tiles}..remove(at),
              );
            case 4 when had.isNotEmpty:
              row.surface = had[random.nextInt(had.length)];
            case 5:
              row.shown = !row.shown;
            case 6:
              row.opacity = random.nextInt(4) / 3;
            case 7:
              row.blendMode = _blends[random.nextInt(_blends.length)];
            case 8:
              row.blur = random.nextInt(3) * 2;
          }
        }
        // Slots let go beside those a row holds, and tiles moved.
        final own = [
          for (final row in stack)
            for (final tile in row.surface.tiles.values)
              if (!tile.isOnlyOnEngine) tile,
        ];
        if (own.isNotEmpty && random.nextInt(3) == 0) {
          ledger.retire(own[random.nextInt(own.length)]);
        }
        if (random.nextInt(4) == 0) {
          await ledger.foldABatch();
        }
        final rows = [
          for (final row in stack)
            if (row.shown && row.surface.tiles.isNotEmpty) row.asLaid,
        ];
        laid += rows.length;

        List<int> laidBy(EngineTileLedger ledger) => rowsLaidOnce(
          composite,
          letters,
          canvas,
          rows,
          ledger: ledger,
        );
        final kept = laidBy(ledger);

        // Freed with its turn: each holds a page of its own.
        final anew = EngineTileLedger(appGpuEngine);
        try {
          expect(kept, laidBy(anew), reason: 'turn $turn');
        } finally {
          anew.free();
        }
      }

      // ⛔LIVENESS: a row that did not change was handed over by no turn but
      // its first — with the turns' own ledgers, which hand over each.
      expect(GpuTileSet.debugMade - made - laid, lessThan(laid));
    });
  }
}

const _blends = [
  LayerBlendMode.normal,
  LayerBlendMode.multiply,
  LayerBlendMode.screen,
];

/// A row of the stack as it stands.
final class _Row {
  _Row(CanvasSize canvas)
    : surface = BitmapSurface(canvasSize: canvas, tileSize: gpuTileSide);

  BitmapSurface surface;
  bool shown = true;
  double opacity = 1;
  LayerBlendMode blendMode = LayerBlendMode.normal;
  int blur = 0;

  EngineTiles get asLaid => EngineTiles(
    lineage: this,
    surface: surface,
    opacity: opacity,
    blendMode: blendMode,
    effects: [
      if (blur > 0) fx(EffectKind.blur, {'blurriness': blur.toDouble()}),
    ],
  );
}

/// A tile of bytes of its own, clear in places.
BitmapTile _tileOf(math.Random random) {
  final seed = random.nextInt(1 << 20);
  return BitmapTile.written(
    size: gpuTileSide,
    write: (pixels) {
      for (var at = 0; at < pixels.length; at += 4) {
        final n = (at * 2654435761 + seed * 40503) >> 13;
        pixels[at] = n & 255;
        pixels[at + 1] = n >> 8 & 255;
        pixels[at + 2] = n >> 16 & 255;
        pixels[at + 3] = (at ~/ 512 + seed) % 3 == 0 ? 0 : 128 + (n & 127);
      }
    },
  );
}
