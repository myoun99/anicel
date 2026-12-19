import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_texture_mode.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';

/// 🗣️유저 2026-12-19 「기본적으로 다 클튜대로」 (board clip-studios-ten-paper-
/// modes): each way a brush meets its paper, by name, against the formula
/// 관제 measured in Clip Studio for it — the app's own height against its
/// own. One flat dab on one flat paper, whose eleven answers lie 8 levels
/// apart at the least: a way sent as another's is another number.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const tipLevel = 87;
  const paperLevel = 189;
  const density = 0.5;

  BrushTipMask flat(String id, int level) => BrushTipMask(
    id: id,
    size: 8,
    alpha: Uint8List(64)..fillRange(0, 64, level),
  );
  final tip = flat('flat-tip', tipLevel);
  final paper = flat('flat-paper', paperLevel);

  int laid(BrushTextureMode mode) {
    const canvas = CanvasSize(width: 128, height: 128);
    final stroke = BrushLiveStrokeRasterizer(
      pasteboard: canvas.pasteboardAt(PasteboardReach.none),
      tileSize: 128,
    )..blendFrom([
      BrushDab(
        center: CanvasPoint(x: 32, y: 32),
        color: 0xFF000000,
        size: 40,
        opacity: 1,
        flow: 1,
        hardness: 1,
        pressure: 1,
        sequence: 0,
        tipMask: tip,
        textureMask: paper,
        textureDensity: density,
        textureMode: mode,
      ),
    ], from: 0);
    final row = Uint8List(128 * 4);
    stroke
      ..copyRow(0, 32, 128, row, 0)
      ..clear();
    return row[32 * 4 + 3];
  }

  const c = tipLevel / 255;
  const p = paperLevel / 255;
  // The paper drawn towards white by what the density leaves of it.
  const white = 1 - (1 - p) * density;
  final formulas = <BrushTextureMode, double>{
    BrushTextureMode.normal: c * (white + 0.5),
    BrushTextureMode.multiply: c * white,
    BrushTextureMode.subtract: c + white - 1,
    BrushTextureMode.compare: math.min(c, white),
    BrushTextureMode.outline: c + density * (c + p - 1),
    BrushTextureMode.overlay: 2 * c * white,
    BrushTextureMode.colorDodge: c / (1 - white),
    BrushTextureMode.colorBurn: 1 - (1 - c) / white,
    BrushTextureMode.hardMix: 2 * c + white - 1,
    BrushTextureMode.clipHeight: 10 * density * c - p,
    BrushTextureMode.height: (p + density * c - 1) * 4,
  };

  test('every way has its formula', () {
    expect(formulas.keys, unorderedEquals(BrushTextureMode.values));
  });

  for (final MapEntry(key: mode, value: formula) in formulas.entries) {
    test(mode.name, () {
      final level = formula.clamp(0.0, 1.0) * 255;
      expect(laid(mode), closeTo(level, 1.5));
    });
  }
}
