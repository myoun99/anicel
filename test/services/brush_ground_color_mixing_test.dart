import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/services/brush_dab_share.dart';
import 'package:anicel/src/services/brush_ground_color_mixing.dart';
import 'package:anicel/src/services/brush_preset_defaults.dart';
import 'package:anicel/src/services/brush_stroke_landing.dart';

import '../helpers/a_mixing_stroke_on_the_engine.dart';
import '../helpers/surface_rgba_in_place.dart';

/// A dab carrying [color] at ([x], 64); only colour, position, size and
/// [pressure] matter here. It stands for no path, so it takes a whole
/// stamp's pickup and refill.
BrushDab dabAt(double x, int color, {double pressure = 1.0}) => BrushDab(
  center: CanvasPoint(x: x, y: 64),
  color: color,
  size: 10,
  opacity: 1.0,
  flow: 1.0,
  hardness: 1.0,
  tipShape: BrushTipShape.round,
  pressure: pressure,
  sequence: 0,
);

const _canvas = CanvasSize(width: 512, height: 128);

/// A cel of [argb] where x is under 256, bare canvas past it — where the
/// dabs from [bareFrom] lie.
BitmapSurface groundOf(int argb) =>
    aGroundOf(_canvas, (x, _) => x < 256 ? argb : 0);

/// The first x of bare canvas a dab of [dabAt]'s lies wholly on.
const double bareFrom = 300;

final BitmapSurface bare = aGroundOf(_canvas, (_, _) => 0);

int redOf(BrushDab dab) => (dab.color >> 16) & 0xFF;

int alphaOf(BrushDab dab) => (dab.color >> 24) & 0xFF;

/// What [shape] lays of [dabs] over [ground], each dab a batch of its own.
List<BrushDab> laid(
  BrushShape shape,
  BitmapSurface ground,
  List<BrushDab> dabs, {
  math.Random? random,
}) {
  final stroke = AMixingStroke(shape, ground: ground, random: random);
  try {
    return [for (final dab in dabs) ...stroke.lay([dab])];
  } finally {
    stroke.end();
  }
}

void main() {
  const red = 0xFFFF0000;
  const black = 0xFF000000;
  const blue = 0xFF0000FF;
  const white = 0xFFFFFFFF;

  BrushShape mixing({
    double paintAmount = 1.0,
    double paintDensity = 1.0,
    double colorStretch = 0.0,
  }) => BrushShape(
    mixesGroundColor: true,
    paintAmount: paintAmount,
    paintDensity: paintDensity,
    colorStretch: colorStretch,
  );

  /// The red channel of what a black brush of [shape] lays over white
  /// ground, [over] dabs, and then over bare canvas, [after] dabs.
  List<int> blackOverWhite(BrushShape shape, {int over = 1, int after = 0}) =>
      laid(shape, groundOf(white), [
        for (var i = 0; i < over; i += 1) dabAt(20 + i * 10.0, black),
        for (var i = 0; i < after; i += 1) dabAt(bareFrom + i * 10.0, black),
      ]).map(redOf).toList();

  test('🎯a stamp is a tenth of how thick the tip is: a flat mixing brush lays '
      'whole stamps where a round one lays a share', () {
    final mixer = BrushGroundColorMixer(
      shape: const BrushShape(
        mixesGroundColor: true,
        paintAmount: 1,
        colorStretch: 0.5,
      ),
    );
    BrushDab laid(double roundness) => mixer.apply([
      BrushDab(
        center: CanvasPoint(x: 0, y: 0),
        color: 0xFF000000,
        size: 40,
        opacity: 1,
        flow: 1,
        hardness: 1,
        roundness: roundness,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: 0,
        pathStep: 0.8,
      ),
    ]).single;
    expect(stampShareOf(laid(1)), closeTo(0.2, 0.001));
    expect(stampShareOf(laid(0.2)), 1);
    expect(stampShareOf(laid(0.4)), closeTo(0.5, 0.002));
    // What it picks up is its share of that stamp as well.
    expect(laid(0.2).mix!.pull, greaterThan(laid(1).mix!.pull));
  });

  test('🎯a sweep over several whole stamps picks up as they would one after '
      'another — stamps set farther apart are as many as they are', () {
    final mixer = BrushGroundColorMixer(
      shape: const BrushShape(
        mixesGroundColor: true,
        paintAmount: 1,
        colorStretch: 0.5,
      ),
    );
    double pull({required double over, required int stamps}) => mixer.apply([
      BrushDab(
        center: CanvasPoint(x: 0, y: 0),
        color: 0xFF000000,
        size: 40,
        opacity: 1,
        flow: 1,
        hardness: 1,
        roundness: 0.1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: 0,
        pathStep: over,
        sweep: stamps < 2
            ? null
            : BrushDabSweep(backX: -over, backY: 0, stamps: stamps),
      ),
    ]).single.mix!.pull;
    // A whole stamp of it is 0.4 px: a tenth of 4.
    final one = pull(over: 0.4, stamps: 1);
    expect(pull(over: 1.6, stamps: 4), closeTo(1 - math.pow(1 - one, 4), 1e-9));
    expect(pull(over: 1.6, stamps: 1), closeTo(one, 1e-9));
    expect(pull(over: 1.6, stamps: 2), closeTo(1 - math.pow(1 - one, 2), 1e-9));
  });

  test('a brush that does not mix returns its dabs untouched', () {
    final mixer = BrushGroundColorMixer(shape: const BrushShape());
    final dabs = [dabAt(0, red)];

    expect(mixer.apply(dabs), same(dabs));
  });

  test('a loaded brush on bare canvas lays its own colour', () {
    // Transparent pixels have RGB 0; letting them into what the brush
    // carries would drag every stroke toward black.
    expect(laid(mixing(), bare, [dabAt(20, white)]).single.color, white);
  });

  test('🎯a stamp picks the canvas up and the next one lays it with its own '
      'colour — by 물감량 a quarter, a half and three quarters', () {
    // A black brush over white at 색 늘이기 0: its first stamp picks the white
    // up whole before it lays, and lays 0.229 of black with the rest of that;
    // the second lays what the first picked up.
    List<int> of(double amount) =>
        blackOverWhite(mixing(paintAmount: amount), over: 2);

    expect([of(0.25), of(0.5), of(0.75)], [
      [241, 241],
      [197, 197],
      [119, 119],
    ]);
  });

  test('🎯a brush full of paint lays its own colour whatever it crosses', () {
    // Clip Studio's 물감량 100 ↩️mixed in ours till 2027-01-01.
    expect(blackOverWhite(mixing(), over: 4), [0, 0, 0, 0]);
  });

  test('🎯the higher the colour stretch, the less a stamp picks up — and at '
      '1 it still picks some up', () {
    // Clip Studio's 색 늘이기: the higher, the further a picked-up colour is
    // drawn out. ↩️It was how much a stamp lifted until 2026-10-30, and at 1
    // nothing till 2027-01-01.
    int whiteAt(double stretch) => blackOverWhite(
      mixing(paintAmount: 0.5, colorStretch: stretch),
      over: 2,
    ).last;

    expect([whiteAt(0), whiteAt(0.5), whiteAt(1)], [197, 65, 39]);
  });

  test('🎯over bare canvas a loaded brush comes back to its own colour — '
      'the sooner, the more paint it holds', () {
    List<int> of(double amount) => blackOverWhite(
      mixing(paintAmount: amount, colorStretch: 0.5),
      over: 6,
      after: 5,
    );
    final more = of(0.8);
    final half = of(0.5);

    for (final laid in [more, half]) {
      final carried = laid.sublist(6);
      expect(carried.first, greaterThan(0), reason: 'it carries the white');
      for (var i = 1; i < carried.length; i += 1) {
        expect(carried[i], lessThan(carried[i - 1]), reason: '$laid');
      }
    }
    for (var i = 6; i < half.length; i += 1) {
      expect(more[i], lessThan(half[i]), reason: '$more · $half');
    }
    // With no stretch, a dab past the ink: the last one's white, then none.
    expect(blackOverWhite(mixing(paintAmount: 0.5), over: 2, after: 2), [
      197,
      197,
      197,
      0,
    ]);
  });

  test('ink that half covers the canvas is picked up half as thick', () {
    final brush = mixing(paintAmount: 0.5);
    final solid = blackOverWhite(brush, over: 2).last;
    final partial = redOf(
      laid(brush, groundOf(0x80FFFFFF), [
        dabAt(20, black),
        dabAt(30, black),
      ]).last,
    );

    expect(partial, greaterThan(0));
    expect(partial, lessThan(solid));
  });

  test('a thinner paint is as thick as its density, and as what the brush '
      'carries for the rest', () {
    BrushDab at(double density, {double amount = 0.5}) => laid(
      mixing(paintAmount: amount, paintDensity: density),
      bare,
      [dabAt(20, red)],
    ).single;

    // Nothing carried, on bare canvas: its density alone, whatever its load.
    expect(alphaOf(at(1)), 255);
    expect(alphaOf(at(0.5)), closeTo(255 * 0.5, 1));
    expect(alphaOf(at(0)), 0);
    expect(alphaOf(at(0.5, amount: 1)), alphaOf(at(0.5)));
    expect(at(0.5).color & 0xFFFFFF, red & 0xFFFFFF);
    // Off solid ink it carries 1 ÷ 9.75 of that.
    final over = laid(
      mixing(paintAmount: 0.5, paintDensity: 0.5, colorStretch: 0.5),
      groundOf(white),
      [dabAt(20, red), dabAt(30, red)],
    ).last;
    expect(alphaOf(over), closeTo(255 * (0.5 + 0.5 / 9.75), 1));
  });

  test('what the brush carries runs on across the dabs of one batch and '
      'the next', () {
    // Ordering is load-bearing: the rasterizers may never reorder dabs in a
    // mixing stroke.
    final brush = mixing(paintAmount: 0.5, colorStretch: 0.5);
    final stroke = AMixingStroke(brush, ground: groundOf(white));
    final batched = stroke
        .lay([dabAt(20, black), dabAt(30, black), dabAt(40, black)])
        .map(redOf)
        .toList();
    stroke.end();

    expect(batched[0], greaterThan(0), reason: 'of what lies under it');
    expect(batched[1], batched[0], reason: 'what the first picked up');
    expect(batched[2], greaterThan(batched[1]));
    expect(blackOverWhite(brush, over: 3), batched);
  });

  test('a copy of a dab — symmetry\'s, a second tip\'s — lays its '
      'original\'s colour, and the brush moves once for both', () {
    final brush = mixing(paintAmount: 0.5);
    final stroke = AMixingStroke(brush, ground: groundOf(white));
    final laid = stroke.lay(
      [dabAt(20, black), dabAt(30, black)],
      copied: (mixed) => [
        for (final dab in mixed) ...[
          dab,
          dab.copyWith(
            center: CanvasPoint(x: dab.center.x + 180, y: dab.center.y),
          ),
        ],
      ],
    );
    stroke.end();

    final reds = laid.map(redOf).toList();
    final once = blackOverWhite(brush, over: 2);
    expect(reds, [once[0], once[0], once[1], once[1]]);
  });

  test('🚨it picks up what the stroke itself has laid — the canvas as it '
      'stands, not as the stroke began', () {
    // Clip Studio's: dragged back over its own ink, a brush carries that
    // (card a-mixing-brush-mixes-as-clip-studio-does).
    // The white wider than the black: whole under all of it, its own soft edge
    // outside.
    final brush = mixing(paintAmount: 0.5);
    final [_, _, over] = laid(brush, bare, [
      dabAt(300, white).copyWith(size: 40),
      dabAt(300, black),
      dabAt(300, black),
    ]);

    expect(
      redOf(over),
      closeTo(blackOverWhite(brush, over: 2).last, 1),
      reason: 'over white it laid, as over the cel\'s — under the black dab '
          'before it, as that found it',
    );
  });

  test('🎯a mixing dab moves the canvas, and one thinner than the ink it '
      'meets thins it — kept by JSON, and not by a brush that erases', () {
    final brush = mixing(
      paintAmount: 0.0,
      paintDensity: 0.0,
      colorStretch: 0.5,
    );
    final [first, dab] = laid(brush, groundOf(blue), [
      dabAt(60, red),
      dabAt(20, red),
    ]);
    expect(dab.mixes, isTrue);
    expect(dab.rewritesTheCel, isTrue);
    expect(dab.toJson()['mixes'], isTrue);
    expect(BrushDab.fromJson(dab.toJson()), dab);
    expect(dab, isNot(dab.copyWith(mixes: false)));
    expect((first.opens, dab.opens), (true, false));
    expect(BrushDab.fromJson(first.toJson()), first);
    expect(first, isNot(first.copyWith(opens: false)));
    expect(
      dabAt(20, red).toJson().containsKey('mixes'),
      isFalse,
      reason: 'the default writes nothing',
    );

    // Over solid blue, half the way to as thick as what it laid, 1 ÷ 9.75.
    final landed = strokeLandedOn(groundOf(blue), BrushDabSequence([dab]));
    final ink = surfaceRgbaInPlace(
      groundOf(blue).putMaterializedTiles([
        for (final one in landed) (coord: one.coord, tile: one.tile),
      ]),
      20,
      64,
    );
    expect(ink! & 0xFF, closeTo((255 + 26) / 2, 1));
    // A dab kept before there was such a brush lies over it, as it did.
    expect(
      strokeLandedOn(
        groundOf(blue),
        BrushDabSequence([dab.copyWith(mixes: false)]),
      ),
      isEmpty,
    );

    expect(BrushEditCanvasInputSettings.fromShape(brush).mixes, isTrue);
    final erasing = BrushEditCanvasInputSettings.fromShape(brush, erase: true);
    expect(erasing.mixes, isFalse);
    expect(erasing.rewritesTheCel, isFalse);
  });

  group('a dry brush — no paint of its own', () {
    // 수채 섞기 (유저, gouache card Q8): 「필압 최대로 그려도 색이 안 나옴,
    // 다른 칠해진 색을 섞을 뿐」.
    final dry = mixing(paintAmount: 0.0, paintDensity: 0.0);

    test('🎯it is the density that lays nothing on bare canvas, whatever the '
        'load — and with it a brush lays its own colour with no load', () {
      List<BrushDab> of(double amount, double density) => laid(
        mixing(paintAmount: amount, paintDensity: density),
        bare,
        [dabAt(20, red), dabAt(60, red)],
      );

      expect(of(0.5, 0).map(alphaOf), [0, 0]);
      expect(of(0, 1).map((dab) => dab.color), [red, red]);
      expect(of(0, 0.5).map(alphaOf), everyElement(closeTo(255 * 0.5, 1)));
    });

    test('lays nothing on bare canvas', () {
      expect(laid(dry, bare, [dabAt(20, red), dabAt(30, red)]).map(alphaOf), [
        0,
        0,
      ]);
    });

    test('🎯lays what it picks up, thicker the longer it rubs, and thins '
        'over bare canvas', () {
      final stretched = mixing(
        paintAmount: 0.0,
        paintDensity: 0.0,
        colorStretch: 0.5,
      );
      final dabs = laid(stretched, groundOf(blue), [
        for (var i = 0; i < 4; i += 1) dabAt(20 + i * 10.0, red),
        for (var i = 0; i < 4; i += 1) dabAt(bareFrom + i * 10.0, red),
      ]);

      expect(
        dabs.map((dab) => dab.color & 0xFFFFFF),
        everyElement(blue & 0xFFFFFF),
        reason: 'the ground\'s colour, never its own red',
      );
      final alphas = dabs.map(alphaOf).toList();
      expect(alphas.take(2), [
        26,
        26,
      ], reason: 'what the first took up, 1 ÷ 9.75 of it, twice');
      // The first past the blue lays what the last on it took up.
      for (var i = 2; i < 5; i += 1) {
        expect(alphas[i], greaterThan(alphas[i - 1]), reason: '$alphas');
      }
      for (var i = 5; i < 8; i += 1) {
        expect(alphas[i], lessThan(alphas[i - 1]), reason: '$alphas');
      }
    });

    test('at colour stretch 1 it still picks up, a little a stamp', () {
      final dabs = laid(
        mixing(paintAmount: 0.0, paintDensity: 0.0, colorStretch: 1.0),
        groundOf(blue),
        [dabAt(20, red), dabAt(30, red), dabAt(40, red)],
      );

      expect(dabs.map(alphaOf), [14, 14, 27]);
    });
  });

  group('絵の具量 and 絵の具濃度 follow the pen (gouache card Q9 = a)', () {
    // 유저 2026-10-30 「필압 줄을 넣는다」 — the same rows size and flow
    // have; Clip Studio's 불투명 수채 · 투명 수채 · 구아슈 carry them.
    BrushShape pressing(BrushPressureTarget target, BrushInputSource source) =>
        BrushShape(
          mixesGroundColor: true,
          paintAmount: 0.5,
          curves: {(target, source): BrushPressureCurve.linearFrom(0.0)},
        );

    test('a lighter touch lays thinner paint', () {
      final shape = pressing(
        BrushPressureTarget.paintDensity,
        BrushInputSource.pressure,
      );
      final light = laid(shape, bare, [dabAt(20, red, pressure: 0.5)]);
      final hard = laid(shape, bare, [dabAt(20, red, pressure: 1.0)]);

      expect(alphaOf(light.single), closeTo(255 * 0.5, 1));
      expect(alphaOf(hard.single), 0xFF);
    });

    test('🎯a lighter touch lays less of its own colour over what it '
        'crosses', () {
      final shape = pressing(
        BrushPressureTarget.paintAmount,
        BrushInputSource.pressure,
      );
      int redLaid(double pressure) => redOf(
        laid(shape, groundOf(white), [
          dabAt(20, black, pressure: pressure),
          dabAt(30, black, pressure: pressure),
        ]).last,
      );

      expect(redLaid(0.2), greaterThan(redLaid(1.0)));
    });

    test('a load pressed down to nothing still lays as thick as the '
        'density', () {
      final shape = pressing(
        BrushPressureTarget.paintAmount,
        BrushInputSource.pressure,
      );

      expect(laid(shape, bare, [dabAt(20, red, pressure: 0.0)]).single.color,
          red);
    });

    test('the ランダム row throws the stroke\'s own dice, and is skipped '
        'without them', () {
      final shape = pressing(
        BrushPressureTarget.paintDensity,
        BrushInputSource.random,
      );
      // Apart, so none reads another's ink.
      final dabs = [for (var i = 0; i < 4; i += 1) dabAt(20 + i * 20.0, red)];
      final dice = math.Random(7);

      expect(
        laid(shape, bare, dabs, random: math.Random(7)).map(alphaOf),
        [
          for (var i = 0; i < 4; i += 1)
            closeTo(255 * dice.nextDouble(), 1),
        ],
      );
      expect(laid(shape, bare, dabs).map(alphaOf), everyElement(0xFF));
    });

    test('the built-in mixing brushes keep their values, with no such '
        'row', () {
      final pressed = [
        for (final preset in defaultBrushPresets)
          for (final (target, _) in preset.settings.shape.curves.keys)
            if (target == BrushPressureTarget.paintAmount ||
                target == BrushPressureTarget.paintDensity)
              preset.id.value,
      ];

      expect(pressed, isEmpty);
    });
  });
}
