import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/sheet_form_fitting.dart';
import 'package:anicel/src/models/sheet_paper.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/user_sheet_form.dart';
import 'package:anicel/src/models/xdts_sheet_form.dart';
import 'package:anicel/src/models/xdts_viewer_sheet.dart';

import '../helpers/a_company_paper.dart';

/// 🗣️I-197-Q3 (유저 2026-12-09): 「그림 위에서 끌어 맞추기(숫자는 옆에)」,
/// and Q4 「그림대로」 — the 「서식 맞추기」 window's handles: where each
/// stands on a paper, what dragging it changes, and the bars it lights.
void main() {
  final paper = aCompanyPaper.form;

  /// [handle] of [form] dragged by [by] millimetres.
  UserSheetForm dragged(
    SheetFormHandle handle,
    Offset by, [
    UserSheetForm? form,
  ]) {
    return handle.draggedBy(form ?? paper, by);
  }

  test('a handle stands on the line it moves, read off the numbers that '
      'print — the body\'s corners, the second body\'s left, a kind\'s '
      'start and its first column\'s end, the first row and the last', () {
    final sheet = XdtsSheetForm(paper, columns: 0);
    double mm(int pixels) => pixels * 25.4 / XdtsSheetForm.dpi;
    void near(SheetFormHandle handle, double x, double y) {
      final at = handle.at(paper);
      expect(at.dx, closeTo(x, 0.11), reason: '${handle.name} across');
      expect(at.dy, closeTo(y, 0.11), reason: '${handle.name} down');
    }

    final left = mm(sheet.bodyLeft(0));
    final top = mm(sheet.bodyTop);
    final right = left + mm(sheet.bodyWidth);
    final bottom = top + mm(sheet.bodyHeight);
    near(SheetFormHandle.corner, left, top);
    near(SheetFormHandle.rightTop, right, top);
    near(SheetFormHandle.rightBottom, right, bottom);
    near(SheetFormHandle.leftBottom, left, bottom);
    near(SheetFormHandle.secondBody, mm(sheet.bodyLeft(1)), top);
    near(SheetFormHandle.actionWidth, left + mm(sheet.keyColWidth), top);
    near(SheetFormHandle.dialogueStart, left + mm(sheet.dialogLeft), top);
    near(SheetFormHandle.dialogueEnd, left + mm(sheet.cellsLeft), top);
    near(
      SheetFormHandle.cellWidth,
      left + mm(sheet.cellsLeft + sheet.cellsColWidth),
      top,
    );
    near(SheetFormHandle.cameraStart, left + mm(sheet.cameraLeft), top);
    near(
      SheetFormHandle.cameraWidth,
      left + mm(sheet.cameraLeft + sheet.cameraColWidth),
      top,
    );
    near(SheetFormHandle.firstRow, left, mm(sheet.rowsTop));
    near(
      SheetFormHandle.lastRow,
      left,
      mm(sheet.rowsTop + sheet.rowBottom(XdtsSheetForm.bodyRows - 1)),
    );
  });

  test('a corner moves the body or stretches it — the left and top move it '
      'whole, the right counts the camera columns, the foot is its height',
      () {
    final moved = dragged(SheetFormHandle.corner, const Offset(2, -3));
    expect(moved.marginLeftMm, paper.marginLeftMm + 2);
    expect(moved.bodyTopMm, paper.bodyTopMm - 3);
    expect(moved.bodyHeightMm, paper.bodyHeightMm, reason: 'moved, whole');

    final wider = dragged(
      SheetFormHandle.rightBottom,
      Offset(paper.cameraColWidthMm, 5),
    );
    expect(wider.cameraColAmount, paper.cameraColAmount + 1);
    expect(wider.bodyHeightMm, paper.bodyHeightMm + 5);

    final narrower = dragged(
      SheetFormHandle.rightTop,
      Offset(-paper.cameraColWidthMm * 0.6, 1),
    );
    expect(narrower.cameraColAmount, paper.cameraColAmount - 1);
    expect(narrower.bodyTopMm, paper.bodyTopMm + 1);

    final lower = dragged(SheetFormHandle.leftBottom, const Offset(1, 4));
    expect(lower.marginLeftMm, paper.marginLeftMm + 1);
    expect(lower.bodyHeightMm, paper.bodyHeightMm + 4);
  });

  test('a column\'s handle sets its kind\'s width — the dialogue\'s start the '
      'frame numbers\', its end the dialogue\'s — and the camera block\'s '
      'start how many CELL columns stand before it', () {
    expect(
      dragged(SheetFormHandle.actionWidth, const Offset(1, 9)).keyColWidthMm,
      paper.keyColWidthMm + 1,
    );
    expect(
      dragged(
        SheetFormHandle.dialogueStart,
        const Offset(1.5, 0),
      ).lastKeyColWidthMm,
      paper.lastKeyColWidthMm + 1.5,
    );
    expect(
      dragged(SheetFormHandle.dialogueEnd, const Offset(-2, 0))
          .dialogColWidthMm,
      paper.dialogColWidthMm - 2,
    );
    expect(
      dragged(SheetFormHandle.cellWidth, const Offset(0.5, 0)).cellsColWidthMm,
      paper.cellsColWidthMm + 0.5,
    );
    expect(
      dragged(
        SheetFormHandle.cameraStart,
        Offset(paper.cellsColWidthMm * 2.2, 0),
      ).cellsColAmount,
      paper.cellsColAmount + 2,
    );
    expect(
      dragged(SheetFormHandle.cameraWidth, const Offset(-1, 0))
          .cameraColWidthMm,
      paper.cameraColWidthMm - 1,
    );
    expect(
      dragged(SheetFormHandle.secondBody, const Offset(3, 0)).bodyHMarginMm,
      paper.bodyHMarginMm + 3,
    );
  });

  test('the first row is the head\'s foot; the last row stretches every row '
      'and second alike, so the last ends where it is let go', () {
    expect(
      dragged(SheetFormHandle.firstRow, const Offset(0, 1.5)).headerHeightMm,
      paper.headerHeightMm + 1.5,
    );
    final taller = dragged(SheetFormHandle.lastRow, const Offset(0, 21));
    // To the printer's pixel each of a second's rows is rounded to — the
    // last row prints on the step of them nearest where it was let go.
    const rowsStep =
        XdtsSheetForm.rowsPerSecond * 25.4 / XdtsSheetForm.dpi / 2;
    expect(
      SheetFormHandle.lastRow.at(taller).dy,
      closeTo(SheetFormHandle.lastRow.at(paper).dy + 21, rowsStep),
    );
    expect(
      taller.secondHeightMm / taller.rowHeightMm,
      closeTo(paper.secondHeightMm / paper.rowHeightMm, 0.2),
      reason: 'a second keeps its rows and its gap in proportion',
    );
  });

  test('🗣️the memo and the logo each have a corner that moves the place '
      'and one that sizes it, standing where the sheet prints the place '
      '(I-197-Q4: 「다 조절할수 있어야함. 메모란이랑 헤더도」)', () {
    // The paper with a memo and a logo of a size: a place of none has its
    // two corners at one point.
    final placed = [
      (SheetFormNumber.memoLeft, 12.0),
      (SheetFormNumber.memoTop, 18.0),
      (SheetFormNumber.memoWidth, 150.0),
      (SheetFormNumber.memoHeight, 15.0),
      (SheetFormNumber.logoLeft, 170.0),
      (SheetFormNumber.logoTop, 4.0),
      (SheetFormNumber.logoWidth, 60.0),
      (SheetFormNumber.logoHeight, 10.0),
    ].fold(paper, (form, number) => number.$1.on(form, number.$2));
    final sheet = XdtsSheetForm(placed, columns: 0);
    double mm(int pixels) => pixels * 25.4 / XdtsSheetForm.dpi;
    for (final (place, corner, size) in [
      (sheet.memo, SheetFormHandle.memoCorner, SheetFormHandle.memoSize),
      (sheet.logo, SheetFormHandle.logoCorner, SheetFormHandle.logoSize),
    ]) {
      expect(corner.at(placed).dx, closeTo(mm(place.left), 0.01));
      expect(corner.at(placed).dy, closeTo(mm(place.top), 0.01));
      expect(
        size.at(placed).dx,
        closeTo(mm(place.left + place.width), 0.01),
      );
      expect(
        size.at(placed).dy,
        closeTo(mm(place.top + place.height), 0.01),
      );
    }

    final moved = dragged(
      SheetFormHandle.memoCorner,
      const Offset(3, -2),
      placed,
    );
    expect(moved.memo.leftMm, placed.memo.leftMm + 3);
    expect(moved.memo.topMm, placed.memo.topMm - 2);
    expect(moved.memo.widthMm, placed.memo.widthMm, reason: 'moved, whole');
    final sized = dragged(
      SheetFormHandle.logoSize,
      const Offset(4, 1.5),
      placed,
    );
    expect(sized.logo.widthMm, placed.logo.widthMm + 4);
    expect(sized.logo.heightMm, placed.logo.heightMm + 1.5);
    expect(sized.logo.leftMm, placed.logo.leftMm, reason: 'sized in place');
  });

  test('the bars a handle lights are the numbers it moves — and no drag '
      'moves any other', () {
    for (final handle in SheetFormHandle.on(paper)) {
      final moved = dragged(handle, const Offset(9.9, 4.4));
      final changed = {
        for (final number in SheetFormNumber.values)
          if (number.of(moved) != number.of(paper)) number,
      };
      expect(changed, handle.changes, reason: handle.name);
    }
  });

  test('a number keeps to its floor and to its kind — a count whole, a '
      'length to a hundredth of a millimetre', () {
    expect(SheetFormNumber.cells.on(paper, 0).cellsColAmount, 1);
    expect(SheetFormNumber.cameras.on(paper, -2).cameraColAmount, 0);
    expect(SheetFormNumber.cellWidth.on(paper, 0).cellsColWidthMm, 0.5);
    expect(SheetFormNumber.actions.on(paper, 6.6).keyColAmount, 7);
    expect(SheetFormNumber.left.on(paper, 9.004).marginLeftMm, 9.0);
    expect(SheetFormNumber.row.on(paper, 4.2561).rowHeightMm, 4.26);
    expect(SheetFormNumber.memoWidth.on(paper, 0).memo.widthMm, 0.5);
    expect(SheetFormNumber.logoLeft.on(paper, 7.123).logo.leftMm, 7.12);
    expect(SheetFormNumber.memoTop.of(paper), paper.memo.topMm);
  });

  test('a second body\'s handle stands only on a paper of two; a camera '
      'column\'s end only where there is one', () {
    final one = SheetFormNumber.cameras.on(
      UserSheetForm.fromJson({...paper.toJson(), 'bodies': 1})!,
      0,
    );
    expect(SheetFormHandle.on(one), isNot(contains(SheetFormHandle.secondBody)));
    expect(SheetFormHandle.on(one), isNot(contains(SheetFormHandle.cameraWidth)));
    expect(SheetFormHandle.on(paper), SheetFormHandle.values);
  });

  test('a new paper starts as the viewer\'s A3 sheet is laid, its bodies '
      'measured from the paper\'s top — so it prints as that sheet does', () {
    final fresh = paperStartingFrom(
      XdtsViewerSheet.a3SixSeconds,
      id: 'new',
      name: 'OO 스튜디오',
      picture: 'scan.png',
      paperFormat: SheetPaperFormat.a3,
    );
    expect(fresh.bodyTopMm, 96, reason: 'its margin and its body top');
    final ours = XdtsSheetForm(fresh, columns: 0);
    final viewers = XdtsSheetForm(XdtsViewerSheet.a3SixSeconds, columns: 0);
    expect(ours.bodyTop, viewers.bodyTop);
    expect(ours.bodyLeft(1), viewers.bodyLeft(1));
    expect(ours.cameraLeft, viewers.cameraLeft);
    expect(ours.rowBottom(71), viewers.rowBottom(71));
    expect(ours.infoTop, viewers.infoTop);
    // The memo a printer's pixel apart at most: its top is one number here,
    // where the viewer rounds the margin and its own apart.
    expect(
      (ours.memo.left, ours.memo.width, ours.memo.height),
      (viewers.memo.left, viewers.memo.width, viewers.memo.height),
    );
    expect(ours.memo.top, closeTo(viewers.memo.top, 1));
  });

  group('🗣️the header (I-197-Q5 「머리칸도 끌어 맞춤」 — 「칸 경계를 끌어 '
      '맞추고 칸마다 들어갈 값을 고른다」)', () {
    // Three boxes of three widths, the header set off the paper's corner.
    final boxed = <(SheetFormValue, double)>[
      (SheetFormNumber.infoLeft, 60.0),
      (SheetFormNumber.infoTop, 5.0),
      (SheetFormNumber.infoTitle, 4.0),
      (SheetFormNumber.infoBody, 9.0),
      (const SheetFormBoxWidth(0), 30.0),
      (const SheetFormBoxWidth(1), 22.0),
      (const SheetFormBoxWidth(2), 41.0),
    ].fold(
      paper.withBoxAdded().withBoxAdded().withBoxAdded(),
      (form, number) => number.$1.on(form, number.$2),
    );

    test('its corner, its title row\'s bottom, its bottom and each box\'s '
        'right edge stand where the sheet prints them', () {
      final sheet = XdtsSheetForm(boxed, columns: 0);
      double mm(int pixels) => pixels * 25.4 / XdtsSheetForm.dpi;
      void near(SheetFormGrip grip, int x, int y) {
        expect(grip.at(boxed).dx, closeTo(mm(x), 0.01), reason: grip.id);
        expect(grip.at(boxed).dy, closeTo(mm(y), 0.01), reason: grip.id);
      }

      near(SheetFormHandle.infoCorner, sheet.infoLeft, sheet.infoTop);
      near(
        SheetFormHandle.infoTitleLine,
        sheet.infoLeft,
        sheet.infoTitleBottom,
      );
      near(SheetFormHandle.infoBottom, sheet.infoLeft, sheet.infoBottom);
      expect(sheet.info, hasLength(3));
      for (var box = 0; box < 3; box += 1) {
        final place = sheet.info[box];
        near(SheetFormBoxEdge(box), place.left + place.width, sheet.infoTop);
      }
      expect(
        sheetFormGrips(boxed).whereType<SheetFormBoxEdge>(),
        [for (var box = 0; box < 3; box += 1) SheetFormBoxEdge(box)],
        reason: 'a grip a box',
      );
    });

    test('a box\'s edge sizes that box alone; the rows\' handles their '
        'heights; the corner moves the header', () {
      final wider = const SheetFormBoxEdge(
        1,
      ).draggedBy(boxed, const Offset(5, 3));
      expect(wider.info[1].widthMm, boxed.info[1].widthMm + 5);
      expect(wider.info[0].widthMm, boxed.info[0].widthMm);
      expect(wider.info[2].widthMm, boxed.info[2].widthMm);
      expect(wider.infoTitleHeightMm, boxed.infoTitleHeightMm);

      final titled = SheetFormHandle.infoTitleLine.draggedBy(
        boxed,
        const Offset(7, 1.5),
      );
      expect(titled.infoTitleHeightMm, 5.5);
      expect(titled.infoBodyHeightMm, 9);
      final bodied = SheetFormHandle.infoBottom.draggedBy(
        boxed,
        const Offset(7, -2),
      );
      expect(bodied.infoBodyHeightMm, 7);
      expect(bodied.infoTitleHeightMm, 4);
      final moved = SheetFormHandle.infoCorner.draggedBy(
        boxed,
        const Offset(-10, 3),
      );
      expect((moved.infoOriginLeftMm, moved.infoOriginTopMm), (50, 8));
      expect(moved.info[0].widthMm, boxed.info[0].widthMm, reason: 'whole');
    });

    test('a box takes the value picked; one added takes the first value no '
        'box has and the last\'s width; one taken away closes up', () {
      expect(
        [for (final box in boxed.info) box.field],
        [
          TimesheetHeaderField.episode,
          TimesheetHeaderField.title,
          TimesheetHeaderField.scene,
        ],
      );
      final cut = boxed.withBoxField(1, TimesheetHeaderField.cut);
      expect(cut.info[1].field, TimesheetHeaderField.cut);
      expect(cut.info[1].widthMm, boxed.info[1].widthMm);

      final wide = const SheetFormBoxWidth(2).on(boxed, 44);
      final added = wide.withBoxAdded();
      expect(added.info, hasLength(4));
      expect(added.info[3].field, TimesheetHeaderField.cut);
      expect(added.info[3].widthMm, 44);

      final fewer = added.withoutBox(1);
      expect(
        [for (final box in fewer.info) box.field],
        [
          TimesheetHeaderField.episode,
          TimesheetHeaderField.scene,
          TimesheetHeaderField.cut,
        ],
      );
      expect(const SheetFormBoxWidth(0).on(boxed, 0).info[0].widthMm, 0.5);
      expect(
        [for (var box = 0; box < 3; box += 1) SheetFormBoxWidth(box).of(boxed)],
        [30, 22, 41],
      );
    });
  });
}
