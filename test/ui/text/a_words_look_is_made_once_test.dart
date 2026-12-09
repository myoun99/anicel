import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/text/laid_out_glyph.dart';
import 'package:anicel/src/ui/text/vertical_writing_text.dart'
    show paintVerticalText;
import 'package:anicel/src/ui/text/word_bake.dart';
import 'package:anicel/src/ui/text/word_condensation.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart';
import 'package:anicel/src/ui/timeline/timeline_glyph_cache.dart';
import 'package:anicel/src/ui/timeline/timeline_row_run_labels_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_run_end_handles.dart'
    show paintTimelineRunGlyph;
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart'
    show TimesheetDocumentPainter;

import '../../helpers/word_bakes.dart';
import '../timeline/timeline_frame_geometry_probe.dart';

/// 🚨A WORD'S LOOK IS MADE ONCE (F-658, 2026-12-09 — the conte zoomed a
/// notch at a time on the user's OP): a style is one object a look — the
/// block word's type, a word inked where it is painted — and the glyph cache
/// knows a style by its object, so a row's words make and hash none per word
/// per paint; a baked word draws with one paint an ink. ↩️Every word of
/// every paint made its style twice or three times, the cache hashed each
/// whole, and each baked word made a paint and a native colour filter.
void main() {
  /// A style no other test holds: a new object at every call.
  TextStyle fresh({double fontSize = 11, String? fontFamily}) =>
      TextStyle(fontSize: fontSize, fontFamily: fontFamily);

  void aCanvas(void Function(Canvas canvas) paint) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    paint(canvas);
    recorder.endRecording().dispose();
  }

  test('a style is keyed once in its life, however many words are set in '
      'it', () {
    final style = fresh(fontSize: 13.25);
    final before = debugStyleKeysMade;
    for (var paint = 0; paint < 3; paint += 1) {
      laidOutGlyph('12', style);
      laidOutGlyph('345', style, tightening: 0.5);
    }
    expect(debugStyleKeysMade - before, 1);
  });

  test('a word inked where it is painted is set in one style an ink', () {
    final style = fresh();
    const ink = Color(0xFF00AA00);
    final inked = styleInked(style, ink);

    expect(styleInked(style, ink), same(inked));
    expect(
      styleInked(style, const Color.fromARGB(255, 0, 170, 0)),
      same(inked),
      reason: 'an equal ink is the same look',
    );
    expect(inked, style.copyWith(color: ink));
    expect(styleInked(style, const Color(0xFFAA0000)), isNot(same(inked)));
    expect(styleInked(fresh(), ink), isNot(same(inked)), reason: 'its own');
  });

  test('a block word\'s type is one style a look', () {
    final base = fresh(fontSize: 14, fontFamily: 'Face');
    TextStyle look({
      Color ink = const Color(0xFF101010),
      double fontSize = 9,
      bool bold = true,
    }) => timelineBlockWordStyle(
      base,
      ink: ink,
      fontSize: fontSize,
      bold: bold,
    );

    expect(look(), same(look()));
    expect(
      look(),
      base.copyWith(
        color: const Color(0xFF101010),
        fontSize: 9,
        fontWeight: FontWeight.bold,
        height: 1,
        leadingDistribution: TextLeadingDistribution.even,
      ),
    );
    expect(look(fontSize: 10), isNot(same(look())));
    expect(look(bold: false), isNot(same(look())));
    expect(look(ink: const Color(0xFF202020)), isNot(same(look())));
  });

  test('a row\'s numbers are set in one style an ink, paint after paint', () {
    const cell = 30.0;
    const blocks = <(int, int)>[(0, 2), (2, 3), (5, 4), (9, 2)];
    final painter = TimelineRowRunLabelsPainter(
      layer: Layer(
        id: const LayerId('numbers'),
        name: 'A',
        frames: [
          for (final (start, _) in blocks)
            Frame(id: FrameId('f$start'), duration: 1),
        ],
        timeline: {
          for (final (start, length) in blocks)
            start: TimelineExposure.drawing(FrameId('f$start'), length: length),
        },
      ),
      geometry: testFrameGeometry(
        frameCellExtent: cell,
        frameEndIndexExclusive: 12,
      ),
      crossAxisExtent: 28,
      showSeconds: false,
      countingBase: 24,
      baseTextStyle: fresh(fontSize: 14, fontFamily: 'Face'),
    );
    final labels = painter.runLabelsInWindow();
    expect(labels.length, greaterThanOrEqualTo(3), reason: 'fixture');
    final inks = {for (final label in labels) painter.inkFor(label)};

    final before = debugStyleKeysMade;
    for (var paint = 0; paint < 2; paint += 1) {
      aCanvas(
        (canvas) => painter.paintWords(canvas, const Size(cell * 12, 28)),
      );
    }
    expect(debugStyleKeysMade - before, lessThanOrEqualTo(inks.length));
  });

  test('a word inked by its ground is set in one style a ground ink', () {
    final style = fresh();
    final before = debugStyleKeysMade;
    for (var paint = 0; paint < 3; paint += 1) {
      aCanvas(
        (canvas) => paintTimelineGlyphOnGround(
          canvas,
          Offset.zero,
          '7',
          style,
          ground: const Color(0xFF202020),
        ),
      );
    }
    expect(debugStyleKeysMade - before, 1);
  });

  test('a seconds corner is set in one style a size and an ink', () {
    final face = fresh(fontFamily: 'Face');
    final before = debugStyleKeysMade;
    for (var paint = 0; paint < 3; paint += 1) {
      secondsCornerGlyph(const Rect.fromLTWH(0, 0, 40, 20), (
        text: '1',
        fontSize: 9,
        color: const Color(0xFF333333),
        face: face,
      ));
    }
    expect(debugStyleKeysMade - before, 1);
    expect(timelineSecondsType(face, 9), same(timelineSecondsType(face, 9)));
  });

  test('a ruler\'s fitted size is one style a size', () {
    final face = fresh(fontFamily: 'Face');
    final sized = styleSized(face, 7.5);
    expect(styleSized(face, 7.5), same(sized));
    expect(sized, face.copyWith(fontSize: 7.5));
    expect(styleSized(face, 8), isNot(same(sized)));
  });

  test('a word centred on its ink is one style a style', () {
    final style = fresh();
    final centred = timelineWordInkCentred(style);
    expect(timelineWordInkCentred(style), same(centred));
    expect(
      centred,
      style.copyWith(
        height: 1,
        leadingDistribution: TextLeadingDistribution.even,
      ),
    );
  });

  test('a column is set in one style a size, paint after paint', () {
    final style = fresh(fontSize: 12);
    final before = debugStyleKeysMade;
    for (var paint = 0; paint < 3; paint += 1) {
      aCanvas(
        (canvas) => paintVerticalText(
          canvas,
          'あいう',
          style: style,
          centerX: 10,
          top: 0,
          mainExtent: 60,
          naturalCellExtent: 20,
          setWord: paintScaledText,
        ),
      );
    }
    expect(debugStyleKeysMade - before, 1);
  });

  test('a run button\'s glyph is set in one style a type', () {
    final type = fresh(fontSize: 9);
    final before = debugStyleKeysMade;
    for (var paint = 0; paint < 3; paint += 1) {
      aCanvas(
        (canvas) => paintTimelineRunGlyph(
          canvas,
          text: '+',
          slot: const Rect.fromLTWH(0, 0, 12, 12),
          type: type,
        ),
      );
    }
    expect(debugStyleKeysMade - before, 1);
  });

  test('the sheet\'s words are one style a look', () {
    final face = fresh(fontFamily: 'Face');
    TextStyle words({bool bold = false}) =>
        TimesheetDocumentPainter.wordsStyle(face, fontSize: 10, bold: bold);
    expect(words(), same(words()));
    expect(words(bold: true), isNot(same(words())));
    expect(
      words(bold: true),
      face.copyWith(
        color: words().color,
        fontSize: 10,
        fontWeight: FontWeight.w600,
      ),
    );
  });

  testWidgets('words baked in one ink draw with one paint, made opaque', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    const fit = (x: 0.25, y: 1.0);
    TextPainter word(Color ink) => TextPainter(
      text: TextSpan(
        text: 'かぎ',
        style: TextStyle(fontSize: 12, color: ink),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    const ink = Color(0x99336699);
    final first = word(ink);
    await tester.pumpWidget(
      Center(
        child: CustomPaint(
          size: const Size(40, 20),
          painter: _WordPainter(first, fit),
        ),
      ),
    );
    await pumpUntilAWordBakeLands(tester);

    final spy = _DrawnImages();
    paintFittedText(spy, first, Offset.zero, fit);
    paintFittedText(spy, first, const Offset(0, 20), fit);
    expect(spy.paints, hasLength(2), reason: 'fixture: drawn from its bake');
    expect(spy.paints.last, same(spy.paints.first));
    expect(
      spy.paints.first.colorFilter,
      ColorFilter.mode(ink.withValues(alpha: 1), BlendMode.srcIn),
    );
  });
}

class _WordPainter extends CustomPainter with RepaintOnWordBakes {
  _WordPainter(this.word, this.fit);

  final TextPainter word;
  final WordFit fit;

  @override
  void paintWords(Canvas canvas, Size size) =>
      paintFittedText(canvas, word, Offset.zero, fit);

  @override
  bool shouldRepaint(_WordPainter oldDelegate) => false;
}

/// The paints a word was drawn from its bake with.
class _DrawnImages implements Canvas {
  final paints = <Paint>[];

  @override
  void drawImageRect(ui.Image image, Rect src, Rect dst, Paint paint) =>
      paints.add(paint);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
