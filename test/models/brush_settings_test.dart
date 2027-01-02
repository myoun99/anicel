import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_flow_by_spacing.dart';
import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_texture_mode.dart';
import 'package:anicel/src/models/brush_tip_rotation_mode.dart';
import 'package:anicel/src/models/separable_blend_mode.dart';

void main() {
  group('BrushSettings', () {
    test('default values are stable', () {
      final brush = BrushSettings();

      expect(brush.color, 0xFF000000);
      expect(brush.size, 4.0);
      expect(brush.opacity, 1.0);
      expect(brush.flow, 1.0);
      expect(brush.hardness, 1.0);
      expect(brush.spacing, 0.1);
      expect(brush.sizePressureCurve, isNull);
      expect(brush.opacityPressureCurve, isNull);
      expect(brush.flowPressureCurve, isNull);
      expect(brush.hardnessPressureCurve, isNull);
      expect(brush.roundness, 1.0);
      expect(brush.angleDegrees, 0.0);
    });

    test('copyWith updates each field independently', () {
      final brush = BrushSettings();

      expect(brush.copyWith(color: 0xFFFFFFFF).color, 0xFFFFFFFF);
      expect(brush.copyWith(size: 8).size, 8);
      expect(brush.copyWith(opacity: 0.5).opacity, 0.5);
      expect(brush.copyWith(flow: 0.25).flow, 0.25);
      expect(brush.copyWith(hardness: 0.75).hardness, 0.75);
      expect(brush.copyWith(spacing: 0.2).spacing, 0.2);
      expect(
        brush
            .copyWith(sizePressureCurve: BrushPressureCurve.identity())
            .sizePressureCurve,
        BrushPressureCurve.identity(),
      );
      expect(
        brush
            .copyWith(opacityPressureCurve: BrushPressureCurve.identity())
            .opacityPressureCurve,
        BrushPressureCurve.identity(),
      );
      expect(brush.copyWith(roundness: 0.5).roundness, 0.5);
      expect(brush.copyWith(angleDegrees: 45).angleDegrees, 45.0);
      expect(brush, BrushSettings());
    });

    test('equality includes new fields', () {
      final brush = BrushSettings();

      expect(brush.copyWith(flow: 0.5), isNot(brush));
      expect(brush.copyWith(hardness: 0.5), isNot(brush));
      expect(brush.copyWith(spacing: 0.2), isNot(brush));
      expect(
        brush.copyWith(sizePressureCurve: BrushPressureCurve.identity()),
        isNot(brush),
      );
      expect(
        brush.copyWith(opacityPressureCurve: BrushPressureCurve.identity()),
        isNot(brush),
      );
      expect(brush.copyWith(roundness: 0.5), isNot(brush));
      expect(brush.copyWith(angleDegrees: 45), isNot(brush));
    });

    test('toJson includes new fields', () {
      final json = BrushSettings().toJson();

      expect(
        json.keys,
        containsAll(<String>[
          'color',
          'size',
          'opacity',
          'flow',
          'hardness',
          'spacing',
          'roundness',
          'angleDegrees',
        ]),
      );
    });

    test('fromJson round-trips new fields', () {
      final brush = BrushSettings(
        color: 0xFF123456,
        size: 12,
        opacity: 0.6,
        flow: 0.4,
        hardness: 0.8,
        spacing: 0.15,
        sizePressureCurve: BrushPressureCurve.linearFrom(0.3),
        opacityPressureCurve: BrushPressureCurve.identity(),
        roundness: 0.35,
        angleDegrees: 120,
      );

      expect(BrushSettings.fromJson(brush.toJson()), brush);
    });

    test('how a brush\'s flow goes by its spacing comes through the round '
        'trip and an edit, and one that evens it writes nothing (Q3)', () {
      for (final by in BrushFlowBySpacing.values) {
        final brush = BrushSettings(flowBySpacing: by);

        expect(BrushSettings.fromJson(brush.toJson()).flowBySpacing, by);
        expect(brush.copyWith(size: 30).flowBySpacing, by);
        expect(
          brush.shape.withMask(BrushMaskSlot.dual, null).flowBySpacing,
          by,
        );
        expect(brush == BrushSettings(), by == BrushFlowBySpacing.evened);
      }
      expect(
        BrushSettings().toJson().keys,
        isNot(anyOf(contains('adjustsFlowBySpacing'), contains('flowBySpacing'))),
      );
    });

    test('a brush kept by 1.0.1 is read as it was', () {
      BrushFlowBySpacing readFrom(Map<String, dynamic> kept) =>
          BrushSettings.fromJson({
            ...BrushSettings().toJson(),
            ...kept,
          }).flowBySpacing;

      expect(readFrom({}), BrushFlowBySpacing.evened);
      expect(
        readFrom({'adjustsFlowBySpacing': false}),
        BrushFlowBySpacing.whole,
      );
      expect(
        BrushSettings(
          flowBySpacing: BrushFlowBySpacing.whole,
        ).toJson()['adjustsFlowBySpacing'],
        isFalse,
      );
    });

    // Card an-imported-brushs-stamp-share-is-not-clip-studios.
    test('📏a flow scaled by its spacing is Clip Studio\'s', () {
      for (final (flow, spacing, roundness, stamp) in [
        (0.3, 0.04, 1.0, 9),
        (0.3, 0.05, 1.0, 11),
        (0.3, 0.08, 1.0, 18),
        (0.3, 0.10, 1.0, 23),
        (0.3, 0.12, 1.0, 27),
        (0.3, 0.30, 1.0, 69),
        (0.8, 0.04, 1.0, 24),
        (0.8, 0.12, 1.0, 73),
        (1.0, 0.04, 1.0, 30),
        // Half as thick: gaps of 2, 6 and 10 in a hundred of the size.
        (1.0, 0.02, 0.5, 30),
        (1.0, 0.06, 0.5, 92),
        (1.0, 0.10, 0.5, 153),
        // Past a third of the nib, whole.
        (0.3, 0.50, 1.0, 76.5),
      ]) {
        final brush = BrushShape(
          flow: flow,
          spacing: spacing,
          roundness: roundness,
          flowBySpacing: BrushFlowBySpacing.scaled,
        );
        expect(
          brush.stampFlowAt(100) * 255,
          closeTo(stamp, 1),
          reason: 'flow $flow, spacing $spacing, $roundness as thick',
        );
        for (final by in [
          BrushFlowBySpacing.evened,
          BrushFlowBySpacing.whole,
        ]) {
          expect(brush.copyWith(flowBySpacing: by).stampFlowAt(100), flow);
        }
      }
    });

    // 📏One stamp at 5 px and 10 % is 0.584 of one laid whole, near enough
    // three times the pixel its gap is held to; at 20 px, 0.3 of it.
    test('a stamp is thinned for the gap it is laid at', () {
      const brush = BrushShape(
        flow: 0.5,
        spacing: 0.1,
        leastGap: 1,
        flowBySpacing: BrushFlowBySpacing.scaled,
      );
      expect(brush.stampFlowAt(5), closeTo(0.3, 1e-9));
      expect(brush.stampFlowAt(20), closeTo(0.15, 1e-9));
      expect(brush.stampFlowAt(2), 0.5);
      expect(
        brush.copyWith(leastGap: 0).stampFlowAt(5),
        closeTo(0.15, 1e-9),
      );
      // Half as thick, half as far apart: as much of a stamp as a whole one's.
      expect(
        brush.copyWith(roundness: 0.5).stampFlowAt(5),
        closeTo(0.3, 1e-9),
      );
    });

    test('a brush keeps the least gap of its stamps through the round trip, '
        'and every other writes none', () {
      final held = BrushSettings(leastGap: 1);
      expect(BrushSettings.fromJson(held.toJson()).leastGap, 1);
      expect(held.shape, isNot(BrushSettings().shape));
      expect(BrushSettings().toJson().containsKey('leastGap'), isFalse);
      expect(held.copyWith(size: 3).leastGap, 1);
    });

    test('a brush that keeps its darkest dab keeps that through the round '
        'trip, its second tip\'s beside it, and every other writes nothing '
        'for either', () {
      final first = BrushSettings(keepsDarkestDab: true);
      final second = BrushSettings(dualKeepsDarkestDab: true);

      for (final (brush, one, other) in [
        (first, true, false),
        (second, false, true),
      ]) {
        for (final kept in [
          BrushSettings.fromJson(brush.toJson()),
          brush.copyWith(size: 30),
        ]) {
          expect(kept.keepsDarkestDab, one);
          expect(kept.dualKeepsDarkestDab, other);
        }
        final unmasked = brush.shape.withMask(BrushMaskSlot.texture, null);
        expect(unmasked.keepsDarkestDab, one);
        expect(unmasked.dualKeepsDarkestDab, other);
        expect(brush, isNot(BrushSettings()));
      }
      expect(first, isNot(second));
      expect(
        BrushSettings().toJson().keys,
        isNot(anyOf(contains('keepsDarkestDab'), contains('dualKeepsDarkestDab'))),
      );
    });

    test('the paper\'s height survives the round trip, and a multiplied '
        'paper writes nothing new (F-451)', () {
      final brush = BrushSettings(textureMode: BrushTextureMode.height);
      expect(BrushSettings.fromJson(brush.toJson()), brush);
      expect(BrushSettings().toJson().containsKey('textureMode'), isFalse);
    });

    test('the second tip\'s mode and its way along the path survive the '
        'round trip', () {
      // ⚠️The mode had no key until the second tip became a stroke: a
      // saved brush came back multiplying.
      final brush = BrushSettings(
        dualCompositeMode: SeparableBlendMode.colorBurn,
        dualSpacing: 0.35,
        dualRoundness: 0.45,
        dualAngleDegrees: 25,
        dualRotationMode: BrushTipRotationMode.direction,
        dualAngleJitter: 0.3,
        dualScatterRadiusRatio: 0.8,
        dualScatterCount: 4,
        dualScatterBothAxes: false,
      );
      final back = BrushSettings.fromJson(brush.toJson());
      expect(back, brush);
      expect(back.dualCompositeMode, SeparableBlendMode.colorBurn);
      expect(
        BrushSettings().toJson().containsKey('dualCompositeMode'),
        isFalse,
        reason: 'multiply, the default, writes nothing',
      );
      expect(() => BrushSettings(dualScatterCount: 0), throwsArgumentError);
      expect(() => BrushSettings(dualRoundness: 0), throwsArgumentError);
      expect(() => BrushSettings(dualSpacing: 0), throwsArgumentError);
      expect(() => BrushSettings(dualAngleJitter: 2), throwsArgumentError);
    });

    test('where a scatter throws survives the round trip, each tip\'s its '
        'own, and none writes nothing', () {
      final brush = BrushSettings(scatterBias: 0, dualScatterBias: -0.5);
      final json = brush.toJson();
      expect(BrushSettings.fromJson(json), brush);
      expect((json['scatterBias'], json['dualScatterBias']), (0, -0.5));
      expect(brush, isNot(BrushSettings()));
      expect(BrushSettings().toJson().keys, isNot(contains(contains('Bias'))));
      expect(
        () => BrushSettings(scatterBias: double.nan),
        throwsArgumentError,
      );
      expect(
        () => BrushSettings(dualScatterBias: double.infinity),
        throwsArgumentError,
      );
    });

    test('the tips a turn holds survive the round trip, one writes nothing, '
        'and none is refused (F-456-Q4)', () {
      final brush = BrushSettings(tipsPerTurn: 3);
      expect(BrushSettings.fromJson(brush.toJson()).tipsPerTurn, 3);
      expect(BrushSettings.fromJson(brush.toJson()), brush);
      expect(brush, isNot(BrushSettings()));
      expect(BrushSettings().toJson().containsKey('tipsPerTurn'), isFalse);
      expect(() => BrushSettings(tipsPerTurn: 0), throwsArgumentError);
    });

    test('🚨pressure on a target with no legacy key survives the round trip '
        '— the pencil pressing into the tooth (F-451)', () {
      final curve = BrushPressureCurve.linearFrom(0.5);
      final brush = BrushSettings(
        sizePressureCurve: curve,
        curves: {
          for (final target in [
            BrushPressureTarget.textureDensity,
            BrushPressureTarget.roundness,
            BrushPressureTarget.spacing,
          ])
            (target, BrushInputSource.pressure): curve,
        },
      );
      final json = brush.toJson();
      expect(BrushSettings.fromJson(json), brush);
      expect(
        (json['curves'] as Map).keys,
        unorderedEquals([
          'textureDensity.pressure',
          'roundness.pressure',
          'spacing.pressure',
        ]),
        reason: 'the four legacy keys are not written twice',
      );
    });

    test('fromJson supports legacy color/size/opacity JSON', () {
      final brush = BrushSettings.fromJson({
        'color': 0xFFFFFFFF,
        'size': 6,
        'opacity': 0.5,
      });

      expect(brush, BrushSettings(color: 0xFFFFFFFF, size: 6, opacity: 0.5));
      expect(brush.flow, 1.0);
      expect(brush.hardness, 1.0);
      expect(brush.spacing, 0.1);
      expect(brush.sizePressureCurve, isNull);
      expect(brush.opacityPressureCurve, isNull);
      expect(brush.flowPressureCurve, isNull);
      expect(brush.hardnessPressureCurve, isNull);
      expect(brush.roundness, 1.0);
      expect(brush.angleDegrees, 0.0);
    });

    test('fromJson migrates legacy pressure toggles to curves (BB-3)', () {
      // pressureSize ON with a minimum floor becomes the straight line
      // (0, min)-(1, 1); pressureOpacity ON becomes the identity line.
      final brush = BrushSettings.fromJson({
        'color': 0xFF000000,
        'size': 10,
        'opacity': 1.0,
        'pressureSize': true,
        'pressureOpacity': true,
        'minimumSizeRatio': 0.3,
      });

      expect(brush.sizePressureCurve, BrushPressureCurve.linearFrom(0.3));
      expect(brush.opacityPressureCurve, BrushPressureCurve.identity());
      expect(brush.flowPressureCurve, isNull);
      expect(brush.hardnessPressureCurve, isNull);
      // Behavior parity with the old formula at any pressure.
      expect(
        brush.sizePressureCurve!.evaluate(0.5),
        closeTo(0.3 + 0.7 * 0.5, 1e-12),
      );
    });

    test('fromJson ignores legacy toggles when OFF', () {
      final brush = BrushSettings.fromJson({
        'color': 0xFF000000,
        'size': 10,
        'opacity': 1.0,
        'pressureSize': false,
        'pressureOpacity': false,
        'minimumSizeRatio': 0.3,
      });

      expect(brush.sizePressureCurve, isNull);
      expect(brush.opacityPressureCurve, isNull);
    });

    test('invalid size throws', () {
      expect(() => BrushSettings(size: 0), throwsArgumentError);
    });

    test('invalid roundness throws', () {
      expect(() => BrushSettings(roundness: 0), throwsArgumentError);
      expect(() => BrushSettings(roundness: 1.1), throwsArgumentError);
      expect(() => BrushSettings(roundness: double.nan), throwsArgumentError);
    });

    test('non-finite angle throws', () {
      expect(
        () => BrushSettings(angleDegrees: double.infinity),
        throwsArgumentError,
      );
    });

    test('invalid opacity throws', () {
      expect(() => BrushSettings(opacity: -0.1), throwsArgumentError);
      expect(() => BrushSettings(opacity: 1.1), throwsArgumentError);
    });

    test('invalid flow throws', () {
      expect(() => BrushSettings(flow: -0.1), throwsArgumentError);
      expect(() => BrushSettings(flow: 1.1), throwsArgumentError);
    });

    test('invalid hardness throws', () {
      expect(() => BrushSettings(hardness: -0.1), throwsArgumentError);
      expect(() => BrushSettings(hardness: 1.1), throwsArgumentError);
    });

    test('invalid spacing throws', () {
      expect(() => BrushSettings(spacing: 0), throwsArgumentError);
    });
  });
}
