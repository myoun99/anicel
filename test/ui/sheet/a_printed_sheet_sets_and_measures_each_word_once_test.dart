import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/ui/conte/conte_page_painter.dart'
    show conteWrappedLines;
import 'package:anicel/src/ui/sheet_painting.dart';
import 'package:anicel/src/ui/text/laid_out_glyph.dart'
    show debugGlyphsLaidOut;

import '../../helpers/canvas_on_its_pixels.dart';

TextStyle _face(double size, {required bool bold, required Color color}) =>
    TextStyle(fontSize: size, color: color);

/// 🔬A PRINTED SHEET SETS AND MEASURES EACH OF ITS WORDS ONCE (card
/// the-sheet-lays-its-own-words-every-paint, 12-11): the printer every
/// sheet's words go through — the conte's paper, a header's run-on lines,
/// a value shrunk to its box — laid each one out afresh at every paint,
/// and a shrinking one twice, measured for its size and then set, outside
/// the one glyph cache every other painter sets its words from (UI-R16).
///
/// ⚠️Two oracles: the paragraph PAINTED (a word from the cache is drawn as
/// the paragraph it was laid out as, a word set afresh is a new one), and
/// the cache's own count of what it laid out — a measurement draws nothing.
void main() {
  // Words no other test sets, so the cache holds none of them yet.
  const marks = [
    SheetWords(
      SheetPaintLayer.content,
      text: 'printed once: a column of prose that wraps',
      slot: Rect.fromLTWH(0, 0, 60, 80),
      size: 10,
      argb: 0xFF000000,
      h: SheetAlign.center,
    ),
    SheetWords(
      SheetPaintLayer.content,
      text: 'printed once 3+1\n2',
      slot: Rect.fromLTWH(0, 90, 40, 30),
      size: 10,
      argb: 0xFF000000,
      h: SheetAlign.end,
      fit: SheetWordsFit.oneLine,
    ),
    SheetWords(
      SheetPaintLayer.content,
      text: 'printed once, a title shrunk to its box',
      slot: Rect.fromLTWH(0, 130, 50, 12),
      size: 10,
      argb: 0xFF000000,
      fit: SheetWordsFit.shrink,
    ),
  ];

  Set<ui.Paragraph> printed() {
    final canvas = _Paragraphs();
    const SheetCanvasPrinter(style: _face).paint(
      canvas,
      const Size(60, 150),
      (viewport: null, devicePixelRatio: 1, paper: const Size(60, 150)),
      marks,
    );
    return canvas.drawn;
  }

  test('a sheet printed again draws the words it drew and lays none out',
      () {
    final before = debugGlyphsLaidOut;
    final first = printed();
    // Three words set, and the shrinking one measured at its own size
    // before it is set at the size that fits.
    expect(
      debugGlyphsLaidOut - before,
      4,
      reason: 'LIVENESS: the words are set and measured from the cache',
    );
    expect(first, hasLength(3), reason: 'LIVENESS: three words painted');
    final between = debugGlyphsLaidOut;
    final again = printed();
    expect(debugGlyphsLaidOut, between, reason: 'printed again, laid out');
    expect(again, first);
  });

  test('the PDF breaks its lines from the layout the paper sets them by',
      () {
    const text = 'printed once, lines the PDF breaks as the paper does';
    final style = _face(10, bold: false, color: const Color(0xFF000000));
    final before = debugGlyphsLaidOut;
    expect(
      conteWrappedLines(text, style, 60),
      hasLength(greaterThan(1)),
      reason: 'LIVENESS: broken into lines',
    );
    expect(
      debugGlyphsLaidOut - before,
      1,
      reason: 'LIVENESS: laid out in the cache',
    );
    final between = debugGlyphsLaidOut;
    conteWrappedLines(text, style, 60);
    expect(debugGlyphsLaidOut, between, reason: 'broken again, laid out');
  });
}

class _Paragraphs with CanvasOnItsPixels implements Canvas {
  final drawn = <ui.Paragraph>{};

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) =>
      drawn.add(paragraph);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
