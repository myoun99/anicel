import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/channel_shift.dart' show ChannelSource;
import 'package:anicel/src/core/cloud_noise.dart' show CloudNoise;
import 'package:anicel/src/core/color_change.dart';
import 'package:anicel/src/core/color_matrix.dart';
import 'package:anicel/src/core/ink_fade.dart';
import 'package:anicel/src/core/light_table.dart';
import 'package:anicel/src/core/moved_about.dart';
import 'package:anicel/src/core/picture_by_rows.dart';
import 'package:anicel/src/core/pixel_law.dart' show PixelLawKind, WidePixel;
import 'package:anicel/src/core/place_law.dart';
import 'package:anicel/src/core/placed_picture.dart';
import 'package:anicel/src/core/round_law.dart';
import 'package:anicel/src/core/soft_edge.dart' show blurSigmaPerRadius;
import 'package:anicel/src/core/wave_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/levels_channel.dart';
import 'package:anicel/src/services/composite_effect_paint.dart';
import 'package:anicel/src/services/effect_operation.dart';

import '../helpers/a_chain_planned.dart';
import '../helpers/an_effect_sampled.dart';

/// The ONE translation from resolved effect samples to what a draw paints
/// (R6): what the engine lays (composite_tree_plan.dart), so its contract
/// is where every row agrees — or would silently disagree.
///
/// ↩️It was pinned on the Skia paint it folded into
/// (`resolveCompositeEffectPaint`) till the Flutter chain went
/// (the-flutter-fx-chain-is-a-second-chain).
void main() {
  // For a chain that does not ask where a pixel lies.
  const anywhere = (paper: CanvasSize(width: 8, height: 8), x: 0, y: 0);

  ResolvedLayerEffect colour({double brightness = 0, double contrast = 0}) =>
      ResolvedLayerEffect(
        kind: EffectKind.brightnessContrast,
        values: [brightness, contrast],
      );

  ResolvedLayerEffect blur(double blurriness, {int dimensions = 0}) =>
      ResolvedLayerEffect(
        kind: EffectKind.blur,
        values: [blurriness, dimensions.toDouble()],
      );

  CompositeEffectPlan planOf(List<ResolvedLayerEffect> effects) =>
      resolveCompositeEffectPlan(
        effects,
        paper: const ui.Rect.fromLTWH(0, 0, 64, 48),
      );

  Matcher lawOf(PixelLawKind kind) =>
      isA<PaintedLaw>().having((painted) => painted.law.kind, 'law', kind);

  test('a wipe paints once it hides something, by its paper\'s whole '
      'pixels', () {
    ResolvedLayerEffect wipe(double completion) => fx(EffectKind.linearWipe, {
      'wipeCompletion': completion,
      'wipeAngle': 30,
    });
    expect(paintedEffectsOf([wipe(0)]), isEmpty);
    expect(paintedEffectsOf([wipe(0.5)]), hasLength(1));
    ResolvedLayerEffect iris(Map<String, double> lanes) =>
        fx(EffectKind.irisWipe, lanes);
    expect(paintedEffectsOf([iris(const {})]), isEmpty);
    expect(
      paintedEffectsOf([iris(const {'irisInner': 30})]),
      isEmpty,
      reason: 'an inner radius it does not use',
    );
    for (final lanes in const [
      {'irisOuter': 30.0},
      {'irisUsesInner': 1.0, 'irisInner': 30.0},
    ]) {
      expect(paintedEffectsOf([iris(lanes)]), hasLength(1), reason: '$lanes');
    }

    final lines = PaintedWipe(wipe(40));
    expect(
      lines
          .on(const ui.Rect.fromLTRB(0.4, -0.3, 63.6, 48.4))
          .words(alone: false),
      lines.on(const ui.Rect.fromLTRB(0, 0, 64, 48)).words(alone: false),
    );
  });

  test('an iris of points between two whole ones has the nearer', () {
    const paper = ui.Rect.fromLTRB(0, 0, 64, 48);
    List<int> of(double points) => PaintedWipe(
      fx(EffectKind.irisWipe, {'irisPoints': points, 'irisOuter': 20}),
    ).on(paper).words(alone: false);
    expect(of(7.6), of(8));
    expect(of(7.4), of(6), reason: 'and an odd one the even one under it');
  });

  test('an empty chain paints nothing and grows no buffer', () {
    expect(paintedEffectsOf(const []), isEmpty);
    final plan = planOf(const []);
    expect(plan.finalEffects, isEmpty);
    expect(plan.outsetPixels, EdgeInsets.zero);
  });

  test('a colour-only chain is one matrix — no offscreen', () {
    final painted = paintedEffectsOf([colour(brightness: 20)]);
    expect(
      (painted.single as PaintedColour).matrix,
      brightnessContrastMatrix(brightness: 20, contrast: 0),
      reason: 'the matrix IS the math core — no second implementation here',
    );
    expect(planOf([colour(brightness: 20)]).outsetPixels, EdgeInsets.zero);
  });

  test('two colour effects FOLD into one matrix', () {
    final painted = paintedEffectsOf([
      colour(brightness: 10),
      ResolvedLayerEffect(kind: EffectKind.hueSaturation, values: [0, -100, 0]),
    ]);
    expect(
      (painted.single as PaintedColour).matrix,
      composeColorMatrices(
        hueSaturationMatrix(hueDegrees: 0, saturation: -100, lightness: 0),
        brightnessContrastMatrix(brightness: 10, contrast: 0),
      ),
      reason: 'list order = application order, folded outer∘inner',
    );
  });

  test('🚨a layer colour is laid on what shows — never folded onto the '
      'colour before it, which carries a brightening past white: white '
      'comes out in the sub colour, not past it', () {
    final shown = layerColorStep(
      const LayerColor(main: 0xFF0000FF, sub: 0xFF804020),
    );
    final bright = colour(brightness: 60);

    expect(
      [
        for (final painted in paintedEffectsOf([bright, shown]))
          (painted as PaintedColour).matrix,
      ],
      [
        brightnessContrastMatrix(brightness: 60, contrast: 0),
        layerColorMatrix(main: 0xFF0000FF, sub: 0xFF804020),
      ],
    );
    expect(paintedEffectsOf([shown]), hasLength(1));
    expect(
      resolveColorOnlyMatrix([bright, shown]),
      isNull,
      reason: 'no one matrix says it',
    );
    expect(
      resolveColorOnlyMatrix([shown]),
      layerColorMatrix(main: 0xFF0000FF, sub: 0xFF804020),
    );

    final white = pixelThroughChain(
      [bright, shown],
      on: anywhere,
      red: 255,
      green: 255,
      blue: 255,
      alpha: 200,
    );
    expect(
      [white.red.round(), white.green.round(), white.blue.round(), white.alpha],
      [0x80, 0x40, 0x20, 200],
    );
  });

  // 🗣️the-fx-list-grows-on-its-laid-floor-Q1 (유저 2026-12-22): 「AE 의 색
  // 바꾸기 fx 들부터」.
  group('Tint and Fill', () {
    const ink = 0xFF201040;
    const paper = 0xFFE0C060;
    ResolvedLayerEffect tint({double amount = 100}) => fx(EffectKind.tint, {
      'mapBlackTo': ink + 0.0,
      'mapWhiteTo': paper + 0.0,
      'amountToTint': amount,
    });
    ResolvedLayerEffect fill({double opacity = 100}) => fx(EffectKind.fill, {
      'fillColor': ink + 0.0,
      'fillOpacity': opacity,
    });

    List<int> through(List<ResolvedLayerEffect> chain, int r, int g, int b) {
      final made = pixelThroughChain(
        chain,
        on: anywhere,
        red: r,
        green: g,
        blue: b,
        alpha: 90,
      );
      return [
        made.red.round(),
        made.green.round(),
        made.blue.round(),
        made.alpha,
      ];
    }

    test('a tint takes black to the one colour and white to the other, what '
        'lies between by its luminance, and keeps the alpha', () {
      expect(through([tint()], 0, 0, 0), [0x20, 0x10, 0x40, 90]);
      expect(through([tint()], 255, 255, 255), [0xE0, 0xC0, 0x60, 90]);
      // Green shows 0.7152 of the way.
      expect(through([tint()], 0, 255, 0), [169, 142, 87, 90]);
    });

    test('a tint just added takes the hue out', () {
      expect(
        through([fx(EffectKind.tint, const {})], 0, 255, 0),
        [182, 182, 182, 90],
      );
    });

    test('a fill is all one colour, whatever was there, and keeps the '
        'alpha — red as it is added', () {
      expect(through([fill()], 12, 200, 77), [0x20, 0x10, 0x40, 90]);
      expect(
        through([fx(EffectKind.fill, const {})], 12, 200, 77),
        [255, 0, 0, 90],
      );
      expect(
        (paintedEffectsOf([fill()]).single as PaintedColour).matrix.skip(15),
        [0, 0, 0, 1, 0],
        reason: 'what the engine is handed keeps it too',
      );
    });

    test('a tint of an amount lies that far from what was there; a fill at '
        'an opacity shows none of it, and is that much less there', () {
      expect(through([tint(amount: 25)], 0, 0, 0), [8, 4, 16, 90]);
      expect(through([fill(opacity: 50)], 0, 255, 0), [0x20, 0x10, 0x40, 45]);
      expect(through([fill(opacity: 0)], 0, 255, 0).last, 0);
    });

    test('a fill at a share of its effect opacity is the two pictures '
        'crossfaded, each by what it leaves of the alpha', () {
      final shared = fx(EffectKind.fill, {
        'fillColor': ink + 0.0,
        'fillOpacity': 50,
        'effectOpacity': 40,
      });
      // 0.6 of the picture as it was over 0.4 of one half as there: 0.8
      // there, a quarter of it the fill's.
      expect(through([shared], 0, 200, 100), [8, 154, 91, 72]);
      expect(
        (paintedEffectsOf([shared]).single as PaintedColour).matrix[18],
        closeTo(0.8, 1e-9),
      );
    });

    test('🚨each is laid on what shows, never folded onto a brightening '
        'past white', () {
      final bright = colour(brightness: 60);
      expect(
        through([bright, tint()], 255, 255, 255),
        [0xE0, 0xC0, 0x60, 90],
      );
      for (final shown in [tint(), fill()]) {
        expect(paintedEffectsOf([bright, shown]), hasLength(2));
        expect(resolveColorOnlyMatrix([bright, shown]), isNull);
      }
    });
  });

  // What each makes of a colour is counted by hand (color_change_test), and
  // the engine's held against this one
  // (the_engine_changes_a_colour_as_the_eyedropper_reads_it_test).
  group('Change Color and Change to Color', () {
    ResolvedLayerEffect turned({double degrees = 120, double? share}) =>
        fx(EffectKind.changeColor, {
          'colorToChange': 0xFFFF0000 + 0.0,
          'hueTransform': degrees,
          'effectOpacity': ?share,
        });

    ({double red, double green, double blue, int alpha}) through(
      List<ResolvedLayerEffect> chain,
      int r,
      int g,
      int b,
    ) => pixelThroughChain(
      chain,
      on: anywhere,
      red: r,
      green: g,
      blue: b,
      alpha: 90,
    );

    test('a colour changed is an op of its own, between the colours either '
        'side of it', () {
      final painted = paintedEffectsOf([
        colour(brightness: 20),
        turned(),
        colour(brightness: 10),
        colour(contrast: 10),
      ]);
      expect(painted, [
        isA<PaintedColour>(),
        lawOf(PixelLawKind.change),
        isA<PaintedColour>(),
      ]);
      expect(resolveColorOnlyMatrix([turned()]), isNull);
      expect(planOf([turned()]).finalEffects, hasLength(1));
      expect(planOf([turned()]).outsetPixels, EdgeInsets.zero);
    });

    test('one that moves nothing, whatever it chooses, is no op', () {
      expect(paintedEffectsOf([turned(degrees: 0)]), isEmpty);
      expect(planOf([turned(degrees: 360)]).finalEffects, isEmpty);
    });

    test('at a share of its opacity it is mixed after it, and the '
        'eyedropper reads the mix', () {
      final painted = paintedEffectsOf([turned(share: 40)]);
      expect(painted.first, lawOf(PixelLawKind.change));
      expect((painted.last as PaintedMix).share, 0.4);
      // Red turned a third of the way round OKLab, in doubles.
      void reads(double share, List<double> bytes) {
        final read = through([turned(share: share)], 255, 0, 0);
        for (final (at, is_) in [read.red, read.green, read.blue].indexed) {
          expect(is_, closeTo(bytes[at], 0.3), reason: 'at $share: $read');
        }
        expect(read.alpha, 90);
      }

      reads(100, [0, 164.11, 71.32]);
      reads(40, [153, 65.64, 28.53]);
      expect(through([turned()], 0, 0, 255).blue, 255.0, reason: 'not red');
    });

    test('the mask shown is a grey of how much each colour is chosen', () {
      final mask = fx(EffectKind.changeColor, {
        'colorToChange': 0xFFFF0000 + 0.0,
        'changeColorView': 1,
      });
      expect(through([mask], 250, 0, 0), (
        red: 255.0,
        green: 255.0,
        blue: 255.0,
        alpha: 90,
      ));
      expect(through([mask], 0, 0, 255).red, 0.0);
    });

    test('each of Change to Color\'s words says what is set and how', () {
      ColorChange changeOf(Map<String, double> lanes) =>
          (paintedEffectsOf([
                fx(EffectKind.changeToColor, {
                  'changeFrom': 0xFFCC4D33 + 0.0,
                  'changeTo': 0xFF3366E6 + 0.0,
                  ...lanes,
                }),
              ]).single
              as PaintedLaw).law as ColorChange;
      ColorChange wanted({
        bool light = false,
        bool saturated = false,
        bool transforms = false,
        bool matte = false,
      }) => ColorChange.to(
        from: 0xFFCC4D33,
        to: 0xFF3366E6,
        // 5, 50 and 50 percent, as it opens.
        hueTolerance: 0.05,
        lightnessTolerance: 0.5,
        saturationTolerance: 0.5,
        softness: 0.5,
        light: light,
        saturated: saturated,
        transforms: transforms,
        showsTheChoice: matte,
      );
      expect(changeOf(const {}).words, wanted().words);
      expect(changeOf({'changeWhat': 1}).words, wanted(light: true).words);
      expect(changeOf({'changeWhat': 2}).words, wanted(saturated: true).words);
      expect(
        changeOf({'changeWhat': 3, 'changeBy': 1}).words,
        wanted(light: true, saturated: true, transforms: true).words,
      );
      expect(
        changeOf({'viewCorrectionMatte': 1}).words,
        wanted(matte: true).words,
      );
    });

    test('each of Leave Color\'s lanes is its change\'s, and one that takes '
        'nothing out is no op', () {
      final painted = paintedEffectsOf([
        fx(EffectKind.leaveColor, {
          'amountToDecolor': 60,
          'colorToLeave': 0xFF3366E6 + 0.0,
          'leaveTolerance': 25,
          'edgeSoftness': 35,
          'matchColors': 1,
        }),
      ]);
      expect(
        (painted.single as PaintedLaw).law.words,
        ColorChange.leave(
          kept: 0xFF3366E6,
          choice: ColorChoice.hue,
          tolerance: 0.25,
          softness: 0.35,
          amount: 0.6,
        ).words,
      );
      final none = fx(EffectKind.leaveColor, {'edgeSoftness': 35});
      expect(none.isNoOp, isTrue);
      expect(paintedEffectsOf([none]), isEmpty);
    });

    test('each of Change Color\'s lanes is its change\'s', () {
      final painted = paintedEffectsOf([
        fx(EffectKind.changeColor, {
          'hueTransform': 30,
          'lightnessTransform': -20,
          'saturationTransform': 10,
          'colorToChange': 0xFF3366E6 + 0.0,
          'matchingTolerance': 25,
          'matchingSoftness': 35,
          'matchColors': 2,
          'invertColorCorrectionMask': 1,
        }),
      ]);
      expect(
        (painted.single as PaintedLaw).law.words,
        ColorChange.by(
          chosen: 0xFF3366E6,
          choice: ColorChoice.chroma,
          tolerance: 0.25,
          softness: 0.35,
          hueDegrees: 30,
          lightness: -0.2,
          saturation: 0.1,
          inverted: true,
        ).words,
      );
    });
  });

  group('Levels', () {
    ResolvedLayerEffect levels(Map<String, double> lanes) =>
        ResolvedLayerEffect(
          kind: EffectKind.levels,
          values: [
            for (final spec in EffectKind.levels.specs)
              lanes[spec.id] ?? spec.defaultValue,
          ],
        );

    ({double red, double green, double blue, int alpha}) through(
      Map<String, double> lanes, {
      int alpha = 90,
    }) => pixelThroughChain(
      [levels(lanes)],
      on: anywhere,
      red: 51,
      green: 104,
      blue: 160,
      alpha: alpha,
    );

    test('is an op of its own, between the colours either side of it', () {
      final halved = levels({'rgbOutputWhite': 100});
      expect(
        paintedEffectsOf([
          colour(brightness: 20),
          halved,
          colour(brightness: 10),
        ]),
        [isA<PaintedColour>(), isA<PaintedTables>(), isA<PaintedColour>()],
      );
      expect(resolveColorOnlyMatrix([halved]), isNull);
      expect(planOf([halved]).finalEffects, hasLength(1));
      expect(planOf([halved]).outsetPixels, EdgeInsets.zero);
    });

    test('just added are no op', () {
      expect(paintedEffectsOf([levels(const {})]), isEmpty);
    });

    test('each lane is its channel\'s level, 255 the whole of one', () {
      (int, int, int, int) of(Map<String, double> lanes) {
        final read = through(lanes, alpha: 204);
        return (
          read.red.round(),
          read.green.round(),
          read.blue.round(),
          read.alpha,
        );
      }

      for (final (at, channel) in LevelsChannel.values.indexed) {
        (int, int, int, int) only(int red, int green, int blue, int alpha) => (
          at == 0 || at == 1 ? red : 51,
          at == 0 || at == 2 ? green : 104,
          at == 0 || at == 3 ? blue : 160,
          at == 4 ? alpha : 204,
        );
        // (c − 51) of 204; c of 204 at most.
        expect(of({channel.inputBlack: 51}), only(0, 66, 136, 191));
        expect(of({channel.inputWhite: 204}), only(64, 130, 200, 255));
        // The square of the share.
        expect(of({channel.gamma: 0.5}), only(10, 42, 100, 163));
        // 51 and what of 204 the share is; the share of 204.
        expect(of({channel.outputBlack: 51}), only(92, 134, 179, 214));
        expect(of({channel.outputWhite: 204}), only(41, 83, 128, 163));
      }
    });

    test('at a share of its opacity it is mixed after it, each picture by how '
        'much its own alpha covers', () {
      final set = {'alphaOutputWhite': 0.0, 'effectOpacity': 40.0};
      expect(paintedEffectsOf([levels(set)]), [
        isA<PaintedTables>(),
        isA<PaintedMix>()
            .having((mix) => mix.share, 'share', 0.4)
            .having((mix) => mix.back, 'back', 1),
      ]);
      // What it made covers nothing, so the colour is all what was there.
      expect(through({...set, 'rgbOutputWhite': 0}, alpha: 100), (
        red: 51.0,
        green: 104.0,
        blue: 160.0,
        alpha: 60,
      ));
      // Both cover alike: two fifths of the way to black.
      expect(
        through({'rgbOutputWhite': 0, 'effectOpacity': 40}, alpha: 100).red,
        closeTo(30.6, 1e-9),
      );
      // An alpha of 100 made whole: 60 of what was there to 102 of black.
      final lifted = through({
        'alphaInputWhite': 100,
        'rgbOutputWhite': 0,
        'effectOpacity': 40,
      }, alpha: 100);
      expect(lifted.alpha, 162);
      expect(lifted.green, closeTo(104 * 60 / 162, 1e-9));
    });

    test('nothing of a pixel left is no colour lost', () {
      expect(through({'alphaOutputWhite': 0}), (
        red: 51.0,
        green: 104.0,
        blue: 160.0,
        alpha: 0,
      ));
    });

    test('a chain that shows what is clear stands for all of the paper, '
        'whatever its picture is', () {
      const paper = ui.Rect.fromLTWH(0, 0, 64, 48);
      const picture = ui.Rect.fromLTWH(-10, 8, 20, 20);
      ui.Rect standsFor(List<ResolvedLayerEffect> effects, ui.Rect content) =>
          extentWithItsReach(content, effects, paper: paper);
      final shows = levels({'alphaOutputBlack': 51});
      const all = ui.Rect.fromLTRB(-10, 0, 64, 48);
      expect(standsFor([shows], picture), all);
      // Between two steps, and before one that reaches past it.
      final keyed = fx(EffectKind.colorKey, const {});
      expect(standsFor([shows, keyed], picture), all);
      expect(standsFor([shows, blur(3)], picture), all.inflate(3));
      expect(
        standsFor([levels({'alphaInputBlack': 51})], picture),
        picture,
        reason: 'what is clear stays so',
      );
      expect(standsFor([shows], ui.Rect.zero), ui.Rect.zero);
    });
  });

  test('Exposure, Gamma/Pedestal/Gain and Color Balance are each an op of '
      'their own that leaves the alpha, and none just added', () {
    for (final (kind, lane) in [
      (EffectKind.exposure, 'masterExposure'),
      (EffectKind.gammaPedestalGain, 'redGain'),
      (EffectKind.colorBalance, 'midtoneBlueBalance'),
    ]) {
      final set = fx(kind, {lane: 2});
      expect(
        paintedEffectsOf([colour(brightness: 20), set]),
        [isA<PaintedColour>(), isA<PaintedTables>()],
        reason: kind.label,
      );
      expect(planOf([set]).outsetPixels, EdgeInsets.zero, reason: kind.label);
      expect(paintedEffectsOf([fx(kind, const {})]), isEmpty);
    }
  });

  group('Invert and Color Balance (HLS)', () {
    ResolvedLayerEffect inverted(double channel, {double blend = 0}) => fx(
      EffectKind.invert,
      {'invertChannel': channel, 'invertBlend': blend},
    );

    test('a part of HLS is an op of its own, red, green, blue and YIQ a '
        'matrix of what shows, and the alpha its table', () {
      final before = colour(brightness: 20);
      for (var channel = 0; channel < 13; channel += 1) {
        final painted = paintedEffectsOf([before, inverted(channel + 0.0)]);
        expect(painted, [
          isA<PaintedColour>(),
          switch (channel) {
            4 || 5 || 6 || 7 => lawOf(PixelLawKind.hls),
            12 => isA<PaintedTables>(),
            _ => isA<PaintedColour>(),
          },
        ], reason: 'the word at $channel');
        expect(paintedEffectsOf([inverted(channel + 0.0, blend: 100)]), isEmpty);
      }
      expect(
        paintedEffectsOf([
          before,
          fx(EffectKind.colorBalanceHls, const {'hlsHue': 40}),
        ]),
        [isA<PaintedColour>(), lawOf(PixelLawKind.change)],
      );
      expect(
        paintedEffectsOf([fx(EffectKind.colorBalanceHls, const {})]),
        isEmpty,
      );
    });

    test('Blend With Original keeps as much of what was', () {
      for (final (channel, red, green) in [
        // Of 200 and 40 to 55 and 215, and of a lightness of 240 to 270.
        (0.0, 91.25, 171.25),
        (6.0, 211.25, 51.25),
      ]) {
        final out = pixelThroughChain(
          [inverted(channel, blend: 25)],
          on: anywhere,
          red: 200,
          green: 40,
          blue: 40,
          alpha: 90,
        );
        expect(out.red, closeTo(red, 0.01));
        expect(out.green, closeTo(green, 0.01));
        expect(out.alpha, 90);
      }
    });

    test('the alpha inverted shows what is clear, black, all over the paper',
        () {
      final alpha = inverted(12);
      expect(paintedEffectsOf([alpha]).single.drawsAnywhere, isTrue);
      expect(paintedEffectsOf([inverted(4)]).single.drawsAnywhere, isFalse);
      ({double red, double green, double blue, int alpha}) through(
        ResolvedLayerEffect effect,
        int alpha,
      ) => pixelThroughChain(
        [effect],
        on: anywhere,
        red: 200,
        green: 40,
        blue: 7,
        alpha: alpha,
      );
      expect(through(alpha, 90), (red: 200.0, green: 40.0, blue: 7.0, alpha: 165));
      expect(through(alpha, 0), (red: 0.0, green: 0.0, blue: 0.0, alpha: 255));
      expect(through(inverted(12, blend: 25), 40).alpha, 171);
    });
  });

  group('Threshold, Posterize and Shift Channels', () {
    test('are each an op of their own', () {
      final before = colour(brightness: 20);
      for (final (effect, made) in [
        (fx(EffectKind.threshold, const {}), lawOf(PixelLawKind.steps)),
        (fx(EffectKind.posterize, const {}), lawOf(PixelLawKind.steps)),
        (
          fx(EffectKind.shiftChannels, const {'takeRedFrom': 4}),
          isA<PaintedShift>(),
        ),
      ]) {
        expect(paintedEffectsOf([before, effect]), [
          isA<PaintedColour>(),
          made,
        ], reason: effect.kind.label);
        expect(planOf([effect]).outsetPixels, EdgeInsets.zero);
      }
      expect(
        paintedEffectsOf([fx(EffectKind.shiftChannels, const {})]),
        isEmpty,
        reason: 'each channel from itself',
      );
    });

    test('an alpha taken from all there is shows what is clear, black, all '
        'over the paper, and no other does', () {
      ResolvedLayerEffect alphaFrom(double source) => fx(
        EffectKind.shiftChannels,
        {'takeAlphaFrom': source, 'takeRedFrom': 8},
      );
      for (var source = 1.0; source < 10; source += 1) {
        expect(
          paintedEffectsOf([alphaFrom(source)]).single.drawsAnywhere,
          source == 8,
          reason: 'its word at $source',
        );
      }
      ({double red, double green, double blue, int alpha}) through(
        double source,
        int alpha,
      ) => pixelThroughChain(
        [alphaFrom(source)],
        on: anywhere,
        red: 200,
        green: 40,
        blue: 7,
        alpha: alpha,
      );
      expect(
        through(8, 0),
        (red: 255.0, green: 0.0, blue: 0.0, alpha: 255),
      );
      expect(
        through(2, 90),
        (red: 255.0, green: 40.0, blue: 7.0, alpha: 40),
      );
    });
  });

  test('Selective Color is a law of the colour alone, and none where no ink '
      'moves', () {
    for (final group in ['reds', 'magentas', 'whites', 'neutrals', 'blacks']) {
      for (final ink in ['Cyan', 'Magenta', 'Yellow', 'Black']) {
        final moved = fx(EffectKind.selectiveColor, {'$group$ink': 1});
        expect(paintedEffectsOf([moved]), [lawOf(PixelLawKind.selective)]);
        expect(planOf([moved]).outsetPixels, EdgeInsets.zero);
      }
    }
    expect(
      paintedEffectsOf([
        fx(EffectKind.selectiveColor, const {'inkMethod': 1}),
        fx(EffectKind.selectiveColor, const {
          'bluesCyan': 20,
          'bluesMagenta': 20,
          'bluesYellow': 20,
          'bluesBlack': -20,
        }),
      ]),
      isEmpty,
    );
  });

  group('What is laid whatever lies there', () {
    const paper = CanvasSize(width: 64, height: 48);
    const kinds = [
      EffectKind.beam,
      EffectKind.ellipse,
      EffectKind.solidComposite,
    ];

    test('a beam, an ellipse and a colour under it draw all over the paper',
        () {
      const ink = ui.Rect.fromLTWH(3, 4, 5, 6);
      const stands = ui.Rect.fromLTWH(0, 0, 64, 48);
      for (final kind in kinds) {
        for (final over in [0.0, 1.0]) {
          final effect = fx(kind, {
            if (kind != EffectKind.solidComposite) 'overOriginal': over,
          });
          expect(
            planOf([effect]).inkPast(ink, stands: stands),
            stands,
            reason: '${kind.label}, $over',
          );
        }
      }
    });

    ({double red, double green, double blue, int alpha}) read(
      ResolvedLayerEffect effect, {
      required int x,
      int alpha = 255,
    }) => pixelThroughChain(
      [effect],
      red: 10,
      green: 20,
      blue: 30,
      alpha: alpha,
      on: (paper: paper, x: x, y: 24),
    );

    test('🚨the eyedropper reads nothing of them past the paper', () {
      for (final (effect, past) in [
        // By itself there is nothing but it.
        (fx(EffectKind.beam, const {'beamLength': 1}), 0),
        (fx(EffectKind.beam, const {'beamLength': 1, 'overOriginal': 1}), 255),
        (fx(EffectKind.ellipse, const {'overOriginal': 1}), 255),
        // The picture alone, as much of it as is let.
        (fx(EffectKind.solidComposite, const {'sourceOpacity': 40}), 102),
      ]) {
        for (final x in [-1, 64]) {
          expect(
            read(effect, x: x).alpha,
            closeTo(past, 0.6),
            reason: '${effect.kind.label} at $x',
          );
        }
      }
      expect(
        read(fx(EffectKind.solidComposite, const {}), x: 63, alpha: 0),
        (red: 255.0, green: 255.0, blue: 255.0, alpha: 255),
      );
      expect(
        read(
          fx(EffectKind.solidComposite, const {'solidOpacity': 40}),
          x: 63,
          alpha: 0,
        ).alpha,
        102,
      );
    });

    List<int> wordsOf(EffectKind kind, Map<String, double> lanes) =>
        PaintedBeam(fx(kind, lanes))
            .on(const ui.Rect.fromLTWH(0, 0, 640, 480))
            .words(blend: 32, paper: const [0, 0, 640, 480]);

    test('a beam lies where its points rest, and an ellipse as wide as it '
        'says', () {
      final beam = wordsOf(EffectKind.beam, const {'beamLength': 1});
      // A tenth in from either side, half way down; 8 thick.
      expect(beam.sublist(8, 11), [64 * 1024, 240 * 1024, 4 * 1024]);
      expect(beam.sublist(83, 88), [0, 0, 1 << 30, 0, 512 * 1024]);
      final round = wordsOf(EffectKind.ellipse, const {
        'ellipseWidth': 200,
        'ellipseHeight': 60,
        'ellipseThickness': 12,
      });
      expect(round.sublist(8, 11), [320 * 1024, 240 * 1024, 6 * 1024]);
      expect(round[83] / 1024, closeTo(100, 0.01));
      expect(round[84 + 5 * 63] / 1024, closeTo(30, 0.02));
    });

    test('a beam that comes nearer lies so by its 3D Perspective alone', () {
      List<int> as(double inDepth) => wordsOf(EffectKind.beam, {
        'beamStartThickness': 4,
        'beamEndThickness': 40,
        'beamInDepth': inDepth,
      });
      expect(as(1), isNot(as(0)));
      expect(as(1), wordsOf(EffectKind.beam, const {
        'beamStartThickness': 4,
        'beamEndThickness': 40,
      }));
    });
  });

  group('Black & White, Photo Filter and Vibrance', () {
    test('are each a law of the colour alone, the last none where nothing '
        'moves', () {
      for (final (effect, law) in [
        (fx(EffectKind.blackAndWhite, const {}), PixelLawKind.greys),
        (fx(EffectKind.photoFilter, const {}), PixelLawKind.glass),
        (
          fx(EffectKind.photoFilter, const {'photoFilterGlass': 20}),
          PixelLawKind.glass,
        ),
        (
          fx(EffectKind.vibrance, const {'vibranceAmount': 1}),
          PixelLawKind.vibrance,
        ),
        (
          fx(EffectKind.vibrance, const {'vibranceSaturation': 1}),
          PixelLawKind.vibrance,
        ),
      ]) {
        expect(paintedEffectsOf([effect]), [lawOf(law)]);
        expect(planOf([effect]).outsetPixels, EdgeInsets.zero);
      }
      expect(
        paintedEffectsOf([
          fx(EffectKind.vibrance, const {}),
          fx(EffectKind.photoFilter, const {'photoFilterDensity': 0}),
        ]),
        isEmpty,
      );
    });
  });

  group('Glow', () {
    ResolvedLayerEffect glow(Map<String, double> lanes, {double? share}) =>
        fx(EffectKind.glow, {...lanes, 'effectOpacity': ?share});

    test('is its bright part, that blurred, and the light laid with the '
        'picture its first was handed', () {
      final painted = paintedEffectsOf([
        colour(brightness: 20),
        glow(const {}),
        colour(brightness: 10),
      ]);
      expect(painted, [
        isA<PaintedColour>(),
        isA<PaintedBright>(),
        isA<GaussianBlur>(),
        isA<PaintedGlow>().having((glow) => glow.back, 'back', 2),
        isA<PaintedColour>(),
      ]);
      expect((painted[1] as PaintedBright).words.take(3), [0, 39321, 26214]);
      final blurred = painted[2] as GaussianBlur;
      expect(blurred.sigmaX, closeTo(10 / 3, 1e-9));
      expect(blurred.sigmaY, closeTo(10 / 3, 1e-9));
      expect(blurred.edge, BlurEdge.black);
      expect(resolveColorOnlyMatrix([glow(const {})]), isNull);
    });

    test('of no radius has no blur, and is a glow all the same', () {
      expect(paintedEffectsOf([glow({'glowRadius': 0})]), [
        isA<PaintedBright>(),
        isA<PaintedGlow>().having((glow) => glow.back, 'back', 1),
      ]);
      expect(planOf([glow({'glowRadius': 0})]).finalEffects, hasLength(1));
    });

    test('at a share of its opacity is mixed with what its first was '
        'handed', () {
      for (final (radius, back) in [(10.0, 3), (0.0, 2)]) {
        expect(
          paintedEffectsOf([glow({'glowRadius': radius}, share: 40)]).last,
          isA<PaintedMix>()
              .having((mix) => mix.share, 'share', 0.4)
              .having((mix) => mix.back, 'back', back),
        );
      }
    });

    test('grows its buffer by how far its light goes, along its dimensions',
        () {
      expect(planOf([glow(const {})]).outsetPixels, const EdgeInsets.all(10));
      (int, int) reach(double dimensions) => paintedEffectsOf([
        glow({'glowDimensions': dimensions}),
      ]).whereType<GaussianBlur>().single.wholeReach;
      expect([reach(0), reach(1), reach(2)], [(10, 10), (10, 0), (0, 10)]);
    });

    test('the eyedropper reads a pixel as if there were none', () {
      expect(
        pixelThroughChain(
          [glow(const {})],
          on: anywhere,
          red: 200,
          green: 180,
          blue: 10,
          alpha: 90,
        ),
        (red: 200.0, green: 180.0, blue: 10.0, alpha: 90),
      );
    });
  });

  group('Gradient Ramp', () {
    ResolvedLayerEffect ramp(
      Map<String, double> lanes, {
      Map<String, CanvasPoint?> points = const {},
      double? share,
    }) => fx(EffectKind.gradientRamp, {
      ...lanes,
      'effectOpacity': ?share,
    }, points: points);

    // A paper that does not begin where the chain's pixels do.
    const paper = ui.Rect.fromLTWH(10, 20, 200, 100);
    List<int> wordsOf(ResolvedLayerEffect of) =>
        (paintedEffectsOf([of]).first as PaintedGradient).on(paper).words;
    List<int> place(double x, double y) => [
      (x * 256).round().toUnsigned(32),
      (y * 256).round().toUnsigned(32),
    ];

    test('is an op of its own, between the colours either side of it', () {
      expect(
        paintedEffectsOf([
          colour(brightness: 20),
          ramp(const {}),
          colour(brightness: 10),
        ]),
        [isA<PaintedColour>(), isA<PaintedGradient>(), isA<PaintedColour>()],
      );
      expect(planOf([ramp(const {})]).finalEffects, hasLength(1));
      expect(planOf([ramp(const {})]).outsetPixels, EdgeInsets.zero);
      expect(resolveColorOnlyMatrix([ramp(const {})]), isNull);
    });

    test('goes from the top of the paper to its bottom till its points are '
        'keyed, black to white', () {
      expect(wordsOf(ramp(const {})), [
        ...place(110, 20),
        ...place(110, 120),
        0,
        0xFFFFFF,
        0,
        65535,
        0,
        256,
      ]);
    });

    test('stands on the paper where its points are, in its colours, as its '
        'shape and its blend say', () {
      expect(
        wordsOf(
          ramp(
            {
              'rampStartColor': 0xFF112233 + 0.0,
              'rampEndColor': 0xFFAABBCC + 0.0,
              'rampShape': 1,
              'rampScatter': 100,
              'rampBlend': 75,
            },
            points: {
              'rampStart': CanvasPoint(x: -30.5, y: 4),
              'rampEnd': CanvasPoint(x: 8, y: 9.25),
            },
          ),
        ),
        [
          ...place(-20.5, 24),
          ...place(18, 29.25),
          0x332211,
          0xCCBBAA,
          1,
          16384,
          25600,
          256,
        ],
      );
    });

    test('at a share of its opacity is mixed with what it was handed; all of '
        'the original is none of it', () {
      expect(paintedEffectsOf([ramp(const {}, share: 40)]), [
        isA<PaintedGradient>(),
        isA<PaintedMix>()
            .having((mix) => mix.share, 'share', 0.4)
            .having((mix) => mix.back, 'back', 1),
      ]);
      expect(paintedEffectsOf([ramp({'rampBlend': 100})]), isEmpty);
      expect(paintedEffectsOf([ramp({'rampBlend': 99})]), hasLength(1));
    });

    test('the eyedropper reads it where the pixel lies, its alpha kept', () {
      ({double red, double green, double blue, int alpha}) read(
        int y, {
        double? share,
      }) => pixelThroughChain(
        [ramp(const {}, share: share)],
        on: (paper: const CanvasSize(width: 8, height: 100), x: 3, y: y),
        red: 200,
        green: 180,
        blue: 10,
        alpha: 90,
      );
      final fifth = read(20);
      // Its middle is 20.5 down, and it is thrown half a byte either way.
      expect(fifth.red, closeTo(52.275, 0.51));
      expect((fifth.green, fifth.blue), (fifth.red, fifth.red));
      expect(fifth.alpha, 90);
      expect(read(100).red, 255);
      expect(
        read(20, share: 50).green,
        closeTo((180 + fifth.green) / 2, 0.01),
      );
    });
  });

  group('Noise', () {
    ResolvedLayerEffect noise(
      Map<String, double> lanes, {
      int? frame,
      double? share,
    }) => fx(EffectKind.noise, {
      'noiseAmount': 40,
      ...lanes,
      'effectOpacity': ?share,
    }, frame: frame);

    List<int> wordsOf(ResolvedLayerEffect of) =>
        (paintedEffectsOf([of]).first as PaintedNoise).noise.words;

    test('is an op of its own, between the colours either side of it', () {
      expect(
        paintedEffectsOf([
          colour(brightness: 20),
          noise(const {}),
          colour(brightness: 10),
        ]),
        [isA<PaintedColour>(), isA<PaintedNoise>(), isA<PaintedColour>()],
      );
      expect(planOf([noise(const {})]).finalEffects, hasLength(1));
      expect(planOf([noise(const {})]).outsetPixels, EdgeInsets.zero);
      expect(resolveColorOnlyMatrix([noise(const {})]), isNull);
    });

    test('throws as far as its amount, for its frame, each channel by its own '
        'number or all by one', () {
      expect(wordsOf(noise(const {}, frame: 12)), [12, 26214, 1]);
      expect(wordsOf(noise(const {})).first, 0);
      expect(wordsOf(noise({'useColorNoise': 0}))[2], 0);
      expect(wordsOf(noise({'noiseAmount': 100}))[1], 65535);
    });

    test('at a share of its opacity is mixed with what it was handed; of no '
        'amount it is none', () {
      expect(paintedEffectsOf([noise(const {}, share: 40)]), [
        isA<PaintedNoise>(),
        isA<PaintedMix>()
            .having((mix) => mix.share, 'share', 0.4)
            .having((mix) => mix.back, 'back', 1),
      ]);
      expect(noise({'noiseAmount': 0}).isNoOp, isTrue);
    });
  });

  group('Drop Shadow', () {
    ResolvedLayerEffect shadow(Map<String, double> lanes, {double? share}) =>
        fx(EffectKind.dropShadow, {...lanes, 'effectOpacity': ?share});

    test('is what the picture casts, that blurred, and the picture its '
        'first was handed over it', () {
      final painted = paintedEffectsOf([
        colour(brightness: 20),
        shadow({'shadowSoftness': 10}),
        colour(brightness: 10),
      ]);
      expect(painted, [
        isA<PaintedColour>(),
        isA<PaintedCast>(),
        isA<GaussianBlur>(),
        isA<PaintedOver>().having((over) => over.back, 'back', 2),
        isA<PaintedColour>(),
      ]);
      final blurred = painted[2] as GaussianBlur;
      expect(blurred.sigmaX, closeTo(10 / 3, 1e-9));
      expect(blurred.sigmaY, closeTo(10 / 3, 1e-9));
      expect(blurred.edge, BlurEdge.black);
      expect(resolveColorOnlyMatrix([shadow(const {})]), isNull);
    });

    test('as hard as it falls has no blur; all there is has no picture over '
        'it', () {
      expect(paintedEffectsOf([shadow(const {})]), [
        isA<PaintedCast>(),
        isA<PaintedOver>().having((over) => over.back, 'back', 1),
      ]);
      expect(planOf([shadow(const {})]).finalEffects, hasLength(1));
      expect(paintedEffectsOf([shadow({'shadowOnly': 1})]), [
        isA<PaintedCast>(),
      ]);
      expect(planOf([shadow({'shadowOnly': 1})]).finalEffects, hasLength(1));
      expect(
        paintedEffectsOf([
          shadow({'shadowOnly': 1, 'shadowSoftness': 3}),
        ]),
        [isA<PaintedCast>(), isA<GaussianBlur>()],
      );
    });

    test('at a share of its opacity is mixed with what its first was '
        'handed', () {
      for (final (softness, alone, back) in [
        (10.0, 0.0, 3),
        (0.0, 0.0, 2),
        (10.0, 1.0, 2),
        (0.0, 1.0, 1),
      ]) {
        final lanes = {'shadowSoftness': softness, 'shadowOnly': alone};
        expect(
          paintedEffectsOf([shadow(lanes, share: 40)]).last,
          isA<PaintedMix>()
              .having((mix) => mix.share, 'share', 0.4)
              .having((mix) => mix.back, 'back', back),
        );
      }
    });

    test('grows its buffer to the sides it falls to, and by its softness '
        'every way', () {
      EdgeInsets outset(double direction, {double softness = 0}) => planOf([
        shadow({
          'shadowDirection': direction,
          'shadowDistance': 40,
          'shadowSoftness': softness,
        }),
      ]).outsetPixels;
      expect(outset(0), const EdgeInsets.only(top: 40));
      expect(outset(90), const EdgeInsets.only(right: 40));
      expect(outset(180), const EdgeInsets.only(bottom: 40));
      expect(outset(270), const EdgeInsets.only(left: 40));
      // 28.28 each way: it lies on the twenty-ninth pixel too.
      expect(outset(135), const EdgeInsets.only(right: 29, bottom: 29));
      final soft = outset(90, softness: 10);
      expect(soft.left, 10);
      expect(soft.right, 50);
      // One over another falls on from where the first fell.
      expect(
        planOf([
          shadow({'shadowDirection': 90, 'shadowDistance': 40}),
          blur(4),
          fx(EffectKind.colorKey, const {}),
          shadow({'shadowDirection': 270, 'shadowDistance': 3}),
        ]).outsetPixels,
        const EdgeInsets.fromLTRB(7, 4, 44, 4),
      );
    });

    // What is asked again where the picture changed, or of a part of it: the
    // picture lies there itself, and its shadow falls there from the left.
    test('takes what shows from where that falls from', () {
      final cast =
          paintedEffectsOf([
                shadow({'shadowDirection': 90, 'shadowDistance': 40.5}),
              ]).first
              as PaintedCast;
      const shows = ui.Rect.fromLTRB(100, 100, 120, 130);
      expect(cast.takes(shows), const ui.Rect.fromLTRB(59, 100, 120, 130));
      expect(cast.past(shows), const ui.Rect.fromLTRB(100, 100, 161, 130));
    });

    test('the eyedropper reads a pixel as if there were none', () {
      expect(
        pixelThroughChain(
          [shadow(const {})],
          on: anywhere,
          red: 200,
          green: 180,
          blue: 10,
          alpha: 90,
        ),
        (red: 200.0, green: 180.0, blue: 10.0, alpha: 90),
      );
    });
  });

  group('Radial Shadow', () {
    const paper = ui.Rect.fromLTWH(0, 0, 64, 48);
    List<PaintedEffect> laid(Map<String, double> lanes) => paintedEffectsOf([
      fx(EffectKind.radialShadow, lanes),
    ], paper: paper);

    test('is what the picture casts, thrown from its light and blurred, and '
        'the picture over it', () {
      final painted = laid(const {'shadowSoftness': 21});
      expect(painted, [
        isA<PaintedCast>().having(
          (each) => each.cast.words,
          'words',
          [0, 32768, 0, 0, 0],
        ),
        // A quarter in from the paper's upper left, and a tenth of it on.
        isA<PaintedPlaced>().having(
          (each) => each.law.words,
          'words',
          PlacedPicture.thrown(paper, (16, 12), far: 0.1).words,
        ),
        isA<GaussianBlur>()
            .having((blur) => blur.sigmaX, 'sigma', 7)
            .having((blur) => blur.edge, 'edge', BlurEdge.black),
        isA<PaintedOver>().having((over) => over.back, 'back', 3),
      ]);
    });

    test('goes to no blur, to nowhere, and with no picture over it, as its '
        'lanes say', () {
      expect(
        [
          for (final lanes in const [
            <String, double>{},
            {'shadowOnly': 1.0},
            {'projectionDistance': 0.0},
          ])
            [for (final painted in laid(lanes)) painted.runtimeType],
        ],
        [
          [PaintedCast, PaintedPlaced, PaintedOver],
          [PaintedCast, PaintedPlaced],
          [PaintedCast, PaintedOver],
        ],
      );
    });

    test('takes a colour of the picture as a Glass Edge alone', () {
      int stain(Map<String, double> lanes) =>
          (laid(lanes).first as PaintedCast).cast.stain;
      expect(stain(const {'colorInfluence': 200}), 0);
      expect(stain(const {'shadowRender': 1}), 4096);
      expect(stain(const {'shadowRender': 1, 'colorInfluence': 50}), 2048);
    });

    test('is as large as its light throws it, and the eyedropper reads a '
        'pixel as if there were none', () {
      const ink = ui.Rect.fromLTRB(20, 10, 30, 40);
      final past = planOf([
        fx(
          EffectKind.radialShadow,
          const {'projectionDistance': 50},
          points: {'lightSource': CanvasPoint(x: 0, y: 0)},
        ),
      ]).past(ink);
      for (final (got, want) in [
        (past.left, ink.left),
        (past.top, ink.top),
        (past.right, 60.0),
        (past.bottom, 80.0),
      ]) {
        expect(got, closeTo(want, 4));
      }
      expect(
        pixelThroughChain(
          [fx(EffectKind.radialShadow, const {})],
          on: anywhere,
          red: 200,
          green: 180,
          blue: 10,
          alpha: 90,
        ),
        (red: 200.0, green: 180.0, blue: 10.0, alpha: 90),
      );
    });
  });

  test('a bevel is its picture softened as far as its edge is thick, and it '
      'lit by how that rises', () {
    List<PaintedEffect> painted(Map<String, double> lanes) => paintedEffectsOf([
      fx(EffectKind.bevelAlpha, {'lightAngle': 90, ...lanes}),
    ]);
    final [height, light] = painted(const {
      'edgeThickness': 9,
      'lightColor': 0xFFFF8000 + 0.0,
      'lightIntensity': 0.5,
    });
    expect(height, isA<GaussianBlur>().having((it) => it.sigmaX, 'sigma', 3));
    final [times, ...rest] = (light as PaintedBevel).words;
    // The first of a Gaussian of 3 and the one beside it, 1 and 0.9460, of
    // the 7.5 all of it comes to: 3.86 times.
    expect(times, closeTo(3.86 * 256, 2));
    expect(rest, [-4096, 0, 32768, 16448, 0]);
    // Each pixel is lit by the ones beside it.
    const box = ui.Rect.fromLTRB(3, 4, 5, 6);
    expect(
      (light.takes(box), light.past(box)),
      (box.inflate(1), box.inflate(1)),
    );
    // Thinner than a pixel it is a pixel's, as much fainter.
    final [thin as GaussianBlur, faint as PaintedBevel] = painted(const {
      'edgeThickness': 0.25,
      'lightIntensity': 0.8,
    });
    expect(thin.sigmaX, closeTo(1 / 3, 1e-9));
    expect(faint.words.last, (0.2 * 65536).round());
    expect(painted(const {'edgeThickness': 0}), isEmpty);
    expect(painted(const {'lightIntensity': 0}), isEmpty);
  });

  test('a rough edge is told how deep each pixel lies and eats as deep as its '
      'clouds say, over a tenth of that for each of its Edge Sharpness', () {
    const box = ui.Rect.fromLTRB(3, 4, 5, 6);
    const paper = ui.Rect.fromLTWH(10, 20, 100, 50);
    ({List<RoundLaw> depth, List<int> words}) rough(Map<String, double> lanes) {
      final [...depth, last as PaintedRough] = paintedEffectsOf([
        fx(EffectKind.roughenEdges, lanes),
      ]);
      expect(last.back, depth.length);
      expect((last.past(box), last.takes(box)), (box, box));
      return (
        depth: [for (final law in depth) (law as PaintedRound).law],
        words: last.on(paper).words(alone: 32),
      );
    }

    // Eight pixels and a half, half one more for the edge's own and one that
    // may lie in the last: told nine away, 7281 to each.
    final (:depth, :words) = rough(const {
      'edgeColor': 0xFFFF8000 + 0.0,
      'edgeType': 1,
    });
    expect([for (final law in depth) law.kind], [
      RoundLawKind.covered,
      RoundLawKind.depth,
      RoundLawKind.depth,
    ]);
    expect([for (final law in depth) law.words], [
      [643],
      [7281, 9, 1, 0],
      [7281, 9, 1, 3],
    ]);
    expect(
      [for (final law in depth) (law.right, law.down)],
      [(2, 2), (0, 9), (9, 0)],
    );
    expect(words.length, 16 + 14 * 20);
    expect(words.first, 2, reason: 'what is gone is coloured');
    expect(
      words.sublist(10, 16),
      [7281, 8 * 7281, 7281, 0xFFFF, 0x8080, 0],
      reason: 'a pixel, eight and one',
    );
    // Its own clouds: of its kind, two of them, all of Border where they
    // have no say.
    expect(words.sublist(3, 9), [0, 2, 65536, 0, 0, 32]);
    expect(rough(const {'fractalInfluence': 0}).words.sublist(5, 7), [
      0,
      (65535 / 2).round(),
    ]);
    // As large as a quarter of fx Fractal Noise's at the same scale, and
    // longer the way it is stretched, ten times at a hundred.
    List<int> noises({required double width, required double height}) =>
        PaintedClouds(
          fx(EffectKind.fractalNoise, {
            'complexity': 2,
            'noiseUniformScaling': 0,
            'noiseScaleWidth': width,
            'noiseScaleHeight': height,
            'subInfluence': 50,
            'subScaling': 50,
          }),
        ).on(paper).words(blend: 0, share: 0).sublist(CloudNoise.howWords);
    for (final (stretch, width, height) in const [
      (0.0, 20.0, 20.0),
      (100.0, 200.0, 20.0),
      (-100.0, 20.0, 200.0),
    ]) {
      expect(
        rough({'edgeScale': 80, 'edgeStretch': stretch}).words.sublist(16),
        noises(width: width, height: height),
        reason: '$stretch',
      );
    }
    // How each Edge Type has it: what goes and what stays, of which clouds.
    expect(
      [
        for (var type = 0.0; type < 8; type += 1)
          (
            rough({'edgeType': type}).words.first,
            rough({'edgeType': type}).words[3],
          ),
      ],
      [(0, 0), (2, 0), (0, 1), (0, 2), (0, 0), (2, 0), (1, 0), (3, 0)],
    );
    // A Border of forty, over four pixels at a sharpness of one; a rusty one
    // over all of it, and so told as far past it as half of that.
    int over(Map<String, double> lanes) {
      final (:depth, :words) = rough({'edgeBorder': 40, ...lanes});
      return (words[12] / depth.last.words.first).round();
    }

    expect(over(const {}), 4);
    expect(over(const {'edgeSharpness': 0}), 40);
    expect(over(const {'edgeSharpness': 10}), 1);
    expect(over(const {'edgeType': 4}), 40);
    // Told by fewer pixels where they are far: seven down and as many again
    // eight apart, and stretches of thirteen.
    final rusty = rough(const {'edgeBorder': 40, 'edgeType': 5}).depth;
    expect([for (final law in rusty.skip(1)) law.words], [
      [1074, 7, 1, 0],
      [1074, 7, 8, 1],
      [1074, 6, 1, 2],
      [1074, 61, 13, 3],
    ]);
    expect(
      [for (final law in rusty) (law.right, law.down)],
      [(2, 2), (0, 7), (0, 56), (6, 0), (67, 0)],
    );
    // As far as its lanes go it is one the engine runs.
    final most = rough(const {'edgeBorder': 500, 'edgeSharpness': 0});
    final [pixel, reach, apart, _] = most.depth.last.words;
    expect(reach + apart ~/ 2, lessThan(1024));
    expect(pixel * reach, lessThanOrEqualTo(65535));
    expect(most.words[10] + most.words[11], lessThanOrEqualTo(65535));
    expect(
      paintedEffectsOf([
        fx(EffectKind.roughenEdges, const {'edgeBorder': 0}),
      ]),
      isEmpty,
    );
  });

  group('Simple Choker', () {
    ResolvedLayerEffect choker(double matte, {double? share}) => fx(
      EffectKind.simpleChoker,
      {'chokeMatte': matte, 'effectOpacity': ?share},
    );

    test('is a disc grown by another, and the picture as opaque as that — '
        'mixed, at a share, with what the first was handed', () {
      final painted = paintedEffectsOf([
        colour(brightness: 20),
        choker(-5, share: 40),
        colour(brightness: 10),
      ]);
      expect(painted, [
        isA<PaintedColour>(),
        for (final reach in [2, 3])
          isA<PaintedRound>()
              .having((each) => each.law.kind, 'kind', RoundLawKind.disc)
              .having((each) => each.law.words.first, 'grows', 1)
              .having((each) => each.law.right, 'right', reach)
              .having((each) => each.law.down, 'down', reach),
        isA<PaintedAsOpaque>().having((each) => each.back, 'back', 2),
        isA<PaintedMix>()
            .having((mix) => mix.share, 'share', 0.4)
            .having((mix) => mix.back, 'back', 3),
        isA<PaintedColour>(),
      ]);
      expect(planOf([choker(-5)]).finalEffects, hasLength(1));
      expect(planOf([choker(-5)]).outsetPixels, const EdgeInsets.all(5));
      expect(resolveColorOnlyMatrix([choker(-5)]), isNull);
    });

    test('over nothing shrinks it, and of nothing is none', () {
      final shrunk = paintedEffectsOf([choker(1)]).first as PaintedRound;
      expect(shrunk.law.words.first, 0);
      expect(choker(0).isNoOp, isTrue);
      expect(paintedEffectsOf([choker(0)]), isEmpty);
    });
  });

  // The two go by one law, so a key's edge goes as far as a choke's.
  test('a Matte Choker blurs its choke and cuts it back, twice over; what '
      'does nothing is not there', () {
    List<PaintedEffect> painted(Map<String, double> lanes) => paintedEffectsOf([
      fx(EffectKind.matteChoker, {
        'geometricSoftness1': 0,
        'choke1': 0,
        ...lanes,
      }),
    ]);
    expect(painted(const {}), isEmpty);
    expect(painted(const {'greyLevelSoftness1': 0}), isEmpty);
    expect(painted(const {'geometricSoftness1': 6}), [
      isA<GaussianBlur>()
          .having((blur) => blur.sigmaX, 'sigma', 2)
          .having((blur) => blur.sigmaY, 'sigma', 2),
      isA<PaintedTables>(),
      isA<PaintedAsOpaque>().having((each) => each.back, 'back', 2),
    ]);
    expect(
      painted(const {'geometricSoftness2': 6, 'choke1': 1, 'iterations': 2}),
      [
        for (var at = 0; at < 2; at += 1) ...[
          isA<PaintedRound>(),
          isA<GaussianBlur>(),
        ],
        isA<PaintedAsOpaque>().having((each) => each.back, 'back', 4),
      ],
      reason: 'the second\'s Gray Level Softness is a hundred: nothing cut',
    );
  });

  test('a luma key is thinned by what a choke is', () {
    List<int> firstWords(EffectKind kind, String lane) => paintedEffectsOf([
      fx(kind, {lane: 2.5}),
    ]).whereType<PaintedRound>().single.law.words;
    expect(
      firstWords(EffectKind.lumaKey, 'lumaThin'),
      firstWords(EffectKind.simpleChoker, 'chokeMatte'),
    );
  });

  // 🗣️I-226-Q1 (유저 2026-12-16): 「공통 바닥부터」 — an effect's opacity
  // mixes what it makes over what it was handed: a colour's folded into
  // its matrix, a Gaussian's the mix after it.
  test('a colour at a share of its opacity is its matrix that far from the '
      'identity; a Gaussian at one is mixed after it', () {
    final matrix = brightnessContrastMatrix(brightness: 20, contrast: 10);
    ResolvedLayerEffect shared(double opacity) => ResolvedLayerEffect(
      kind: EffectKind.brightnessContrast,
      values: [20, 10, opacity],
    );
    expect(
      (paintedEffectsOf([shared(40)]).single as PaintedColour).matrix,
      lerpColorMatrixFromIdentity(matrix, 0.4),
    );
    expect(
      (paintedEffectsOf([shared(100)]).single as PaintedColour).matrix,
      matrix,
    );
    final blurred = paintedEffectsOf([
      ResolvedLayerEffect(kind: EffectKind.blur, values: [6, 0, 0, 40]),
      colour(brightness: 20),
    ]);
    expect(blurred, [
      isA<GaussianBlur>(),
      isA<PaintedMix>().having((mix) => mix.share, 'share', closeTo(0.4, 1e-9)),
      isA<PaintedColour>(),
    ]);
    expect(paintedEffectsOf([blur(6)]), [isA<GaussianBlur>()]);
  });

  test('a chain that resolves to the identity is dropped', () {
    // Reachable through clamping and through a hue rotation of 360.
    final plan = planOf([
      ResolvedLayerEffect(kind: EffectKind.hueSaturation, values: [360, 0, 0]),
    ]);
    expect(plan.finalEffects, isEmpty);
    expect(plan.isSingleDraw, isTrue);
  });

  test('a blur paints after the colour before it, in the chain\'s order', () {
    expect(paintedEffectsOf([colour(brightness: 20), blur(6, dimensions: 1)]), [
      isA<PaintedColour>(),
      isA<GaussianBlur>(),
    ]);
    expect(
      planOf([colour(brightness: 20), blur(6, dimensions: 1)]).finalEffects,
      hasLength(2),
    );
  });

  test('the blur outset is the blurriness, whichever way it runs — what a '
      'group buffer must grow by', () {
    expect(planOf([blur(6)]).outsetPixels, const EdgeInsets.all(6));
    expect(
      planOf([blur(9, dimensions: 2)]).outsetPixels,
      const EdgeInsets.symmetric(vertical: 9),
    );
    const bounds = ui.Rect.fromLTWH(0, 0, 10, 10);
    expect(
      planOf([blur(4)]).grown(bounds),
      const ui.Rect.fromLTWH(-4, -4, 18, 18),
    );
    expect(
      planOf([colour(brightness: 5)]).grown(bounds),
      bounds,
      reason: 'colour spreads nothing — no buffer growth, no wasted offscreen',
    );
  });

  test('blurs one over another reach as far as their reaches together', () {
    expect(
      planOf([blur(4), colour(brightness: 5), blur(6)]).outsetPixels,
      const EdgeInsets.all(10),
    );
  });

  // How far the engine's weights reach and how far its chain puts past
  // what it reads are one number (composite_tree_plan.dart): the walk
  // lies too far off the Gaussian to tell a pixel short (mutants D06 ·
  // D20, 11-08).
  test('a Gaussian between whole pixels reaches the next whole one, and '
      'none the way it does not run', () {
    GaussianBlur only(ResolvedLayerEffect effect) =>
        paintedEffectsOf([effect]).single as GaussianBlur;
    expect(only(blur(2.5, dimensions: 1)).wholeReach, (3, 0));
    expect(only(blur(4)).wholeReach, (4, 4));
  });

  test('a Fast Box Blur is its boxes: how wide each way in a 64th of a '
      'pixel, how many, and as far as they reach together', () {
    BoxBlur boxes(double radius, {double times = 3, double along = 0}) =>
        paintedEffectsOf([
              fx(EffectKind.fastBoxBlur, {
                'blurRadius': radius,
                'iterations': times,
                'blurDimensions': along,
              }),
            ]).single
            as BoxBlur;
    final both = boxes(12.52);
    expect((both.radii, both.times), ((801, 801), 3));
    expect(both.wholeReach, (39, 39));
    expect(boxes(12, times: 2, along: 1).radii, (768, 0));
    expect(boxes(12, times: 2, along: 1).wholeReach, (24, 0));
    expect(boxes(12, times: 1, along: 2).radii, (0, 768));
    expect(boxes(12, times: 1, along: 2).wholeReach, (0, 12));
    expect(
      planOf([
        fx(EffectKind.fastBoxBlur, const {'blurRadius': 12.52}),
      ]).outsetPixels,
      const EdgeInsets.all(39),
    );
  });


  group('Channel Blur', () {
    /// What each op of it is, by the lanes named: a blur as it is told, and
    /// what is laid of it.
    List<Object> laidBy(Iterable<PaintedEffect> painted) => [
      for (final each in painted)
        switch (each) {
          GaussianBlur(:final reachX, :final reachY, :final edge) => (
            reachX,
            reachY,
            edge,
          ),
          PaintedAsOpaque(:final back) => back,
          PaintedTaken(:final colours, :final onThePaper) => (
            colours: colours,
            onThePaper: onThePaper,
          ),
          _ => each,
        },
    ];
    const of10 = (10.0, 10.0, BlurEdge.black);

    test('is the alpha blurred and the picture under it, then the colours of '
        'each radius', () {
      final painted = paintedEffectsOf([
        fx(EffectKind.channelBlur, const {
          'redBlurriness': 10,
          'greenBlurriness': 2,
          'blueBlurriness': 10,
          'alphaBlurriness': 20,
        }),
      ]);
      expect(laidBy(painted), [
        (20.0, 20.0, BlurEdge.black),
        1,
        of10,
        (colours: 5, onThePaper: false),
        (2.0, 2.0, BlurEdge.black),
        (colours: 2, onThePaper: false),
      ]);
    });

    test('blurs none of what has no radius', () {
      List<Object> of(Map<String, double> lanes) =>
          laidBy(paintedEffectsOf([fx(EffectKind.channelBlur, lanes)]));
      expect(of(const {'blueBlurriness': 10}), [
        of10,
        (colours: 4, onThePaper: false),
      ]);
      expect(of(const {'alphaBlurriness': 10}), [of10, 1]);
      expect(of(const {}), isEmpty);
      expect(of(const {'blurDimensions': 1}), isEmpty);
      expect(
        planOf([
          fx(EffectKind.channelBlur, const {'repeatEdgePixels': 1}),
        ]).preSteps,
        isEmpty,
        reason: 'no paper is cut for a blur of none',
      );
    });

    test('goes the way it is told, as far as any blur of that radius', () {
      GaussianBlur along(double dimensions) => paintedEffectsOf([
        fx(EffectKind.channelBlur, {
          'greenBlurriness': 6,
          'blurDimensions': dimensions,
        }),
      ]).whereType<GaussianBlur>().single;
      for (final (dimensions, x, y) in [(0.0, 6, 6), (1.0, 6, 0), (2.0, 0, 6)]) {
        final blur = along(dimensions);
        expect((blur.reachX, blur.reachY), (x, y), reason: '$dimensions');
        expect((blur.sigmaX, blur.sigmaY), (x / 3, y / 3));
      }
    });

    test('that reads past the paper is a step of its own, on the paper', () {
      final plan = planOf([
        fx(EffectKind.channelBlur, const {
          'greenBlurriness': 10,
          'repeatEdgePixels': 1,
        }),
      ]);
      final lead = plan.preSteps.single.lead! as PaperEdgeEffect;
      expect(laidBy(lead.made), [
        (10.0, 10.0, BlurEdge.replicate),
        (colours: 2, onThePaper: true),
      ]);
      expect(plan.finalEffects, isEmpty);

      ui.Rect past(Map<String, double> lanes) => planOf([
        fx(EffectKind.channelBlur, {...lanes, 'repeatEdgePixels': 1}),
      ]).preSteps.single.lead!.past(const ui.Rect.fromLTRB(30, 20, 34, 24));
      final wide = past(const {'greenBlurriness': 10});
      expect(wide.left, 20);
      expect(
        past(const {
          'redBlurriness': 1,
          'greenBlurriness': 10,
        }).expandToInclude(wide),
        past(const {'redBlurriness': 1, 'greenBlurriness': 10}),
        reason: 'as far as the widest of its colours goes',
      );
    });
  });

  group('Unsharp Mask', () {
    ResolvedLayerEffect unsharp(Map<String, double> lanes) =>
        fx(EffectKind.unsharpMask, lanes);

    test('is the picture blurred by its radius, and carried on away from '
        'that', () {
      final [blur, apart] = paintedEffectsOf([
        unsharp(const {
          'unsharpAmount': 250,
          'unsharpRadius': 5,
          'unsharpThreshold': 51,
        }),
      ]);
      expect((blur as GaussianBlur).reachX, 5);
      expect((blur.reachY, blur.edge), (5, BlurEdge.black));
      expect((apart as PaintedApart).words, [2, 32768, 13107]);
      expect(
        (paintedEffectsOf([unsharp(const {'unsharpAmount': 1})]).first
                as GaussianBlur)
            .sigmaX,
        1,
        reason: 'as it is added',
      );
    });

    test('of no amount is none', () {
      expect(unsharp(const {}).isNoOp, isTrue);
      expect(unsharp(const {'unsharpRadius': 9}).isNoOp, isTrue);
      expect(unsharp(const {'unsharpAmount': 100}).isNoOp, isFalse);
    });
  });

  test('a box of less than its 64th of a pixel is none', () {
    for (final (radius, draws) in [(0.0, false), (0.007, false), (0.01, true)]) {
      expect(
        paintedEffectsOf([
          fx(EffectKind.fastBoxBlur, {'blurRadius': radius}),
        ]).isNotEmpty,
        draws,
        reason: '$radius',
      );
    }
  });

  group('What makes a pixel of the ones round it', () {
    RoundLaw lawOfOne(EffectKind kind, Map<String, double> lanes) =>
        (paintedEffectsOf([fx(kind, lanes)]).single as PaintedRound).law;

    test('is an op of its own, a change of a pixel as far as it reads', () {
      const drawn = ui.Rect.fromLTRB(20, 10, 30, 40);
      for (final (kind, lanes, past) in [
        (
          EffectKind.sharpen,
          const {'sharpenAmount': 1.0},
          const ui.Rect.fromLTRB(19, 9, 31, 41),
        ),
        (
          EffectKind.findEdges,
          const <String, double>{},
          const ui.Rect.fromLTRB(19, 9, 31, 41),
        ),
        // Its height softened over three pixels, of what that reads past the
        // paper's edge from one past the last lit.
        (
          EffectKind.emboss,
          const {'relief': 3.0, 'embossDirection': 60.0},
          const ui.Rect.fromLTRB(13, 3, 37, 47),
        ),
      ]) {
        final plan = planOf([fx(kind, lanes)]);
        expect(plan.finalEffects, hasLength(1), reason: '$kind');
        expect(plan.past(drawn), past, reason: '$kind');
        expect(plan.clearShown, isNull, reason: '$kind');
      }
    });

    test('is told what its kernel counts by', () {
      final sharp = lawOfOne(EffectKind.sharpen, {'sharpenAmount': 50});
      expect(sharp.kind, RoundLawKind.sharpen);
      expect(sharp.words, [2048], reason: 'half of 4096');
      expect(sharp.holdsThePaper, isFalse);

      final [lab, lines, kept] = paintedEffectsOf([
        fx(EffectKind.findEdges, {'invertEdges': 1, 'edgesBlend': 25}),
      ]);
      expect(lab, isA<PaintedInLab>());
      final edges = (lines as PaintedRound).law;
      expect(edges.kind, RoundLawKind.edges);
      expect(edges.words, [1, 4]);
      expect(edges.holdsThePaper, isTrue);
      expect(
        kept,
        isA<PaintedMix>()
            .having((mix) => mix.share, 'share', 0.75)
            .having((mix) => mix.back, 'back', 2),
      );
    });

    test('an emboss softens how high the picture stands as far as its Relief, '
        'and lights that', () {
      List<PaintedEffect> embossed(
        Map<String, double> lanes, {
        EffectKind kind = EffectKind.emboss,
      }) => paintedEffectsOf([fx(kind, lanes)]);
      List<int> words(List<PaintedEffect> of) => (of[2] as PaintedRelief).words;

      final far = embossed({'relief': 6, 'embossDirection': 90});
      expect(far, hasLength(3));
      expect((far[0] as PaintedHeight).reach, 6);
      final height = far[1] as GaussianBlur;
      expect((height.sigmaX, height.sigmaY, height.edge), (
        2,
        2,
        BlurEdge.black,
      ));
      // An edge of black and white rises between the two pixels beside its
      // first by those two's own weights, 1 and e^(-1/8), of all within six:
      // so much of half of all a height may be is forty-five degrees.
      var all = 1.0;
      for (var by = 1; by <= 6; by += 1) {
        all += 2 * math.exp(-by * by / 8);
      }
      final rises = 32767.5 * (1 + math.exp(-1 / 8)) / all;
      // From the right, thirty degrees up: 4096 times the cosine of that.
      expect(words(far), [rises.round(), 3547, 0, 0]);
      // A pixel more than shows is read, and none more is drawn.
      const box = ui.Rect.fromLTRB(3, 4, 5, 6);
      expect((far[2].takes(box), far[2].past(box)), (box.inflate(1), box));

      final half = words(embossed({'relief': 6, 'embossContrast': 50}));
      expect(half.first, (2 * rises).round());
      final up = embossed(
        {'embossDirection': 0, 'embossBlend': 50, 'relief': 6},
        kind: EffectKind.colorEmboss,
      );
      expect(words(up), [rises.round(), 0, -3547, 1]);
      expect(
        up.last,
        isA<PaintedMix>()
            .having((mix) => mix.share, 'share', 0.5)
            .having((mix) => mix.back, 'back', 3),
      );

      // No slope is shorter than a pixel, but as much less steep; and one of
      // no steepness is flat.
      final near = embossed({'relief': 0.5});
      expect((near[1] as GaussianBlur).sigmaX, closeTo(1 / 3, 1e-12));
      expect(
        words(near).first,
        closeTo(2 * words(embossed({'relief': 1})).first, 1),
      );
      expect(words(embossed({'embossContrast': 0})).first, 0x7fffffff);
    });

    test('is none where nothing of it shows', () {
      for (final (kind, lanes) in [
        (EffectKind.sharpen, const <String, double>{}),
        (EffectKind.findEdges, const {'edgesBlend': 100.0}),
        (EffectKind.emboss, const {'embossBlend': 100.0}),
        (EffectKind.colorEmboss, const {'relief': 0.0}),
        (EffectKind.colorEmboss, const {'embossContrast': 0.0}),
      ]) {
        expect(paintedEffectsOf([fx(kind, lanes)]), isEmpty, reason: '$lanes');
      }
      // A grey one is grey all the same.
      expect(
        paintedEffectsOf([
          fx(EffectKind.emboss, const {'relief': 0}),
        ]),
        hasLength(3),
      );
    });

    test('at a share of its opacity is mixed with what it was handed; the '
        'eyedropper reads a pixel as if there were none', () {
      final half = ResolvedLayerEffect(
        kind: EffectKind.findEdges,
        values: const [0, 0, 50],
      );
      expect(paintedEffectsOf([half]), [
        isA<PaintedInLab>(),
        isA<PaintedRound>(),
        isA<PaintedMix>()
            .having((mix) => mix.share, 'share', 0.5)
            .having((mix) => mix.back, 'back', 2),
      ]);
      expect(
        pixelThroughChain(
          [fx(EffectKind.emboss, const {})],
          red: 10,
          green: 20,
          blue: 30,
          alpha: 200,
          on: anywhere,
        ),
        (red: 10.0, green: 20.0, blue: 30.0, alpha: 200),
      );
    });
  });

  group('Minimax', () {
    ResolvedLayerEffect minimax(Map<String, double> lanes) =>
        fx(EffectKind.minimax, {'minimaxRadius': 3, ...lanes});
    List<ExtremeSquare> squares(Map<String, double> lanes) =>
        paintedEffectsOf([minimax(lanes)]).cast<ExtremeSquare>().toList();

    test('is the most, the least, or the one and then the other', () {
      (bool, bool) goes(Map<String, double> lanes) {
        final square = squares(lanes).single;
        return (square.most, square.andBack);
      }

      expect(
        [for (var i = 0.0; i < 4; i += 1) goes({'minimaxOperation': i})],
        [(false, false), (true, false), (false, true), (true, true)],
      );
      expect(goes(const {}), (true, false), reason: 'as added');
    });

    test('goes along its Direction, a whole radius, of the channels named', () {
      List<(int, int)> along(double direction) => [
        for (final square in squares({'minimaxDirection': direction}))
          square.wholeReach,
      ];
      expect(along(0), [(3, 3)]);
      expect(along(1), [(3, 0)]);
      expect(along(2), [(0, 3)]);
      expect(squares({'minimaxRadius': 2.5}).single.wholeReach, (3, 3));
      expect(
        [
          for (var i = 0.0; i < 6; i += 1)
            squares({'minimaxChannel': i}).single.channels,
        ],
        ExtremeChannels.values,
      );
      expect(
        [for (final channels in ExtremeChannels.values) channels.word],
        [0x0e, 0x1e, 0x02, 0x04, 0x08, 0x10],
      );
      expect(paintedEffectsOf([minimax({'minimaxRadius': 0.4})]), isEmpty);
    });

    test('takes a change as far as its squares go, one after the other; its '
        'edges not shrunk, it is a step on the paper', () {
      const drawn = ui.Rect.fromLTRB(20, 10, 30, 40);
      expect(
        planOf([minimax(const {'minimaxOperation': 3})]).past(drawn),
        drawn.inflate(6),
      );
      final kept = planOf([
        minimax(const {'minimaxOperation': 3, 'dontShrinkEdges': 1}),
      ]);
      final lead = kept.preSteps.single.lead! as PaperEdgeEffect;
      expect((lead.made.single as WayBlur).edge, BlurEdge.replicate);
      expect(kept.past(drawn), drawn.inflate(6));
      expect(
        kept.past(const ui.Rect.fromLTRB(0, 0, 10, 10)),
        const ui.Rect.fromLTRB(0, 0, 16, 16),
        reason: 'no farther than the paper',
      );
    });
  });

  group('What reads each pixel from another place', () {
    const paper = ui.Rect.fromLTWH(10, 20, 100, 50);
    MovedEffect moved(
      EffectKind kind,
      Map<String, double> lanes, {
      Map<String, CanvasPoint?> points = const {},
    }) =>
        resolveCompositeEffectPlan([
              fx(kind, lanes, points: points),
            ], paper: paper).preSteps.single.lead!
            as MovedEffect;

    test('lies round where its centre stands on the paper, as far out as its '
        'radius', () {
      final sphere = moved(EffectKind.spherize, {'sphereRadius': 12.5});
      // The paper's middle, from that of the first pixel.
      expect(sphere.about.start, (59.5, 44.5));
      expect(sphere.about.moves, (47, 32, 73, 58));
      final put = moved(
        EffectKind.spherize,
        {'sphereRadius': 12.5},
        points: {'sphereCenter': CanvasPoint(x: 5.25, y: 7)},
      );
      expect(put.about.start, (14.75, 26.5));

      // Keyed past what the engine counts, it is held where it does.
      final off = moved(
        EffectKind.spherize,
        {'sphereRadius': 12.5},
        points: {'sphereCenter': CanvasPoint(x: 4e6, y: -4e6)},
      );
      expect(off.about.start, (524287.5, -524288.5));

      // A percent of the longer side: 30.
      final twirl = moved(EffectKind.twirl, {'twirlAngle': 5});
      expect(twirl.about.moves, (30, 15, 90, 75));

      final bulge = moved(EffectKind.bulge, {'bulgeDown': 20});
      expect(bulge.about.moves, (10, 25, 110, 65));
    });

    test('takes a change to those it moves as near as one is read from, and '
        'to no other', () {
      // A drop draws no pixel farther than 0.113 of its 12.5, and one is
      // read from between two: 3 in all, of 47 to 73 and 32 to 58.
      final sphere = moved(EffectKind.spherize, {'sphereRadius': 12.5});
      expect(sphere.about.away, 3);
      for (final (drawn, past) in const [
        (
          ui.Rect.fromLTRB(55, 40, 60, 42),
          ui.Rect.fromLTRB(52, 37, 63, 45),
        ),
        (
          ui.Rect.fromLTRB(20, 40, 47, 41),
          ui.Rect.fromLTRB(20, 37, 50, 44),
        ),
        (
          ui.Rect.fromLTRB(20, 40, 44, 41),
          ui.Rect.fromLTRB(20, 40, 44, 41),
        ),
        (
          ui.Rect.fromLTRB(50, 61, 51, 70),
          ui.Rect.fromLTRB(50, 61, 51, 70),
        ),
      ]) {
        expect(sphere.past(drawn), past, reason: '$drawn');
      }
      expect(sphere.about.beyond, 1);
      // Drawn in past five of its drop, some are read from past its rim.
      final drawnIn = moved(EffectKind.bulge, {'bulgeHeight': -4}).about;
      expect((drawnIn.beyond, drawnIn.away), (1, 24));
      expect(moved(EffectKind.bulge, {'bulgeHeight': -8}).about.beyond, 46);
    });

    /// What [law]'s table says at [step]: its two, [once] to the one.
    (double, double) said(MovedAbout law, int step, {int once = 1 << 24}) {
      final [first, second] = Int32List.sublistView(law.words, 18)
          .sublist(2 * step, 2 * step + 2);
      return (first / once, second / once);
    }

    test('reads no pixel farther from itself than it says', () {
      // The kernel's own sums over every step of the table, a pixel to the
      // right of the centre.
      double farthest(MovedEffect effect, double reach) {
        final law = effect.about;
        var most = 0.0;
        for (var step = 0; step <= 2048; step += 1) {
          final (far, turned) = said(law, step);
          final (x, y) = (far - 1, turned);
          most = math.max(most, math.sqrt(x * x + y * y) * reach * step / 2048);
        }
        return most;
      }

      for (final degrees in [5.0, -45.0, 90.0, 200.0, 3600.0]) {
        final twirl = moved(EffectKind.twirl, {'twirlAngle': degrees});
        final most = farthest(twirl, 30);
        expect(twirl.about.away, greaterThanOrEqualTo(most.ceil()));
        expect(twirl.about.away, lessThan(1.3 * most + 3), reason: '$degrees');
      }
      final sphere = moved(EffectKind.spherize, {'sphereRadius': 1000});
      expect(farthest(sphere, 1000), inInclusiveRange(111, 112));
      expect(sphere.about.away, 114);
      // Drawn in, a pixel is read from past the rim no farther than told.
      for (final height in [-3.0, -4.9, -5.2, -8.0]) {
        final MovedEffect(:about) = moved(
          EffectKind.bulge,
          {'bulgeHeight': height},
        );
        final most = [
          for (var step = 0; step <= 2048; step += 1)
            said(about, step).$1 * 50 * step / 2048,
        ].reduce(math.max);
        expect(about.beyond + 50, greaterThanOrEqualTo(most), reason: '$height');
      }
      final bulge = moved(EffectKind.bulge, {'bulgeHeight': -3});
      expect(bulge.about.away - farthest(bulge, 50), inInclusiveRange(1, 2));
    });

    test('is told what its kernel counts by', () {
      final law = moved(EffectKind.bulge, {'bulgeDown': 20}).about;
      expect(law.words, hasLength(18 + 2 * 2049));
      expect(law.words.take(18), [
        // From the middle of the first pixel.
        59 * 1024 + 512,
        44 * 1024 + 512,
        (2048 * 65536 / 50).round(),
        (2048 * 65536 / 20).round(),
        10,
        25,
        110,
        65,
        1,
        7,
        ...List.filled(8, 0),
      ]);
      (double, double) times(MovedAbout law, int step) => said(law, step);

      // A drop's middle shows half of what lies round it.
      expect(times(law, 0).$1, 0.5);
      expect(times(law, 2048), (1, 0));

      // A quarter turn clockwise is read from a quarter the other way.
      final twirl = moved(EffectKind.twirl, {'twirlAngle': 90}).about;
      expect(times(twirl, 0), (0, -1));
      expect(times(twirl, 2048), (1, 0));

      // Let go of from half of the way out on: nothing till there.
      final let = moved(EffectKind.bulge, {'taperRadius': 25}).about;
      final whole = moved(EffectKind.bulge, const {}).about;
      expect(times(let, 1000), times(whole, 1000));
      expect(times(let, 1030).$1, greaterThan(times(whole, 1030).$1));
      final (halfway, all) = (times(let, 1536).$1, times(whole, 1536).$1);
      expect((1 - halfway) / (1 - all), closeTo(0.5, 1e-6));
      // A quarter of the way let go, 27 of 32 are left.
      final (quarter, there) = (times(let, 1280).$1, times(whole, 1280).$1);
      expect((1 - quarter) / (1 - there), closeTo(27 / 32, 1e-6));
    });

    test('a bulge pinned to its edges is let go of over as far as it is wide, '
        'and half the paper at the most', () {
      List<int> pinned(double down) => moved(EffectKind.bulge, {
        'pinAllEdges': 1,
        'bulgeWidth': 30,
        'bulgeDown': down,
      }).about.words.sublist(10, 18);
      List<int> over(double across, double down) => [
        16 | 32 | 64 | 128,
        0,
        9 * 1024 + 512,
        19 * 1024 + 512,
        109 * 1024 + 512,
        69 * 1024 + 512,
        (16777216 / across).round(),
        (16777216 / down).round(),
      ];
      expect(pinned(20), over(30, 20));
      expect(pinned(40), over(30, 25));
    });

    test('a ripple pushes down to the right, or outward', () {
      const lanes = {'rippleRadius': 40.0, 'rippleWidth': 10.0};
      final both = moved(EffectKind.ripple, lanes).about;
      final outward = moved(EffectKind.ripple, {
        ...lanes,
        'rippleConversion': 1,
        'ripplePhase': 180,
      }).about;
      expect((both.words[10], outward.words[10]), (2, 4));
      // 40 percent of the longer side.
      expect(both.moves, (20, 5, 100, 85));
      expect(both.away, 11);
      expect(both.strays, (11, 11));
      expect(both.beyond, 11);
      (double, double) pushed(MovedAbout law, int step) =>
          said(law, step, once: 1 << 14);
      // A crest at the centre half as high as told, a trough half a turn on,
      // and nothing at the rim.
      const aslant = 10 * math.sqrt1_2;
      expect(pushed(both, 0).$1, closeTo(aslant, 1e-4));
      expect(pushed(both, 0).$2, pushed(both, 0).$1);
      expect(pushed(outward, 0), (-10, 0));
      expect(pushed(both, 2048), (0, 0));
      // Half its width out a trough, and all of it a crest: an eighth and a
      // quarter of the way, of which 0.6709 and 0.4447 are left.
      expect(pushed(both, 256).$1, closeTo(-0.6709 * aslant, 1e-3));
      expect(pushed(both, 512).$1, closeTo(0.4447 * aslant, 1e-3));
    });

    test('a wave goes along its line from the paper\'s corner, and pushes to '
        'the side', () {
      const lanes = {'waveHeight': 20.0, 'waveWidth': 60.0};
      final law = moved(EffectKind.waveWarp, lanes).about;
      expect(law.words.take(18), [
        // Half a pixel before the corner: a pixel is where its middle is.
        9 * 1024 + 512,
        19 * 1024 + 512,
        (2048 * 65536 / 60).round(),
        0,
        ...[-524288, -524288, 524288, 524288].map((at) => at.toUnsigned(32)),
        0,
        11,
        1 | 2,
        ...List.filled(7, 0),
      ]);
      (double, double) pushed(MovedAbout law, int step) =>
          said(law, step, once: 1 << 14);
      // Clockwise of up a quarter, it goes to the right: up at its crest, as
      // far as down in its trough.
      expect(pushed(law, 512), (0, -10));
      expect(pushed(law, 1536), (0, 10));
      // Up, to the left; a half turn on already; a dab's own ways past.
      final up = moved(EffectKind.waveWarp, {
        ...lanes,
        'waveDirection': 0,
        'wavePhase': -180,
      }).about;
      expect(pushed(up, 512), (-10, 0));
      expect(up.words[2], 0);
      expect(up.words[3].toSigned(32), -(2048 * 65536 / 60).round());
      expect(up.words[11], 1024 * 65536);
      // To the sides of its way alone, and a pixel past them.
      for (final (direction, across, down) in [
        (90.0, 1, 11),
        (0.0, 11, 1),
        (30.0, 10, 6),
      ]) {
        final wave = moved(EffectKind.waveWarp, {
          ...lanes,
          'waveDirection': direction,
        });
        expect((wave.about.away, wave.about.strays), (11, (across, down)));
        const dab = ui.Rect.fromLTRB(5, 5, 6, 6);
        final spread = ui.Rect.fromLTRB(
          5.0 - across,
          5.0 - down,
          6.0 + across,
          6.0 + down,
        );
        expect(wave.past(dab), spread);
        expect(wave.takes(dab), spread);
      }
    });

    test('what does not move is read from where it lies', () {
      final sphere = moved(EffectKind.spherize, {'sphereRadius': 1000});
      const off = ui.Rect.fromLTRB(5000, 5000, 5010, 5010);
      expect(sphere.past(off), off);
      expect(sphere.takes(off), off);
    });

    test('a chain is asked from its last draw back to its first', () {
      CompositeEffectPlan plan(List<ResolvedLayerEffect> effects) =>
          resolveCompositeEffectPlan(effects, paper: paper);
      final sphere = fx(EffectKind.spherize, {'sphereRadius': 12.5});
      final blur = fx(EffectKind.blur, {'blurriness': 6});
      final [ball, blurred] = [sphere, blur].map((at) => plan([at])).toList();
      // Beside the ball, 48 to 73: the blur alone reads into it.
      const shows = ui.Rect.fromLTRB(76, 40, 80, 42);
      expect(ball.takes(shows), shows);
      final asked = plan([sphere, blur]).takes(shows);
      expect(asked, ball.takes(blurred.takes(shows)));
      expect(asked, isNot(blurred.takes(ball.takes(shows))));
      expect(plan([blur, sphere]).takes(shows), blurred.takes(shows));
    });

    test('a wave is held still where its menu says', () {
      List<int> pinned(int to) => moved(EffectKind.waveWarp, {
        'wavePinning': to.toDouble(),
      }).about.words.sublist(10, 18);
      const line = 1 | 2;
      // Whole a wave from there, 40 pixels, and half the paper's height.
      final (across, down) = ((16777216 / 40).round(), (16777216 / 25).round());
      final paperIn = [9728, 19968, 112128, 71168, across, down];
      expect(pinned(0), [line, 0, 0, 0, 0, 0, 0, 0]);
      expect(pinned(1), [line | 16 | 32 | 64 | 128, 0, ...paperIn]);
      expect(pinned(2), [line | 256, 0, 60928, 45568, 0, 0, down, down]);
      for (final (to, sides) in [
        (3, 16),
        (4, 32),
        (5, 64),
        (6, 128),
        (7, 32 | 128),
        (8, 16 | 64),
      ]) {
        expect(pinned(to), [line | sides, 0, ...paperIn], reason: '$to');
      }
    });

    test('a lens bends as wide as it sees, of the side it is told', () {
      final law = moved(EffectKind.opticsCompensation, {'fieldOfView': 60}).about;
      // A width of 100 for a third of a half turn: 95.5 pixels for a radian,
      // and a quarter turn off its middle 150.
      const off = 300 / math.pi;
      const most = 150;
      expect(law.words[10], 8);
      expect(law.words[2], closeTo(2048 * 65536 / most, 2));
      // All of the widest pasteboard, a pixel at its sight's end read from
      // 7.9 times as far.
      expect(law.moves, (-90, -30, 210, 120));
      expect(law.away, closeTo(6.9 * most + 1, 1.01));
      expect(said(law, 0), (1, 0));
      // Half of a quarter turn, whose tangent is one.
      expect(said(law, 1024).$1, closeTo(4 / math.pi, 1e-6));
      expect(said(law, 2048).$1, closeTo(7.9, 1e-6));
      for (final (way, wide) in [(1, 50), (2, 111.80340)]) {
        final other = moved(EffectKind.opticsCompensation, {
          'fieldOfView': 60,
          'fovOrientation': way.toDouble(),
        }).about;
        expect(
          other.words[2],
          closeTo(2048 * 65536 / (wide * 1.5), 4),
          reason: '$way',
        );
      }
      // Made straight again as far as there is any picture: 167.7 pixels.
      final again = moved(EffectKind.opticsCompensation, {
        'fieldOfView': 60,
        'reverseLensDistortion': 1,
      }).about;
      const corner = 167.70510;
      expect(again.words[10], 0);
      expect(again.words[2], closeTo(2048 * 65536 / corner, 2));
      expect(
        said(again, 2048).$1,
        closeTo(math.atan(corner / off) / (corner / off), 1e-6),
      );
      // Its centre keyed far away, it bends what the engine still counts.
      final far = moved(
        EffectKind.opticsCompensation,
        {'fieldOfView': 60, 'reverseLensDistortion': 1},
        points: {'viewCenter': CanvasPoint(x: 1e7, y: -1e7)},
      ).about;
      expect(far.start, (-90 + 60000 - 0.5, 120 - 60000 - 0.5));
    });

    test('a turn of each wave goes from its beginning to itself', () {
      // A quarter, a half less a little and nine tenths of a turn on.
      const ways = {
        WaveShape.sine: (0.0, 1.0, 0.0, -0.5878),
        WaveShape.square: (1.0, 1.0, 1.0, -1.0),
        WaveShape.triangle: (0.0, 1.0, 0.0, -0.4),
        WaveShape.sawtooth: (0.0, 0.5, 1.0, -0.2),
        WaveShape.circle: (0.0, 1.0, 0.0, -0.8),
        WaveShape.semicircle: (-0.7321, 1.0, -0.7321, -0.9079),
        WaveShape.uncircle: (0.0, 1.0, 0.0, -0.0835),
      };
      for (final MapEntry(key: shape, value: (begun, first, half, last))
          in ways.entries) {
        for (final turns in [0, 1, -2]) {
          final at = [0.0, 0.25, 0.5 - 1e-9, 0.9].map((on) => on + turns);
          expect(
            at.map(shape.at),
            pairwiseCompare<double, double>(
              [begun, first, half, last],
              (want, got) => (want - got).abs() < 2e-3,
              'as',
            ),
            reason: '$shape $turns',
          );
        }
      }
      expect(ways.length + 2, WaveShape.values.length);
    });

    test('a turn of noise is as high as any wave, begins where it ends, and '
        'is thrown a step at a time or smooth', () {
      const noise = WaveShape.noise;
      const smooth = WaveShape.smoothNoise;
      for (final shape in [noise, smooth]) {
        final all = [for (var at = 0; at < 1024; at += 1) shape.at(at / 1024)];
        final highest = all.map((at) => at.abs()).reduce(math.max);
        expect(highest, inInclusiveRange(0.97, 1), reason: '$shape');
        // As much of it up as down, more or less.
        expect(all.reduce((sum, at) => sum + at) / 1024, closeTo(0, 0.15));
        expect(shape.at(1), shape.at(0));
        expect(shape.at(-0.25), shape.at(0.75));
      }
      // Eight of these to a step, and none of a step the next one's.
      for (var step = 0; step < 128; step += 1) {
        expect(noise.at((step * 8 + 7) / 1024), noise.at(step / 128));
        expect(noise.at((step + 1) / 128), isNot(noise.at(step / 128)));
      }
      // Nought at each of sixteen, and as steep before one as after it.
      for (var step = 0; step < 16; step += 1) {
        expect(smooth.at(step / 16), 0);
        const by = 1 / 65536;
        final (before, after) = (
          -smooth.at((step - by * 16) / 16) / by,
          smooth.at((step + by * 16) / 16) / by,
        );
        expect(before, closeTo(after, 0.1), reason: '$step');
      }
    });

    test('is none where it moves no pixel', () {
      for (final (kind, lanes) in [
        (EffectKind.twirl, const <String, double>{}),
        (EffectKind.twirl, const {'twirlRadius': 80.0}),
        (EffectKind.twirl, const {'twirlAngle': 90.0, 'twirlRadius': 0.0}),
        (EffectKind.spherize, const {'sphereRadius': 0.4}),
        (EffectKind.bulge, const {'bulgeHeight': 0.0}),
        (EffectKind.bulge, const {'bulgeWidth': 0.0}),
        (EffectKind.bulge, const {'bulgeDown': 0.0}),
        (EffectKind.ripple, const <String, double>{}),
        (EffectKind.ripple, const {'rippleRadius': 50.0, 'rippleHeight': 0.0}),
        (EffectKind.waveWarp, const {'waveHeight': 0.0}),
        (EffectKind.turbulentDisplace, const {'displaceAmount': 0.0}),
        (EffectKind.opticsCompensation, const <String, double>{}),
        (EffectKind.opticsCompensation, const {'reverseLensDistortion': 1.0}),
        (EffectKind.offset, const <String, double>{}),
        (EffectKind.cornerPin, const <String, double>{}),
        (EffectKind.magnify, const {'magnifyOpacity': 0.0}),
        (EffectKind.warp, const {'warpBend': 0.0}),
        (EffectKind.warp, const {'warpBend': 0.0, 'warpStyle': 13.0}),
        (EffectKind.meshWarp, const {'meshRows': 3.0}),
      ]) {
        final plan = resolveCompositeEffectPlan(
          [fx(kind, lanes)],
          paper: paper,
        );
        expect(plan.preSteps, isEmpty, reason: '$kind $lanes');
      }
    });

    test('is none where it lays the picture where it lies, whatever its '
        'points say', () {
      List<CompositeEffectStep> steps(
        EffectKind kind,
        Map<String, double> lanes,
        Map<String, (double, double)> points,
      ) => resolveCompositeEffectPlan([
        fx(
          kind,
          lanes,
          points: {
            for (final MapEntry(:key, value: (x, y)) in points.entries)
              key: CanvasPoint(x: x, y: y),
          },
        ),
      ], paper: paper).preSteps;
      // The paper's middle, and a whole paper off it.
      for (final at in [(50.0, 25.0), (150.0, -25.0)]) {
        expect(steps(EffectKind.offset, {}, {'shiftCenterTo': at}), isEmpty);
      }
      const off = {'shiftCenterTo': (51.0, 25.0)};
      expect(steps(EffectKind.offset, {}, off), hasLength(1));
      expect(steps(EffectKind.offset, {'offsetBlend': 100}, off), isEmpty);
      const corners = {
        'pinUpperLeft': (0.0, 0.0),
        'pinUpperRight': (100.0, 0.0),
        'pinLowerLeft': (0.0, 50.0),
        'pinLowerRight': (100.0, 50.0),
      };
      expect(steps(EffectKind.cornerPin, {}, corners), isEmpty);
      expect(
        steps(EffectKind.cornerPin, {}, {
          ...corners,
          'pinLowerRight': (100.0, 50.5),
        }),
        hasLength(1),
      );
      expect(steps(EffectKind.mirror, {}, {}), hasLength(1));
      // A lens of no opacity laid by none takes the picture away.
      expect(
        steps(EffectKind.magnify, {'magnifyOpacity': 0, 'magnifyBlend': 0}, {}),
        hasLength(1),
      );
    });

    test('a transform lays by its map, and is as clear as its opacity '
        'says — each alone where the other changes nothing', () {
      List<Type> kinds(Map<String, double> lanes, {CanvasPoint? position}) => [
        for (final painted in paintedEffectsOf([
          fx(
            EffectKind.transform,
            lanes,
            points: {
              'transformAnchor': CanvasPoint(x: 30, y: 10),
              'transformPosition': position ?? CanvasPoint(x: 30, y: 10),
            },
          ),
        ], paper: paper))
          painted.runtimeType,
      ];
      for (final lanes in const [
        <String, double>{},
        {'skewAxis': 40.0},
        {'transformRotation': -720.0},
        // One scale for both while it is on, whatever the other says.
        {'scaleWidth': 30.0},
      ]) {
        expect(kinds(lanes), isEmpty, reason: '$lanes');
      }
      expect(
        kinds(const {}, position: CanvasPoint(x: 30.5, y: 10)),
        [PaintedPlaced],
      );
      expect(kinds(const {'skew': 5}), [PaintedPlaced]);
      expect(
        kinds(const {'scaleWidth': 30, 'uniformScale': 0}),
        [PaintedPlaced],
      );
      expect(kinds(const {'scaleHeight': 50}), [PaintedPlaced]);
      expect(kinds(const {'transformOpacity': 50}), [PaintedColour]);
      expect(
        kinds(const {'transformRotation': 10, 'transformOpacity': 50}),
        [PaintedPlaced, PaintedColour],
      );
    });

    test('a pin is one map, or laid by its rows where none lays it', () {
      PlaceLaw pinned((double, double) lowerLeft, (double, double) lowerRight) {
        CanvasPoint at((double, double) point) =>
            CanvasPoint(x: point.$1, y: point.$2);
        return moved(
          EffectKind.cornerPin,
          const {},
          points: {
            'pinLowerLeft': at(lowerLeft),
            'pinLowerRight': at(lowerRight),
          },
        ).law;
      }

      expect(pinned((10, 40), (90, 60)), isA<PlacedPicture>());
      final crossed = pinned((90, 60), (10, 40));
      expect(crossed, isA<PictureByRows>());
      // Round from the upper left: its left side goes to the lower left.
      expect(
        (crossed as PictureByRows).lays,
        const ui.Rect.fromLTRB(10, 20, 110, 80),
      );
      expect(pinned((50, 0), (50, 0)), isA<PictureByRows>());
    });

    test('a lens takes its size, and its feather too, as many times as large '
        'as it shows the picture, where it is linked', () {
      List<int> lens(double link) => moved(EffectKind.magnify, {
        'magnification': 300,
        'magnifySize': 10,
        'magnifyFeather': 4,
        'magnifyLink': link,
      }).law.words;
      // How far out it is all there, 1024 to the pixel: its feather, a third
      // of that and half a pixel within its size.
      for (final (link, far) in const [
        (0.0, 10 - 4 - 4 / 3 - 0.5),
        (1.0, 30 - 4 - 4 / 3 - 0.5),
        (2.0, 30 - 12 - 4 - 0.5),
      ]) {
        expect(lens(link)[13] / 1024, closeTo(far, 0.001), reason: '$link');
      }
    });

    test('an offset is laid over what was there by what its blend leaves, '
        'and by the opacity every effect has', () {
      final off = {'shiftCenterTo': CanvasPoint(x: 80, y: 45)};
      expect(moved(EffectKind.offset, const {}, points: off).share, 1);
      expect(
        moved(EffectKind.offset, const {
          'offsetBlend': 25,
          'effectOpacity': 50,
        }, points: off).share,
        0.375,
      );
    });

    test('is refused where a route has no paper for it', () {
      for (final (kind, lanes) in [
        (EffectKind.twirl, const {'twirlAngle': 90.0}),
        (EffectKind.ripple, const {'rippleRadius': 50.0}),
        (EffectKind.waveWarp, const <String, double>{}),
        (EffectKind.turbulentDisplace, const <String, double>{}),
        (EffectKind.warp, const <String, double>{}),
      ]) {
        expect(
          () => paintedEffectsOf([fx(kind, lanes)]),
          throwsAssertionError,
          reason: '$kind',
        );
      }
    });
  });

  test('a lens runs apart, as a plug-in does: over as far past the board as '
      'it draws, whatever else its chain does', () {
    const board = ui.Rect.fromLTWH(-100, -50, 300, 150);
    CompositeEffectPlan plan(List<ResolvedLayerEffect> effects) =>
        resolveCompositeEffectPlan(
          effects,
          paper: const ui.Rect.fromLTWH(0, 0, 100, 50),
        );
    final lens = fx(EffectKind.cameraLensBlur, const {'blurRadius': 5});
    final blur = fx(EffectKind.blur, const {'blurriness': 90});
    final alone = plan([lens]);
    expect(alone.runsApart, isTrue);
    expect(alone.apartPast(board), alone.past(board));
    expect(alone.past(board), isNot(board), reason: 'premise');
    expect(plan([lens, blur]).apartPast(board), alone.past(board));
    final blurred = plan([blur]);
    expect(blurred.runsApart, isFalse);
    expect(blurred.apartPast(board), board);
  });

  test('a chain that may draw where nothing is drawn is made wherever it '
      'shows, however little it is handed', () {
    const paper = ui.Rect.fromLTWH(0, 0, 100, 50);
    const board = ui.Rect.fromLTWH(-100, -50, 300, 150);
    const dab = ui.Rect.fromLTWH(40, 20, 5, 5);
    ui.Rect made(
      ResolvedLayerEffect effect, {
      ui.Rect stands = board,
      ui.Rect shows = board,
    }) => resolveCompositeEffectPlan([
      effect,
    ], paper: paper).runsOver(dab, stands: stands, shows: shows);
    final lens = fx(EffectKind.cameraLensBlur, const {'blurRadius': 5});
    expect(made(lens), board);
    // What is clear, all over the paper, of a picture that stands for less.
    final inverted = fx(EffectKind.invert, const {'invertChannel': 14});
    expect(made(inverted, stands: dab), paper);
    final blur = fx(EffectKind.blur, const {'blurriness': 6});
    final blurred = made(blur);
    expect(blurred, isNot(dab));
    expect(blurred.expandToInclude(paper), paper, reason: 'round the dab');
    expect(made(blur, shows: dab.shift(const ui.Offset(60, 0))), ui.Rect.zero);
  });

  group('A chain runs no wider than its ink goes on the way:', () {
    const paper = ui.Rect.fromLTWH(0, 0, 1000, 1000);
    const everywhere = ui.Rect.fromLTRB(-30000, -30000, 30000, 30000);
    CompositeEffectPlan plan(List<ResolvedLayerEffect> effects) =>
        resolveCompositeEffectPlan(effects, paper: paper);

    /// How far past the paper, all inked, [effects] run.
    double runs(List<ResolvedLayerEffect> effects) =>
        plan(effects)
            .runsOver(paper, stands: paper, shows: everywhere)
            .right -
        paper.right;
    ResolvedLayerEffect choked(Map<String, double> lanes) => fx(
      EffectKind.matteChoker,
      {'geometricSoftness1': 30, 'choke1': 0, ...lanes},
    );

    test('🎯a hundred rounds of a Matte Choker that leaves an edge where it '
        'was, by that edge — and a change is still told as far as all of them '
        'read', () {
      final once = runs([choked(const {})]);
      expect(once, inInclusiveRange(30, 33));
      final often = plan([choked(const {'iterations': 100})]);
      expect(runs([choked(const {'iterations': 100})]), lessThan(500));
      expect(often.past(paper).right - paper.right, 3000);
    });

    test('what shrinks is run no wider, and what grows by all it grows', () {
      expect(
        runs([choked(const {'choke1': 20, 'iterations': 20})]),
        lessThan(120),
      );
      expect(
        runs([choked(const {'choke1': -20, 'iterations': 20})]),
        inInclusiveRange(420, 520),
      );
    });

    test('🎯a hundred rounds that draw in more than they let go, by no more '
        'than one does', () {
      const rounds = {
        'geometricSoftness1': 37.0,
        'choke1': 40.0,
        'geometricSoftness2': 37.0,
        'choke2': -20.0,
      };
      final once = runs([choked(rounds)]);
      expect(once, inInclusiveRange(1, 40));
      expect(runs([choked(const {...rounds, 'iterations': 100})]), once);
    });

    test('what an edge drawn in by a part of a pixel leaves of that pixel is '
        'ink yet', () {
      final [disc] = RoundLaw.spread(-1.5);
      const ink = ui.Rect.fromLTRB(-40, -40, 0, 0);
      expect(
        PaintedRound(disc).inkOf(const InkFade.within(ink))!.any,
        const ui.Rect.fromLTRB(-39, -39, -1, -1),
      );
    });

    test('and of what comes after, no less than what it is laid with', () {
      final wide = fx(EffectKind.blur, const {'blurriness': 90});
      final cut = fx(EffectKind.levels, const {'alphaInputBlack': 200});
      ui.Rect ink(List<ResolvedLayerEffect> effects) =>
          plan(effects).inkPast(paper, stands: everywhere);
      expect(ink([wide]).right, 1090);
      expect(ink([wide, cut]).right, lessThan(1010), reason: 'cut back');
      final half = fx(EffectKind.levels, const {
        'alphaInputBlack': 200,
        'effectOpacity': 50,
      });
      expect(ink([wide, half]).right, 1090, reason: 'half of it uncut');
      expect(ink([wide, wide]).right, 1180, reason: 'as far as they reach');
      expect(
        plan([wide]).inkPast(ui.Rect.zero, stands: everywhere),
        ui.Rect.zero,
      );
    });
  });

  test('a Mosaic is a step that takes a change to all its blocks touch, on '
      'past the paper as they go', () {
    CompositeEffectPlan blocks(ui.Rect paper) => resolveCompositeEffectPlan([
      fx(EffectKind.mosaic, {'horizontalBlocks': 7, 'verticalBlocks': 4}),
    ], paper: paper);
    const paper = ui.Rect.fromLTWH(10, 20, 100, 50);
    final lead = blocks(paper).preSteps.single.lead! as MosaicEffect;
    expect((lead.across, lead.down, lead.sharp), (7, 4, false));
    // 14.28 across and 12.5 down: the second and the third, and the first.
    expect(
      blocks(paper).past(const ui.Rect.fromLTRB(30, 21, 40, 22.5)),
      const ui.Rect.fromLTRB(24, 20, 53, 33),
    );
    // A block that begins where a pixel does takes in none before it.
    expect(
      blocks(paper).past(const ui.Rect.fromLTRB(110, 45, 111, 46)),
      const ui.Rect.fromLTRB(110, 45, 125, 58),
    );
    expect(
      blocks(paper).past(const ui.Rect.fromLTRB(-5, 10, -4, 11)),
      const ui.Rect.fromLTRB(-19, 7, 10, 20),
    );
    expect(blocks(paper).past(ui.Rect.zero), ui.Rect.zero);
  });

  test('a Median is a step that takes a change as far as its square reaches '
      '— none, of one pixel alone', () {
    const paper = ui.Rect.fromLTWH(10, 20, 100, 50);
    CompositeEffectPlan middle(Map<String, double> lanes) =>
        resolveCompositeEffectPlan([
          fx(EffectKind.median, lanes),
        ], paper: paper);
    final plan = middle({'medianRadius': 6.6, 'operateOnAlpha': 1});
    final lead = plan.preSteps.single.lead! as MedianEffect;
    expect((lead.reach, lead.onAlpha, lead.paper), (7, true, paper));
    expect(
      plan.past(const ui.Rect.fromLTRB(30, 21, 40, 22)),
      const ui.Rect.fromLTRB(23, 14, 47, 29),
    );
    expect(plan.past(ui.Rect.zero), ui.Rect.zero);
    expect(middle({'medianRadius': 0.4}).preSteps, isEmpty);
    final kept = middle({'medianRadius': 1}).preSteps.single.lead!;
    expect((kept as MedianEffect).onAlpha, isFalse);
    expect(
      EffectKind.median.parameters.first.maximum,
      255,
      reason: 'as far as the engine counts (median.rs, FARTHEST)',
    );
  });

  group('What another row tells', () {
    const paper = ui.Rect.fromLTRB(10.4, 20, 110, 70.5);
    // The paper on whole pixels, as every step on it has it.
    const sides = [10, 20, 110, 71];
    ResolvedLayerEffect told(EffectKind kind, Map<String, double> lanes) => fx(
      kind,
      lanes,
      layers: {
        kind.parameters
            .firstWhere((each) => each.unit == EffectParameterUnit.layer)
            .id: const LayerId('m'),
      },
    );
    CompositeEffectPlan by(EffectKind kind, Map<String, double> lanes) =>
        resolveCompositeEffectPlan([told(kind, lanes)], paper: paper);
    ToldEffect leadOf(CompositeEffectPlan plan) =>
        plan.preSteps.single.lead! as ToldEffect;

    /// [most] pixels as the engine takes them (displaced.wgsl).
    int engine(double most) => (most * 4294967296 / 65535).round();

    test('displaces a pixel by the numbers its menus name, as far as the '
        'most, and tells a change as far on', () {
      final plan = by(EffectKind.displacementMap, {
        'displacedAcrossBy': 3,
        'mostAcross': 7.5,
        'displacedDownBy': 7,
        'mostDown': -2,
      });
      final lead = leadOf(plan);
      expect(effectReadsRow(lead.effect), const LayerId('m'));
      expect(lead.law.words, [
        ...sides,
        ChannelSource.alpha.index,
        engine(7.5),
        ChannelSource.saturation.index,
        engine(-2),
        0,
        9,
        3,
      ]);
      expect(
        plan.past(const ui.Rect.fromLTRB(30, 30, 31, 31)),
        const ui.Rect.fromLTRB(21, 27, 40, 34),
      );
      expect(plan.past(ui.Rect.zero), ui.Rect.zero);
      expect(plan.clearShown, isNull);
    });

    test('wrapped, may bring any of it to any of the paper', () {
      final plan = by(EffectKind.displacementMap, {'wrapPixelsAround': 1});
      expect(leadOf(plan).law.words[8], 1);
      final whole = ui.Rect.fromLTRB(
        sides[0] + 0.0,
        sides[1] + 0.0,
        sides[2] + 0.0,
        sides[3] + 0.0,
      );
      expect(
        plan.past(const ui.Rect.fromLTRB(30, 30, 31, 31)),
        whole,
      );
    });

    test('displaces none by a half or by none, nor by no pixels — and all '
        'as far by all there is', () {
      for (final lanes in const [
        {'displacedAcrossBy': 9.0, 'displacedDownBy': 10.0},
        {'displacedAcrossBy': 10.0, 'mostDown': 0.0},
        {'mostAcross': 0.0, 'mostDown': 0.0},
      ]) {
        expect(
          by(EffectKind.displacementMap, lanes).preSteps,
          isEmpty,
          reason: '$lanes',
        );
      }
      final one = leadOf(
        by(EffectKind.displacementMap, {'displacedAcrossBy': 9}),
      );
      expect(one.law.words.sublist(4), [
        ChannelSource.fullOff.index,
        0,
        ChannelSource.green.index,
        engine(5),
        0,
        1,
        6,
      ]);
      final all = leadOf(
        by(EffectKind.displacementMap, {'displacedAcrossBy': 8}),
      );
      expect(all.law.words.sublist(4, 6), [
        ChannelSource.fullOn.index,
        engine(5),
      ]);
    });

    test('mattes by the number its menu names — what is clear on the paper '
        'shown where that stands for its alpha', () {
      final cut = by(EffectKind.setMatte, {'mattedBy': 4});
      expect(leadOf(cut).law.words, [
        ...sides,
        ChannelSource.luminance.index,
        1,
        0,
        0,
        65535,
        1,
        0,
      ]);
      expect(cut.clearShown, isNull);
      final stands = by(EffectKind.setMatte, {
        'mattedBy': 8,
        'invertMatte': 1,
        'matteCutsTheOriginal': 0,
        'premultiplyMatte': 0,
      });
      expect(leadOf(stands).law.words.sublist(4), [
        ChannelSource.fullOn.index,
        0,
        1,
        0,
        65535,
        0,
        0,
      ]);
      expect(stands.clearShown, paper);
      expect(
        cut.past(const ui.Rect.fromLTRB(30, 30, 31, 31)),
        const ui.Rect.fromLTRB(30, 30, 31, 31),
      );
    });

    test('wipes by how bright it is, from where that is dark: a level of a '
        'byte soft at the least', () {
      List<int> words(double completion, double softness) => leadOf(
        by(EffectKind.gradientWipe, {
          'wipeCompletion': completion,
          'wipeSoftness': softness,
        }),
      ).law.words.sublist(4);
      expect(ChannelSource.luminance.index, 4);
      expect(words(100, 0), [4, 1, 0, 65535, 257, 1, 1]);
      expect(words(50, 0), [4, 1, 0, 32639, 257, 1, 1]);
      expect(words(50, 100), [4, 1, 0, 0, 65535, 1, 1]);
      expect(words(25, 40), [4, 1, 0, 16384 + 6554 - 26214 - 1, 26214, 1, 1]);
      expect(
        leadOf(
          by(EffectKind.gradientWipe, {
            'wipeCompletion': 1,
            'invertGradient': 1,
          }),
        ).law.words.sublist(4, 7),
        [4, 1, 1],
      );
      expect(by(EffectKind.gradientWipe, const {}).preSteps, isEmpty);
    });

    test('lights by which way the light goes: as it is added, from the upper '
        'left', () {
      List<int> words(double light, double contrast) => leadOf(
        by(EffectKind.texturize, {
          'lightDirection': light,
          'textureContrast': contrast,
        }),
      ).law.words.sublist(4, 7);
      final law = leadOf(by(EffectKind.texturize, const {})).law.words;
      // Three pixels high: three eighths of 2^41, over 65535.
      expect(law.take(7), [...sides, -11585, -11585, 12583104]);
      expect(law.skip(7), LightTable.srgb.words);
      expect(words(0, 2), [0, 16384, 25166208]);
      expect(words(90, 0.3), [-16384, 0, 3774931]);
      expect(words(200, 1), [5604, -15396, 12583104]);
      expect(
        by(EffectKind.texturize, {'textureContrast': 0}).preSteps,
        isEmpty,
      );
    });

    test('lights by the eight pixels round it', () {
      expect(
        by(
          EffectKind.texturize,
          const {},
        ).past(const ui.Rect.fromLTRB(30, 30, 31, 31)),
        const ui.Rect.fromLTRB(29, 29, 32, 32),
      );
    });

    test('blurs where it is white as a Gaussian Blur of its Maximum Blur '
        'does, told as far as it is read; and none by none of it', () {
      ({List<int> words, double reach}) blur(
        double most, [
        double inverts = 0,
      ]) {
        final plan = by(EffectKind.compoundBlur, {
          'maximumBlur': most,
          'invertBlur': inverts,
        });
        final past = plan.past(const ui.Rect.fromLTRB(500, 500, 501, 501));
        return (words: leadOf(plan).law.words, reach: 500 - past.left);
      }

      // A third of it is its sigma, in 65536ths.
      expect(blur(20).words, [...sides, 436907, 0, 53]);
      expect(blur(7.5, 1).words.sublist(4), [163840, 1, 21]);
      expect(
        [for (final most in [0.5, 1.0, 20.0, 4000.0]) blur(most).reach],
        [5, 6, 53, 10445],
      );
      for (final most in [0.0, 0.00002]) {
        expect(
          by(EffectKind.compoundBlur, {'maximumBlur': most}).preSteps,
          isEmpty,
        );
      }
    });
  });

  group('A pattern', () {
    const paper = CanvasSize(width: 256, height: 256);
    const onPaper = ui.Rect.fromLTWH(0, 0, 256, 256);
    const kinds = [
      EffectKind.checkerboard,
      EffectKind.grid,
      EffectKind.circle,
      EffectKind.vignette,
      EffectKind.fourColorGradient,
      EffectKind.fractalNoise,
      EffectKind.cellPattern,
      EffectKind.focusLines,
      EffectKind.speedLines,
    ];

    test('of no opacity over the picture is no paint, and by itself leaves '
        'nothing', () {
      for (final kind in kinds) {
        ResolvedLayerEffect none(double blend) =>
            fx(kind, {'patternOpacity': 0, 'patternBlend': blend});
        expect(paintedEffectsOf([none(1)]), isEmpty, reason: kind.label);
        expect(paintedEffectsOf([none(0)]), hasLength(1), reason: kind.label);
      }
    });

    test('of one colour draws where nothing is, and four colours, clouds and '
        'cells only where something is', () {
      const ink = ui.Rect.fromLTWH(3, 4, 5, 6);
      const stands = ui.Rect.fromLTWH(0, 0, 64, 48);
      for (final kind in kinds) {
        ui.Rect? past(EffectOperation blend) => planOf([
          fx(kind, {'patternBlend': blend.index.toDouble()}),
        ]).inkPast(ink, stands: stands);
        final byItsColour = switch (kind) {
          EffectKind.fourColorGradient ||
          EffectKind.fractalNoise ||
          EffectKind.cellPattern => false,
          _ => true,
        };
        for (final blend in EffectOperation.values) {
          // By any blend but Normal a pattern changes what is there alone.
          final anywhere =
              byItsColour &&
              (blend == EffectOperation.none ||
                  blend == EffectOperation.normal);
          expect(
            past(blend),
            anywhere ? stands : ink,
            reason: '${kind.label} by $blend',
          );
        }
      }
    });

    List<int> wordsOf(
      EffectKind kind,
      Map<String, double> lanes, [
      Map<String, CanvasPoint> points = const {},
    ]) => PaintedPattern(fx(kind, lanes, points: points))
        .on(onPaper)
        .words(blend: 0, colour: 0, share: 0, paper: const [0, 0, 256, 256]);

    test('is as large by a corner before its anchor as by one past it', () {
      final sizes = [
        for (final (x, y) in const [(140.0, 150.0), (60.0, 150.0), (60.0, 50.0)])
          wordsOf(
            EffectKind.grid,
            const {'patternSizeFrom': 0},
            {
              'patternAnchor': CanvasPoint(x: 100, y: 100),
              'patternCorner': CanvasPoint(x: x, y: y),
            },
          ),
      ];
      expect(sizes[0].sublist(10, 12), [40 * 1024, 50 * 1024]);
      expect(sizes[1], sizes[0]);
      expect(sizes[2], sizes[0]);
    });

    test('🔬a circle\'s thickness and feathers are pixels, or shares of its '
        'radius, and its edge\'s radius may be the outer', () {
      const pixels = {
        'circleEdge': 2.0,
        'circleRadius': 80.0,
        'circleThickness': 20.0,
        'circleFeatherOuter': 8.0,
        'circleFeatherInner': 4.0,
      };
      expect(
        wordsOf(EffectKind.circle, {
          ...pixels,
          'circleEdge': 3,
          'circleThickness': 25,
        }),
        wordsOf(EffectKind.circle, pixels),
      );
      expect(
        wordsOf(EffectKind.circle, {
          ...pixels,
          'circleEdge': 4,
          'circleThickness': 25,
          'circleFeatherOuter': 10,
          'circleFeatherInner': 5,
        }),
        wordsOf(EffectKind.circle, pixels),
      );
      List<int> between(double one, double other) => wordsOf(
        EffectKind.circle,
        {'circleEdge': 1, 'circleRadius': one, 'circleEdgeRadius': other},
      );
      expect(between(40, 75), between(75, 40));
      expect(
        PaintedPattern(
          fx(EffectKind.circle, const {'circleFeatherInner': 20}),
        ).on(onPaper).takenAt(128, 128),
        65535,
        reason: 'a disc of no hole has none to soften',
      );
    });

    test('a vignette is as large as its paper: half the colour in the middle '
        'of each side, more in the corners and none in the middle', () {
      final painted = PaintedPattern(fx(EffectKind.vignette, const {}));
      expect(painted.colour, 0);
      expect(painted.laying.over, LayerBlendMode.multiply);
      for (final (wide, high) in const [(320, 180), (90, 200)]) {
        final on = painted.on(
          ui.Rect.fromLTWH(0, 0, wide.toDouble(), high.toDouble()),
        );
        final (across, down) = (wide ~/ 2, high ~/ 2);
        // A soft circle's half lies a little within its edge.
        for (final side in [(0, down), (across, 0)]) {
          expect(
            on.takenAt(side.$1, side.$2) / 65535,
            inInclusiveRange(0.5, 0.62),
            reason: '$wide by $high at $side',
          );
        }
        expect(on.takenAt(0, 0) / 65535, greaterThan(0.87));
        expect(on.takenAt(across, down) / 65535, lessThan(0.02));
      }
    });

    test('🚨the eyedropper reads nothing of one past its paper, nor of one '
        'laid by a blend but Normal over nothing', () {
      WidePixel read(double blend, {required int x, int alpha = 0}) {
        final (:red, :green, :blue, alpha: out) = pixelThroughChain(
          [
            fx(EffectKind.circle, {'patternBlend': blend, 'circleInverted': 1}),
          ],
          red: 10,
          green: 20,
          blue: 30,
          alpha: alpha,
          on: (paper: paper, x: x, y: 128),
        );
        return (
          red: red.round(),
          green: green.round(),
          blue: blue.round(),
          alpha: out,
        );
      }

      const was = (red: 10, green: 20, blue: 30, alpha: 200);
      expect(read(1, x: -5, alpha: 200), was);
      expect(read(1, x: 256, alpha: 200), was);
      expect(read(0, x: -5, alpha: 200).alpha, 0);
      expect(read(0, x: 2, alpha: 200).alpha, 255);
      expect(read(1, x: 128).alpha, 0, reason: 'clear, where none is laid');
      final multiply = EffectOperation.multiply.index.toDouble();
      expect(read(multiply, x: 2).alpha, 0, reason: 'nothing to multiply');
      expect(read(multiply, x: 2, alpha: 200).alpha, 200);
      expect(read(multiply, x: 128, alpha: 200), was);
      expect(read(1, x: 2, alpha: 200).alpha, 255);
    });
  });

  test('an Arithmetic is three tables, and none where its numbers leave every '
      'value itself', () {
    List<PaintedEffect> laid(Map<String, double> lanes) =>
        paintedEffectsOf([fx(EffectKind.arithmetic, lanes)]);
    expect(laid(const {}), isEmpty, reason: 'as it is added');
    expect(laid(const {'arithmeticOperator': 3}), isEmpty, reason: '+ 0');
    expect(laid(const {'blueValue': 1}), [isA<PaintedTables>()]);
    // Multiplied by nothing, nothing is left.
    expect(
      laid(const {'arithmeticOperator': 11}),
      [isA<PaintedTables>()],
    );
  });

  test('a Channel Mixer is a colour laid on what shows, none as it is '
      'added', () {
    expect(paintedEffectsOf([fx(EffectKind.channelMixer, const {})]), isEmpty);
    expect(
      paintedEffectsOf([
        colour(brightness: 40),
        fx(EffectKind.channelMixer, const {'mixRedGreen': 50}),
      ]),
      [isA<PaintedColour>(), isA<PaintedColour>()],
    );
  });

  test('🗣️I-132-Q3: Blur Dimensions says which way the blurriness runs', () {
    (double, double) sigmasOf(int dimensions) => switch (paintedEffectsOf([
      blur(4, dimensions: dimensions),
    ]).single) {
      GaussianBlur(:final sigmaX, :final sigmaY) => (sigmaX, sigmaY),
      final other => throw StateError('$other'),
    };
    const sigma = 4 * blurSigmaPerRadius;
    expect(sigmasOf(0), (sigma, sigma), reason: 'Horizontal and Vertical');
    expect(sigmasOf(1), (sigma, 0.0), reason: 'Horizontal');
    expect(sigmasOf(2), (0.0, sigma), reason: 'Vertical');
    expect(
      planOf([blur(0, dimensions: 2)]).finalEffects,
      isEmpty,
      reason: 'no blurriness is no blur, whichever way it would run',
    );
  });
}

/// The law of a step that moves pixels about.
extension on MovedEffect {
  MovedAbout get about => law as MovedAbout;
}
