import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/ui/canvas/fill_range_mark.dart';
import 'package:anicel/src/ui/canvas/paper_background.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨The app's transparency checker is ONE draw, however much it covers
/// (F-373, 2026-10-17) — and still the cells it always was.
///
/// It was a `drawRect` per grey cell, replayed every frame on Impeller:
/// 94,000 of them under a 4000×3000 picture in the import window, most of
/// a second of raster for every press there.
void main() {
  // Counted on a canvas that answers its clip: the checker is cut to it
  // (`drawShadedRect`, deep-zoom-blanks-the-canvas), which flutter_test's
  // recording canvas cannot say.
  test('a picture-sized checker is one draw, not one per cell', () {
    final canvas = _CountingCanvas();
    paintAlphaCheckerboard(canvas, const Rect.fromLTWH(0, 0, 4000, 3000));
    expect(canvas.drawCalls, 1);
  });

  test('🚨each checker is made again when the screen stands again in a '
      'context made anew — its tile, drawn before, draws empty after', () {
    addTearDown(LostScreen.debugForget);
    final mark = FillRangeMark(
      FillRange.over(
        FloodFillRegion(
          left: 0,
          top: 0,
          width: 2,
          height: 2,
          mask: Uint8List(4)..fillRange(0, 4, 255),
        ),
      ).coveredWithin(null)!,
    );
    final canvas = _ShaderCanvas();
    List<ui.Shader?> paintBoth() {
      canvas.shaders.clear();
      paintAlphaCheckerboard(canvas, const Rect.fromLTWH(0, 0, 64, 64));
      mark.paint(canvas);
      return [...canvas.shaders];
    }

    final [paper, fill] = paintBoth();
    final [paperAgain, fillAgain] = paintBoth();
    expect(paperAgain, same(paper), reason: 'made once, not at each paint');
    expect(fillAgain, same(fill), reason: 'made once, not at each paint');

    LostScreen.debugStandAgain((
      reason: 0x300E,
      seenAt: DateTime(2026, 11, 26, 9, 15),
      by: ScreenGoneBy.engine,
    ));

    final [paperAnew, fillAnew] = paintBoth();
    expect(paperAnew, isNot(same(paper)));
    expect(fillAnew, isNot(same(fill)));
  });

  testWidgets('cells of eight from the origin, grey where row + column is '
      'odd, white elsewhere, hard-edged at every whole zoom — and nothing '
      'outside what it was given', (tester) async {
    // Off the cell grid on every side: the cells stand on the canvas's
    // origin, not on the rect's corner.
    const rect = Rect.fromLTWH(3, 5, 61, 43);
    for (final zoom in [1, 2, 3]) {
      final width = ((rect.right + 4) * zoom).ceil();
      final height = ((rect.bottom + 4) * zoom).ceil();
      final rgba = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..scale(zoom.toDouble());
        paintAlphaCheckerboard(canvas, rect);
        final image = await recorder.endRecording().toImage(width, height);
        try {
          final data = await image.toByteData();
          return data!.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      });
      int red(int x, int y) => rgba![(y * width + x) * 4];
      int alpha(int x, int y) => rgba![(y * width + x) * 4 + 3];

      var cells = 0;
      for (var row = 0; row * 8 < rect.bottom; row += 1) {
        for (var column = 0; column * 8 < rect.right; column += 1) {
          final centre = Offset(column * 8 + 4, row * 8 + 4);
          if (!rect.deflate(1).contains(centre)) {
            continue;
          }
          cells += 1;
          expect(
            red((centre.dx * zoom).floor(), (centre.dy * zoom).floor()),
            (row + column).isOdd ? 0xCC : 0xFF,
            reason: 'zoom $zoom, cell ($column, $row)',
          );
        }
      }
      expect(cells, greaterThan(20), reason: 'CONTROL: cells were read');

      // Across a run of cell edges, every pixel is one of the two colours:
      // sampled nearest, as the rects it replaced were laid.
      final y = (20 * zoom).floor();
      final reds = {
        for (var x = (9 * zoom).ceil(); x < ((rect.right - 1) * zoom); x += 1)
          red(x, y),
      };
      expect(reds, {0xCC, 0xFF}, reason: 'zoom $zoom: no edge is smoothed');

      expect(alpha(zoom, zoom), 0, reason: 'zoom $zoom: left of and above');
      expect(
        alpha(width - 1, height - 1),
        0,
        reason: 'zoom $zoom: right of and below',
      );
    }
  });
}

/// The shader of every paint laid over the whole clip; everything else is
/// a no-op.
class _ShaderCanvas implements ui.Canvas {
  final shaders = <ui.Shader?>[];

  @override
  Rect getLocalClipBounds() => const Rect.fromLTWH(0, 0, 4000, 3000);

  @override
  void drawPaint(Paint paint) => shaders.add(paint.shader);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Counts every draw under a clip as wide as the picture; everything else
/// is a no-op.
class _CountingCanvas implements ui.Canvas {
  int drawCalls = 0;

  @override
  Rect getLocalClipBounds() => const Rect.fromLTWH(0, 0, 4000, 3000);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName.toString().startsWith('Symbol("draw')) {
      drawCalls += 1;
    }
    return null;
  }
}
