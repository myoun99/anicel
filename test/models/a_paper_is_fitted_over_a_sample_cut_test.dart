import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/sheet_form_sample.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/xdts_sheet_form.dart';

import '../helpers/a_company_paper.dart';

/// 🗣️I-197-Q4 (유저 2026-12-09): 「미리보기로 액션란 se란 카메라란같은곳에
/// 써줘서 알기쉽게하기. 각 블록당 1개 넣으면되고 좌우로는 해당 칸에 전부
/// 넣기 … se는 12코마부터 18코마까지 내용은 이름 대사」 — the cut a paper is
/// shown with while it is fitted, printed as any cut is.
void main() {
  final paper = aCompanyPaper.form;
  const words = (name: '이름', dialogue: '대사', memo: '메모');

  TimesheetDocument printed() {
    final sample = sheetFormSample(paper, words: words);
    return TimesheetDocument.fromCut(
      cut: sample.cut,
      projectName: 'sample',
      fps: 24,
      trackSeLayers: sample.seLayers,
      instructionDefById: CameraInstructionSet.standard.defById,
    );
  }

  final starts = [
    for (var body = 0; body < paper.bodyAmount; body += 1)
      body * XdtsSheetForm.bodyRows,
  ];

  List<TimesheetColumn> columnsOf(
    TimesheetDocument document,
    TimesheetColumnKind kind,
  ) => [
    for (final column in document.columns)
      if (column.kind == kind) column,
  ];

  test('every ACTION and CELL column holds an entry at each body\'s first '
      'frame', () {
    final document = printed();
    for (final (kind, count) in [
      (TimesheetColumnKind.action, paper.keyColAmount),
      (TimesheetColumnKind.cel, paper.cellsColAmount),
    ]) {
      final columns = columnsOf(document, kind);
      expect(columns, hasLength(count), reason: kind.name);
      for (final column in columns) {
        for (final start in starts) {
          expect(
            (column.cells[start].kind, column.cells[start].label),
            (TimesheetCellKind.drawing, '1'),
            reason: '${kind.name} at $start',
          );
        }
      }
    }
  });

  test('the SE column says a line from frame 12 to 18 of each body, and '
      'nothing before it', () {
    final se = columnsOf(printed(), TimesheetColumnKind.se).single;
    for (final start in starts) {
      expect(se.cells[start + 10].kind, TimesheetCellKind.empty);
      expect(se.cells[start + 11].kind, TimesheetCellKind.drawing);
      expect(se.cells[start + 11].label, contains(words.dialogue));
      expect(se.cells[start + 17].kind, TimesheetCellKind.held);
      expect(se.cells[start + 18].kind, isNot(TimesheetCellKind.held));
    }
  });

  test('every camera column writes something in each body', () {
    final cameras = columnsOf(printed(), TimesheetColumnKind.camera);
    expect(cameras, hasLength(paper.cameraColAmount));
    for (final camera in cameras) {
      for (final start in starts) {
        final body = camera.cells.sublist(
          start,
          start + XdtsSheetForm.bodyRows,
        );
        expect(
          body.where((cell) => cell.kind != TimesheetCellKind.empty),
          isNotEmpty,
          reason: 'a camera column at $start',
        );
      }
    }
  });

  test('the page\'s memo is the sample\'s', () {
    expect(printed().pageMemos, [words.memo]);
  });
}
