import 'dart:ui' as ui;

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-29: 「우리서식에도 로고 찍을수있게는 하되 딱히 없는걸
/// 기본값으로」 — the work's logo in the last box of our own sheet's head,
/// where the format puts it in; without it the head is what it was.
void main() {
  const path = 'logo.png';

  TimesheetDocumentLayout sheet({
    bool puts = true,
    String? logo = path,
    TimesheetSheetKind kind = TimesheetSheetKind.sixSeconds,
    Set<TimesheetHeaderField> hidden = const {},
  }) => TimesheetDocumentLayout(
    document: TimesheetDocument.fromCut(
      cut: Cut(
        id: const CutId('cut'),
        name: '12',
        duration: 24 * 14,
        canvasSize: const CanvasSize(width: 1920, height: 1080),
        metadata: CutMetadata(sheetKind: kind),
        layers: const [],
      ),
      projectName: 'P',
      fps: 24,
      info: TimesheetInfo(
        logoAssetPath: logo,
        sheetLogo: puts,
        hiddenFields: hidden,
      ),
    ),
  );

  List<Rect> boxes(TimesheetDocumentLayout layout) => [
    for (final box in layout.headerFieldBoxes(0)) box.rect,
  ];

  test('the format puts it in, and the box is the last of the head', () {
    for (final kind in [
      TimesheetSheetKind.sixSeconds,
      TimesheetSheetKind.threeSeconds,
    ]) {
      final layout = sheet(kind: kind);
      final band = layout.headerBandRect(0);
      final logo = layout.logoBoxRect(0)!;
      expect(layout.document.printedLogo, path);
      expect(
        (logo.top, logo.right, logo.bottom),
        (band.top, band.right, band.bottom),
      );
      expect(boxes(layout).first.left, band.left);
      expect(boxes(layout).last.right, logo.left);
      expect(logo.width, greaterThan(logo.height), reason: '$kind');
      expect(
        layout.logoBoxRect(1)!.top - layout.headerBandRect(1).top,
        0,
        reason: 'every page has it',
      );
    }
  });

  test('its box is as wide whichever others are shown', () {
    expect(
      sheet(hidden: {TimesheetHeaderField.title}).logoBoxRect(0),
      sheet().logoBoxRect(0),
    );
    expect(
      sheet(hidden: {...TimesheetHeaderField.values}).logoBoxRect(0),
      sheet().logoBoxRect(0),
    );
  });

  test('not put in, or in a work with none, the head is what it was', () {
    final plain = sheet(puts: false, logo: null);
    for (final layout in [sheet(puts: false), sheet(logo: null)]) {
      expect(layout.document.printedLogo, isNull);
      expect(layout.logoBoxRect(0), isNull);
      expect(boxes(layout), boxes(plain));
    }
    expect(boxes(plain).last.right, plain.headerBandRect(0).right);
  });

  test('an XDTS sheet prints it in its own place, whatever the format says', () {
    for (final puts in [true, false]) {
      final layout = sheet(
        kind: TimesheetSheetKind.xdtsA3SixSeconds,
        puts: puts,
      );
      expect(layout.document.printedLogo, path);
      expect(layout.logoBoxRect(0), isNull);
    }
  });

  group('printed', () {
    const red = Color(0xFFFF0000);

    /// A logo of [size], red all over.
    Future<ui.Image> mark(Size size) {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(Offset.zero & size, Paint()..color = red);
      return recorder.endRecording().toImage(
        size.width.round(),
        size.height.round(),
      );
    }

    /// Where the head of [layout]'s first page is red, printed a pixel to a
    /// unit — null where nothing is.
    Future<Rect?> redIn(
      TimesheetDocumentLayout layout,
      ui.Image logo, {
      Set<TimesheetContentPart>? parts,
      Set<SheetPaintLayer>? layers,
    }) async {
      final page = layout.pageRect(0);
      final recorder = ui.PictureRecorder();
      TimesheetDocumentPainter(
        words: timesheetWordsIn(AppLanguage.ja),
        face: const TextStyle(),
        document: layout.document,
        layout: layout,
        layers: layers,
        contentParts: parts,
        imageFor: (asked, {width}) => asked == path ? logo : null,
      ).paint(Canvas(recorder), layout.documentSize);
      final width = page.right.ceil();
      final height = layout.memoBandRect(0).bottom.ceil();
      final image = await recorder.endRecording().toImage(width, height);
      final bytes = (await image.toByteData())!;
      Rect? found;
      for (var y = 0; y < height; y += 1) {
        for (var x = 0; x < width; x += 1) {
          final at = (y * width + x) * 4;
          if (bytes.getUint8(at) > 200 &&
              bytes.getUint8(at + 1) < 40 &&
              bytes.getUint8(at + 2) < 40 &&
              bytes.getUint8(at + 3) > 200) {
            final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
            found = found?.expandToInclude(pixel) ?? pixel;
          }
        }
      }
      return found;
    }

    testWidgets('🎯as large as its box takes, its shape kept, in the middle', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final layout = sheet();
        final box = layout.logoBoxRect(0)!;
        for (final size in [const Size(300, 60), const Size(60, 120)]) {
          final red = (await redIn(layout, await mark(size)))!;
          expect(red.width / red.height, closeTo(size.aspectRatio, 0.2));
          expect(red.center.dx, closeTo(box.center.dx, 1.5));
          expect(red.center.dy, closeTo(box.center.dy, 1.5));
          expect(box.deflate(4).contains(red.topLeft), isTrue);
          expect(box.deflate(4).contains(red.bottomRight), isTrue);
          expect(
            red.width > box.width - 20 || red.height > box.height - 20,
            isTrue,
            reason: 'it fills its box one way: $red in $box',
          );
        }
      });
    });

    testWidgets('its box is ruled as the others are, by the form', (
      tester,
    ) async {
      await tester.runAsync(() async {
        // No field shown: the line at its left is its own, not the last's.
        final layout = sheet(hidden: {...TimesheetHeaderField.values});
        final recorder = ui.PictureRecorder();
        TimesheetDocumentPainter(
          words: timesheetWordsIn(AppLanguage.ja),
          face: const TextStyle(),
          document: layout.document,
          layout: layout,
          layers: {SheetPaintLayer.form},
        ).paint(Canvas(recorder), layout.documentSize);
        final width = layout.pageRect(0).right.ceil();
        final image = await recorder.endRecording().toImage(
          width,
          layout.memoBandRect(0).bottom.ceil(),
        );
        final bytes = (await image.toByteData())!;
        int inkAt(double x, double y) =>
            bytes.getUint8((y.floor() * width + x.floor()) * 4 + 3);

        final box = layout.logoBoxRect(0)!;
        for (final x in [box.left, box.right - 0.6]) {
          expect(
            inkAt(x - 0.5, box.center.dy) + inkAt(x + 0.5, box.center.dy),
            greaterThan(100),
            reason: 'a line down at $x',
          );
        }
        expect(inkAt(box.center.dx, box.center.dy), 0, reason: 'empty');
      });
    });

    testWidgets('as the logo of the values, and no part else', (tester) async {
      await tester.runAsync(() async {
        final logo = await mark(const Size(100, 50));
        final layout = sheet();
        expect(
          await redIn(layout, logo, parts: {TimesheetContentPart.logo}),
          isNotNull,
        );
        expect(
          await redIn(layout, logo, parts: {TimesheetContentPart.header}),
          isNull,
        );
        expect(
          await redIn(layout, logo, layers: {SheetPaintLayer.form}),
          isNull,
          reason: 'the form is its boxes alone',
        );
        expect(await redIn(sheet(puts: false), logo), isNull);
      });
    });
  });
}
