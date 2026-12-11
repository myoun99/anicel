import 'sheet_paper.dart' show SheetPaperFormat;
import 'timesheet_info.dart' show TimesheetHeaderField;

/// A box of a sheet's info header: the label printed over it, its width,
/// and which of our header's values it holds (I-162-Q2: 「채운다」) — none,
/// on a company's paper whose box we write nothing in (🗣️I-197-Q9, 유저
/// 2026-12-10: 「구성도 바꾼다」, its values 「…/이름/없음」).
typedef SheetInfoBox = ({
  String label,
  double widthMm,
  TimesheetHeaderField? field,
});

/// A place a sheet sets out from the margin's corner, with no edge drawn
/// round it: the memo's, the logo's.
typedef SheetDataField = ({
  double leftMm,
  double topMm,
  double widthMm,
  double heightMm,
});

/// The numbers a timesheet's paper is laid out by: where its bodies, their
/// columns and rows, its header boxes, its memo and its logo stand, in
/// millimetres from the margin's corner — what [XdtsSheetForm] lays out.
///
/// 🗣️I-197 (유저 2026-12-07): 「회사별로 타임시트 용지 다른데 슬슬 다른
/// 용지 서식 불러오는 커스텀 프리셋기능 생각중. 불러와서 그 파일에 맞춰서
/// 칸 위치 유저가 지정해서 프리셋으로 등록」. A company's paper is fitted
/// by the numbers the XDTS Viewer's sheets are read by ([XdtsViewerSheet]):
/// one width a column kind (I-162's template, and I-197-Q3's cost —
/// 「그림 위에서 끌어 맞추기」).
abstract interface class SheetTemplate {
  /// Its paper, standing upright.
  SheetPaperFormat get paperFormat;

  /// The corner the sheet is drawn from.
  double get marginLeftMm;
  double get marginTopMm;

  /// The 3-second bodies a page lays side by side, 72 frames each.
  int get bodyAmount;

  /// The ACTION block's columns, the CELL block's and the camera block's.
  int get keyColAmount;
  int get cellsColAmount;
  int get cameraColAmount;

  /// The frames a page holds.
  int get frameLength;

  double get bodyWidthMm;
  double get bodyHeightMm;

  /// The gap between two bodies.
  double get bodyHMarginMm;

  /// How far below the margin's corner the bodies stand.
  double get bodyTopMm;

  /// The block heads' height, over the rows.
  double get headerHeightMm;

  /// An ACTION column's width, and the frame-number column's after them —
  /// none, and the numbers stand outside the body.
  double get keyColWidthMm;
  double get lastKeyColWidthMm;

  double get dialogColWidthMm;
  double get cellsColWidthMm;
  double get cameraColWidthMm;

  /// A frame row's height, and a second's — its 24 rows and the gap of
  /// its closing double rule.
  double get rowHeightMm;
  double get secondHeightMm;

  /// Where the info header stands from the margin's corner, and its two
  /// rows' heights: the labels' and the values'.
  double get infoOriginLeftMm;
  double get infoOriginTopMm;
  double get infoTitleHeightMm;
  double get infoBodyHeightMm;

  /// The info header's boxes, left to right.
  List<SheetInfoBox> get info;

  /// Whether the sheet box writes the sheets the cut fills over the one
  /// it is on, or the one over them all.
  bool get totalOverCurrent;

  /// The places for the memo and for the logo.
  SheetDataField get memo;
  SheetDataField get logo;

  /// The place the sheet writes a cut's O.L lengths in — null on a sheet
  /// with none.
  SheetDataField? get overlapLength;
}
