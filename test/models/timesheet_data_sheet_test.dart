import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';

import '../helpers/a_company_paper.dart';
import '../helpers/run_edge_fixtures.dart';

/// UI-R24 #1: the DATA sheet — the timesheet's export-source view. Ghost
/// chains render VERBATIM (the per-entry labels XDTS/TDTS write) instead
/// of the notation shorthand; holds stay holds (labels never tile down
/// held rows).
Layer _repeatLayer() {
  final layer = Layer(
    id: const LayerId('a'),
    name: 'A',
    frames: [
      Frame(id: const FrameId('c1'), name: '1', duration: 1),
      Frame(id: const FrameId('c2'), name: '2', duration: 1),
    ],
    timeline: const {
      0: TimelineExposure.drawing(FrameId('c1'), length: 2),
      2: TimelineExposure.drawing(
        FrameId('c2'),
        length: 2,
        endEdge: repeatMark,
      ),
    },
  );
  return rederiveRunBehaviors(layer, drawnFrameCount: 12);
}

TimesheetDocument _document(Layer layer, {required bool dataSheet}) {
  return TimesheetDocument.fromCut(
    cut: Cut(
      id: const CutId('cut-1'),
      name: 'Cut 1',
      layers: [layer],
      duration: 12,
      canvasSize: const CanvasSize(width: 1280, height: 720),
    ),
    projectName: 'Project',
    fps: 24,
    dataSheet: dataSheet,
  );
}

void main() {
  test('a rear repeat prints the NOTATION word normally and the VERBATIM '
      'export labels in DATA mode — holds stay holds, never tiled', () {
    final layer = _repeatLayer();
    // The derived timeline: 1(2) 2(2) then repeat ghosts 1(2) 2(2)…
    expect(layer.timeline[4]!.ghost, isTrue);

    final notation = _document(layer, dataSheet: false).columns.first.cells;
    expect(notation[0].kind, TimesheetCellKind.drawing);
    expect(notation[0].label, '1');
    expect(notation[4].kind, TimesheetCellKind.repeatStart);
    expect(notation[5].kind, TimesheetCellKind.repeatSpan);

    final data = _document(layer, dataSheet: true).columns.first.cells;
    // The authored blocks are untouched…
    expect(data[0].kind, TimesheetCellKind.drawing);
    expect(data[0].label, '1');
    expect(data[2].label, '2');
    // …and the ghost chain prints its concrete per-entry labels exactly
    // where XDTS writes its value changes.
    expect(data[4].kind, TimesheetCellKind.drawing);
    expect(data[4].label, '1');
    expect(data[6].kind, TimesheetCellKind.drawing);
    expect(data[6].label, '2');
    expect(data[8].label, '1');
    expect(data[10].label, '2');
    // Held rows remain HELD — the label never tiles down the hold.
    expect(data[1].kind, TimesheetCellKind.held);
    expect(data[5].kind, TimesheetCellKind.held);
  });

  test('R26 #26: a rear HOLD prints the hold word normally and, in DATA '
      'mode, ONE cel at the run start with held rows after it', () {
    var layer = Layer(
      id: const LayerId('h'),
      name: 'H',
      frames: [
        Frame(
          id: const FrameId('cel'),
          name: '1',
          duration: 1,
        ),
      ],
      timeline: const {
        0: TimelineExposure.drawing(
          FrameId('cel'),
          length: 2,
          endEdge: holdMark,
        ),
      },
    );
    layer = rederiveRunBehaviors(layer, drawnFrameCount: 12);
    expect(layer.timeline[2]!.ghost, isTrue);

    final notation = _document(layer, dataSheet: false).columns.first.cells;
    // The hold word starts RIGHT AFTER the cel's first row (UI-R25 #1):
    // 1止め — the block's own held row joins the word span, and the rest
    // of the column is blank paper.
    expect(notation[1].kind, TimesheetCellKind.holdStart);
    expect(notation[1].spanLength, 11);
    expect(notation[2].kind, TimesheetCellKind.empty);

    final data = _document(layer, dataSheet: true).columns.first.cells;
    // R26 #26: a hold is the SAME cel exposed longer — the real data is
    // ONE drawing at row 0 held to the cut end, never a second label at
    // the ghost's start.
    expect(data[0].kind, TimesheetCellKind.drawing);
    expect(data[0].label, '1');
    expect(data[0].spanLength, 12, reason: 'the run swallows the hold');
    for (var row = 1; row < 12; row += 1) {
      expect(data[row].kind, TimesheetCellKind.held, reason: 'row $row');
      expect(data[row].label, isNull, reason: 'row $row prints no cel');
    }
  });

  test('🗣️F-647 ③: a rear HOLD after a layer\'s LAST cel of many is that cel '
      'held to the end on the NOTATION sheet as on the DATA sheet — its '
      'stretch line runs on', () {
    var layer = Layer(
      id: const LayerId('e'),
      name: 'E',
      frames: [
        Frame(id: const FrameId('c1'), name: '1', duration: 1),
        Frame(id: const FrameId('c2'), name: '2', duration: 1),
      ],
      timeline: const {
        0: TimelineExposure.drawing(FrameId('c1'), length: 2),
        2: TimelineExposure.drawing(
          FrameId('c2'),
          length: 2,
          endEdge: holdMark,
        ),
      },
    );
    layer = rederiveRunBehaviors(layer, drawnFrameCount: 12);
    expect(layer.timeline[4]!.ghost, isTrue, reason: '⛔premise');

    for (final dataSheet in [false, true]) {
      final cells = _document(layer, dataSheet: dataSheet).columns.first.cells;
      final sheet = dataSheet ? 'data' : 'notation';
      expect(cells[2].label, '2', reason: sheet);
      expect(cells[2].spanLength, 10, reason: '$sheet: the run swallows it');
      for (var row = 3; row < 12; row += 1) {
        expect(
          (cells[row].kind, cells[row].spanOffset),
          (TimesheetCellKind.held, row - 2),
          reason: '$sheet, row $row',
        );
      }
    }
  });

  test('R26 #26: a FRONT + REAR hold around one block is ONE cel in DATA '
      'mode — the label prints at the fused run start only', () {
    var layer = Layer(
      id: const LayerId('h'),
      name: 'H',
      frames: [
        Frame(
          id: const FrameId('cel'),
          name: '1',
          duration: 1,
        ),
      ],
      timeline: const {
        4: TimelineExposure.drawing(
          FrameId('cel'),
          length: 2,
          startEdge: holdMark,
          endEdge: holdMark,
        ),
      },
    );
    layer = rederiveRunBehaviors(layer, drawnFrameCount: 12);

    final data = _document(layer, dataSheet: true).columns.first.cells;
    final drawingRows = [
      for (var row = 0; row < 12; row += 1)
        if (data[row].kind == TimesheetCellKind.drawing) row,
    ];
    expect(
      drawingRows,
      <int>[0],
      reason: 'one cel, at the first row of the fused run',
    );
    expect(data[0].label, '1');
    for (var row = 1; row < 12; row += 1) {
      expect(data[row].kind, TimesheetCellKind.held, reason: 'row $row');
    }
  });

  for (final dotMark in InbetweenMark.values) {
  test('🗣️an UNNAMED cel keeps its mark through the fused run, and a dotted '
      'row keeps its dot — one mark as data (유저 2026-09-24), whichever of '
      'the two it wears (I-130: $dotMark)', () {
    var layer = Layer(
      id: const LayerId('h'),
      name: 'H',
      frames: [Frame(id: const FrameId('cel'), duration: 1)],
      timeline: {
        4: TimelineExposure.drawing(
          const FrameId('cel'),
          length: 3,
          breakdownMarks: {1: dotMark},
          startEdge: holdMark,
          endEdge: holdMark,
        ),
      },
    );
    layer = rederiveRunBehaviors(layer, drawnFrameCount: 12);

    final data = _document(layer, dataSheet: true).columns.first.cells;
    expect(data[0].kind, TimesheetCellKind.drawing, reason: '⛔전제');
    expect(data[0].mark, unnamedDrawingMark, reason: 'the head wears it');
    expect(data[0].label, isEmpty, reason: 'and writes no word');
    expect(data[5].kind, TimesheetCellKind.mark, reason: 'the block dot');
    expect(data[5].mark, dotMark);
    for (final row in [1, 4, 6, 7, 11]) {
      expect(data[row].kind, TimesheetCellKind.held, reason: 'row $row');
      expect(data[row].mark, isNull, reason: 'row $row');
    }
  });
  }

  // 🗣️F-453 (유저 2026-10-23): 「타임시트패널의 셀란은 항상 데이터시트임.
  // 데이터시트 표기시트를 따르지않음. 데이터시트 고정이 업계 기본이기때문」.
  test('the CELL block prints its data on a NOTATION sheet too; the ACTION '
      'block prints the notation', () {
    final action = _repeatLayer();
    final douga = _repeatLayer().copyWith(
      id: const LayerId('d'),
      name: 'D',
      mark: const LayerMark(process: LayerProcess.inbetween),
    );
    final document = TimesheetDocument.fromCut(
      cut: Cut(
        id: const CutId('cut-1'),
        name: 'Cut 1',
        layers: [action, douga],
        duration: 12,
        canvasSize: const CanvasSize(width: 1280, height: 720),
      ),
      projectName: 'Project',
      fps: 24,
    );
    List<TimesheetCell> cellsOf(LayerId id) =>
        document.columns.singleWhere((column) => column.layerId == id).cells;

    expect(
      document.columns.singleWhere((c) => c.layerId == douga.id).kind,
      TimesheetColumnKind.cel,
      reason: '⛔전제: a 動画 row takes the CELL block',
    );
    expect(cellsOf(action.id)[4].kind, TimesheetCellKind.repeatStart);
    expect(cellsOf(douga.id)[4].kind, TimesheetCellKind.drawing);
    expect(cellsOf(douga.id)[4].label, '1');
    expect(cellsOf(douga.id)[6].label, '2');
  });

  // I-162-Q1 (유저 2026-11-05): 「XDTS 서식에서만 뷰어 표기」 — the viewer
  // writes its own リピート from the values.
  test('an XDTS sheet prints the ACTION block\'s data on a NOTATION sheet '
      'too — its notation is the viewer\'s', () {
    TimesheetDocument on(TimesheetSheet kind) => TimesheetDocument.fromCut(
      cut: Cut(
        id: const CutId('cut-1'),
        name: 'Cut 1',
        layers: [_repeatLayer()],
        duration: 12,
        canvasSize: const CanvasSize(width: 1280, height: 720),
        metadata: CutMetadata(sheetKind: kind),
      ),
      projectName: 'Project',
      fps: 24,
    );

    final xdts = on(TimesheetSheetKind.xdtsA3SixSeconds);
    expect(xdts.xdtsForm, isNotNull, reason: '⛔전제: the viewer\'s form');
    final cells = xdts.columns.first.cells;
    expect(cells[4].kind, TimesheetCellKind.drawing);
    expect(cells[4].label, '1');
    expect(cells[6].label, '2');
    expect(
      on(TimesheetSheetKind.sixSeconds).columns.first.cells[4].kind,
      TimesheetCellKind.repeatStart,
      reason: 'our own sheet keeps its words',
    );
    expect(
      on(aCompanyPaper).columns.first.cells[4].kind,
      TimesheetCellKind.repeatStart,
      reason: "a company's paper is no XDTS sheet: it writes ours (I-197)",
    );
  });
}
