import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/brush_pressure_dynamics.dart';

import '../helpers/a_dab_laid_alone.dart';

/// A paper a brush has the whole stroke take once
/// ([BrushShape.textureOnStroke], card an-imported-brushs-paper-lies-on-the-
/// whole-stroke): the grain as deep however the dabs piled.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final paper = BrushTipMask(
    id: 'paper',
    size: 2,
    alpha: Uint8List.fromList(const [255, 128, 64, 0]),
  );

  BrushDab dab(int at, {required bool once, double x = 40}) => BrushDab(
    center: CanvasPoint(x: x, y: 40),
    color: 0xFF000000,
    size: 30,
    opacity: 1,
    flow: 0.5,
    hardness: 1,
    pressure: 1,
    sequence: at,
    textureMask: paper,
    textureOnStroke: once,
  );

  test('the grain stands as deep under sixteen dabs as under one', () {
    List<double> under(int count, {required bool once}) {
      final laid = dabsLaidAlone([
        for (var at = 0; at < count; at += 1) dab(at, once: once),
      ]);
      return [
        for (final at in const [(40, 40), (41, 40), (40, 41), (41, 41)])
          laid[at] ?? 0,
      ];
    }

    Matcher high(double stroke) => equals([
      for (final grain in const [1.0, 128 / 255, 64 / 255, 0.0])
        closeTo(stroke * grain, 1.01 / 255),
    ]);
    expect(under(1, once: true), high(0.5));
    expect(under(2, once: true), high(0.75));
    expect(under(16, once: true), high(1));
    expect(under(16, once: false)[1], greaterThan(0.98), reason: 'filled in');
  });

  // 📏관제 2026-12-31: 「획이 길어져도 걸음마다의 값이 늘지 않는지(앞서 그은
  // 데를 다시 얹지 않는지)」 — what a later step walks again, the paper meets
  // anew from the stroke without it, never over itself.
  test('a stroke gone on with holds what it held, and meets it once where a '
      'step comes back', () {
    final short = dabsLaidAlone([dab(0, once: true), dab(1, once: true)]);
    final long = dabsLaidAlone([
      dab(0, once: true),
      dab(1, once: true),
      for (var at = 2; at < 12; at += 1) dab(at, once: true, x: 160),
    ]);
    for (final MapEntry(key: at, value: alpha) in short.entries) {
      expect(long[at], alpha, reason: '$at');
    }
  });

  test('its density is the brush\'s, whatever the pen presses', () {
    final shape = BrushShape(
      textureMaskSource: paper,
      curves: {
        (BrushPressureTarget.textureDensity, BrushInputSource.pressure):
            BrushPressureCurve.identity(),
      },
    );
    double at(double pressure, {required bool once}) => applyBrushInputDynamics(
      dab(0, once: once).copyWith(pressure: pressure, textureDensity: 0.8),
      shape: shape,
    ).textureDensity;
    expect(at(0.5, once: true), 0.8);
    expect(at(0.5, once: false), closeTo(0.4, 1e-9));
  });

  test('a brush and a dab keep it, and one of ours says nothing', () {
    for (final once in [true, false]) {
      final brush = BrushSettings(textureOnStroke: once);
      expect(BrushSettings.fromJson(brush.toJson()), brush);
      expect(brush.toJson().containsKey('textureOnStroke'), once);
      final one = dab(0, once: once);
      expect(BrushDab.fromJson(one.toJson()), one);
      expect(one.toJson().containsKey('textureOnStroke'), once);
    }
  });
}
