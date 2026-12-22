import 'dart:ui' as ui;

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cel_number_letters.dart';
import 'package:anicel/src/models/inbetween_mark.dart';
import 'package:anicel/src/ui/text/canvas_letter_shapes.dart';
import 'package:anicel/src/ui/text/cel_number_paint.dart';
import 'package:anicel/src/ui/timeline/head_ring.dart'
    show headRingBoxScaledTo, headRingBoxSize, headRingLineFor;
import 'package:anicel/src/ui/timeline/inbetween_mark_painter.dart'
    show inbetweenMarkRingWidth;
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_faces.dart';

/// 🗣️F-735 (유저 2026-12-20): a cel number's letters wear its drawing's head
/// ring round the number — 「이름에 동그라미나 삼각형 … 인식해서 텍스트
/// 표기하도록」, drawn as the sheet and the timeline draw it — and write the
/// sheet's hold word after the cel 「타임시트에서 적는거랑 동일하게」.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  CelNumberLetters letters(
    String text, {
    CelNumberRing? ring,
    AppLanguage? holdIn,
  }) => CelNumberLetters(
    text: text,
    color: 0xFF000000,
    center: CanvasPoint(x: 400, y: 300),
    scale: CanvasPoint(x: 1, y: 1),
    ring: ring,
    holdIn: holdIn,
  );

  /// Each letter [of] lays, and where its box's left stands.
  List<(String, double)> lettersLaid(CelNumberLetters of) => [
    for (final layer in celNumberShapes(of)!.layers.skip(1))
      for (final shape in layer.shapes)
        if (shape case CanvasLetterClusters(:final clusters))
          for (final (:text, :left, baseline: _) in clusters) (text, left),
  ];

  /// The contours the bottom layer of [of] covers: its ring's.
  List<List<ui.Offset>> ringOf(CelNumberLetters of) {
    final [ring, ...] = celNumberShapes(of)!.layers;
    final [shape as CanvasLetterContours] = ring.shapes;
    return shape.contours;
  }

  /// The ring's outside, across: its first contour's left and right.
  (double, double) ringAcross(CelNumberLetters of) {
    final xs = [for (final corner in ringOf(of).first) corner.dx];
    return (
      xs.reduce((a, b) => a < b ? a : b),
      xs.reduce((a, b) => a > b ? a : b),
    );
  }

  test('the sheet\'s hold word follows the cel, in its notation', () {
    for (final notation in AppLanguage.values) {
      expect(
        celNumberSays(letters('A1', holdIn: notation)),
        'A1${timesheetWordsIn(notation).hold}',
      );
    }
    expect(celNumberSays(letters('A1', holdIn: AppLanguage.ja)), 'A1止め');
    expect(celNumberSays(letters('A1')), 'A1');
  });

  test('the ring stands under the number alone — the row\'s name before it, '
      'the end after it', () {
    final ringed = letters(
      'A25end',
      ring: (mark: InbetweenMark.one, start: 1, end: 3),
    );
    expect(ringOf(ringed), hasLength(2), reason: 'its outside, and its hole');
    final (left, right) = ringAcross(ringed);
    final laid = lettersLaid(ringed);
    expect([for (final (text, _) in laid) text].join(), 'A25end');
    for (final (text, at) in laid) {
      final inside = at > left && at < right;
      expect(inside, '25'.contains(text), reason: '$text at $at');
    }
  });

  testWidgets('the ring closes round the letters themselves, their ink in its '
      'middle, as the timeline\'s does — not round their line and its leading', (
    tester,
  ) async {
    await tester.runAsync(loadTheAppFaces);
    final number = celNumberLayoutOf(letters('25'));
    final ys = [
      for (final corner in ringOf(
        letters('25', ring: (mark: InbetweenMark.one, start: 0, end: 2)),
      ).first)
        corner.dy,
    ];
    final top = ys.reduce((a, b) => a < b ? a : b);
    final foot = ys.reduce((a, b) => a > b ? a : b);
    expect(
      foot - top,
      closeTo(headRingBoxScaledTo(Size(1, number.letterSize)).height, 1e-6),
    );
    // The digits' ink, top row to bottom, of the layout as it paints.
    final (first, last) = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      number.paint(ui.Canvas(recorder));
      final image = await recorder.endRecording().toImage(200, 100);
      final rgba = (await image.toByteData())!.buffer.asUint8List();
      image.dispose();
      final inked = [
        for (var y = 0; y < 100; y += 1)
          if ([
            for (var x = 0; x < 200; x += 1) rgba[(y * 200 + x) * 4 + 3],
          ].any((alpha) => alpha > 127))
            y,
      ];
      return (inked.first, inked.last + 1);
    }))!;
    expect((top + foot) / 2, closeTo((first + last) / 2, 1.5));
  });

  test('the ring is the timeline\'s, scaled with its word: round letters four '
      'times a block name\'s, four times its box and its line', () {
    expect(
      headRingBoxScaledTo(const Size(40, 48)),
      headRingBoxSize(const Size(10, 12)) * 4,
    );
    expect(headRingLineFor(48), inbetweenMarkRingWidth * 4);
    expect(headRingLineFor(12), inbetweenMarkRingWidth);
  });

  test('its edge is cut as its letters\' is', () {
    final layers = celNumberShapes(
      letters('A1', ring: (mark: InbetweenMark.one, start: 1, end: 2)),
    )!.layers;
    expect(layers.first.hard, layers.last.hard);
    expect(layers.first.argb, layers.last.argb);
  });

  test('mark 2 is its triangle', () {
    final ringed = letters(
      'A25',
      ring: (mark: InbetweenMark.two, start: 1, end: 3),
    );
    expect(ringOf(ringed).first, hasLength(3));
  });

  test('the ring takes room: its letters\' box is the wider', () {
    final bare = celNumberBox(letters('A25end'));
    final ringed = celNumberBox(
      letters('A25end', ring: (mark: InbetweenMark.one, start: 1, end: 3)),
    );
    expect(ringed.width, greaterThan(bare.width));
    expect(ringed.height, greaterThan(bare.height));
    expect(ringed.center, _near(bare.center, 0.5), reason: 'still centred');
  });

  test('a held cel\'s ring and its hold word: the word after the ring', () {
    final ringed = letters(
      'A1',
      ring: (mark: InbetweenMark.one, start: 1, end: 2),
      holdIn: AppLanguage.ja,
    );
    final (_, right) = ringAcross(ringed);
    final laid = lettersLaid(ringed);
    expect([for (final (text, _) in laid) text].join(), 'A1止め');
    for (final (text, at) in laid.skip(2)) {
      expect(at, greaterThanOrEqualTo(right - 1e-6), reason: text);
    }
  });
}

Matcher _near(ui.Offset to, double within) => predicate<ui.Offset>(
  (at) => (at - to).distance <= within,
  'within $within of $to',
);
