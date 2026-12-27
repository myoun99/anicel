// The first stroke compiles the executor and the stroke's kernels: 40 s on
// a machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_anti_alias.dart';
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

/// A tip's picture is kept at its own size and laid from it (card a-big-tip-
/// picture-is-kept-at-256-and-lays-blurred-at-its-own-size, 2026-12-27);
/// ↩️every import was read down to 256 a side, and a tip drawn for 1000 px
/// was laid from a quarter of it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<BrushTipMask> imported(
    int side,
    int Function(int x, int y) coverage, {
    int? height,
  }) => brushTipMaskFromCoverage(
    Uint8List.fromList([
      for (var y = 0; y < (height ?? side); y += 1)
        for (var x = 0; x < side; x += 1) coverage(x, y),
    ]),
    size: (width: side, height: height ?? side),
    id: 'tip $side',
  );

  int grain(int x, int y) => (x * 73856093 ^ y * 19349663) >> 3 & 0xFF;

  List<int> sidesOf(BrushTipMask mask) => [
    for (BrushTipMask? at = mask; at != null; at = at.lesser) at.size,
  ];

  /// The alphas one black dab of [tip] lays, [size] across, on a canvas it
  /// lies whole on.
  ({Uint8List rgba, int width}) laid(
    BrushTipMask tip, {
    required double size,
    BrushAntiAlias antiAlias = BrushAntiAlias.none,
  }) {
    const side = 1100;
    final rasterizer = BrushLiveStrokeRasterizer(
      pasteboard: const CanvasSize(
        width: side,
        height: side,
      ).pasteboardAt(PasteboardReach.whole),
    );
    addTearDown(rasterizer.clear);
    rasterizer.blendFrom([
      BrushDab(
        center: CanvasPoint(x: side / 2, y: side / 2),
        color: 0xFF000000,
        size: size,
        opacity: 1,
        flow: 1,
        hardness: 1,
        pressure: 1,
        sequence: 0,
        tipShape: BrushTipShape.round,
        tipMask: tip,
        antiAlias: antiAlias,
      ),
    ], from: 0);
    final rgba = rasterizer.strokePixelsWithinBounds()!;
    return (rgba: rgba, width: math.sqrt(rgba.length / 4).round());
  }

  test('a picture is kept at its own size up to the most, and read down '
      'beside it', () async {
    expect(sidesOf(await imported(200, grain)), [200]);
    expect(sidesOf(await imported(256, grain)), [256]);
    expect(sidesOf(await imported(300, grain)), [300, 256]);
    expect(sidesOf(await imported(1000, grain)), [1000, 512, 256]);
    expect(sidesOf(await imported(2000, grain)), [1024, 512, 256]);
  });

  test('a launch reads the library to what the import made', () async {
    for (final side in [1000, 1400]) {
      final made = await imported(side, grain, height: 333);
      final read = await decodeBrushTipImage(
        await encodeBrushTipImage(made),
        id: made.id,
      );
      expect(sidesOf(read), sidesOf(made));
      expect(read, made);
      expect(read.lesser, made.lesser);
      expect(read.lesser!.lesser, made.lesser!.lesser);
    }
  });

  test('a mask carried whole carries those read down', () async {
    final made = await imported(600, grain);
    final read = BrushTipMask.fromJson(
      jsonDecode(jsonEncode(made.toJson())) as Map<String, dynamic>,
    );
    expect(sidesOf(read), [600, 512, 256]);
    expect(read.lesser!.lesser, made.lesser!.lesser);
  });

  test('a dab reads the smallest that has a texel for each of its pixels',
      () async {
    final mask = await imported(1000, grain);
    expect(mask.readAt(20).size, 256);
    expect(mask.readAt(256).size, 256);
    expect(mask.readAt(256.5).size, 512);
    expect(mask.readAt(512).size, 512);
    expect(mask.readAt(513).size, 1000);
    expect(mask.readAt(3000).size, 1000);
  });

  test('levels turn those read down with it', () async {
    final turned = brushTipMaskWithLevels(
      await imported(600, (_, _) => 255),
      invert: true,
    );
    expect(sidesOf(turned), [600, 512, 256]);
    expect(turned.readAt(100).alpha[128 * 256 + 128], 0);
  });

  test('a paper is tiled from the smallest, its grain as large as it was',
      () async {
    final paper = await imported(1000, grain);
    expect(BrushShape(textureMaskSource: paper).textureMask, paper.least);
    expect(paper.least.size, 256);
  });

  test('stripes four pixels apart are laid apart at their own size', () async {
    final tip = await imported(1000, (x, _) => x % 8 < 4 ? 255 : 0);
    for (final antiAlias in [BrushAntiAlias.none, BrushAntiAlias.low]) {
      final (:rgba, :width) = laid(tip, size: 1000, antiAlias: antiAlias);
      final row = [
        for (var x = width ~/ 2 - 40; x < width ~/ 2 + 40; x += 1)
          rgba[(width * (width ~/ 2) + x) * 4 + 3],
      ];
      expect(row.reduce(math.max), greaterThan(230), reason: '$antiAlias');
      expect(row.reduce(math.min), lessThan(25), reason: '$antiAlias');
    }
  });

  test('a dab of 256 px and under lays what the picture at 256 lays', () async {
    final tip = await imported(1000, grain);
    final alone = BrushTipMask(
      id: 'alone',
      size: 256,
      alpha: tip.least.alpha,
    );
    for (final antiAlias in [BrushAntiAlias.none, BrushAntiAlias.high]) {
      for (final size in [30.0, 256.0]) {
        final (:rgba, width: _) = laid(tip, size: size, antiAlias: antiAlias);
        expect(
          rgba,
          laid(alone, size: size, antiAlias: antiAlias).rgba,
          reason: '$antiAlias at $size',
        );
        expect(rgba.any((byte) => byte != 0), isTrue, reason: '⛔premise');
      }
    }
  });
}
