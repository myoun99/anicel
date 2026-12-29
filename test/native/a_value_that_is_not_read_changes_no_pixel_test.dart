import 'dart:math' as math;
import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/effect_layouts.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_row_laid_on_the_engine.dart';

/// What the app's effects say of when a value is read (`EffectLayout
/// .reads`) is what the engine draws: at a word that does not read it the
/// value may be anything and no pixel changes, and at each that does it
/// changes some. A row that greys a value the picture still follows, or
/// leaves lit one it does not, tells the hand a lie.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  const paper = CanvasSize(width: side, height: 96);
  const itself = LayerId('itself');
  late GpuComposite composite;
  late EngineLetters letters;
  late EngineTileLedger ledger;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    ledger = EngineTileLedger(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    ledger.pool.free();
    composite.free();
  });

  /// Colours and alphas that change from pixel to pixel, with holes in them.
  final picture = () {
    final pixels = Uint8List(side * side * 4);
    for (var y = 14; y < 84; y += 1) {
      for (var x = 18; x < 112; x += 1) {
        if ((x ~/ 11 + y ~/ 13) % 4 == 3) {
          continue;
        }
        final at = (y * side + x) * 4;
        pixels
          ..[at] = (x * 7 + y * 3) % 256
          ..[at + 1] = (x * 5 + y * 11) % 256
          ..[at + 2] = (x * 13 + y) % 256
          ..[at + 3] = 90 + (x * 3 + y * 5) % 166;
      }
    }
    return BitmapSurface(
      canvasSize: paper,
      tileSize: side,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
    );
  }();

  CanvasPoint somewhere(math.Random by) => CanvasPoint(
    x: 20 + by.nextDouble() * 88,
    y: 16 + by.nextDouble() * 64,
  );

  /// A value [spec] may hold, none of them so far that nothing shows.
  double someOf(EffectParameterSpec spec, math.Random by) {
    const words = {EffectParameterUnit.choice, EffectParameterUnit.flag};
    if (words.contains(spec.unit)) {
      return by.nextInt(spec.maximum.round() + 1).toDouble();
    }
    if (spec.unit == EffectParameterUnit.color) {
      return (0xFF000000 | by.nextInt(0x1000000)).toDouble();
    }
    if (spec.unit == EffectParameterUnit.degrees) {
      return spec.clamp(by.nextDouble() * 300 - 100);
    }
    final end = by.nextBool() ? spec.maximum : spec.minimum;
    final most = math.min(40, (spec.maximum - spec.minimum) * .4);
    return spec.clamp(
      spec.defaultValue +
          (end - spec.defaultValue).clamp(-most, most) *
              (.2 + .7 * by.nextDouble()),
    );
  }

  for (final kind in EffectKind.values) {
    final reads = effectLayoutOf(kind).reads;
    if (reads.isEmpty) {
      continue;
    }
    final specs = kind.parameters;

    Uint8List laid(Map<String, double> says, Map<String, CanvasPoint> at) =>
        aRowLaidOnce(
          composite,
          letters,
          picture,
          [
            ResolvedLayerEffect(
              kind: kind,
              values: [for (final spec in specs) says[spec.id]!],
              points: at,
              layers: {
                for (final spec in specs)
                  if (spec.unit == EffectParameterUnit.layer) spec.id: itself,
              },
              frame: 3,
            ),
          ],
          ledger: ledger,
          reads: {itself: picture},
        );

    /// Whether another [value] changes the picture where [menu] says [word],
    /// the rest of the effect the [setting]th of any it may be.
    bool changes(String value, String menu, int word, int setting) {
      final by = math.Random(setting * 977 + 13);
      final at = {
        for (final spec in specs)
          if (spec.unit == EffectParameterUnit.point) spec.id: somewhere(by),
      };
      final says = {
        for (final spec in specs) spec.id: someOf(spec, by),
        // What lies over the picture is seen.
        for (final spec in specs)
          if (spec.id.endsWith('Opacity')) spec.id: 80.0,
        for (final spec in specs)
          if (spec.id.endsWith('Blend') && spec.choices.isNotEmpty)
            spec.id: 1.0,
        menu: word.toDouble(),
      };
      final before = laid(says, at);
      final spec = specs.firstWhere((spec) => spec.id == value);
      final after = spec.unit == EffectParameterUnit.point
          ? laid(says, {...at, value: somewhere(by)})
          : laid({
              ...says,
              value: [
                for (var i = 0; i < 40; i += 1) someOf(spec, by),
              ].firstWhere((other) => other != says[value]),
            }, at);
      return !listEquals(before, after);
    }

    for (final MapEntry(key: value, value: (id: menu, :words))
        in reads.entries) {
      test('${kind.name}: $value is read while $menu says $words', () {
        final last = specs.firstWhere((spec) => spec.id == menu).maximum;
        for (var word = 0; word <= last; word += 1) {
          final settings = List.generate(24, (index) => index);
          if (words.contains(word)) {
            expect(
              settings.any((n) => changes(value, menu, word, n)),
              isTrue,
              reason: 'at $word nothing it says is seen',
            );
          } else {
            expect(
              [for (final n in settings.take(8)) changes(value, menu, word, n)],
              everyElement(isFalse),
              reason: 'at $word it is still read',
            );
          }
        }
      });
    }
  }
}
