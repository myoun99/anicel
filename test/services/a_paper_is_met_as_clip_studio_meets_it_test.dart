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
/// own, and Photoshop's seven against the ones measured in it (12-20, board
/// photoshops-ten-texture-modes-have-their-laws). A flat dab on a flat
/// paper, twice: no two ways answer both within 16 levels, so a way sent as
/// another's is another number.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const dabs = [
    (tip: 53, paper: 125, density: 0.25),
    (tip: 194, paper: 68, density: 1.0),
  ];

  BrushTipMask flat(String id, int level) => BrushTipMask(
    id: '$id-$level',
    size: 8,
    alpha: Uint8List(64)..fillRange(0, 64, level),
  );

  int laid(
    BrushTextureMode mode,
    ({int tip, int paper, double density}) dab,
  ) {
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
        tipMask: flat('flat-tip', dab.tip),
        textureMask: flat('flat-paper', dab.paper),
        textureDensity: dab.density,
        textureMode: mode,
      ),
    ], from: 0);
    final row = Uint8List(128 * 4);
    stroke
      ..copyRow(0, 32, 128, row, 0)
      ..clear();
    return row[32 * 4 + 3];
  }

  double overlay(double c, double p) =>
      c < 0.5 ? 2 * c * p : 1 - 2 * (1 - c) * (1 - p);
  // The paper drawn towards white by what the density leaves of it, and
  // what Photoshop's dodge and burn take of the density.
  double white(double p, double d) => 1 - (1 - p) * d;
  double reach(double d) => d * 248 / 255;
  final formulas =
      <BrushTextureMode, double Function(double c, double p, double d)>{
        BrushTextureMode.normal: (c, p, d) => c * (white(p, d) + 0.5),
        BrushTextureMode.multiply: (c, p, d) => c * white(p, d),
        BrushTextureMode.subtract: (c, p, d) => c + white(p, d) - 1,
        BrushTextureMode.compare: (c, p, d) => math.min(c, white(p, d)),
        BrushTextureMode.outline: (c, p, d) => c + d * (c + p - 1),
        BrushTextureMode.overlay: (c, p, d) => overlay(c, white(p, d)),
        BrushTextureMode.colorDodge: (c, p, d) => c / (1 - white(p, d)),
        BrushTextureMode.colorBurn: (c, p, d) => 1 - (1 - c) / white(p, d),
        BrushTextureMode.hardMix: (c, p, d) => 2 * c + white(p, d) - 1,
        BrushTextureMode.clipHeight: (c, p, d) => 10 * d * c - p,
        BrushTextureMode.height: (c, p, d) => (p + d * c - 1) * 4,
        BrushTextureMode.photoshopSubtract: (c, p, d) => c - d * p,
        BrushTextureMode.photoshopOverlay: (c, p, d) =>
            c + d * (overlay(c, p) - c),
        BrushTextureMode.photoshopColorDodge: (c, p, d) =>
            c / (1 - reach(d) * p),
        BrushTextureMode.photoshopColorBurn: (c, p, d) =>
            1 - (1 - c) / white(p, reach(d)),
        BrushTextureMode.photoshopHardMix: (c, p, d) =>
            4 * c - 3 * (1 - d * p),
        BrushTextureMode.photoshopHeight: (c, p, d) => 12 * d * c - p,
        BrushTextureMode.photoshopLinearHeight: (c, p, d) =>
            math.max(12 * d * c - p, 12 * d * c * (1 - p)),
      };

  test('every way has its formula', () {
    expect(formulas.keys, unorderedEquals(BrushTextureMode.values));
  });

  for (final MapEntry(key: mode, value: formula) in formulas.entries) {
    test(mode.name, () {
      for (final dab in dabs) {
        final answer = formula(dab.tip / 255, dab.paper / 255, dab.density);
        expect(
          laid(mode, dab),
          closeTo(answer.clamp(0.0, 1.0) * 255, 1.5),
          reason: '$dab',
        );
      }
    });
  }
}
