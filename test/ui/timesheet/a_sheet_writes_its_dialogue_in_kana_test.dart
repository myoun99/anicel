import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/dialogue_reading.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/services/dialogue_reader.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timesheet/paint_timesheet_page.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_paper.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';

import '../../helpers/painted_glyph_boxes.dart';

/// 🗣️I-217 (유저 2026-12-10): 「타임시트에 대사는 히라가나,가타카나로만
/// 써야하고 콘티용지엔 한자로 쓰는데」 — the sheet writes a line in kana, a
/// glyph a row: as many glyphs as the kana has, not the line.
/// A one-second sheet whose SE row holds [frames], each six frames long.
TimesheetDocument _sheetOf(List<Frame> frames) => TimesheetDocument.fromCut(
  cut: Cut(
    id: const CutId('c'),
    name: '1',
    duration: 24,
    canvasSize: const CanvasSize(width: 1920, height: 1080),
    layers: const [],
  ),
  projectName: 'P',
  fps: 24,
  trackSeLayers: [
    Layer(
      id: const LayerId('se'),
      name: 'SE1',
      kind: LayerKind.se,
      frames: frames,
      timeline: {
        for (var index = 0; index < frames.length; index += 1)
          index * 6: TimelineExposure.drawing(frames[index].id, length: 6),
      },
    ),
  ],
  cutStartFrame: 0,
);

void main() {
  /// How many glyphs the sheet's SE column writes for one unnamed block
  /// whose line is [line], read by a hand as [hand].
  int glyphsWritten(String line, SeReading? hand) {
    final sheet = _sheetOf([
      Frame(
        id: const FrameId('s'),
        duration: 6,
        name: line,
        seReading: hand,
      ),
    ]);
    final layout = TimesheetDocumentLayout(document: sheet);
    final column = sheet.columns.indexWhere(
      (column) => column.kind == TimesheetColumnKind.se,
    );
    final left = layout.halfLeft(0, 0) + layout.columnLeftInHalf(column);
    final width = layout.columnWidthFor(TimesheetColumnKind.se);
    final ink = PaintedGlyphBoxes();
    TimesheetDocumentPainter(
      words: timesheetWordsIn(AppLanguage.en),
      face: const TextStyle(),
      document: sheet,
      layout: layout,
    ).paint(ink, Size(layout.paperLeft + layout.paperWidth + 8, 2000));
    return ink.boxes
        .where(
          (box) =>
              box.center.dx >= left &&
              box.center.dx <= left + width &&
              box.center.dy >= layout.halfRowsTop(0),
        )
        .length;
  }

  test('🚨a line with kanji is written in its draft\'s kana', () {
    expect(glyphsWritten('三匹', null), 'さんひき'.length);
  });

  test('a hand\'s reading is written over the draft', () {
    expect(glyphsWritten('三匹', (kana: 'さんびき', line: '三匹')), 4);
    expect(glyphsWritten('一人', (kana: 'ひとり', line: '一人')), 3);
  });

  test('a line in kana is written as it is', () {
    expect(glyphsWritten('やめて', null), 3);
  });

  test('a page\'s lines are read with the dictionary loaded once', () {
    final sheet = _sheetOf([
      Frame(id: const FrameId('a'), duration: 6, name: '猫と犬'),
      Frame(id: const FrameId('b'), duration: 6, name: '空の色'),
    ]);
    final letGoes = DialogueReader.debugLetGoes;
    final recorder = ui.PictureRecorder();
    paintTimesheetPage(
      Canvas(recorder),
      document: sheet,
      layout: TimesheetDocumentLayout(document: sheet),
      pageIndex: 0,
      words: timesheetWordsIn(AppLanguage.en),
      face: const TextStyle(),
      width: 400,
      height: 600,
    );
    recorder.endRecording().dispose();
    expect(DialogueReader.debugLetGoes - letGoes, 1);
  });

  testWidgets('🚨the sheet panel holds the dictionary while it shows, so a '
      'cut it crosses to loads it nothing', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final papers = find.byType(TimesheetPaper).evaluate().length;
    expect(papers, greaterThan(0), reason: '⛔premise: the sheet shows');
    expect(DialogueReader.debugHolders, papers);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(DialogueReader.debugHolders, 0);
  });
}
