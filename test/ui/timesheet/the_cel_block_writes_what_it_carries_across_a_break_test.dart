import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';

/// 🗣️I-207 (유저 2026-12-09): 「업계에서 셀란은 페이지 넘어갈때(같은 페이지
/// 내에서 칸이 옆으로 넘어갈때도 마찬가지), 시작부분에 현재 비쳐지고있는
/// 번호를 그리는게 룰 … 67코마가 x일때도 마찬가지. 73코마에 x를 그림. 이는
/// 표기만 이렇게 하는것 … 그리고 추가로 x 이후는 포녹6초시트처럼 뒤 칸을
/// 물결표시로 채움」.
///
/// On the 6-second sheet a column turns at frame 72 (its 73rd コマ): the
/// CELL block's first row there writes the drawing it still shows — or the
/// × of the run of nothing it is in — and a run of nothing waves down its
/// rows past the ×. The ACTION block keeps its own (F-430).
void main() {
  const held = LayerId('cel-held');
  const nothing = LayerId('cel-nothing');
  const keyNothing = LayerId('key-nothing');

  /// A row — the CELL block's where [cel] — of the drawings 29, 30 and 31
  /// standing on [timeline].
  Layer row(
    LayerId id, {
    required Map<int, TimelineExposure> timeline,
    bool cel = true,
  }) => Layer(
    id: id,
    name: id.value,
    kind: LayerKind.animation,
    mark: cel
        ? const LayerMark(process: LayerProcess.inbetween)
        : LayerMark.none,
    frames: [
      Frame(id: FrameId('${id.value}-1'), duration: 1, name: '29'),
      Frame(id: FrameId('${id.value}-2'), duration: 1, name: '30'),
      Frame(id: FrameId('${id.value}-3'), duration: 1, name: '31'),
    ],
    timeline: timeline,
  );

  /// The second drawing — or the [second] — held from frame 66 through the
  /// column's turn; and nothing from frame 60 to frame 100.
  Map<int, TimelineExposure> heldAcross(LayerId id, {int second = 2}) => {
    0: TimelineExposure.drawing(FrameId('${id.value}-1'), length: 66),
    66: TimelineExposure.drawing(FrameId('${id.value}-$second'), length: 54),
  };
  Map<int, TimelineExposure> nothingAcross(LayerId id) => {
    0: TimelineExposure.drawing(FrameId('${id.value}-1'), length: 60),
    100: TimelineExposure.drawing(FrameId('${id.value}-2'), length: 50),
  };

  TimesheetDocument sheet({int second = 2}) => TimesheetDocument.fromCut(
    cut: Cut(
      id: const CutId('cut'),
      name: '1',
      duration: 150,
      canvasSize: const CanvasSize(width: 1920, height: 1080),
      layers: [
        row(held, timeline: heldAcross(held, second: second)),
        row(nothing, timeline: nothingAcross(nothing)),
        row(keyNothing, timeline: nothingAcross(keyNothing), cel: false),
      ],
    ),
    projectName: 'P',
    fps: 24,
  );

  /// The cell of [layer]'s column on [row] of page 0's [half].
  Rect cellOf(TimesheetDocumentLayout layout, LayerId layer, int row,
      {int half = 1}) {
    final columns = layout.document.columns;
    final column = columns.indexWhere((column) => column.layerId == layer);
    final left = layout.halfLeft(0, half) + layout.columnLeftInHalf(column);
    final rows = layout.halfRows(0);
    return Rect.fromLTRB(
      left,
      rows.topOf(row),
      left + layout.columnWidthFor(columns[column].kind),
      rows.bottomOf(row),
    );
  }

  /// How many pixels of [layer]'s cell on [row] of the second column the
  /// values print off its middle line — a word or a wave, never a stretch
  /// line — read four to a unit, a row's edges left out.
  Future<int> offTheLine(
    WidgetTester tester,
    LayerId layer,
    int row,
  ) async {
    final document = sheet();
    final layout = TimesheetDocumentLayout(document: document);
    final cell = cellOf(layout, layer, row);
    const scale = 4.0;
    final width = (cell.width * scale).floor();
    final height = (cell.height * scale).floor();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..scale(scale)
      ..translate(-cell.left, -cell.top);
    TimesheetDocumentPainter(
      document: document,
      layout: layout,
      face: const TextStyle(),
      words: timesheetWordsIn(AppLanguage.ja),
      layers: SheetStratum.content.layers,
      contentParts: const {
        TimesheetContentPart.action,
        TimesheetContentPart.cel,
      },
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
    var off = 0;
    for (var y = 3; y < height - 3; y += 1) {
      for (var x = 0; x < width; x += 1) {
        final fromTheMiddle = (x + 0.5 - width / 2).abs();
        if (fromTheMiddle > 4 && bytes[(y * width + x) * 4 + 3] != 0) {
          off += 1;
        }
      }
    }
    return off;
  }

  testWidgets('the CELL block\'s first row past the turn writes the drawing '
      'it still shows, then its line goes on', (tester) async {
    expect(await offTheLine(tester, held, 0), greaterThan(0));
    expect(
      await offTheLine(tester, held, 1),
      0,
      reason: 'CONTROL: a held row past it is its line alone',
    );
  });

  testWidgets('in a run of nothing it writes the × — and waves down every '
      'row past it, where the ACTION block keeps its stretch line', (
    tester,
  ) async {
    expect(await offTheLine(tester, nothing, 0), greaterThan(0));
    for (final wave in [1, 2, 10]) {
      expect(
        await offTheLine(tester, nothing, wave),
        greaterThan(0),
        reason: 'row $wave waves',
      );
    }
    expect(
      await offTheLine(tester, keyNothing, 0),
      0,
      reason: 'the ACTION block carries nothing across (I-207 is the '
          'CELL block\'s)',
    );
    expect(
      await offTheLine(tester, keyNothing, 1),
      0,
      reason: 'the ACTION block\'s run past an × is its line (F-430)',
    );
  });

  test('what the turn writes is in the print a drag is compared by: the '
      'head it carries is read from the column before', () {
    Object printOf(TimesheetDocument document) {
      final layout = TimesheetDocumentLayout(document: document);
      return timesheetDragPrint(
        document: document,
        layout: layout,
        // The second column's first rows alone: frame 66 is far above.
        shown: cellOf(layout, held, 0).expandToInclude(
          cellOf(layout, held, 3),
        ),
        cutId: const CutId('cut'),
        preview: null,
      );
    }

    expect(printOf(sheet()), isNot(printOf(sheet(second: 3))));
    expect(
      printOf(sheet()),
      printOf(sheet()),
      reason: 'CONTROL: the same sheet prints the same',
    );
  });
}
