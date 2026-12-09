import 'package:anicel/src/models/sheet_paper.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/user_sheet_form.dart';

/// The picture [aCompanyPaper] is drawn from.
const aCompanyPaperPicture = 'studio.png';

/// A company's paper (I-197): a B4 of two bodies, four ACTION columns and
/// three CELL ones.
const aCompanyPaper = CompanySheet(
  UserSheetForm(
    id: 'studio',
    name: 'OO 스튜디오',
    picture: aCompanyPaperPicture,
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
