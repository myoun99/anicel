import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_strata.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';

import '../../helpers/a_company_paper.dart';

/// 🗣️I-197 (유저 2026-12-07): 「불러온 서식은 우리 레이어 층에 맞게 용지
/// 서식쪽 층 바꿔치기하는느낌해서 바닥에 깔수있도록」 — a company's paper is
/// its picture, laid in the form's stratum where the viewer's lines are
/// drawn on its sheets, and the form hears the picture land.
void main() {
  /// The form stratum of a cut printed on [kind], its pictures read by
  /// [imageFor], and what says one landed.
  Future<(RenderCustomPaint, ValueNotifier<int>)> formOf(
    WidgetTester tester, {
    required TimesheetSheet kind,
    required ui.Image? Function(String path) imageFor,
  }) async {
    const cutId = CutId('cut');
    final document = TimesheetDocument.fromCut(
      cut: Cut(
        id: cutId,
        name: '1',
        duration: 24,
        canvasSize: const CanvasSize(width: 1920, height: 1080),
        metadata: CutMetadata(sheetKind: kind),
        layers: const [],
      ),
      projectName: 'P',
      fps: 24,
    );
    final drag = ValueNotifier<TimelineDragPreview?>(null);
    addTearDown(drag.dispose);
    final landed = ValueNotifier<int>(0);
    addTearDown(landed.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 360,
            height: 320,
            child: TimesheetStrata(
              layout: TimesheetDocumentLayout(document: document),
              viewport: CanvasViewport(panX: 0, panY: 0, zoom: 1),
              words: timesheetWordsIn(AppLanguage.ja),
              dragPreview: drag,
              cutId: cutId,
              imageFor: (path, {width}) => imageFor(path),
              imageRepaint: landed,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (
      tester.renderObject<RenderCustomPaint>(
        find.byKey(const ValueKey<String>('timesheet-form-paint')),
      ),
      landed,
    );
  }

  testWidgets('its picture is the form, over the whole page', (tester) async {
    const red = Color(0xFFFF0000);
    final image = (await tester.runAsync(() {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 4, 4),
        Paint()..color = red,
      );
      return recorder.endRecording().toImage(4, 4);
    }))!;
    addTearDown(image.dispose);

    /// The share of page 0's pixels the form stratum of a cut on [kind]
    /// prints red, its pictures read by [imageFor].
    Future<double> redOf(
      TimesheetSheet kind,
      ui.Image? Function(String path) imageFor,
    ) async {
      final document = TimesheetDocument.fromCut(
        cut: Cut(
          id: const CutId('cut'),
          name: '1',
          duration: 24,
          canvasSize: const CanvasSize(width: 1920, height: 1080),
          metadata: CutMetadata(sheetKind: kind),
          layers: const [],
        ),
        projectName: 'P',
        fps: 24,
      );
      final layout = TimesheetDocumentLayout(document: document);
      final page = layout.pageRect(0);
      const width = 48;
      final height = (width * page.height / page.width).floor();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)
        ..scale(width / page.width)
        ..translate(-page.left, -page.top);
      TimesheetDocumentPainter(
        document: document,
        layout: layout,
        face: const TextStyle(),
        words: timesheetWordsIn(AppLanguage.ja),
        layers: SheetStratum.form.layers,
        imageFor: (path, {width}) => imageFor(path),
      ).paint(canvas, layout.documentSize);
      final picture = recorder.endRecording();
      final bytes = (await tester.runAsync(() async {
        final printed = await picture.toImage(width, height);
        final data = await printed.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        printed.dispose();
        return data!.buffer.asUint8List();
      }))!;
      picture.dispose();
      var reds = 0;
      for (var at = 0; at < bytes.length; at += 4) {
        if (bytes[at] == 255 && bytes[at + 1] == 0 && bytes[at + 2] == 0) {
          reds += 1;
        }
      }
      return reds / (width * height);
    }

    expect(
      await redOf(
        aCompanyPaper,
        (path) => path == aCompanyPaperPicture ? image : null,
      ),
      greaterThan(0.9),
    );
    expect(
      await redOf(aCompanyPaper, (_) => null),
      0,
      reason: 'CONTROL: a picture not yet read is not drawn',
    );
    expect(
      await redOf(TimesheetSheetKind.xdtsA3SixSeconds, (_) => image),
      0,
      reason: "CONTROL: the viewer's sheet draws its lines, no picture",
    );
  });

  testWidgets('its values are ours: it ends the cut on our line, and draws '
      "none of the viewer's O.L marks (I-162-Q1: 「XDTS 서식에서만 뷰어 "
      '표기」)', (tester) async {
    /// Whether the values of a cut on [kind], [part] of them alone, print
    /// anything on page 0.
    Future<bool> prints(TimesheetSheet kind, TimesheetContentPart part) async {
      final document = TimesheetDocument.fromCut(
        cutStartFrame: 10,
        transitionSpans: const [
          (start: 6, length: 8, mark: CameraInstructionMarkType.ol),
        ],
        cut: Cut(
          id: const CutId('cut'),
          name: '1',
          duration: 30,
          canvasSize: const CanvasSize(width: 1920, height: 1080),
          metadata: CutMetadata(sheetKind: kind),
          layers: const [],
        ),
        projectName: 'P',
        fps: 24,
      );
      final layout = TimesheetDocumentLayout(document: document);
      final page = layout.pageRect(0);
      const width = 96;
      final height = (width * page.height / page.width).floor();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)
        ..scale(width / page.width)
        ..translate(-page.left, -page.top);
      TimesheetDocumentPainter(
        document: document,
        layout: layout,
        face: const TextStyle(),
        words: timesheetWordsIn(AppLanguage.ja),
        layers: SheetStratum.content.layers,
        contentParts: {part},
      ).paint(canvas, layout.documentSize);
      final picture = recorder.endRecording();
      final bytes = (await tester.runAsync(() async {
        final printed = await picture.toImage(width, height);
        final data = await printed.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        printed.dispose();
        return data!.buffer.asUint8List();
      }))!;
      picture.dispose();
      for (var at = 3; at < bytes.length; at += 4) {
        if (bytes[at] != 0) {
          return true;
        }
      }
      return false;
    }

    const viewer = TimesheetSheetKind.xdtsA3SixSeconds;
    expect(await prints(aCompanyPaper, TimesheetContentPart.cutEnd), isTrue);
    expect(
      await prints(viewer, TimesheetContentPart.cutEnd),
      isFalse,
      reason: 'CONTROL: the viewer ends a column with its own mark',
    );
    expect(
      await prints(aCompanyPaper, TimesheetContentPart.overlaps),
      isFalse,
    );
    expect(
      await prints(viewer, TimesheetContentPart.overlaps),
      isTrue,
      reason: "CONTROL: the viewer's sheet draws its O.L",
    );
  });

  testWidgets("its rows are ours: no viewer's end mark under a column's "
      'last frame', (tester) async {
    /// Whether the ACTION block of a cut on [kind] — one row, a drawing
    /// held its twelve frames — prints anything in the row under them.
    Future<bool> marksUnder(TimesheetSheet kind) async {
      final document = TimesheetDocument.fromCut(
        cut: Cut(
          id: const CutId('cut'),
          name: '1',
          duration: 12,
          canvasSize: const CanvasSize(width: 1920, height: 1080),
          metadata: CutMetadata(sheetKind: kind),
          layers: [
            Layer(
              id: const LayerId('a'),
              name: 'A',
              kind: LayerKind.animation,
              frames: [Frame(id: const FrameId('a1'), duration: 1)],
              timeline: const {
                0: TimelineExposure.drawing(FrameId('a1'), length: 12),
              },
            ),
          ],
        ),
        projectName: 'P',
        fps: 24,
      );
      final layout = TimesheetDocumentLayout(document: document);
      final form = document.xdtsForm!;
      final unit = TimesheetDocumentLayout.rowHeight / form.rowHeight;
      final page = layout.pageRect(0);
      const width = 600;
      final scale = width / page.width;
      final height = (page.height * scale).floor();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)
        ..scale(scale)
        ..translate(-page.left, -page.top);
      TimesheetDocumentPainter(
        document: document,
        layout: layout,
        face: const TextStyle(),
        words: timesheetWordsIn(AppLanguage.ja),
        layers: SheetStratum.content.layers,
        contentParts: const {TimesheetContentPart.action},
      ).paint(canvas, layout.documentSize);
      final picture = recorder.endRecording();
      final bytes = (await tester.runAsync(() async {
        final printed = await picture.toImage(width, height);
        final data = await printed.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        printed.dispose();
        return data!.buffer.asUint8List();
      }))!;
      picture.dispose();
      int across(int formPixels) => (formPixels * unit * scale).round();
      final left = across(form.bodyLeft(0));
      final right = across(form.bodyLeft(0) + form.bodyWidth);
      final top = across(form.rowsTop + form.rowTop(12)) + 1;
      final bottom = across(form.rowsTop + form.rowBottom(12)) - 1;
      for (var y = top; y < bottom; y += 1) {
        for (var x = left; x < right; x += 1) {
          if (bytes[(y * width + x) * 4 + 3] != 0) {
            return true;
          }
        }
      }
      return false;
    }

    expect(await marksUnder(aCompanyPaper), isFalse);
    expect(
      await marksUnder(TimesheetSheetKind.xdtsA3SixSeconds),
      isTrue,
      reason: 'CONTROL: the viewer ends the column with its mark',
    );
  });

  testWidgets('a picture that lands repaints its form — and no other '
      'paper\'s', (tester) async {
    Future<bool> repainted(TimesheetSheet kind) async {
      final (form, landed) = await formOf(
        tester,
        kind: kind,
        imageFor: (_) => null,
      );
      expect(form.debugNeedsPaint, isFalse, reason: 'the premise: settled');
      landed.value += 1;
      return form.debugNeedsPaint;
    }

    expect(await repainted(aCompanyPaper), isTrue);
    expect(await repainted(TimesheetSheetKind.xdtsA3SixSeconds), isFalse);
    expect(await repainted(TimesheetSheetKind.sixSeconds), isFalse);
  });
}
