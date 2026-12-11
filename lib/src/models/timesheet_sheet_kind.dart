import 'dart:math' as math;

import 'sheet_paper.dart';
import 'user_sheet_form.dart';
import 'xdts_sheet_form.dart';
import 'xdts_viewer_sheet.dart';

/// What a cut's timesheet prints on: a paper the app knows
/// ([TimesheetSheetKind]) or a company's own ([CompanySheet], 🗣️I-197) —
/// each cut its own (timesheet-sheet-kind-scope-Q1: 「컷마다 따로」).
sealed class TimesheetSheet {
  /// The viewer's sheet a cut printed on this one lays its ink on unless
  /// the export picks another.
  XdtsViewerSheet get viewerSheet;

  /// The paper it prints on.
  SheetPaper get paper;

  /// The 3-second strips a page lays side by side.
  int get strips;

  /// The frames a page holds at [fps].
  int pageFramesAt(int fps);

  /// The SE columns a strip prints with no SE row behind them, and the
  /// camera block's.
  int get seColumns;
  int get cameraColumns;

  /// The sheet laid out for [columns] rows in the wider of its blocks, on
  /// a sheet laid out by its numbers ([SheetTemplate]) — null on one of
  /// our own.
  XdtsSheetForm? xdtsFormFor({required int columns});

  /// The ACTION block's columns and the CELL block's, for [actions] and
  /// [cells] rows on them.
  ({int action, int cel}) celBlockColumns({
    required int actions,
    required int cells,
  });
}

/// The cel rows a sheet has no column for, of [rows] in its blocks
/// ([SheetSources.celRows]): on a company's paper, which does not widen,
/// those past its blocks' columns — printed nowhere and warned of
/// (🗣️I-197-Q6 「넘친 행은 안 찍고 경고」 · Q8 「서식 버튼이 빨개지고
/// 툴팁으로」). None on any other paper: its blocks grow for its rows.
extension TimesheetSheetRowsLeftOff on TimesheetSheet {
  int celRowsLeftOff(({int action, int cel}) rows) {
    final blocks = celBlockColumns(actions: rows.action, cells: rows.cel);
    return math.max(0, rows.action - blocks.action) +
        math.max(0, rows.cel - blocks.cel);
  }
}

/// Which paper a cut's timesheet prints on (유저 2026-09-25, 사진 TOEI_3sec ·
/// TOEI_book): the 6-second sheet lays two 3-second strips side by side, 8
/// cel columns a strip; the 3-second sheet is one strip across the same
/// paper, its cells as wide as the 6-second sheet's and as many as the two
/// halves span — 19 (유저 2026-10-08, F-252: 「셀 칸 하나 가로길이
/// 유지한채로 그만큼 칸 더 많이 만들도록」; SE and CAM by our own rule).
/// ↩️It printed 12 cel columns half again as wide
/// (timesheet-3s-columns-Q1: 「사진대로 ACTION 12 · CELL 12」).
///
/// And the XDTS Viewer's four sheets (I-162, 유저 2026-11-05: 「타임시트
/// 서식에 우리식 3초/6초에 추가로 xdts의 서식같은거 다 타입으로 구현하자 …
/// 서식 바꾸면 xdts의 해당 서식에서 보는거랑 똑같은 화면」): each prints as
/// the viewer prints its [xdts] template.
///
/// Each CUT keeps its own (timesheet-sheet-kind-scope-Q1: 「컷마다 따로」);
/// the 6-second sheet unless the cut says otherwise.
enum TimesheetSheetKind implements TimesheetSheet {
  sixSeconds('6s', strips: 2, celColumns: 8),
  threeSeconds('3s', strips: 1, celColumns: 19),
  xdtsA3SixSeconds('xdts-a3-6s', xdts: XdtsViewerSheet.a3SixSeconds),
  xdtsB4ThreeSeconds('xdts-b4-3s', xdts: XdtsViewerSheet.b4ThreeSeconds),
  xdtsB4SixSeconds('xdts-b4-6s', xdts: XdtsViewerSheet.b4SixSeconds),
  xdtsPonocSixSeconds(
    'xdts-ponoc-6s',
    xdts: XdtsViewerSheet.ponocSixSeconds,
  );

  const TimesheetSheetKind(
    this.jsonValue, {
    int strips = 0,
    int celColumns = 0,
    this.xdts,
  }) : _strips = strips,
       blockColumns = celColumns;

  /// The stored key.
  final String jsonValue;

  /// The viewer's sheet this one prints as, or null for one of our own.
  final XdtsViewerSheet? xdts;

  /// The viewer's sheet a cut printed on this one lays its ink on unless
  /// the export picks another: its own, on one of the viewer's — the A3
  /// 6-second sheet on ours. 🗣️I-161-Q8 (유저 2026-11-05): 「기본값은 현재
  /// 타임시트용지패널에서 선택된 서식을 기본으로하고 그게 애니셀서식이면 A3
  /// 6초를 기본값으로」.
  @override
  XdtsViewerSheet get viewerSheet => xdts ?? XdtsViewerSheet.a3SixSeconds;

  /// The paper it prints on: ours the timesheet's ([SheetPaper.timesheet]),
  /// a viewer's sheet its own format at the same dpi — its form, laid out
  /// at the viewer's dpi, is brought down to the timesheet's.
  @override
  SheetPaper get paper => switch (xdts) {
    null => SheetPaper.timesheet,
    final sheet => SheetPaper(
      sheet.paperFormat,
      dpi: SheetPaper.timesheet.dpi,
    ),
  };

  final int _strips;

  /// The ACTION and the CELL blocks' columns a strip of one of our own
  /// sheets carries. A block with more cel rows grows past them (F-406: the
  /// CELL block by the ACTION block's law).
  final int blockColumns;

  /// The 3-second strips a page lays side by side — an XDTS sheet's
  /// bodies.
  @override
  int get strips => xdts?.bodyAmount ?? _strips;

  /// Seconds of rows a strip holds, on our own sheets.
  static const int stripSeconds = 3;

  /// The frames a page holds at [fps]: seconds of rows on our own sheets,
  /// and an XDTS sheet's own count — the viewer counts 24 a second.
  @override
  int pageFramesAt(int fps) =>
      xdts?.frameLength ?? strips * stripSeconds * fps;

  /// The SE columns a strip prints with no SE row behind them — an XDTS
  /// sheet's one dialogue column — and the camera block's.
  @override
  int get seColumns => xdts == null ? 2 : 1;
  @override
  int get cameraColumns => xdts?.cameraColAmount ?? 2;

  /// The viewer's sheet laid out for [columns] rows in the wider of its
  /// blocks, or null on one of our own.
  @override
  XdtsSheetForm? xdtsFormFor({required int columns}) => switch (xdts) {
    null => null,
    final template => XdtsSheetForm(template, columns: columns),
  };

  /// The ACTION block's columns and the CELL block's, for [actions] and
  /// [cells] rows on them: each block its own rows past [blockColumns] on
  /// our own sheets, and both the wider's on an XDTS sheet, as the viewer
  /// widens them ([xdtsFormFor]).
  @override
  ({int action, int cel}) celBlockColumns({
    required int actions,
    required int cells,
  }) => switch (xdtsFormFor(columns: math.max(actions, cells))) {
    final form? => (action: form.keyColumns, cel: form.cellsColumns),
    null => (
      action: math.max(blockColumns, actions),
      cel: math.max(blockColumns, cells),
    ),
  };

  static TimesheetSheetKind fromJson(Object? json) {
    for (final kind in values) {
      if (json == kind.jsonValue) {
        return kind;
      }
    }
    return sixSeconds;
  }
}

/// A company's own paper as the cut that prints on it carries it — the
/// copy its project keeps (🗣️I-197-Q1: 「앱 설정 라이브러리 + 쓰는 프로젝트에
/// 사본」), so no cut names a paper its project lacks. It is laid out by the
/// numbers fitted on its picture, as an XDTS sheet is by its template's.
final class CompanySheet implements TimesheetSheet {
  const CompanySheet(this.form);

  final UserSheetForm form;

  /// The A3 6-second sheet, as on our own papers (I-161-Q8: 「애니셀서식이면
  /// A3 6초를 기본값으로」) — a company's paper is not the viewer's.
  @override
  XdtsViewerSheet get viewerSheet => XdtsViewerSheet.a3SixSeconds;

  /// Its own format at the timesheet's dpi.
  @override
  SheetPaper get paper =>
      SheetPaper(form.paperFormat, dpi: SheetPaper.timesheet.dpi);

  @override
  int get strips => form.bodyAmount;

  /// Its rows, a frame each whatever the rate. 🗣️I-197-Q7 (유저 2026-12-09):
  /// 「그래도 고를 수 있게」 — off 24 a second its seconds' rules stand off
  /// the cut's seconds, and the one who picked it knows.
  @override
  int pageFramesAt(int fps) => form.frameLength;

  /// Its one dialogue column, as an XDTS sheet's.
  @override
  int get seColumns => 1;

  @override
  int get cameraColumns => form.cameraColAmount;

  /// Its columns as printed, whatever [columns] it is asked for: a picture
  /// does not widen. 🗣️I-197-Q6 (유저 2026-12-09): 「넘친 행은 안 찍고
  /// 경고」 + 「그렇게 하고 유저가 회사 3초시트 만든 용지로 바꿔치기하게
  /// 하면됨」 — no paper is put in its place.
  @override
  XdtsSheetForm xdtsFormFor({required int columns}) =>
      XdtsSheetForm(form, columns: 0);

  @override
  ({int action, int cel}) celBlockColumns({
    required int actions,
    required int cells,
  }) => (action: form.keyColAmount, cel: form.cellsColAmount);

  @override
  bool operator ==(Object other) => other is CompanySheet && other.form == form;

  @override
  int get hashCode => form.hashCode;
}

/// Why a cut cannot print on a sheet — and the sheet it prints on instead.
enum TimesheetSheetRefusal {
  /// An XDTS sheet off the viewer's 24 a second ([xdtsViewerReads]): the
  /// 6-second sheet. 🗣️I-162-Q3 (유저 2026-11-05): 「24 계열에서만
  /// 고른다(아니면 회색)」.
  viewerRate(TimesheetSheetKind.sixSeconds),

  /// More cel columns in a block than the 6-second strip holds: the
  /// 3-second sheet (유저 2026-09-25, timesheet-sheet-capacity-Q1 「3초
  /// 시트로 고정(6초 끔)」). An XDTS sheet widens for them as the viewer
  /// does, and the 3-second sheet as F-406 does.
  celColumns(TimesheetSheetKind.threeSeconds);

  const TimesheetSheetRefusal(this.instead);

  final TimesheetSheetKind instead;
}

/// Why a cut carrying [celColumns] cel columns at [fps] frames a second
/// cannot print on [kind], or null where it can — the one question the
/// sheet, its export and the format window's paper all ask: the format
/// window greys a refused paper and says this of it (I-162-Q3, 유저
/// 2026-11-05: 「회색일때 툴팁으로 이유 표시」).
TimesheetSheetRefusal? sheetKindRefusal(
  TimesheetSheet kind, {
  required int celColumns,
  required int fps,
}) {
  if (kind case TimesheetSheetKind(xdts: _?) when !xdtsViewerReads(fps)) {
    return TimesheetSheetRefusal.viewerRate;
  }
  const six = TimesheetSheetKind.sixSeconds;
  if (kind == six && celColumns > six.blockColumns) {
    return TimesheetSheetRefusal.celColumns;
  }
  return null;
}

/// The sheet a cut that chose [chosen] prints on: [chosen] while it can,
/// and the sheet each refusal names instead until one can
/// ([sheetKindRefusal]).
TimesheetSheet sheetKindFor(
  TimesheetSheet chosen, {
  required int celColumns,
  required int fps,
}) => switch (sheetKindRefusal(chosen, celColumns: celColumns, fps: fps)) {
  null => chosen,
  final refusal => sheetKindFor(
    refusal.instead,
    celColumns: celColumns,
    fps: fps,
  ),
};
