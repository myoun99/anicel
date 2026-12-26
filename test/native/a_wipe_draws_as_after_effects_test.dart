import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// (A wipe, its lanes, how far what it leaves may lie from After Effects',
/// of 255, and how opaque some pixels came out.)
typedef _Drawn = (
  EffectKind,
  Map<String, double>,
  double,
  Map<(int, int), double>,
);

/// How far a hard edge aslant may lie from After Effects', which counts how
/// much of a pixel lies past it by its corners, a 16th of a pixel on.
const double _aslant = 24;

/// What After Effects 2027 left of a picture opaque all over, 256 by 256
/// (검증 2026-12-23, on what-moves-the-pixels-joins-the-fx-list), 16 bits a
/// channel. The lanes not named are as they are added.
const _drawn = <_Drawn>[
  (EffectKind.linearWipe, {'wipeCompletion': 50}, 0.5, {
    (127, 9): 0,
    (128, 9): 255,
    (22, 39): 0,
    (196, 175): 255,
  }),
  (EffectKind.linearWipe, {'wipeCompletion': 30, 'wipeAngle': 30}, _aslant, {
    (21, 147): 72.7,
    (207, 254): 171.3,
    (99, 192): 80.7,
    (156, 225): 58.8,
    (109, 198): 31.9,
    (27, 198): 0,
    (28, 150): 255,
  }),
  (EffectKind.linearWipe, {'wipeCompletion': 50, 'wipeFeather': 40}, 1, {
    (119, 51): 76.1,
    (126, 63): 118.1,
    (112, 87): 41.5,
    (106, 15): 21.4,
    (22, 39): 0,
    (207, 173): 255,
  }),
  (
    EffectKind.linearWipe,
    {'wipeCompletion': 40, 'wipeAngle': -120, 'wipeFeather': 20},
    2,
    {
      (207, 173): 21,
      (119, 51): 176.5,
      (196, 175): 120.2,
      (230, 222): 53.7,
      (178, 54): 0,
      (22, 39): 255,
    },
  ),
  (EffectKind.radialWipe, {'wipeCompletion': 30}, _aslant, {
    (162, 139): 195.2,
    (243, 165): 114.5,
    (140, 132): 231.1,
    (185, 146): 76.7,
    (158, 137): 21.9,
    (178, 54): 0,
    (28, 150): 255,
  }),
  (
    EffectKind.radialWipe,
    {
      'wipeCompletion': 30,
      'wipeStart': 45,
      'wipeWay': 1,
      'wipeCenter.x': 100,
      'wipeCenter.y': 120,
    },
    _aslant,
    {
      (71, 105): 127.5,
      (164, 55): 104.6,
      (190, 29): 104.6,
      (22, 39): 0,
      (119, 51): 0,
      (28, 150): 255,
      (28, 98): 255,
    },
  ),
  (EffectKind.radialWipe, {'wipeCompletion': 40, 'wipeWay': 2}, _aslant, {
    (152, 120): 233.1,
    (173, 113): 188.3,
    (234, 93): 142.4,
    (164, 116): 210.2,
    (22, 39): 0,
    (28, 150): 255,
  }),
  (EffectKind.radialWipe, {'wipeCompletion': 30, 'wipeFeather': 20}, 1.5, {
    (119, 51): 217.1,
    (126, 63): 145.6,
    (239, 174): 226.3,
    (197, 151): 137.9,
    (132, 12): 75,
    (178, 54): 0,
    (22, 39): 255,
  }),
  (EffectKind.radialWipe, {'wipeCompletion': 30, 'wipeFeather': 40}, 2, {
    (207, 173): 225.4,
    (119, 51): 178.9,
    (126, 63): 136.9,
    (112, 87): 213.5,
    (239, 174): 190.6,
    (22, 39): 255,
  }),
  // By a little: its lines go by boxes even so, its sector and its star by
  // the bell while a box would be less than three pixels wide (2026-12-24,
  // on the-fx-list-grows-on-its-laid-floor).
  (EffectKind.linearWipe, {'wipeCompletion': 50, 'wipeFeather': 0.5}, 1, {
    (126, 9): 10.8,
    (127, 9): 67.7,
    (128, 9): 187.3,
    (129, 9): 244.2,
  }),
  (EffectKind.linearWipe, {'wipeCompletion': 50, 'wipeFeather': 2.5}, 1, {
    (126, 9): 37,
    (127, 9): 93.7,
    (128, 9): 161.3,
    (129, 9): 218,
  }),
  (EffectKind.radialWipe, {'wipeCompletion': 30, 'wipeFeather': 1}, 5, {
    (129, 127): 31.5,
    (127, 60): 190.9,
    (128, 60): 64.1,
    (200, 151): 117.7,
    (22, 39): 255,
  }),
  (EffectKind.radialWipe, {'wipeCompletion': 30, 'wipeFeather': 2}, 5, {
    (129, 126): 32.7,
    (127, 60): 169.5,
    (128, 60): 85.5,
    (180, 145): 160.4,
    (178, 54): 0,
  }),
  (EffectKind.radialWipe, {'wipeCompletion': 30, 'wipeFeather': 4}, 5, {
    (129, 126): 91.5,
    (127, 60): 150.7,
    (126, 60): 192.9,
    (200, 151): 124.1,
  }),
  (EffectKind.irisWipe, {'irisOuter': 80, 'irisFeather': 2}, 8, {
    (60, 166): 38,
    (127, 50): 38,
    (113, 72): 159,
    (128, 128): 0,
  }),
  (EffectKind.irisWipe, {'irisOuter': 80, 'irisFeather': 4}, 8, {
    (60, 166): 84,
    (127, 50): 77,
    (113, 72): 149,
    (97, 99): 177,
  }),
  (EffectKind.irisWipe, {'irisOuter': 80, 'irisFeather': 8}, 8, {
    (60, 166): 145,
    (127, 50): 139,
    (63, 165): 54,
    (22, 39): 255,
  }),
  (EffectKind.venetianBlinds, {'wipeCompletion': 30}, 3, {
    (28, 150): 145.4,
    (28, 98): 145.4,
    (88, 105): 144.4,
    (74, 234): 110.6,
    (232, 39): 0,
    (22, 39): 255,
  }),
  (
    EffectKind.venetianBlinds,
    {'wipeCompletion': 50, 'blindsDirection': 30, 'blindsWidth': 25.5},
    _aslant,
    {
      (28, 98): 33.9,
      (17, 14): 183.3,
      (165, 90): 199.2,
      (167, 111): 205.2,
      (28, 150): 0,
      (22, 39): 255,
    },
  ),
  (
    EffectKind.venetianBlinds,
    {'wipeCompletion': 50, 'blindsWidth': 40, 'wipeFeather': 10},
    3,
    {(22, 39): 20.9, (28, 150): 126.7, (207, 173): 151.7, (105, 153): 62.6},
  ),
  (EffectKind.irisWipe, {'irisOuter': 80}, _aslant, {
    (94, 105): 191,
    (188, 152): 157,
    (110, 78): 86,
    (126, 50): 129,
    (131, 53): 197,
    (105, 153): 0,
    (22, 39): 255,
  }),
  // Seven points are six: three corners, and three between.
  (EffectKind.irisWipe, {'irisPoints': 7, 'irisOuter': 80}, _aslant, {
    (94, 105): 191,
    (188, 152): 157,
    (110, 78): 86,
    (152, 162): 0,
  }),
  (EffectKind.irisWipe, {'irisPoints': 32, 'irisOuter': 80}, _aslant, {
    (99, 202): 161,
    (181, 186): 84,
    (48, 130): 116,
    (65, 176): 231,
    (119, 51): 0,
    (22, 39): 255,
  }),
  (
    EffectKind.irisWipe,
    {
      'irisPoints': 8,
      'irisOuter': 90,
      'irisUsesInner': 1,
      'irisInner': 40,
      'irisTurn': 20,
    },
    _aslant + 6,
    {
      (163, 96): 229,
      (160, 60): 204,
      (59, 95): 227,
      (80, 133): 54,
      (98, 192): 0,
      (28, 150): 255,
    },
  ),
  (EffectKind.irisWipe, {'irisOuter': 80, 'irisFeather': 20}, 3, {
    (119, 51): 234,
    (152, 162): 27,
    (126, 63): 22,
    (88, 105): 231,
    (113, 75): 102,
    (105, 153): 0,
    (22, 39): 255,
  }),
  (
    EffectKind.irisWipe,
    {'irisPoints': 12, 'irisOuter': 80, 'irisFeather': 20},
    3,
    {(119, 51): 157, (98, 192): 159, (83, 179): 75, (197, 151): 133},
  ),
];

/// The same on a layer twice as wide as high, 512 by 256, by its left half.
const _drawnWide = <_Drawn>[
  (EffectKind.linearWipe, {'wipeCompletion': 30, 'wipeAngle': 30}, _aslant, {
    (113, 156): 26.9,
    (192, 201): 170.3,
    (185, 197): 160.4,
    (10, 96): 151.4,
    (96, 146): 62.8,
    (32, 179): 0,
    (22, 39): 255,
  }),
  (
    EffectKind.venetianBlinds,
    {'wipeCompletion': 50, 'blindsDirection': 30, 'blindsWidth': 40},
    _aslant,
    {(178, 23): 169.3, (230, 93): 160.4, (22, 39): 255},
  ),
];

/// [kind] at [lanes], a point named by its two.
ResolvedLayerEffect _wipe(EffectKind kind, Map<String, double> lanes) => fx(
  kind,
  lanes,
  points: {
    for (final spec in kind.parameters)
      if (spec.unit == EffectParameterUnit.point)
        spec.id: switch ((lanes['${spec.id}.x'], lanes['${spec.id}.y'])) {
          (final x?, final y?) => CanvasPoint(x: x, y: y),
          _ => null,
        },
  },
);

/// The four wipes, laid by the engine beside After Effects' own.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = fourTilesSide;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  final whole = aPictureOfFourTiles((x, y) => [40, 90, 200, 255]);

  Future<Uint8List> laid(
    ResolvedLayerEffect effect, {
    BitmapSurface? of,
    Rect? paper,
  }) => aRowLaidOnTheEngine(
    composite,
    letters,
    of ?? whole,
    [effect],
    paper: paper,
  );

  void leaves(_Drawn case_, {Rect? paper}) {
    final (kind, lanes, off, drawn) = case_;
    test('${kind.label} $lanes on ${paper ?? 'its canvas'} leaves what After '
        'Effects does', () async {
      final out = await laid(_wipe(kind, lanes), paper: paper);
      for (final MapEntry(key: (x, y), value: left) in drawn.entries) {
        final [r, g, b, a] = out.sublist((y * side + x) * 4).take(4).toList();
        expect(a, closeTo(left, 0.5 + off), reason: 'at ($x, $y)');
        if (a > 200) {
          expect([r, g, b], [40, 90, 200], reason: 'its colour at ($x, $y)');
        }
      }
    });
  }

  _drawn.forEach(leaves);
  for (final each in _drawnWide) {
    leaves(each, paper: const Rect.fromLTWH(0, 0, 512, 256));
  }

  test('🚨the eyedropper reads a pixel as opaque as the wipe leaves it, its '
      'edge feathered or not', () async {
    final inked = aPictureOfFourTiles((x, y) => [40, 90, 200, 255 - y ~/ 4]);
    for (final (kind, lanes, _, _) in _drawn) {
      final effect = _wipe(kind, lanes);
      final out = await laid(effect, of: inked);
      var some = 0;
      for (var at = 0; at < side * side; at += 379) {
        final (x, y) = (at % side, at ~/ side);
        final (:red, :green, :blue, :alpha) = pixelThroughChain(
          [effect],
          red: 40,
          green: 90,
          blue: 200,
          alpha: 255 - y ~/ 4,
          on: (paper: inked.canvasSize, x: x, y: y),
        );
        expect(
          alpha,
          closeTo(out[at * 4 + 3], 1),
          reason: '${kind.label} $lanes at ($x, $y)',
        );
        for (final (channel, was) in [(red, 40), (green, 90), (blue, 200)]) {
          expect(channel, closeTo(was, 0.01));
        }
        some += alpha == 0 || alpha == 255 - y ~/ 4 ? 0 : 1;
      }
      if (lanes.keys.any((lane) => lane.endsWith('Feather'))) {
        expect(some, isPositive, reason: '⛔premise: $kind $lanes');
      }
    }
  });

  test('a wipe that is done leaves nothing, on the paper or past it, and one '
      'that has not begun all of it', () async {
    const small = Rect.fromLTWH(60, 70, 90, 80);
    for (final (kind, turn) in const [
      (EffectKind.linearWipe, 'wipeAngle'),
      (EffectKind.radialWipe, 'wipeStart'),
      (EffectKind.venetianBlinds, 'blindsDirection'),
    ]) {
      for (final feather in const [0.0, 30.0]) {
        final lanes = {'wipeFeather': feather, turn: 30.0};
        final done = await laid(
          _wipe(kind, {...lanes, 'wipeCompletion': 100}),
          paper: small,
        );
        expect(done.every((channel) => channel == 0), isTrue, reason: '$kind');
        final none = await laid(
          _wipe(kind, {...lanes, 'wipeCompletion': 0}),
          paper: small,
        );
        expect(
          [for (var at = 3; at < none.length; at += 4) none[at]],
          everyElement(255),
          reason: '$kind',
        );
      }
    }
    final open = await laid(
      _wipe(EffectKind.irisWipe, {'irisOuter': 2000}),
      paper: small,
    );
    expect(open.every((channel) => channel == 0), isTrue);
  });
}
