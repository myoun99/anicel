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
/// 표기하도록」, drawn as the sheet and the timeline draw it — and the last
/// number's word stands on a line of its own under it (🗣️F-781, 유저
/// 2027-01-01: 「end나 토메 이런건 개행해서 붙이도록」).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  CelNumberLetters letters(
    String text, {
    CelNumberRing? ring,
    CelNumberLastWord? under,
  }) => CelNumberLetters(
    text: text,
    color: 0xFF000000,
    center: CanvasPoint(x: 400, y: 300),
    scale: CanvasPoint(x: 1, y: 1),
    ring: ring,
    under: under,
  );

  /// Each letter [of] lays, its box's left and the line it stands on.
  List<(String, double, double)> lettersOn(CelNumberLetters of) => [
    for (final layer in celNumberShapes(of)!.layers)
      for (final shape in layer.shapes)
        if (shape case CanvasLetterClusters(:final clusters))
          for (final (:text, :left, :baseline) in clusters)
            (text, left, baseline),
  ];

  /// Each letter [of] lays, and where its box's left stands.
  List<(String, double)> lettersLaid(CelNumberLetters of) => [
    for (final (text, left, _) in lettersOn(of)) (text, left),
  ];

  /// The lines [of] lays, top to bottom, each its letters run together.
  List<String> linesOf(CelNumberLetters of) {
    final lines = <double, String>{};
    for (final (text, _, baseline) in lettersOn(of)) {
      lines[baseline] = '${lines[baseline] ?? ''}$text';
    }
    return [
      for (final at in lines.keys.toList()..sort()) lines[at]!,
    ];
  }

  const end = (holdIn: null);
  const held = (holdIn: AppLanguage.ja);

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

  test('the word under the last number: end, or the sheet\'s hold word in '
      'its notation', () {
    for (final notation in AppLanguage.values) {
      expect(
        celNumberWordUnder(letters('A1', under: (holdIn: notation))),
        timesheetWordsIn(notation).hold,
      );
    }
    expect(celNumberWordUnder(letters('A1', under: held)), '止め');
    expect(celNumberWordUnder(letters('A1', under: end)), 'end');
    expect(celNumberWordUnder(letters('A1')), isNull);
  });

  test('it stands on the next line, its middle under the number\'s — ringed '
      'or not', () {
    const ring = (mark: InbetweenMark.one, start: 1, end: 3);
    for (final ringed in [null, ring]) {
      for (final (under, word) in [(end, 'end'), (held, '止め')]) {
        final last = letters('B14', ring: ringed, under: under);
        expect(linesOf(last), ['B14', word], reason: '$ringed');
        final number = celNumberBox(letters('B14', ring: ringed));
        final both = celNumberBox(last);
        expect(both.height, greaterThan(number.height));
        expect(both.center.dx, closeTo(number.center.dx, 1));
      }
    }
  });

  test('a number stands where it did with no word under it: a row\'s cels are '
      'numbered in one place, its last among them', () {
    const ring = (mark: InbetweenMark.one, start: 1, end: 3);
    for (final ringed in [null, ring]) {
      List<(double, double)> numberIn(CelNumberLetters of) {
        final [_, _, _, _, dx, dy] = celNumberShapes(of)!.stand;
        return [
          for (final (_, left, baseline) in lettersOn(of).take(3))
            (left + dx, baseline + dy),
        ];
      }

      expect(
        numberIn(letters('B14', ring: ringed, under: end)),
        numberIn(letters('B14', ring: ringed)),
      );
    }
  });

  test('what its plate covers holds the word under it', () {
    final last = letters('B14', under: end);
    final number = letters('B14');
    expect(
      celNumberExtent(last).bottom,
      greaterThan(celNumberExtent(number).bottom),
    );
    expect(
      celNumberExtent(last).contains(celNumberBox(last).bottomCenter),
      isTrue,
    );
  });

  test('the ring stands under the number alone — what is before it and after '
      'it outside', () {
    final ringed = letters(
      'A25b',
      ring: (mark: InbetweenMark.one, start: 1, end: 3),
    );
    expect(ringOf(ringed), hasLength(2), reason: 'its outside, and its hole');
    final (left, right) = ringAcross(ringed);
    final laid = lettersLaid(ringed);
    expect([for (final (text, _) in laid) text].join(), 'A25b');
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
    final bare = celNumberBox(letters('A25'));
    final ringed = celNumberBox(
      letters('A25', ring: (mark: InbetweenMark.one, start: 1, end: 3)),
    );
    expect(ringed.width, greaterThan(bare.width));
    expect(ringed.height, greaterThan(bare.height));
    expect(ringed.center, _near(bare.center, 0.5), reason: 'still centred');
  });

  test('the last number\'s word stands clear under its ring', () {
    final ringed = letters(
      'A1',
      ring: (mark: InbetweenMark.one, start: 1, end: 2),
      under: held,
    );
    final foot = [for (final corner in ringOf(ringed).first) corner.dy]
        .reduce((a, b) => a > b ? a : b);
    for (final (text, _, baseline) in lettersOn(ringed).skip(2)) {
      expect(baseline, greaterThan(foot), reason: text);
    }
  });
}

Matcher _near(ui.Offset to, double within) => predicate<ui.Offset>(
  (at) => (at - to).distance <= within,
  'within $within of $to',
);
