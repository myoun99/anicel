import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/sheet_form_fitting.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/user_sheet_form.dart';
import 'package:anicel/src/ui/timesheet/cut_sheet_document.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';

import '../../helpers/a_company_paper.dart';

/// 🗣️I-197-Q9 (유저 2026-12-10): 「구성도 바꾼다」 — a box takes one of our
/// values or none (「…/이름/없음」): a company's box we write nothing in.
void main() {
  // Episode, then a box of no value, then scene.
  final form = aCompanyPaper.form
      .withBoxAdded()
      .withBoxAdded()
      .withBoxAdded()
      .withBoxField(1, null);

  test('a box of no value is kept as none through the form\'s spelling, '
      'not dropped', () {
    final read = UserSheetForm.fromJson(form.toJson())!;
    expect(
      [for (final box in read.info) box.field],
      [TimesheetHeaderField.episode, null, TimesheetHeaderField.scene],
    );
    expect(
      read.withBoxAdded().info.last.field,
      TimesheetHeaderField.title,
      reason: 'a box added takes the first value no box takes',
    );
  });

  test('it prints nothing, and the box after it keeps its place', () {
    final layout = TimesheetDocumentLayout(
      document: sampleSheetDocument(
        form,
        words: (name: 'N', dialogue: 'D', memo: 'M'),
      ),
    );
    final boxes = layout.headerFieldBoxes(0);
    expect(
      [for (final box in boxes) box.field],
      [TimesheetHeaderField.episode, TimesheetHeaderField.scene],
    );
    final episode = boxes.first.rect;
    final scene = boxes.last.rect;
    expect(
      scene.left - episode.right,
      greaterThan(episode.width / 2),
      reason: 'the box of no value stands between them, as wide as it is',
    );
  });
}
