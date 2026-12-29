import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// (A wipe, and its lanes: those not named are as they are added.)
typedef _Wiped = (EffectKind, Map<String, double>);

/// Wipes of a hard edge, each counted over the whole of a paper.
const _hard = <_Wiped>[
  (EffectKind.linearWipe, {'wipeCompletion': 50}),
  (EffectKind.linearWipe, {'wipeCompletion': 30, 'wipeAngle': 30}),
  (EffectKind.linearWipe, {'wipeCompletion': 71.3, 'wipeAngle': -160}),
  (EffectKind.radialWipe, {'wipeCompletion': 30}),
  (
    EffectKind.radialWipe,
    {
      'wipeCompletion': 30,
      'wipeStart': 45,
      'wipeWay': 1,
      'wipeCenter.x': 100,
      'wipeCenter.y': 120,
    },
  ),
  (EffectKind.radialWipe, {'wipeCompletion': 40, 'wipeWay': 2}),
  (EffectKind.radialWipe, {'wipeCompletion': 83, 'wipeStart': 200}),
  (EffectKind.venetianBlinds, {'wipeCompletion': 30}),
  (
    EffectKind.venetianBlinds,
    {'wipeCompletion': 50, 'blindsDirection': 30, 'blindsWidth': 25.5},
  ),
  (EffectKind.irisWipe, {'irisOuter': 80}),
  // Seven points are six: three corners, and three between.
  (EffectKind.irisWipe, {'irisPoints': 7, 'irisOuter': 80}),
  (EffectKind.irisWipe, {'irisPoints': 32, 'irisOuter': 80}),
  (
    EffectKind.irisWipe,
    {
      'irisPoints': 8,
      'irisOuter': 90,
      'irisUsesInner': 1,
      'irisInner': 40,
      'irisTurn': 20,
    },
  ),
];

/// How much of a pixel lies past an edge, what is past it the way [degrees]
/// clockwise from straight up and its middle [past] it so far: the area of it
/// there, by 256 lines across it the way the edge runs least.
double _covered(double past, double degrees) {
  if (past.abs() > 0.7072) {
    return past > 0 ? 1 : 0;
  }
  final turn = degrees * math.pi / 180;
  final (across, down) = (math.sin(turn).abs(), math.cos(turn).abs());
  final (less, more) = (math.min(across, down), math.max(across, down));
  var sum = 0.0;
  for (var line = 0; line < 256; line += 1) {
    final there = past + ((line + 0.5) / 256 - 0.5) * less;
    sum += (0.5 + there / more).clamp(0.0, 1.0);
  }
  return sum / 256;
}

/// How far ([x], [y]) lies along [degrees], clockwise from straight up.
double _along(double x, double y, double degrees) {
  final turn = degrees * math.pi / 180;
  return x * math.sin(turn) - y * math.cos(turn);
}

/// What [effect] leaves of the pixels of [paper], 0…1, by how much of each
/// lies past what — in doubles, from what each says of itself.
double Function(int x, int y) _leftBy(
  ResolvedLayerEffect effect,
  CanvasSize paper,
) {
  final lane = effect.parameter;
  final (middleX, middleY) = (paper.width / 2, paper.height / 2);
  switch (effect.kind) {
    // A line that comes the way it is turned, and has gone so much of what
    // the paper is long that way.
    case EffectKind.linearWipe:
      final degrees = lane('wipeAngle');
      final corners = [
        for (final x in [-middleX, middleX])
          for (final y in [-middleY, middleY]) _along(x, y, degrees),
      ];
      final (first, last) = (
        corners.reduce(math.min),
        corners.reduce(math.max),
      );
      final gone = first + (last - first) * lane('wipeCompletion') / 100;
      return (x, y) => _covered(
        _along(x + 0.5 - middleX, y + 0.5 - middleY, degrees) - gone,
        degrees,
      );
    // What lies past both sides of what has been swept, or, of more than
    // half a turn, past either.
    case EffectKind.radialWipe:
      final centre = effect.pointOnPaper('wipeCenter', paper);
      final swept = 360 * lane('wipeCompletion') / 100;
      final from =
          lane('wipeStart') -
          swept * const [0, 1, 0.5][lane('wipeWay').round()];
      return (x, y) {
        final (right, down) = (x + 0.5 - centre.x, y + 0.5 - centre.y);
        final (first, last) = (from + 90, from + swept - 90);
        final one = _covered(_along(right, down, first), first);
        final other = _covered(_along(right, down, last), last);
        if (one == 0 || one == 1 || other == 0 || other == 1) {
          return swept <= 180 ? 1 - one * other : (1 - one) * (1 - other);
        }
        // Both sides run through it: by 64 places a side.
        var left = 0;
        for (var at = 0; at < 64 * 64; at += 1) {
          final (u, v) = (
            right + (at % 64 + 0.5) / 64 - 0.5,
            down + (at ~/ 64 + 0.5) / 64 - 0.5,
          );
          final (a, b) = (_along(u, v, first) > 0, _along(u, v, last) > 0);
          left += (swept <= 180 ? a && b : a || b) ? 0 : 1;
        }
        return left / (64 * 64);
      };
    // So much of every so much, from the middle on.
    case EffectKind.venetianBlinds:
      final each = lane('blindsWidth');
      final blind = each * lane('wipeCompletion') / 100;
      final degrees = lane('blindsDirection') + 90;
      return (x, y) {
        final at = _along(x + 0.5 - middleX, y + 0.5 - middleY, degrees);
        final nearest = (at / each).roundToDouble() * each;
        var left = 1.0;
        for (final begins in [nearest - each, nearest, nearest + each]) {
          left -=
              _covered(at - begins, degrees) -
              _covered(at - begins - blind, degrees);
        }
        return left;
      };
    // What lies in the star, by the side of it that a pixel lies towards.
    case _:
      final centre = effect.pointOnPaper('irisCenter', paper);
      final corners = lane('irisPoints').round() ~/ 2;
      final outer = lane('irisOuter');
      final half = math.pi / corners;
      final inner = effect.flag('irisUsesInner')
          ? lane('irisInner')
          : outer * math.cos(half);
      return (x, y) {
        final (right, down) = (x + 0.5 - centre.x, y + 0.5 - centre.y);
        // How far round from the nearest corner, either way alike.
        final turn = lane('irisTurn') * math.pi / 180;
        final round = (math.atan2(right, -down) - turn) % (2 * half);
        final beside = math.min(round, 2 * half - round);
        final out = math.sqrt(right * right + down * down);
        final (along, aside) = (out * math.cos(beside), out * math.sin(beside));
        // From the corner to where the next side begins.
        final (sideX, sideY) = (
          inner * math.cos(half) - outer,
          inner * math.sin(half),
        );
        final long = math.sqrt(sideX * sideX + sideY * sideY);
        final past = (sideX * aside - sideY * (along - outer)) / long;
        // Which way that is: from the corner's, to the side it lies on.
        final off = math.atan2(sideX, -sideY);
        final corner = math.atan2(right, -down) - round;
        final way = round <= half ? corner + off : corner + 2 * half - off;
        return 1 - _covered(past, way * 180 / math.pi);
      };
  }
}

/// What a feather leaves beside a side of each that runs aslant, away from
/// its corners: Φ(3d / feather) of 255 at d pixels off it, counted by hand
/// from where the side lies: how far off, of 255, how opaque at some pixels.
/// A line at -120 that has gone 40 of the way
/// stands 34.97 short of the middle; (119, 51) is 4.08 past it, and with a
/// sigma of 20/3 that is Φ(0.61), 0.73 of 255.
/// (How soft a feather is is every_softness_is_one_test's.)
const _feathered =
    <(EffectKind, Map<String, double>, double, Map<(int, int), double>)>[
  (
    EffectKind.linearWipe,
    {'wipeCompletion': 40, 'wipeAngle': -120, 'wipeFeather': 20},
    1.5,
    {
      (207, 173): 11.8,
      (119, 51): 186.3,
      (196, 175): 118.3,
      (230, 222): 41.3,
      (178, 54): 0,
      (22, 39): 255,
    },
  ),
  (EffectKind.radialWipe, {'wipeCompletion': 30, 'wipeFeather': 20}, 1.5, {
    (119, 51): 229.5,
    (239, 174): 237.1,
    (197, 151): 140.8,
    (178, 54): 0,
    (22, 39): 255,
  }),
  (EffectKind.radialWipe, {'wipeCompletion': 30, 'wipeFeather': 4}, 5, {
    (126, 60): 222,
    (127, 60): 164.9,
    (128, 60): 90.1,
    (180, 145): 159.1,
    (200, 151): 123.4,
  }),
  (EffectKind.irisWipe, {'irisOuter': 80, 'irisFeather': 4}, 5, {
    (97, 99): 176.3,
    (113, 72): 150.8,
    (113, 75): 47.1,
    (128, 128): 0,
  }),
  (EffectKind.irisWipe, {'irisOuter': 80, 'irisFeather': 20}, 2, {
    (88, 105): 202.6,
    (113, 75): 109.3,
    (152, 162): 52,
    (105, 153): 3.4,
    (22, 39): 255,
  }),
  (
    EffectKind.irisWipe,
    {'irisPoints': 12, 'irisOuter': 80, 'irisFeather': 20},
    2,
    {(98, 192): 147.7, (83, 179): 91.1},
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

/// The four wipes, laid by the engine beside what is counted by hand.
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

  // On a paper of the canvas' size, and on one twice as wide, by its left
  // half.
  for (final (kind, lanes) in _hard) {
    test('${kind.label} $lanes leaves of each pixel what lies past its '
        'edge', () async {
      final effect = _wipe(kind, lanes);
      for (final width in const [side, 2 * side]) {
        final paper = CanvasSize(width: width, height: side);
        final left = _leftBy(effect, paper);
        final out = await laid(effect, paper: paper.canvasRect);
        var some = 0;
        for (var at = 0; at < side * side; at += 1) {
          final (x, y) = (at % side, at ~/ side);
          final [r, g, b, a] = out.sublist(at * 4, at * 4 + 4);
          final want = left(x, y) * 255;
          expect(a, closeTo(want, 1), reason: '($x, $y) on $width');
          if (a > 200) {
            expect([r, g, b], [40, 90, 200], reason: 'its colour');
          }
          some += a > 0 && a < 255 ? 1 : 0;
        }
        final isUpright =
            lanes.length == 1 &&
            (kind == EffectKind.linearWipe ||
                kind == EffectKind.venetianBlinds);
        // Of the wider paper only the half that is looked at counts.
        if (width == side) {
          expect(some, isUpright ? 0 : greaterThan(80), reason: '⛔premise');
        }
      }
    });
  }

  // Counted off a drawing: a line half the way across; a sector of 108
  // degrees from straight up; blinds of 6 of every 20 from the middle; and a
  // triangle 80 out, whose side below lies 40 from the middle.
  test('each leaves what it says', () async {
    for (final (kind, lanes, gone, stays) in const [
      (EffectKind.linearWipe, {'wipeCompletion': 50.0}, [(127, 9)], [(128, 9)]),
      (
        EffectKind.radialWipe,
        {'wipeCompletion': 30.0},
        [(130, 9), (250, 160)],
        [(125, 9), (250, 175)],
      ),
      (
        EffectKind.venetianBlinds,
        {'wipeCompletion': 30.0},
        [(128, 150), (133, 150), (148, 98), (28, 105)],
        [(127, 150), (134, 150), (147, 98), (22, 39)],
      ),
      (
        EffectKind.irisWipe,
        {'irisOuter': 80.0},
        [(128, 50), (128, 166), (70, 166)],
        [(128, 46), (128, 169), (54, 166)],
      ),
    ]) {
      final out = await laid(_wipe(kind, lanes));
      int left((int, int) at) => out[(at.$2 * side + at.$1) * 4 + 3];
      expect(gone.map(left), everyElement(0), reason: kind.label);
      expect(stays.map(left), everyElement(255), reason: kind.label);
    }
  });

  for (final (kind, lanes, off, drawn) in _feathered) {
    test('${kind.label} $lanes', () async {
      final out = await laid(_wipe(kind, lanes));
      for (final MapEntry(key: (x, y), value: left) in drawn.entries) {
        final [r, g, b, a] = out.sublist((y * side + x) * 4).take(4).toList();
        expect(a, closeTo(left, 0.5 + off), reason: 'at ($x, $y)');
        if (a > 200) {
          expect([r, g, b], [40, 90, 200], reason: 'its colour at ($x, $y)');
        }
      }
    });
  }

  test('🚨the eyedropper reads a pixel as opaque as the wipe leaves it, its '
      'edge feathered or not', () async {
    final inked = aPictureOfFourTiles((x, y) => [40, 90, 200, 255 - y ~/ 4]);
    for (final (kind, lanes) in _hard.followedBy([
      for (final (kind, lanes, _, _) in _feathered) (kind, lanes),
    ])) {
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
