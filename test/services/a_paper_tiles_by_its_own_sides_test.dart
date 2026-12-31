// The first stroke compiles the executor and the stroke's kernels: 40 s on
// a machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/brush_tip_coverage.dart';
import 'package:anicel/src/services/brush_tip_image_codec.dart';

/// A paper is tiled as its file draws it: a texel of its picture to a pixel
/// at 100%, and by its picture's own sides (cards an-imported-paper-past-256-
/// tiles-finer-than-its-own-size and an-imported-paper-that-is-not-square-is-
/// tiled-with-bare-bands, 2026-12-28). ↩️Every paper was read down to 256 a
/// side, and one that was not square was tiled with the bare bands that had
/// squared it. 🔬Of the 198 papers of fourteen brush files 161 are past 256,
/// and 60 are not square.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<BrushTipMask> paperOf(
    int width,
    int height,
    int Function(int x, int y) coverage,
  ) => brushTipMaskFromCoverage(
    Uint8List.fromList([
      for (var y = 0; y < height; y += 1)
        for (var x = 0; x < width; x += 1) coverage(x, y),
    ]),
    size: (width: width, height: height),
    id: 'paper',
  );

  /// What one square dab lays over the whole of [paper] tiled on a canvas of
  /// [side] a side, as the brush in hand tiles it: the alpha at each pixel.
  int Function(int x, int y) laidOver(BrushTipMask paper, {required int side}) {
    final rasterizer = BrushLiveStrokeRasterizer(
      pasteboard: CanvasSize(
        width: side,
        height: side,
      ).pasteboardAt(PasteboardReach.whole),
    );
    addTearDown(rasterizer.clear);
    rasterizer.blendFrom([
      BrushDab(
        center: CanvasPoint(x: side / 2, y: side / 2),
        color: 0xFF000000,
        size: side.toDouble(),
        opacity: 1,
        flow: 1,
        hardness: 1,
        pressure: 1,
        sequence: 0,
        tipShape: BrushTipShape.square,
        textureMask: BrushShape(textureMaskSource: paper).textureMask,
      ),
    ], from: 0);
    final rgba = rasterizer.strokePixelsWithinBounds()!;
    expect(rgba.length, side * side * 4, reason: '⛔premise: the whole of it');
    return (x, y) => rgba[(y * side + x) * 4 + 3];
  }

  test('🚨a paper that is not square is tiled by its own sides, with no bare '
      'band between', () async {
    // A mark in the corner of each tile, 40 by 70, on an even ground.
    final paper = await paperOf(
      40,
      70,
      (x, y) => x < 8 && y < 8 ? 255 : 100,
    );
    final at = laidOver(paper, side: 200);
    for (var y = 0; y < 200; y += 1) {
      for (var x = 0; x < 200; x += 1) {
        final marked = x % 40 < 8 && y % 70 < 8;
        if (at(x, y) != (marked ? 255 : 100)) {
          fail('at ($x, $y): ${at(x, y)}');
        }
      }
    }
  });

  test('🚨a paper past 256 is tiled a texel to a pixel', () async {
    final paper = await paperOf(600, 600, (x, y) => (x ~/ 4).isEven ? 255 : 0);
    final at = laidOver(paper, side: 400);
    expect([for (var x = 0; x < 12; x += 1) at(x, 5)], [
      255, 255, 255, 255, 0, 0, 0, 0, 255, 255, 255, 255, //
    ]);
    expect(at(300, 5), (300 ~/ 4).isEven ? 255 : 0);
  });

  test('its sides go with it: through a file of its own, carried whole, and '
      'with its levels turned', () async {
    int grain(int x, int y) => (x * 7 + y * 31) & 0xFF;
    for (final (width, height) in [(394, 630), (90, 41), (1000, 3)]) {
      final made = await paperOf(width, height, grain);
      expect((made.width, made.height), (width, height));
      final written = await decodeBrushTipImage(
        await encodeBrushTipImage(made),
        id: made.id,
      );
      final carried = BrushTipMask.fromJson(
        jsonDecode(jsonEncode(made.toJson())) as Map<String, dynamic>,
      );
      for (final read in [written, carried]) {
        expect(read, made);
        expect((read.width, read.height), (width, height));
        expect(read.picture, [
          for (var y = 0; y < height; y += 1)
            for (var x = 0; x < width; x += 1) grain(x, y),
        ]);
      }
      final turned = brushTipMaskWithLevels(
        made,
        const BrushMaskLevels(invert: true),
      );
      expect((turned.width, turned.height), (width, height));
    }
  });

  test('a mask is another where its picture lies otherwise in the square', () {
    BrushTipMask bare({int? width, int? height}) => BrushTipMask(
      id: 'a',
      size: 4,
      width: width,
      height: height,
      alpha: Uint8List(16),
    );
    expect(bare(width: 2), isNot(bare()));
    expect(bare(height: 2), isNot(bare()));
    expect(bare(width: 4), bare());
    for (final width in [0, 5]) {
      expect(() => bare(width: width), throwsArgumentError);
    }
  });

  test('a file\'s scale is of the picture as it was drawn', () async {
    final kept = await paperOf(100, 50, (_, _) => 9);
    double scale(double? percent, {int drawn = 100}) =>
        brushPaperScale(percent, drawn: drawn, kept: kept);
    expect(scale(182), closeTo(1.82, 1e-12));
    expect(scale(182, drawn: 200), closeTo(3.64, 1e-12));
    for (final none in [null, 0.0, -5.0, double.nan]) {
      expect(scale(none, drawn: 300), 3);
    }
    expect(scale(1), 0.05);
    expect(scale(5000), 10);
  });
}
