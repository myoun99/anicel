import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart' show PasteboardBounds;
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/composite_tree_plan.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/shown_everywhere.dart';


/// 🚨fx Levels is read twice — the engine's `tables.wgsl` over a picture,
/// `ChannelTables.through` over the one pixel the eyedropper reads — in
/// integers, from the same words: the byte the one lays is the byte the
/// other reads (levels-shadow-and-choker-join-the-fx-list). So is fx Shift
/// Channels, the other law of one pixel that makes its alpha another
/// (`shift.wgsl`, `ChannelShift.through`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  ResolvedLayerEffect effectOf(EffectKind kind, Map<String, double> lanes) =>
      ResolvedLayerEffect(
        kind: kind,
        values: [
          for (final spec in kind.specs) lanes[spec.id] ?? spec.defaultValue,
        ],
      );

  /// Every byte of each channel, at every alpha there is between them.
  Uint8List colours() {
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < side * side; i += 1) {
      final alpha = i ~/ side < 64 ? 255 : (i * 5) & 255;
      if (alpha > 0) {
        pixels.setAll(i * 4, [
          i & 255,
          (i * 53) & 255,
          (i * 131 + (i >> 5)) & 255,
          alpha,
        ]);
      }
    }
    return pixels;
  }

  BitmapSurface celOf(Uint8List pixels) => BitmapSurface(
    canvasSize: const CanvasSize(width: side, height: side),
    tileSize: side,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: side,
        pixels: Uint8List.fromList(pixels),
      ),
    },
  );

  final effects = <String, (EffectKind, Map<String, double>)>{
    'the three together': (EffectKind.levels, {
      'rgbInputBlack': 25,
      'rgbInputWhite': 180,
      'rgbGamma': 1.5,
      'rgbOutputBlack': 50,
      'rgbOutputWhite': 230,
    }),
    'each on its own': (EffectKind.levels, {
      'redInputBlack': 200,
      'redInputWhite': 40,
      'greenGamma': 0.4,
      'blueOutputBlack': 255,
      'blueOutputWhite': 0,
    }),
    'the alpha cut hard': (EffectKind.levels, {
      'alphaInputBlack': 90,
      'alphaInputWhite': 140,
      'rgbGamma': 0.7,
    }),
    'the alpha turned over': (EffectKind.levels, {
      'alphaOutputBlack': 255,
      'alphaOutputWhite': 0,
      'redOutputBlack': 120,
    }),
    'bits of a number': (EffectKind.arithmetic, {
      'redValue': 60,
      'greenValue': 129,
      'blueValue': 255,
    }),
    'a number more, come round': (EffectKind.arithmetic, {
      'arithmeticOperator': 3,
      'redValue': 60,
      'greenValue': 128,
      'blueValue': 200,
      'clipResultValues': 0,
    }),
    'the alpha all there is': (EffectKind.shiftChannels, {
      'takeAlphaFrom': 8,
      'takeRedFrom': 3,
    }),
    'the alpha a channel, and a channel it': (EffectKind.shiftChannels, {
      'takeAlphaFrom': 2,
      'takeGreenFrom': 0,
    }),
  };

  for (final MapEntry(key: name, value: (kind, set)) in effects.entries) {
    test('$name: what the engine lays is what the eyedropper reads', () async {
      final was = colours();
      for (final share in [100.0, 40.0]) {
        final effect = effectOf(kind, {...set, 'effectOpacity': share});
        final laid = await aRowLaidOnTheEngine(
          composite,
          letters,
          celOf(was),
          [effect],
        );
        var changed = 0;
        for (var at = 0; at < laid.length; at += 4) {
          final read = pixelThroughChain(
            [effect],
            on: (
              paper: const CanvasSize(width: side, height: side),
              x: at ~/ 4 % side,
              y: at ~/ 4 ~/ side,
            ),
            red: was[at],
            green: was[at + 1],
            blue: was[at + 2],
            alpha: was[at + 3],
          );
          final said =
              '${was.sublist(at, at + 4)} at $share laid '
              '${laid.sublist(at, at + 4)}, read $read';
          expect(laid[at + 3], read.alpha, reason: said);
          // A colour under an alpha of few is held to as few steps.
          final off = read.alpha == 255 && share == 100
              ? 0
              : (256 / (read.alpha + 1)).ceil();
          for (final (c, channel) in [
            read.red,
            read.green,
            read.blue,
          ].indexed) {
            if (read.alpha > 0) {
              expect(
                (laid[at + c] - channel.round()).abs(),
                lessThanOrEqualTo(off),
                reason: said,
              );
            }
          }
          changed += [
            for (var c = 0; c < 4; c += 1)
              if (laid[at + c] != was[at + c]) c,
          ].isEmpty
              ? 0
              : 1;
        }
        expect(changed, greaterThan(8000), reason: '⛔premise: it changes');
      }
    });
  }

  /// Every byte of red at 0.703 of itself — of none does that make one
  /// halfway between two — and [then] of what that hands on: what came of
  /// [was], laid and read.
  Future<List<({int was, int laid, double read})>> ofWhatLiesBetween(
    ResolvedLayerEffect then,
  ) async {
    final was = colours();
    final chain = [
      effectOf(EffectKind.gammaPedestalGain, {'redGain': 0.703}),
      then,
    ];
    final laid = await aRowLaidOnTheEngine(
      composite,
      letters,
      celOf(was),
      chain,
    );
    return [
      // The rows that are opaque.
      for (var at = 0; at < side * 64 * 4; at += 4)
        (
          was: was[at],
          laid: laid[at],
          read: pixelThroughChain(
            chain,
            on: (
              paper: const CanvasSize(width: side, height: side),
              x: at ~/ 4 % side,
              y: at ~/ 4 ~/ side,
            ),
            red: was[at],
            green: was[at + 1],
            blue: was[at + 2],
            alpha: 255,
          ).red.toDouble(),
        ),
    ];
  }

  test('🎯bits of what a colour before it hands on between two bytes are '
      'those of the byte it is nearest', () async {
    final made = await ofWhatLiesBetween(
      effectOf(EffectKind.arithmetic, {'redValue': 128}),
    );
    for (final (:was, :laid, :read) in made) {
      final want = (was * 0.703).round() ^ 128;
      expect((laid, read), (want, want), reason: 'of $was');
    }
    // 127.2: between 127 and 128, which bit 128 sets furthest apart.
    expect(made.where((pixel) => pixel.was == 181), isNotEmpty);
  });

  test('levels of what a colour before them hands on between two bytes lie '
      'as far between', () async {
    final made = await ofWhatLiesBetween(
      effectOf(EffectKind.levels, {'redInputWhite': 64}),
    );
    // Four of a byte for one: of the byte it is nearest it would be two off.
    for (final (:was, :laid, :read) in made) {
      final want = math.min(was * 0.703 * 255 / 64, 255);
      expect(laid, closeTo(want, 0.55), reason: 'of $was');
      expect(read.round(), laid, reason: 'of $was');
    }
  });

  // After Effects' cel is the comp's size, so an alpha turned over there
  // fills the comp round what is drawn. A folder whose rows stand for less
  // than the paper is no less of one.
  void showsTheClear(
    EffectKind kind,
    Map<String, double> lanes, {
    required List<int> shown,
    required List<int> inked,
  }) => test('${kind.label}: what is clear shows all over the paper, and not '
      'past it', () {
    const canvas = CanvasSize(width: 200, height: 160);
    final pixels = Uint8List(side * side * 4);
    for (var at = 0; at < pixels.length; at += 4) {
      pixels.setAll(at, const [10, 20, 30, 255]);
    }
    // A tile of ink from the paper's left out past it.
    final cel = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        TileCoord(x: -1, y: 0): BitmapTile(size: side, pixels: pixels),
      },
    );
    final ledger = EngineTileLedger(appGpuEngine);
    addTearDown(ledger.pool.free);
    final row = EngineTiles(
      lineage: cel,
      surface: cel,
      placement: null,
      effects: [effectOf(kind, lanes)],
      keyedBy: const [],
      held: const [],
    );
    const tiles = [(-1, 0), (0, 0), (1, 0), (-1, 1), (0, 1), (1, 1)];
    // Tile after tile.
    final laid = ledger.held((hold) {
      final plan = GpuPlan(appGpuEngine);
      try {
        planCompositeTree(
          plan,
          [CompositeLeaf<EngineRow>(row)],
          hold: hold,
          paper: canvas.canvasRect,
          shows: shownEverywhere,
          letters: letters,
        );
        final out = composite.run(
          ledger.pool,
          plan,
          tiles,
          (-side, 0, 2 * side, 2 * side),
        );
        try {
          return out.read();
        } finally {
          out.free();
        }
      } finally {
        plan.free();
      }
    });
    for (var at = 0; at < laid.length; at += 4) {
      final (tile, pixel) = (at ~/ 4 ~/ (side * side), at ~/ 4 % (side * side));
      final x = tiles[tile].$1 * side + pixel % side;
      final y = tiles[tile].$2 * side + pixel ~/ side;
      final onPaper = x >= 0 && x < 200 && y < 160;
      expect(
        laid.sublist(at, at + 4),
        onPaper ? shown : (x < 0 && y < side ? inked : [0, 0, 0, 0]),
        reason: '($x, $y)',
      );
    }
  });

  showsTheClear(
    EffectKind.levels,
    {'alphaOutputBlack': 255, 'alphaOutputWhite': 0, 'rgbOutputBlack': 51},
    shown: [51, 51, 51, 255],
    inked: [0, 0, 0, 0],
  );
  showsTheClear(
    EffectKind.shiftChannels,
    {'takeAlphaFrom': 8, 'takeBlueFrom': 8},
    shown: [0, 0, 255, 255],
    inked: [10, 20, 255, 255],
  );
}
