import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/export_overrides.dart';
import '../../models/export_spec.dart';
import '../../models/layer_process.dart';
import '../../models/xdts_sheet_half.dart';
import '../timeline/layer_label_controls.dart' show layerStepAbbrev;
import 'export_list_sheet.dart';
import 'export_plan.dart' show sanitizeExportFileComponent;

/// Page [page], from 0, of the timesheet of the cut [of].
typedef ExportSheetPage = ({Cut of, int page});

/// ONE DOCUMENT FILE of a cut the Cels tab writes beside its cels: a page of
/// its timesheet (or the sheet's digital file), its cut envelope, or its
/// film (I-151).
///
/// 🗣️F-289 (유저 2026-10-05): 「타임시트 탭을 그냥 셀 탭의 내부로 편입.
/// 컷봉투탭도 셀 내부로 편입 … 기존의 범위는 셀의 범위 규칙 따라가고」.
class ExportDocumentSheet extends ExportListSheet {
  const ExportDocumentSheet({
    required this.kind,
    required this.listedIn,
    required this.of,
    required this.named,
    required this.page,
    required this.pageCount,
    required this.fileName,
    this.half,
    this.holds = const [],
    this.skipped = false,
  });

  /// [ExportCelKind.timesheet], [ExportCelKind.envelope] or
  /// [ExportCelKind.video].
  final ExportCelKind kind;

  /// The cut the window lists it in.
  final Cut listedIn;

  /// The cut the document is OF — a timesheet's own cut, an envelope's
  /// owner, and a TDTS's, which holds the group's every sheet — which is
  /// the cut that answers for it: a 겸용 group is one entry of the list,
  /// and each of its cuts keeps a sheet of its own.
  final Cut of;

  /// The cut name it is called by: its cut's ([of]) — a 겸용 group's TDTS,
  /// which holds every cut of it, the group's (`celGroupCutName`).
  final String named;

  /// Which page of the timesheet, from 0; 0 for an envelope; for the
  /// sheet's digital files, which are two whatever its pages, its [half]'s
  /// place.
  final int page;

  /// How many files the document is written as.
  final int pageCount;

  /// Which of the cut's two digital sheet files this is; null for every
  /// other document.
  final XdtsSheetHalf? half;

  /// The cuts whose timesheets a DIGITAL sheet file holds whole, in the
  /// file's order: a TDTS's every cut of the 겸용 group, an XDTS's its own
  /// — none for a document that is a picture.
  final List<Cut> holds;

  /// Whether this is the sheet's digital file, which is data and no picture.
  bool get digital => holds.isNotEmpty;

  /// The timesheet pages the window shows of this file, [pagesOf] a cut as
  /// many as its sheet stands on: a picture's own — or, for a digital sheet
  /// file, which has no picture of its own, every page of every sheet it
  /// holds, turned through under the preview as a book's are.
  ///
  /// 🗣️F-730 (유저 2026-12-20): 「출력탭에서 다른 겸용컷의 시트 확인불가한데
  /// (출력리스트의 블록이 하나라서.) … 미리보기창 밑에 남는줄에 페이지 넘길수있게
  /// 한다던가? pdf랑 같은규칙이기도하니까」. ↩️The first page of one cut's
  /// sheet stood for the whole file (F-618 ④, 유저 2026-11-19: 동화 picked
  /// showed a blank screen).
  List<ExportSheetPage> pagesShown(int Function(Cut cut) pagesOf) => digital
      ? [
          for (final cut in holds)
            for (var page = 0; page < pagesOf(cut); page += 1)
              (of: cut, page: page),
        ]
      : [(of: of, page: page)];

  @override
  final String fileName;

  @override
  final bool skipped;

  /// A page of a document whose kind is written is always a file: its row's
  /// switch turns it off ([skipped]) and refuses nothing.
  @override
  ExportCelRefusal? get refused => null;

  @override
  CutId get deltaCut => of.id;

  @override
  String get idValue => '${kind.jsonValue}-${of.id.value}-$page';

  /// A page says its number; a document that is one file says its cut; a
  /// digital sheet file says its block's stage, as a row's label does.
  @override
  String get word => switch (half) {
    final half? => xdtsHalfWord(half),
    null => pageCount > 1 ? '${page + 1}' : named,
  };

  @override
  String get fullName =>
      exportDocumentBase(kind, named, page, pageCount, half: half);

  /// Nothing is laid over a document.
  @override
  bool get directionLaid => false;

  @override
  bool get cameraLaid => false;

  @override
  bool get guidesLaid => false;

  ExportDocumentPage get ref => (document: kind, page: page, half: half);

  @override
  bool isOffIn(ExportCelsCutDelta delta) => delta.skippedPages.contains(ref);

  @override
  ExportCelsCutDelta offIn(ExportCelsCutDelta delta, {required bool off}) =>
      delta.withPageSkipped(ref, off);

  @override
  bool isRowOffIn(ExportCelsCutDelta delta) =>
      delta.offDocuments.contains(kind);

  @override
  ExportCelsCutDelta rowOffIn(ExportCelsCutDelta delta, {required bool off}) =>
      delta.withDocumentOff(kind, off);
}

/// What a document file is called before its prefix and its extension.
///
/// A TIMESHEET is `TS` and its cut — and its page, from 1, once it has more
/// than one (유저 2026-10-05: 「타임시트는 기본적으로 파일이름 TS로서 출력.
/// TS+컷번호 이런식. 페이지가 2개이상 있다면 TS301_1 , TS301_2 이런식」).
/// ↩️`CUT301` · `CUT301_p1`, the name its tab gave it.
///
/// A cut ENVELOPE keeps `CUT301_envelope`; a cut's FILM is `CUT301` — my
/// call, not the user's (I-151 named none).
///
/// The digital sheet is its two files, each named with its [half]'s mark
/// — `TS301_genga_ts` · `TS301_douga_ts` (I-162-Q6) — and the TDTS one, a
/// 겸용 group's by the group's name, `TS12-57`
/// ([ExportDocumentSheet.named]).
String exportDocumentBase(
  ExportCelKind kind,
  String cutName,
  int page,
  int pageCount, {
  XdtsSheetHalf? half,
}) {
  final cut = sanitizeExportFileComponent(cutName);
  return switch (kind) {
    ExportCelKind.envelope => 'CUT${cut}_envelope',
    ExportCelKind.video => 'CUT$cut',
    _ when half != null => 'TS$cut${half.nameMark}',
    _ => pageCount > 1 ? 'TS${cut}_${page + 1}' : 'TS$cut',
  };
}

/// The extension a document of [kind] is written with under [spec].
String exportDocumentExtension(ExportCelKind kind, CelsExportSpec spec) =>
    switch (kind) {
      ExportCelKind.envelope => spec.envelopeImage.stillFormat.fileExtension,
      ExportCelKind.video => spec.videoFormat.container.fileExtension,
      _ => switch (spec.sheetFormat) {
        ExportTimesheetFormat.xdts => 'xdts',
        ExportTimesheetFormat.tdts => 'tdts',
        ExportTimesheetFormat.sheetImage =>
          spec.sheetImage.stillFormat.fileExtension,
      },
    };

/// What a digital sheet file's [half] is called — its block in the list and
/// its pill in the timesheet's format: its stage, as a row's label says it.
String xdtsHalfWord(XdtsSheetHalf half) => switch (half) {
  XdtsSheetHalf.genga => layerStepAbbrev(LayerProcess.key),
  XdtsSheetHalf.douga => layerStepAbbrev(LayerProcess.inbetween),
};
