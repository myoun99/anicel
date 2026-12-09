// THE 3-SECOND SHEET (유저 2026-09-25, 사진 TOEI_3sec; 「se나 캠은 우리
// 규칙대로」, timesheet-sheet-capacity-Q1 「3초 시트로 고정(6초 끔)」,
// timesheet-sheet-kind-scope-Q1 「컷마다 따로」): a cut keeps its own paper;
// the 3-second sheet is one strip of 72 rows across the same paper, its
// cells as wide as the 6-second sheet's and as many as fit — 19 ACTION and
// 19 CELL columns (유저 2026-10-08, F-252: 「셀 칸 하나 가로길이
// 유지한채로 그만큼 칸 더 많이 만들도록」; ↩️12 and 12 printed wider,
// timesheet-3s-columns-Q1); a cut with more cel rows in either block than
// the 6-second strip's eight prints on it whatever it chose.
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/sheet_paper.dart';
import 'package:anicel/src/models/sheet_sources.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/user_sheet_form.dart';
import 'package:anicel/src/models/xdts_sheet_form.dart';
import 'package:anicel/src/models/xdts_viewer_sheet.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';

/// A cut of [cels] ACTION rows and [inbetweens] 動画 ones, the CELL
/// block's (F-406).
Cut _cut({
  required int cels,
  int inbetweens = 0,
  TimesheetSheet kind = TimesheetSheetKind.sixSeconds,
}) => Cut(
  id: const CutId('cut'),
  name: '1',
  duration: 24,
  canvasSize: const CanvasSize(width: 1920, height: 1080),
  metadata: CutMetadata(sheetKind: kind),
  layers: [
    for (var index = 0; index < cels; index += 1)
      Layer(
        id: LayerId('cel-$index'),
        name: String.fromCharCode(65 + index),
        frames: const [],
      ),
    for (var index = 0; index < inbetweens; index += 1)
      Layer(
        id: LayerId('inbetween-$index'),
        name: 'IB$index',
        mark: const LayerMark(process: LayerProcess.inbetween),
        frames: const [],
      ),
  ],
);

TimesheetDocument _sheet(Cut cut) =>
    TimesheetDocument.fromCut(cut: cut, projectName: 'P', fps: 24);

int _count(TimesheetDocument document, TimesheetColumnKind kind) =>
    document.columns.where((column) => column.kind == kind).length;

void main() {
  test('a cut keeps its own paper — the 6-second sheet unless it says '
      'otherwise, written to the file only when it does', () {
    expect(const CutMetadata().sheetKind, TimesheetSheetKind.sixSeconds);
    expect(const CutMetadata().toJson().containsKey('sheetKind'), isFalse);

    const three = CutMetadata(sheetKind: TimesheetSheetKind.threeSeconds);
    expect(three.toJson()['sheetKind'], '3s');
    expect(CutMetadata.fromJson(three.toJson()), three);
    expect(three, isNot(const CutMetadata()));
  });

  test('the 3-second sheet is a page of 72 rows in ONE strip, 19 ACTION and '
      '19 CELL columns; SE and CAM keep our own rule', () {
    final three = _sheet(_cut(cels: 3, kind: TimesheetSheetKind.threeSeconds));
    final six = _sheet(_cut(cels: 3));

    expect(three.sheetKind, TimesheetSheetKind.threeSeconds);
    expect((three.pageFrameCount, three.halfFrameCount), (72, 72));
    expect(
      (
        _count(three, TimesheetColumnKind.action),
        _count(three, TimesheetColumnKind.cel),
      ),
      (19, 19),
    );
    expect(six.sheetKind, TimesheetSheetKind.sixSeconds);
    expect((six.pageFrameCount, six.halfFrameCount), (144, 72));
    expect(
      (
        _count(six, TimesheetColumnKind.action),
        _count(six, TimesheetColumnKind.cel),
      ),
      (8, 8),
    );
    for (final kind in [TimesheetColumnKind.se, TimesheetColumnKind.camera]) {
      expect(_count(three, kind), _count(six, kind), reason: '$kind');
    }
  });

  test('a cut with more cel rows in either block than the 6-second strip '
      'holds prints on the 3-second sheet whatever it chose — past '
      'nineteen that block grows, the other does not', () {
    expect(_sheet(_cut(cels: 8)).sheetKind, TimesheetSheetKind.sixSeconds);
    expect(_sheet(_cut(cels: 9)).sheetKind, TimesheetSheetKind.threeSeconds);
    // F-406: the paper holds its wider block, not the two together.
    expect(
      _sheet(_cut(cels: 8, inbetweens: 8)).sheetKind,
      TimesheetSheetKind.sixSeconds,
    );
    expect(
      _sheet(_cut(cels: 1, inbetweens: 9)).sheetKind,
      TimesheetSheetKind.threeSeconds,
    );
    expect(
      sheetKindRefusal(TimesheetSheetKind.sixSeconds, celColumns: 8, fps: 24),
      isNull,
    );
    expect(
      sheetKindRefusal(TimesheetSheetKind.sixSeconds, celColumns: 9, fps: 24),
      TimesheetSheetRefusal.celColumns,
    );
    for (final kind in TimesheetSheetKind.values) {
      if (kind != TimesheetSheetKind.sixSeconds) {
        expect(
          sheetKindRefusal(kind, celColumns: 40, fps: 24),
          isNull,
          reason: '$kind widens for them',
        );
      }
    }

    final crowded = _sheet(_cut(cels: 21));
    expect(_count(crowded, TimesheetColumnKind.action), 21);
    expect(_count(crowded, TimesheetColumnKind.cel), 19);
    final crowdedCells = _sheet(_cut(cels: 2, inbetweens: 21));
    expect(_count(crowdedCells, TimesheetColumnKind.action), 19);
    expect(_count(crowdedCells, TimesheetColumnKind.cel), 21);
  });

  test('🚨the 3-second sheet keeps the 6-second sheet\'s cell width, on '
      'the paper too, and prints as many cells as the two halves span — a '
      'twentieth would not fit', () {
    final six = TimesheetDocumentLayout(document: _sheet(_cut(cels: 3)));
    final three = TimesheetDocumentLayout(
      document: _sheet(_cut(cels: 3, kind: TimesheetSheetKind.threeSeconds)),
    );

    expect(three.halfStrips, [(half: 0, rowCount: 72)]);
    expect(six.halfStrips, hasLength(2));
    for (final kind in TimesheetColumnKind.values) {
      expect(
        three.columnWidthFor(kind),
        six.columnWidthFor(kind),
        reason: '$kind',
      );
    }
    expect(
      three.paperScale,
      six.paperScale,
      reason: 'the same rows on the same paper: a cell is as wide there too',
    );
    const cellPair =
        TimesheetDocumentLayout.actionColumnWidth +
        TimesheetDocumentLayout.celColumnWidth;
    expect(three.formWidth, lessThanOrEqualTo(six.formWidth));
    expect(
      three.formWidth + cellPair,
      greaterThan(six.formWidth),
      reason: 'one more ACTION and CELL pair would run past the halves',
    );
    // Frame 80: the second page's ninth row on the 3-second sheet, the
    // first page's right half on the 6-second one.
    expect(three.positionOfFrame(80), (page: 1, half: 0, row: 8));
    expect(six.positionOfFrame(80), (page: 0, half: 1, row: 8));
  });

  // I-81-Q1 (유저 2026-10-30): the timeline's page view 「그 컷의 X시트
  // 장을 따른다」 — the page the cut's sheet prints, crowded cels included.
  test('the page the timeline counts by is the page the sheet prints', () {
    for (final cut in [
      _cut(cels: 3),
      _cut(cels: 3, kind: TimesheetSheetKind.threeSeconds),
      _cut(cels: 9),
      _cut(cels: 1, inbetweens: 9),
      _cut(cels: 3, kind: TimesheetSheetKind.xdtsA3SixSeconds),
      _cut(cels: 9, kind: TimesheetSheetKind.xdtsB4ThreeSeconds),
    ]) {
      for (final fps in [24, 30]) {
        expect(
          sheetPageFramesOf(cut, fps),
          TimesheetDocument.fromCut(
            cut: cut,
            projectName: 'P',
            fps: fps,
          ).pageFrameCount,
          reason: '${cut.layers.length} rows at $fps fps',
        );
      }
    }
    expect(sheetPageFramesOf(_cut(cels: 3), 24), 144);
    expect(sheetPageFramesOf(_cut(cels: 9), 24), 72);
    expect(
      sheetPageFramesOf(
        _cut(cels: 9, kind: TimesheetSheetKind.xdtsB4ThreeSeconds),
        24,
      ),
      72,
    );
  });

  // I-162 (유저 2026-11-05): 「타임시트 서식에 우리식 3초/6초에 추가로 xdts의
  // 서식같은거 다 타입으로 구현하자 … 서식 바꾸면 xdts의 해당 서식에서
  // 보는거랑 똑같은 화면」.
  group('the XDTS Viewer\'s sheets', () {
    List<String> labels(TimesheetDocument sheet, TimesheetColumnKind kind) => [
      for (final column in sheet.columns)
        if (column.kind == kind) column.label,
    ];

    test('a cut keeps an XDTS sheet it chose, by its own key', () {
      for (final kind in TimesheetSheetKind.values) {
        final metadata = CutMetadata(sheetKind: kind);
        expect(CutMetadata.fromJson(metadata.toJson()), metadata);
      }
      expect(
        [
          for (final kind in TimesheetSheetKind.values)
            if (kind.xdts != null) kind.jsonValue,
        ],
        ['xdts-a3-6s', 'xdts-b4-3s', 'xdts-b4-6s', 'xdts-ponoc-6s'],
      );
    });

    test('each row prints in its block, as on our own sheets — 原画 in the '
        'ACTION block, 動画 in the CELL block — where the viewer prints our '
        '原画 file and our 動画 file (I-162-Q6)', () {
      final sheet = _sheet(
        _cut(
          cels: 2,
          inbetweens: 1,
          kind: TimesheetSheetKind.xdtsA3SixSeconds,
        ),
      );
      expect(sheet.sheetKind, TimesheetSheetKind.xdtsA3SixSeconds);
      expect(labels(sheet, TimesheetColumnKind.action), [
        'A',
        'B',
        ...List.filled(5, ''),
      ]);
      expect(labels(sheet, TimesheetColumnKind.cel), [
        'IB0',
        ...List.filled(7, ''),
      ]);
      expect(_count(sheet, TimesheetColumnKind.se), 1);
      expect(_count(sheet, TimesheetColumnKind.camera), 3);
      expect((sheet.pageFrameCount, sheet.halfFrameCount), (144, 72));
      expect(
        (sheet.xdtsForm!.keyColumns, sheet.xdtsForm!.cellsColumns),
        (7, 8),
      );
    });

    test('the books mark the ACTION block\'s rows, as on our own sheets', () {
      Cut booked(TimesheetSheetKind kind) => Cut(
        id: const CutId('cut'),
        name: '1',
        duration: 24,
        canvasSize: const CanvasSize(width: 1920, height: 1080),
        metadata: CutMetadata(sheetKind: kind),
        layers: [
          Layer(id: const LayerId('a'), name: 'A', frames: const []),
          Layer(
            id: const LayerId('book'),
            name: 'BOOK',
            kind: LayerKind.image,
            mark: const LayerMark(process: LayerProcess.art),
            frames: const [],
          ),
          Layer(id: const LayerId('b'), name: 'B', frames: const []),
        ],
      );
      final ours = _sheet(booked(TimesheetSheetKind.sixSeconds)).books;
      expect(ours, isNotEmpty);
      expect(_sheet(booked(TimesheetSheetKind.xdtsA3SixSeconds)).books, ours);
    });

    test('more cel rows than a block holds widen both blocks to the wider, '
        'as the viewer widens a pair — no 3-second sheet in its place', () {
      // The B4 6-second sheet: ACTION 8, CELL 7.
      for (final (cels, inbetweens, wider) in [(10, 3, 10), (1, 9, 9)]) {
        final sheet = _sheet(
          _cut(
            cels: cels,
            inbetweens: inbetweens,
            kind: TimesheetSheetKind.xdtsB4SixSeconds,
          ),
        );
        final reason = '$cels 原画, $inbetweens 動画';
        expect(
          sheet.sheetKind,
          TimesheetSheetKind.xdtsB4SixSeconds,
          reason: reason,
        );
        expect(
          (
            _count(sheet, TimesheetColumnKind.action),
            _count(sheet, TimesheetColumnKind.cel),
          ),
          (wider, wider),
          reason: reason,
        );
        expect(
          (sheet.xdtsForm!.keyColumns, sheet.xdtsForm!.cellsColumns),
          (wider, wider),
          reason: reason,
        );
      }
    });

    test('the paper a cut\'s ink is laid on is the viewer\'s, both blocks '
        'widened for the wider of its 原画 and 動画 files — from our own '
        'sheet too (I-161-Q2 · I-162-Q6)', () {
      // Ten ACTION rows and four 動画 rows: the 原画 file's ten tracks.
      final ours = _sheet(_cut(cels: 10, inbetweens: 4));
      expect(
        ours.sheetKind,
        isA<TimesheetSheetKind>().having((kind) => kind.xdts, 'xdts', isNull),
      );
      expect(ours.xdtsForm, isNull);
      expect(ours.xdtsColumns, 10);
      final onA3 = XdtsSheetForm(
        XdtsViewerSheet.a3SixSeconds,
        columns: ours.xdtsColumns,
      );
      expect(
        (onA3.pageWidth, onA3.pageHeight),
        (2923 + 2 * (3 * 44 + 2 * 79), 4134),
        reason: 'three 44-pixel ACTION columns past the template\'s seven '
            'and two 79-pixel CELL ones past its eight, in both bodies',
      );

      // On the viewer's own sheet the sheet and its ink count alike.
      final onB4 = _sheet(
        _cut(
          cels: 4,
          inbetweens: 10,
          kind: TimesheetSheetKind.xdtsB4SixSeconds,
        ),
      );
      expect(onB4.xdtsColumns, 10);
      expect(
        (onB4.xdtsForm!.keyColumns, onB4.xdtsForm!.cellsColumns),
        (10, 10),
      );
    });

    test('the B4 3-second sheet is one body of 72 rows, its camera block one '
        'column', () {
      final sheet = _sheet(
        _cut(cels: 3, kind: TimesheetSheetKind.xdtsB4ThreeSeconds),
      );
      expect((sheet.pageFrameCount, sheet.halfFrameCount), (72, 72));
      expect(_count(sheet, TimesheetColumnKind.action), 14);
      expect(_count(sheet, TimesheetColumnKind.cel), 14);
      expect(_count(sheet, TimesheetColumnKind.camera), 1);
    });

    test('off the viewer\'s 24 a second a cut that chose one prints on our '
        'sheets (I-162-Q3) — [xdtsViewerReads] is the rate', () {
      for (final kind in TimesheetSheetKind.values) {
        if (kind.xdts == null) {
          continue;
        }
        final at30 = TimesheetDocument.fromCut(
          cut: _cut(cels: 3, kind: kind),
          projectName: 'P',
          fps: 30,
        );
        expect(at30.sheetKind, TimesheetSheetKind.sixSeconds);
        expect(at30.xdtsForm, isNull);
        expect(
          TimesheetDocument.fromCut(
            cut: _cut(cels: 9, kind: kind),
            projectName: 'P',
            fps: 25,
          ).sheetKind,
          TimesheetSheetKind.threeSeconds,
        );
        expect(_sheet(_cut(cels: 3, kind: kind)).sheetKind, kind);
        expect(
          sheetKindRefusal(kind, celColumns: 3, fps: 30),
          TimesheetSheetRefusal.viewerRate,
        );
        expect(sheetKindRefusal(kind, celColumns: 3, fps: 24), isNull);
      }
      for (final ours in [
        TimesheetSheetKind.sixSeconds,
        TimesheetSheetKind.threeSeconds,
      ]) {
        expect(sheetKindRefusal(ours, celColumns: 3, fps: 30), isNull);
      }
    });
  });

  group("a company's paper (I-197)", () {
    // A paper of four ACTION columns and three CELL ones.
    const paper = CompanySheet(
      UserSheetForm(
        id: 'studio',
        name: 'OO 스튜디오',
        picture: 'studio.png',
        paperFormat: SheetPaperFormat.jisB4,
        bodyAmount: 2,
        marginLeftMm: 9,
        bodyTopMm: 40,
        bodyHeightMm: 310,
        bodyHMarginMm: 6,
        headerHeightMm: 6,
        keyColAmount: 4,
        keyColWidthMm: 5,
        lastKeyColWidthMm: 6,
        dialogColWidthMm: 10,
        cellsColAmount: 3,
        cellsColWidthMm: 9,
        cameraColAmount: 2,
        cameraColWidthMm: 9,
        rowHeightMm: 4.2,
        secondHeightMm: 102,
      ),
    );

    test('a cut keeps the copy it chose, under its own key', () {
      const metadata = CutMetadata(sheetKind: paper);
      final json = metadata.toJson();
      expect(json, contains('sheetForm'));
      expect(json, isNot(contains('sheetKind')));
      expect(CutMetadata.fromJson(json), metadata);
      expect(
        CutMetadata.fromJson({'sheetKind': '3s'}).sheetKind,
        TimesheetSheetKind.threeSeconds,
        reason: 'CONTROL: a paper the app knows is read by its key',
      );
    });

    test('its blocks are its columns: a row past them is printed nowhere and '
        'counted, not widened for (I-197-Q6)', () {
      // More ACTION rows than the 6-second sheet holds, and still this paper.
      final sheet = _sheet(_cut(cels: 25, inbetweens: 5, kind: paper));
      expect(sheet.sheetKind, paper, reason: 'no paper is put in its place');
      expect(_count(sheet, TimesheetColumnKind.action), 4);
      expect(_count(sheet, TimesheetColumnKind.cel), 3);
      expect(sheet.unprintedCelRows, (25 - 4) + (5 - 3));
      expect(sheet.xdtsForm!.keyColumns, 4);
      expect(sheet.xdtsForm!.cellsColumns, 3);
      expect(
        _sheet(_cut(cels: 4, inbetweens: 3, kind: paper)).unprintedCelRows,
        0,
        reason: 'CONTROL: rows its columns hold',
      );
      for (final kind in TimesheetSheetKind.values) {
        expect(
          _sheet(_cut(cels: 30, inbetweens: 30, kind: kind)).unprintedCelRows,
          0,
          reason: '$kind grows its blocks for its rows',
        );
      }
    });

    test('a cut keeps it at any rate, a row a frame (I-197-Q7)', () {
      for (final fps in [24, 25, 30]) {
        final sheet = TimesheetDocument.fromCut(
          cut: _cut(cels: 3, kind: paper),
          projectName: 'P',
          fps: fps,
        );
        expect(sheet.sheetKind, paper, reason: '$fps');
        expect(sheet.pageFrameCount, 144, reason: '$fps');
        expect(sheetKindRefusal(paper, celColumns: 9, fps: fps), isNull);
      }
    });
  });
}
