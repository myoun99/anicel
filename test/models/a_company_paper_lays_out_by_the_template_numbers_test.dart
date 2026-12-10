import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/sheet_paper.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/user_sheet_form.dart';
import 'package:anicel/src/models/xdts_sheet_form.dart';
import 'package:anicel/src/models/xdts_viewer_sheet.dart';

/// I-197 (유저 2026-12-07): a company's paper is fitted by the numbers an
/// XDTS Viewer sheet is laid out by — so one fitted with the A3 sheet's
/// numbers lays our values where the A3 sheet lays them, measured from the
/// paper's corner rather than the margin's (a pixel apart where the two
/// round a length each).
void main() {
  const a3 = XdtsViewerSheet.a3SixSeconds;
  // The A3 sheet's numbers, from the paper's top: its margin's 5 mm added
  // to everything the template measures from the margin's corner.
  final fitted = UserSheetForm(
    id: 'studio-a3',
    name: 'OO 스튜디오 6초',
    picture: 'C:/sheets/studio-p3.png',
    paperFormat: SheetPaperFormat.a3,
    bodyAmount: a3.bodyAmount,
    marginLeftMm: a3.marginLeftMm,
    bodyTopMm: a3.marginTopMm + a3.bodyTopMm,
    bodyHeightMm: a3.bodyHeightMm,
    bodyHMarginMm: a3.bodyHMarginMm,
    headerHeightMm: a3.headerHeightMm,
    keyColAmount: a3.keyColAmount,
    keyColWidthMm: a3.keyColWidthMm,
    lastKeyColWidthMm: a3.lastKeyColWidthMm,
    dialogColWidthMm: a3.dialogColWidthMm,
    cellsColAmount: a3.cellsColAmount,
    cellsColWidthMm: a3.cellsColWidthMm,
    cameraColAmount: a3.cameraColAmount,
    cameraColWidthMm: a3.cameraColWidthMm,
    rowHeightMm: a3.rowHeightMm,
    secondHeightMm: a3.secondHeightMm,
    infoOriginLeftMm: a3.infoOriginLeftMm,
    infoOriginTopMm: a3.marginTopMm + a3.infoOriginTopMm,
    infoTitleHeightMm: a3.infoTitleHeightMm,
    infoBodyHeightMm: a3.infoBodyHeightMm,
    info: a3.info,
    memo: (
      leftMm: a3.memo.leftMm,
      topMm: a3.marginTopMm + a3.memo.topMm,
      widthMm: a3.memo.widthMm,
      heightMm: a3.memo.heightMm,
    ),
    logo: (
      leftMm: a3.logo.leftMm,
      topMm: a3.marginTopMm + a3.logo.topMm,
      widthMm: a3.logo.widthMm,
      heightMm: a3.logo.heightMm,
    ),
  );

  List<int> measures(XdtsSheetForm form) => [
    form.pageWidth,
    form.pageHeight,
    for (var body = 0; body < 2; body += 1) form.bodyLeft(body),
    form.bodyTop,
    form.rowsTop,
    form.bodyWidth,
    form.bodyHeight,
    form.dialogLeft,
    form.cellsLeft,
    form.cameraLeft,
    form.cameraBlockWidth,
    for (final row in [0, 23, 24, 71]) form.rowTop(row),
    form.infoTop,
    form.infoTitleBottom,
    form.infoBottom,
    for (final place in form.info) ...[place.left, place.width],
    for (final rect in [form.memo, form.logo]) ...[
      rect.left,
      rect.top,
      rect.width,
      rect.height,
    ],
  ];

  test('fitted with the A3 sheet\'s numbers, it lays out as the A3 sheet '
      'does', () {
    final ours = measures(XdtsSheetForm(fitted, columns: 0));
    final viewers = measures(XdtsSheetForm(a3, columns: 0));
    expect(ours, hasLength(viewers.length));
    for (var at = 0; at < ours.length; at += 1) {
      expect(
        (ours[at] - viewers[at]).abs(),
        lessThanOrEqualTo(1),
        reason: 'measure $at: $ours against $viewers',
      );
    }
    expect(fitted.bodyWidthMm, a3.bodyWidthMm, reason: 'its columns side by '
        'side are the A3 body');
    expect(fitted.frameLength, a3.frameLength);
  });

  test('it keeps every number through its file', () {
    final back = UserSheetForm.fromJson(fitted.toJson())!;
    expect(back.toJson(), fitted.toJson());
    expect(back.picture, 'C:/sheets/studio-p3.png');
    expect(back.info.map((box) => box.field), [
      TimesheetHeaderField.episode,
      TimesheetHeaderField.scene,
      TimesheetHeaderField.cut,
      TimesheetHeaderField.time,
      TimesheetHeaderField.name,
      TimesheetHeaderField.sheet,
    ]);
  });

  test('a file that names no picture, no paper this build has or no body '
      'holds no form', () {
    Map<String, Object?> without(String key, [Object? value]) =>
        {...fitted.toJson(), key: value};
    for (final (key, value) in [
      ('picture', null),
      ('paper', 'A0'),
      ('id', null),
      ('bodies', 0),
    ]) {
      expect(UserSheetForm.fromJson(without(key, value)), isNull, reason: key);
    }
    expect(UserSheetForm.fromJson('studio'), isNull);
    expect(
      UserSheetForm.fromJson(fitted.toJson()),
      isNotNull,
      reason: 'CONTROL: the whole file holds one',
    );
  });
}
