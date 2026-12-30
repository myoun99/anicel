import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;

import '../helpers/a_row_laid_on_the_engine.dart';

/// 🚨fx Change Color, Change to Color and Leave Color are written twice — the
/// engine's `change.wgsl` over a picture, `ColorChange.through` over the one
/// pixel the eyedropper reads —, and so are Color Balance (HLS) and what
/// Invert turns over in HLS (`hls.wgsl`, `HlsChange.through`): in integers,
/// from the same words, the byte the one lays is the byte the other reads,
/// for every way a colour is chosen and changed
/// (the-fx-list-grows-on-its-laid-floor, 유저 2026-12-22).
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

  ResolvedLayerEffect effectOf(EffectKind kind, Map<String, double> set) {
    final specs = ResolvedLayerEffect(kind: kind, values: const []).specs;
    return ResolvedLayerEffect(
      kind: kind,
      values: [for (final spec in specs) set[spec.id] ?? spec.defaultValue],
    );
  }

  /// A tile of colours from all over the cube, greys and the primaries'
  /// edges among them, opaque but for its last rows, half there.
  Uint8List colours() {
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < side * side; i += 1) {
      final colour = switch (i % 16) {
        0 => [i >> 6, i >> 6, i >> 6],
        1 => [255, (i >> 4) & 255, 0],
        2 => [0, (i >> 4) & 255, 255],
        3 => [(i >> 4) & 255, 0, 255],
        _ => [i * 7, i * 53, i * 131 + (i >> 5)],
      };
      pixels.setAll(i * 4, [
        for (final channel in colour) channel & 255,
        if (i ~/ side < 112) 255 else 128,
      ]);
    }
    return pixels;
  }

  final changes = <String, (EffectKind, Map<String, double>)>{
    'moved in HLS': (EffectKind.colorBalanceHls, {
      'hlsHue': 77,
      'hlsLightness': -31,
      'hlsSaturation': 23,
    }),
    'lightened and dulled in HLS': (EffectKind.colorBalanceHls, {
      'hlsHue': -163,
      'hlsLightness': 13,
      'hlsSaturation': -57,
    }),
    'all of an HLS turned over': (EffectKind.invert, {
      'invertChannel': 4,
      'invertBlend': 13,
    }),
    'a grey by its colour': (EffectKind.blackAndWhite, {
      'greyCyans': -120,
      'greyMagentas': 260,
    }),
    'a grey laid in a hue': (EffectKind.blackAndWhite, {'greyIsTinted': 1}),
    'its inks moved by what there is of each': (EffectKind.selectiveColor, {
      'redsBlack': 60,
      'yellowsCyan': -40,
      'greensMagenta': 100,
      'cyansYellow': 70,
      'bluesBlack': -80,
      'magentasCyan': 90,
      'whitesYellow': 55,
      'neutralsMagenta': -35,
      'blacksBlack': -20,
    }),
    'its inks moved by the whole': (EffectKind.selectiveColor, {
      'inkMethod': 1,
      'redsYellow': -60,
      'greensCyan': 30,
      'bluesMagenta': -100,
      'bluesBlack': -100,
      'whitesBlack': 25,
      'neutralsCyan': -15,
      'blacksYellow': -45,
    }),
    'through a glass': (EffectKind.photoFilter, {
      'photoFilterGlass': 5,
      'photoFilterDensity': 80,
      'preserveLuminosity': 0,
    }),
    'through a glass, as bright': (EffectKind.photoFilter, {
      'photoFilterGlass': 20,
      'photoFilterDensity': 70,
    }),
    'its weak colours stronger': (EffectKind.vibrance, {
      'vibranceAmount': 80,
      'vibranceSaturation': 25,
    }),
    'its strong colours weaker': (EffectKind.vibrance, {
      'vibranceAmount': -70,
      'vibranceSaturation': -30,
    }),
    'cut to black and white': (EffectKind.threshold, {}),
    'cut to levels': (EffectKind.posterize, {'posterizeLevel': 9}),
    'its channels what it is as a whole': (EffectKind.shiftChannels, {
      'takeRedFrom': 5,
      'takeGreenFrom': 7,
      'takeBlueFrom': 6,
    }),
    'its channels others and how bright it is': (EffectKind.shiftChannels, {
      'takeRedFrom': 4,
      'takeGreenFrom': 0,
      'takeBlueFrom': 1,
    }),
    'a hue turned over': (EffectKind.invert, {'invertChannel': 5}),
    'a saturation turned over': (EffectKind.invert, {'invertChannel': 7}),
    'turned by red, green and blue': (EffectKind.changeColor, {
      'hueTransform': 77,
      'colorToChange': 0xFFCC4D33 + 0.0,
      'matchingSoftness': 50,
    }),
    'lightened by hue': (EffectKind.changeColor, {
      'lightnessTransform': 31,
      'saturationTransform': -23,
      'colorToChange': 0xFF3366E6 + 0.0,
      'matchingSoftness': 20,
      'matchColors': 1,
    }),
    'dulled by all but chroma': (EffectKind.changeColor, {
      'lightnessTransform': -12,
      'saturationTransform': 64,
      'colorToChange': 0xFF808080 + 0.0,
      'matchingSoftness': 77,
      'matchColors': 2,
      'invertColorCorrectionMask': 1,
    }),
    'its mask': (EffectKind.changeColor, {
      'changeColorView': 1,
      'colorToChange': 0xFF11C0A0 + 0.0,
      'matchingSoftness': 100,
      'matchColors': 2,
    }),
    'all but one colour greyed': (EffectKind.leaveColor, {
      'amountToDecolor': 100,
      'colorToLeave': 0xFFCC4D33 + 0.0,
      'edgeSoftness': 40,
    }),
    'all but one hue half greyed': (EffectKind.leaveColor, {
      'amountToDecolor': 53,
      'colorToLeave': 0xFF3366E6 + 0.0,
      'leaveTolerance': 22,
      'edgeSoftness': 60,
      'matchColors': 1,
    }),
    'a hue set': (EffectKind.changeToColor, {
      'changeFrom': 0xFFCC4D33 + 0.0,
      'changeTo': 0xFF3366E6 + 0.0,
      'hueTolerance': 40,
    }),
    'all of it set': (EffectKind.changeToColor, {
      'changeFrom': 0xFF20A040 + 0.0,
      'changeTo': 0xFFFFE010 + 0.0,
      'changeWhat': 3,
      'hueTolerance': 60,
      'changeSoftness': 0,
    }),
    'all of it moved': (EffectKind.changeToColor, {
      'changeFrom': 0xFFCC4D33 + 0.0,
      'changeTo': 0xFF3366E6 + 0.0,
      'changeWhat': 3,
      'changeBy': 1,
      'hueTolerance': 100,
      'lightnessTolerance': 80,
      'saturationTolerance': 80,
      'changeSoftness': 100,
    }),
    'its matte': (EffectKind.changeToColor, {
      'changeFrom': 0xFF7F40FF + 0.0,
      'hueTolerance': 100,
      'viewCorrectionMatte': 1,
    }),
  };

  for (final MapEntry(key: name, value: (kind, set)) in changes.entries) {
    test('$name: what the engine lays is what the eyedropper reads', () async {
      final was = colours();
      final cel = BitmapSurface(
        canvasSize: const CanvasSize(width: side, height: side),
        tileSize: side,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(
            size: side,
            pixels: Uint8List.fromList(was),
          ),
        },
      );
      for (final share in [100.0, 40.0]) {
        final effect = effectOf(kind, {...set, 'effectOpacity': share});
        final laid = await aRowLaidOnTheEngine(composite, letters, cel, [
          effect,
        ]);
        var changed = 0;
        for (var at = 0; at < laid.length; at += 4) {
          final read = pixelThroughChain(
            [effect],
            on: (paper: cel.canvasSize, x: at ~/ 4 % side, y: at ~/ 4 ~/ side),
            red: was[at],
            green: was[at + 1],
            blue: was[at + 2],
            alpha: was[at + 3],
          );
          final said =
              '${was.sublist(at, at + 4)} at $share laid '
              '${laid.sublist(at, at + 4)}, read $read';
          expect(laid[at + 3], was[at + 3], reason: said);
          // A mix is rounded once more, and a pixel half there holds a
          // colour to half a byte.
          final off = share == 100 && was[at + 3] == 255 ? 0 : 1;
          for (final (c, channel) in [
            read.red,
            read.green,
            read.blue,
          ].indexed) {
            expect(
              (laid[at + c] - channel.round()).abs(),
              lessThanOrEqualTo(off),
              reason: said,
            );
          }
          changed += laid[at] == was[at] && laid[at + 1] == was[at + 1] ? 0 : 1;
        }
        expect(changed, greaterThan(400), reason: '⛔premise: it changes some');
      }
    });
  }
}
