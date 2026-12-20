import 'package:flutter/foundation.dart' show setEquals;

import '../core/display_filter.dart' show PictureLanding;
import 'envelope/cut_envelope_paper.dart';
import 'export_cel_kind.dart';
import 'export_cel_naming.dart';
import 'export_format_selection.dart';
import 'export_size_mode.dart';
import 'layer_mark.dart';
import 'layer_process.dart';
import 'timesheet_sheet_kind.dart';
import 'xdts_sheet_half.dart';
import 'xdts_viewer_sheet.dart';

export 'export_cel_kind.dart';

/// Per-tab export specs (출력 UI v10): everything a tab's settings column
/// holds, as one serializable value. A preset stores exactly one of these
/// (자동 규칙만 — per-cut manual exceptions live on the project as
/// `ExportProjectOverrides`); the queue job carries one; the dialog binds
/// one per tab.

/// 🗣️F-289 (유저 2026-10-05): 「타임시트 탭을 그냥 셀 탭의 내부로 편입.
/// 컷봉투탭도 셀 내부로 편입」 — the timesheet and the cut envelope are KINDS
/// the Cels tab writes ([ExportCelKind]), where they were tabs of their own.
enum ExportTab {
  sequence,
  image,
  cels,

  /// I-220 (유저 2026-12-12): each drawing of the layer in hand as the
  /// screen shows its frame, a file each ([SimpleCelsExportSpec]).
  simpleCels,
  conte,

  /// ae-script-export (유저 2026-10-15): the cels and a script that lays
  /// them out in After Effects ([AeScriptExportSpec]).
  aeScript;

  String get jsonValue => name;

  /// The tab [json] names, or null for a name no tab has — a preset saved
  /// for a tab that is one no longer is no preset of any tab.
  static ExportTab? fromJsonOrNull(Object? json) {
    for (final tab in ExportTab.values) {
      if (tab.jsonValue == json) {
        return tab;
      }
    }
    return null;
  }
}

/// The Scope module: the active cut, or the whole project. Sequence's
/// project scope has NO cut list (in/out alone trims it); the Cels tab's
/// PROJECT scope excludes cuts through the project-side overrides' cut
/// checks — for its cels, its timesheets and its cut envelopes alike — and
/// the cut scope never asks them (`exportCutsInScope`).
enum ExportScopeKind {
  cut,
  project;

  String get jsonValue => name;

  static ExportScopeKind fromJson(Object? json) => switch (json) {
    'project' => ExportScopeKind.project,
    _ => ExportScopeKind.cut,
  };
}

/// Numbered-sequence file naming: `<baseName>_0001.<ext>`. The digit width
/// clamps to 1..8 on write.
///
/// An empty [baseName] is one nobody typed: the stills are numbered under
/// the name of what they cover, as any unnamed export is called (F-404).
class ExportSequenceNaming {
  const ExportSequenceNaming({this.baseName = '', this.digits = 4});

  final String baseName;
  final int digits;

  ExportSequenceNaming copyWith({String? baseName, int? digits}) =>
      ExportSequenceNaming(
        baseName: baseName ?? this.baseName,
        digits: (digits ?? this.digits).clamp(1, 8),
      );

  Map<String, dynamic> toJson() => {
    if (baseName.isNotEmpty) 'baseName': baseName,
    if (digits != 4) 'digits': digits,
  };

  static ExportSequenceNaming fromJson(Map<String, dynamic> json) =>
      ExportSequenceNaming(
        baseName: json['baseName'] as String? ?? '',
        digits: ((json['digits'] as num?)?.round() ?? 4).clamp(1, 8),
      );

  @override
  bool operator ==(Object other) =>
      other is ExportSequenceNaming &&
      other.baseName == baseName &&
      other.digits == digits;

  @override
  int get hashCode => Object.hash(baseName, digits);
}

/// What a cut's timesheet is written as: the sheet's pages rendered on the
/// panel's paper as images, or a digital sheet file — the XDTS's two (one
/// a block, [XdtsSheetHalf]) or the TDTS's one (both blocks,
/// `tdts_builder.dart` — 🗣️I-161-Q12 「TDTS 를 더한다」, its samples the
/// user's own sheets). (The Auto Sheet JSON joins once its sample files
/// arrive.)
enum ExportTimesheetFormat {
  sheetImage,
  xdts,
  tdts;

  String get jsonValue => name;

  /// Whether it is a digital sheet file rather than pictures of the pages.
  bool get isDigital => this != sheetImage;

  static ExportTimesheetFormat fromJson(Object? json) => switch (json) {
    'xdts' => ExportTimesheetFormat.xdts,
    'tdts' => ExportTimesheetFormat.tdts,
    _ => ExportTimesheetFormat.sheetImage,
  };
}

/// What the Conte tab writes: one vector PDF of the whole sheet (text as
/// embedded-font runs, pictures as raster cells), or the pages as images
/// (the timesheet's sheet-image shape).
enum ExportConteFormat {
  pdf,
  pageImage;

  String get jsonValue => name;

  static ExportConteFormat fromJson(Object? json) => switch (json) {
    'pageImage' => ExportConteFormat.pageImage,
    _ => ExportConteFormat.pdf,
  };
}

/// What a picture the export writes keeps of the rows' FX — the window's
/// 레이어 FX, one choice on every tab that writes the rows' pictures. What
/// each keeps of a row is `layerAsOutput`'s.
///
/// 🗣️I-65-Q3 (유저 2026-10-25): 「출력창 fx 타입 세개 만들자. 켬, 기본만 켬,
/// 끔. 켬이랑 끔은 지금처럼 전부 켜고 끄는거고, 기본만 켬은 지금까지 말햇던
/// 셀번호나 참조fx같은것만 키고 트랜스폼 포함해서 나머지 끄는것」. ↩️It was a
/// switch, on or off.
enum ExportLayerFx {
  on,
  basic,
  off;

  String get jsonValue => name;

  static ExportLayerFx fromJson(Object? json) => switch (json) {
    'basic' => ExportLayerFx.basic,
    'off' => ExportLayerFx.off,
    _ => ExportLayerFx.on,
  };
}

/// How a tab that shoots through the camera lands its picture where nothing
/// says otherwise — and what a spec saved without it reads as.
///
/// 🗣️F-652-Q3 (유저 2026-12-05): 「따로로 하자. 둘다 기본값은 프로방식으로」
/// — each export tab that shoots through the camera keeps its own
/// 「카메라 품질」 (its last value, and its presets'), not the screen's
/// (`AppCameraLookSettings`); [PictureLanding.smooth] by default, as the
/// screen's is.
const PictureLanding cameraLookUnsaid = PictureLanding.smooth;

/// A tab's [PictureLanding] as its JSON keeps it under `cameraLook` — saved
/// only where it is not [cameraLookUnsaid], and anything unread reading as
/// that.
PictureLanding cameraLookFromJson(Object? json) =>
    PictureLanding.values.asNameMap()[json] ?? cameraLookUnsaid;

sealed class ExportTabSpec {
  const ExportTabSpec();

  ExportTab get tab;

  Map<String, dynamic> toJson();
}

/// Parses a spec serialized next to its [ExportTab] discriminator.
ExportTabSpec exportTabSpecFromJson(ExportTab tab, Map<String, dynamic> json) {
  return switch (tab) {
    ExportTab.sequence => SequenceExportSpec.fromJson(json),
    ExportTab.image => ImageExportSpec.fromJson(json),
    ExportTab.cels => CelsExportSpec.fromJson(json),
    ExportTab.simpleCels => SimpleCelsExportSpec.fromJson(json),
    ExportTab.conte => ConteExportSpec.fromJson(json),
    ExportTab.aeScript => AeScriptExportSpec.fromJson(json),
  };
}

/// Sequence tab: video or a numbered image sequence over the cut/project.
///
/// [inFrame]/[outFrame] are 0-based inclusive on the scope's own axis
/// (cut-local for [ExportScopeKind.cut], the whole-track play axis for
/// [ExportScopeKind.project]); null = unclipped.
class SequenceExportSpec extends ExportTabSpec {
  const SequenceExportSpec({
    this.format = const ExportFormatSelection(),
    this.scope = ExportScopeKind.cut,
    this.sizeMode = ExportSizeMode.camera,
    this.inFrame,
    this.outFrame,
    this.naming = const ExportSequenceNaming(),
    this.layerFx = ExportLayerFx.on,
    this.includeAudio = true,
    this.cameraLook = cameraLookUnsaid,
  });

  final ExportFormatSelection format;
  final ExportScopeKind scope;
  final ExportSizeMode sizeMode;
  final int? inFrame;
  final int? outFrame;
  final ExportSequenceNaming naming;
  final ExportLayerFx layerFx;
  final bool includeAudio;

  /// How the camera's picture lands in the film ([cameraLookUnsaid]).
  final PictureLanding cameraLook;

  @override
  ExportTab get tab => ExportTab.sequence;

  static const Object _unset = Object();

  SequenceExportSpec copyWith({
    ExportFormatSelection? format,
    ExportScopeKind? scope,
    ExportSizeMode? sizeMode,
    Object? inFrame = _unset,
    Object? outFrame = _unset,
    ExportSequenceNaming? naming,
    ExportLayerFx? layerFx,
    bool? includeAudio,
    PictureLanding? cameraLook,
  }) => SequenceExportSpec(
    format: format ?? this.format,
    scope: scope ?? this.scope,
    sizeMode: sizeMode ?? this.sizeMode,
    inFrame: identical(inFrame, _unset) ? this.inFrame : inFrame as int?,
    outFrame: identical(outFrame, _unset) ? this.outFrame : outFrame as int?,
    naming: naming ?? this.naming,
    layerFx: layerFx ?? this.layerFx,
    includeAudio: includeAudio ?? this.includeAudio,
    cameraLook: cameraLook ?? this.cameraLook,
  );

  @override
  Map<String, dynamic> toJson() => {
    'format': format.toJson(),
    if (scope != ExportScopeKind.cut) 'scope': scope.jsonValue,
    if (sizeMode != ExportSizeMode.camera) 'sizeMode': sizeMode.jsonValue,
    if (inFrame != null) 'inFrame': inFrame,
    if (outFrame != null) 'outFrame': outFrame,
    'naming': naming.toJson(),
    if (layerFx != ExportLayerFx.on) 'layerFx': layerFx.jsonValue,
    if (!includeAudio) 'includeAudio': false,
    if (cameraLook != cameraLookUnsaid) 'cameraLook': cameraLook.name,
  };

  static SequenceExportSpec fromJson(Map<String, dynamic> json) =>
      SequenceExportSpec(
        format: json['format'] == null
            ? const ExportFormatSelection()
            : ExportFormatSelection.fromJson(
                json['format'] as Map<String, dynamic>,
              ),
        scope: ExportScopeKind.fromJson(json['scope']),
        sizeMode: ExportSizeMode.fromJson(json['sizeMode']),
        inFrame: (json['inFrame'] as num?)?.round(),
        outFrame: (json['outFrame'] as num?)?.round(),
        naming: json['naming'] == null
            ? const ExportSequenceNaming()
            : ExportSequenceNaming.fromJson(
                json['naming'] as Map<String, dynamic>,
              ),
        layerFx: ExportLayerFx.fromJson(json['layerFx']),
        includeAudio: json['includeAudio'] as bool? ?? true,
        cameraLook: cameraLookFromJson(json['cameraLook']),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SequenceExportSpec &&
          other.format == format &&
          other.scope == scope &&
          other.sizeMode == sizeMode &&
          other.inFrame == inFrame &&
          other.outFrame == outFrame &&
          other.naming == naming &&
          other.layerFx == layerFx &&
          other.includeAudio == includeAudio &&
          other.cameraLook == cameraLook;

  @override
  int get hashCode => Object.hash(
    format,
    scope,
    sizeMode,
    inFrame,
    outFrame,
    naming,
    layerFx,
    includeAudio,
    cameraLook,
  );
}

/// Image tab: the current frame as one still. Always cut-scoped (the frame
/// under the playhead), so Camera and Canvas are both legal sizes.
class ImageExportSpec extends ExportTabSpec {
  const ImageExportSpec({
    this.format = const ExportFormatSelection(kind: ExportMediaKind.still),
    this.sizeMode = ExportSizeMode.camera,
    this.layerFx = ExportLayerFx.on,
    this.cameraLook = cameraLookUnsaid,
  });

  final ExportFormatSelection format;
  final ExportSizeMode sizeMode;
  final ExportLayerFx layerFx;

  /// How the camera's picture lands in the still ([cameraLookUnsaid]).
  final PictureLanding cameraLook;

  @override
  ExportTab get tab => ExportTab.image;

  ImageExportSpec copyWith({
    ExportFormatSelection? format,
    ExportSizeMode? sizeMode,
    ExportLayerFx? layerFx,
    PictureLanding? cameraLook,
  }) => ImageExportSpec(
    format: format ?? this.format,
    sizeMode: sizeMode ?? this.sizeMode,
    layerFx: layerFx ?? this.layerFx,
    cameraLook: cameraLook ?? this.cameraLook,
  );

  @override
  Map<String, dynamic> toJson() => {
    'format': format.toJson(),
    if (sizeMode != ExportSizeMode.camera) 'sizeMode': sizeMode.jsonValue,
    if (layerFx != ExportLayerFx.on) 'layerFx': layerFx.jsonValue,
    if (cameraLook != cameraLookUnsaid) 'cameraLook': cameraLook.name,
  };

  static ImageExportSpec fromJson(Map<String, dynamic> json) => ImageExportSpec(
    format: json['format'] == null
        ? const ExportFormatSelection(kind: ExportMediaKind.still)
        : ExportFormatSelection.fromJson(
            json['format'] as Map<String, dynamic>,
          ),
    sizeMode: ExportSizeMode.fromJson(json['sizeMode']),
    layerFx: ExportLayerFx.fromJson(json['layerFx']),
    cameraLook: cameraLookFromJson(json['cameraLook']),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ImageExportSpec &&
          other.format == format &&
          other.sizeMode == sizeMode &&
          other.layerFx == layerFx &&
          other.cameraLook == cameraLook;

  @override
  int get hashCode => Object.hash(format, sizeMode, layerFx, cameraLook);
}

/// Cels tab: the AUTO RULES (프리셋 저장분). What they resolve to for a
/// given cut — and how the per-cut manual delta overrides that — lives in
/// `resolveExportCelsSelection`; the delta itself is project data.
///
/// v3 (유저 2026-09-09): one colour LABEL, one TAKE, one selection PRESET,
/// paper APPLIED. The attach/instruction/sheet/folder toggles and the two
/// dead mark slots this used to carry are gone — the label picker is what
/// the slots reserved a seat for, and the presets answer the row questions
/// in one place. v4 (F-289, 2026-10-06): the KINDS come first
/// ([ExportCelKind]), the filters after them.
class CelsExportSpec extends ExportTabSpec {
  const CelsExportSpec({
    this.format = const ExportFormatSelection(kind: ExportMediaKind.still),
    this.sizeMode = ExportSizeMode.canvas,
    this.layerFx = ExportLayerFx.on,
    this.naming = const ExportCelNaming(),
    this.kinds = defaultKinds,
    this.label = defaultLabel,
    this.take,
    this.applyPaper = true,
    this.base = true,
    this.attach = true,
    this.sheetOnly = false,
    this.scope = ExportScopeKind.cut,
    this.sheetFormat = ExportTimesheetFormat.sheetImage,
    this.sheetImage = paperDocumentFormat,
    this.sheetInk = false,
    this.viewerSheet,
    this.xdtsHalves = allXdtsHalves,
    this.tdtsAsTab = false,
    this.envelopePaper = CutEnvelopePaperMode.cut,
    this.envelopeImage = paperDocumentFormat,
    this.videoFormat = const ExportFormatSelection(),
    this.videoAudio = true,
    this.videoSizeMode = ExportSizeMode.camera,
    this.cameraLook = cameraLookUnsaid,
  });

  /// 유저 2026-10-06: 「기본값은 셀/미술/시트 체크 나머진 해제」. ↩️미술 was
  /// the image kind between F-578-Q4 and H103-Q5.
  static const Set<ExportCelKind> defaultKinds = {
    ExportCelKind.cel,
    ExportCelKind.art,
    ExportCelKind.timesheet,
  };

  /// 원화(上がり). A fresh preset exports the key cels; 「라벨 없음」 as the
  /// default would export nothing from a labelled cut.
  static const LayerMark defaultLabel = LayerMark(process: LayerProcess.key);

  final ExportFormatSelection format;
  final ExportSizeMode sizeMode;

  /// The kinds this export writes ([ExportCelKind]) — a row of a kind that
  /// is not here is neither written nor listed.
  final Set<ExportCelKind> kinds;

  /// The ONE colour label an export is about — process × revise picked as a
  /// single item (「원화 작감」, 「LO 上がり」…; 유저: 「색라벨은 하나야. 공정이랑
  /// 수정 나누지않고」). A cel exports only when its own mark wears this
  /// label (F-578), an art row when it wears the 미술 label this one picks
  /// (`labelFilterPicks`, H103-Q6); the take component of this value is not
  /// consulted — [take] is.
  ///
  /// The other kinds do not answer to it: a conte or a direction row is its
  /// kind by being that row. ↩️An art row was art whatever the label (F-289).
  final LayerMark label;

  /// The take a row must wear, or null for 「최신」: among rows sharing a
  /// name and the label, the highest take present (A T1 + A T2 → T2 only;
  /// A T1 + B T2 → both). The one item the export added to the timeline's
  /// take flyout.
  final int? take;

  /// 용지 적용: the paper-labelled rows' drawing is composited into EVERY
  /// output cel. Paper is never a cel of its own (유저: 「모든 출력 셀에 용지
  /// 라벨의 그림을 적용시키는거지」).
  final bool applyPaper;

  /// 선택 = FILTERS THAT STACK, not presets (유저 2026-09-09: 「단일선택이
  /// 아니라 중첩가능이야 … 진짜 여러 항목이 필터로 작동하는거지」):
  /// [base] keeps the base rows, [attach] keeps the attach rows — both on
  /// is the whole stack, attach alone is the parts without their base
  /// (the base still numbers the cels) — and [sheetOnly] keeps, of those,
  /// only the rows on the timesheet (an attach row is on it when its base
  /// is). The label and the take are the filters after these.
  final bool base;
  final bool attach;
  final bool sheetOnly;

  /// What of the rows' effect chains the delivery cel is rendered through
  /// ([ExportLayerFx]).
  ///
  /// 🚨THIS WAS A HARDCODED false, and that was the asymmetry. The other
  /// tabs have carried this switch since R4-new1; the cel tab alone forced
  /// it off, under a rule I wrote in R6a (#794) whose stated reason was
  /// BLUR — 「a blur can never be baked into line art the compositing
  /// department has to work with」.
  ///
  /// ✅유저 2026-08-27 made it a switch: 「셀 출력 강제도 래스터라이즈시키고
  /// 출력하면 되는거니까 멋대로 판단하지말고」. Default ON, because a color
  /// key exists to clean the artwork BEING delivered; an artist who wants the
  /// raw line back turns it off here, which is what every other tab already
  /// let them do.
  final ExportLayerFx layerFx;

  /// The naming as the user set it — what the window shows and a preset
  /// keeps. The run names by [namingInForce].
  final ExportCelNaming naming;

  /// [naming] as this export names its files: under the project scope every
  /// cut has a folder of its own, whatever its pill was left at
  /// ([cutFolderHeld]).
  ///
  /// 🗣️I-153 (유저 2026-11-04): 「범위에서 프로젝트 고르면 이름규칙
  /// 폴더생성에서 컷 체크 고정되도록」. ⚠️The user's own pill is kept as it
  /// was: back on one cut, it says what it said.
  ExportCelNaming get namingInForce =>
      cutFolderHeld ? naming.copyWith(cutFolder: true) : naming;

  /// Whether the scope holds the cut's folder on ([namingInForce]).
  bool get cutFolderHeld => scope == ExportScopeKind.project;

  final ExportScopeKind scope;

  /// 타임시트 형식: what a cut's timesheet is written as — its pages as
  /// pictures ([sheetImage]), or the digital sheet file. 유저 2026-10-05:
  /// 「기존의 범위는 셀의 범위 규칙 따라가고, 형식만 타임시트 형식이라는 항목
  /// 만들어서 법 통일해서 고를수있게」 — so its scope is the cels' ([scope]).
  final ExportTimesheetFormat sheetFormat;

  /// The picture a timesheet page is written as ([paperDocumentFormat]).
  final ExportFormatSelection sheetImage;

  /// 잉크 출력: whether the digital sheet carries its pages' handwriting, as
  /// the XDTS Viewer reads it beside the file (`xdts_viewer_ink.dart`) —
  /// off, a plain XDTS. 🗣️I-161 (유저 2026-11-05): 「형식 xdts로하면 잉크
  /// 출력 on off버튼 둠 … off는 xdts뷰어로 보는거 말고 일반 xdts로
  /// 출력하기위함」. Off from the start, as the sheet was written before it —
  /// my call, not the user's.
  final bool sheetInk;

  /// Whether the digital sheet is written with its ink ([sheetInk]) in a
  /// project counting [fps] frames a second — not in one the viewer's sheet
  /// cannot read true ([xdtsViewerReads], I-161-Q7).
  bool writesSheetInk({required int fps}) =>
      sheetFormat == ExportTimesheetFormat.xdts &&
      sheetInk &&
      xdtsViewerReads(fps);

  /// The viewer sheet the ink is laid on, picked here — or null, each cut
  /// its own sheet's ([viewerSheetFor]). 🗣️I-161-Q8 (유저 2026-11-05):
  /// 「옵션에서 어떤 서식으로 할지 고르게하고, 기본값은 현재 타임시트용지패널에서
  /// 선택된 서식을 기본으로」.
  final XdtsViewerSheet? viewerSheet;

  /// The viewer sheet a cut printed on [kind] lays its ink on.
  XdtsViewerSheet viewerSheetFor(TimesheetSheet kind) =>
      viewerSheet ?? kind.viewerSheet;

  /// 원화 출력 · 동화 출력: which of the digital sheet's two files are
  /// written ([XdtsSheetHalf]) — both, as before, or either alone. 🗣️F-618
  /// ③ (유저 2026-11-19 01:2x): 「xdts일땐 타임시트 형식 항목에 원화출력/
  /// 동화출력 이런식으로 정할수있게. 물론 지금처럼 둘다가능」. Neither is a
  /// timesheet written as nothing, as a kind that is off is ([kinds]).
  final Set<XdtsSheetHalf> xdtsHalves;

  /// Both halves — the digital sheet as it was always written.
  static const Set<XdtsSheetHalf> allXdtsHalves = {
    XdtsSheetHalf.genga,
    XdtsSheetHalf.douga,
  };

  /// Whether this export puts its timesheets into files handed over
  /// ([tdtsAsTab]).
  bool get writesTdtsTabs =>
      tdtsAsTab && sheetFormat == ExportTimesheetFormat.tdts;

  /// 새 파일 · 기존 파일에 탭으로: whether a TDTS goes into a file handed over,
  /// as one more tab of its cut's sheet — the file asked for at each export
  /// (`askTdtsHandedOver`). 🗣️I-231-Q1 (유저 2026-12-20): 「받은 TDTS 에 새
  /// 탭으로 더하기」.
  final bool tdtsAsTab;

  /// 컷봉투 형식: the paper a cut envelope is written on (유저 2026-10-05:
  /// 「기존의 컷봉투탭에 있던 용지는 컷크기/실측용지 이거는 컷봉투 형식안에
  /// 넣고」). The CUT's own pixel size from the start, because the point of
  /// the digital envelope is to drop into the working file as a layer and
  /// line up with the artwork; the real envelope's paper is there for
  /// printing.
  ///
  /// Which FORM prints is not here: it is the work's
  /// (`TimesheetInfo.envelopeFormId`), chosen in the envelope panel — 유저 답
  /// envelope-form-in-export (2026-09-25): 「출력은 작품의 서식을 따른다
  /// (출력 창의 고르기는 뺀다)」.
  ///
  /// 🪦The tab it had could leave strata out and write one file a stratum.
  /// 유저 2026-10-05: 「레이어 항목 버튼? 용지 서식 내용 선화 고르는거 싹 다
  /// 필요없어보이니 삭제」 — an envelope is written whole.
  final CutEnvelopePaperMode envelopePaper;

  /// The picture a cut envelope is written as ([paperDocumentFormat]).
  final ExportFormatSelection envelopeImage;

  /// 동영상 형식: the movie a cut's film is written as ([ExportCelKind.video])
  /// — the Sequence tab's lineup (I-151, 유저 2026-11-03: 「오른쪽 옵션에도
  /// 동영상 형식 넣고. 동영상 출력이랑 똑같이 재사용할것들 재사용」).
  final ExportFormatSelection videoFormat;

  /// Whether the film carries the cut's sound where its format has room for
  /// it — the Sequence tab's switch ([SequenceExportSpec.includeAudio]).
  final bool videoAudio;

  /// The frame a cut's film is written at — 동영상 형식's own 크기: the
  /// camera's, or the cut's canvas.
  ///
  /// 🗣️F-616 (유저 2026-11-19): 「동영상 형식항목에 크기(카메라or캔버스)도
  /// 넣기. 기존 크기 항목은 셀 크기 라는식으로 이름변경. 셀 크기는 기본값
  /// 캔버스, 동영상 항목의 크기는 기본값 카메라」. ↩️The film was written at
  /// the cels' [sizeMode] (I-151 — my call, not the user's).
  final ExportSizeMode videoSizeMode;

  /// How the camera's picture lands in whatever this tab shoots through it
  /// — cels at the camera's [sizeMode], the film at [videoSizeMode]
  /// ([cameraLookUnsaid]).
  final PictureLanding cameraLook;

  @override
  ExportTab get tab => ExportTab.cels;

  static const Object _unset = Object();

  CelsExportSpec copyWith({
    ExportFormatSelection? format,
    ExportSizeMode? sizeMode,
    ExportLayerFx? layerFx,
    ExportCelNaming? naming,
    Set<ExportCelKind>? kinds,
    LayerMark? label,
    Object? take = _unset,
    bool? applyPaper,
    bool? base,
    bool? attach,
    bool? sheetOnly,
    ExportScopeKind? scope,
    ExportTimesheetFormat? sheetFormat,
    ExportFormatSelection? sheetImage,
    bool? sheetInk,
    XdtsViewerSheet? viewerSheet,
    Set<XdtsSheetHalf>? xdtsHalves,
    bool? tdtsAsTab,
    CutEnvelopePaperMode? envelopePaper,
    ExportFormatSelection? envelopeImage,
    ExportFormatSelection? videoFormat,
    bool? videoAudio,
    ExportSizeMode? videoSizeMode,
    PictureLanding? cameraLook,
  }) => CelsExportSpec(
    format: format ?? this.format,
    sizeMode: sizeMode ?? this.sizeMode,
    layerFx: layerFx ?? this.layerFx,
    naming: naming ?? this.naming,
    kinds: kinds ?? this.kinds,
    label: label ?? this.label,
    take: identical(take, _unset) ? this.take : take as int?,
    applyPaper: applyPaper ?? this.applyPaper,
    base: base ?? this.base,
    attach: attach ?? this.attach,
    sheetOnly: sheetOnly ?? this.sheetOnly,
    scope: scope ?? this.scope,
    sheetFormat: sheetFormat ?? this.sheetFormat,
    sheetImage: sheetImage ?? this.sheetImage,
    sheetInk: sheetInk ?? this.sheetInk,
    viewerSheet: viewerSheet ?? this.viewerSheet,
    xdtsHalves: xdtsHalves ?? this.xdtsHalves,
    tdtsAsTab: tdtsAsTab ?? this.tdtsAsTab,
    envelopePaper: envelopePaper ?? this.envelopePaper,
    envelopeImage: envelopeImage ?? this.envelopeImage,
    videoFormat: videoFormat ?? this.videoFormat,
    videoAudio: videoAudio ?? this.videoAudio,
    videoSizeMode: videoSizeMode ?? this.videoSizeMode,
    cameraLook: cameraLook ?? this.cameraLook,
  );

  /// This spec with [kind] written or not.
  CelsExportSpec withKind(ExportCelKind kind, bool written) => copyWith(
    kinds: {
      for (final each in ExportCelKind.values)
        if (each == kind ? written : kinds.contains(each)) each,
    },
  );

  @override
  Map<String, dynamic> toJson() => {
    'format': format.toJson(),
    if (sizeMode != ExportSizeMode.canvas) 'sizeMode': sizeMode.jsonValue,
    if (layerFx != ExportLayerFx.on) 'layerFx': layerFx.jsonValue,
    'naming': naming.toJson(),
    if (!setEquals(kinds, defaultKinds))
      'kinds': [
        for (final kind in ExportCelKind.values)
          if (kinds.contains(kind)) kind.jsonValue,
      ],
    if (label != defaultLabel) 'label': label.toJson(),
    if (take != null) 'take': take,
    if (!applyPaper) 'applyPaper': false,
    if (!base) 'base': false,
    if (!attach) 'attach': false,
    if (sheetOnly) 'sheetOnly': true,
    if (scope != ExportScopeKind.cut) 'scope': scope.jsonValue,
    if (sheetFormat != ExportTimesheetFormat.sheetImage)
      'sheetFormat': sheetFormat.jsonValue,
    if (sheetImage != paperDocumentFormat) 'sheetImage': sheetImage.toJson(),
    if (sheetInk) 'sheetInk': true,
    if (viewerSheet case final sheet?) 'viewerSheet': sheet.jsonValue,
    if (!setEquals(xdtsHalves, allXdtsHalves))
      'xdtsHalves': [
        for (final half in XdtsSheetHalf.values)
          if (xdtsHalves.contains(half)) half.jsonValue,
      ],
    if (tdtsAsTab) 'tdtsAsTab': true,
    if (envelopePaper != CutEnvelopePaperMode.cut)
      'envelopePaper': envelopePaper.toJson(),
    if (envelopeImage != paperDocumentFormat)
      'envelopeImage': envelopeImage.toJson(),
    if (videoFormat != const ExportFormatSelection())
      'videoFormat': videoFormat.toJson(),
    if (!videoAudio) 'videoAudio': false,
    if (videoSizeMode != ExportSizeMode.camera)
      'videoSizeMode': videoSizeMode.jsonValue,
    if (cameraLook != cameraLookUnsaid) 'cameraLook': cameraLook.name,
  };

  static CelsExportSpec fromJson(Map<String, dynamic> json) => CelsExportSpec(
    format: json['format'] == null
        ? const ExportFormatSelection(kind: ExportMediaKind.still)
        : ExportFormatSelection.fromJson(
            json['format'] as Map<String, dynamic>,
          ),
    sizeMode: json['sizeMode'] == null
        ? ExportSizeMode.canvas
        : ExportSizeMode.fromJson(json['sizeMode']),
    layerFx: ExportLayerFx.fromJson(json['layerFx']),
    naming: json['naming'] == null
        ? const ExportCelNaming()
        : ExportCelNaming.fromJson(json['naming'] as Map<String, dynamic>),
    kinds: switch (json['kinds']) {
      final List<dynamic> named => {
        for (final name in named) ?ExportCelKind.fromJson(name),
      },
      _ => defaultKinds,
    },
    label: json.containsKey('label')
        ? LayerMark.fromJson(json['label']).withTake(LayerMark.firstTake)
        : defaultLabel,
    take: json['take'] is int ? json['take'] as int : null,
    applyPaper: json['applyPaper'] as bool? ?? true,
    // 'selection' is the one-day-old preset spelling (base / attach /
    // sheet / direction); read it as the filters it meant.
    base: json['base'] as bool? ?? !_presetJsonWas(json, {'attach', 'direction'}),
    attach: json['attach'] as bool? ?? json['selection'] != 'direction',
    sheetOnly: json['sheetOnly'] as bool? ?? json['selection'] == 'sheet',
    scope: ExportScopeKind.fromJson(json['scope']),
    sheetFormat: ExportTimesheetFormat.fromJson(json['sheetFormat']),
    sheetImage: paperDocumentFormatFromJson(json['sheetImage']),
    sheetInk: json['sheetInk'] as bool? ?? false,
    viewerSheet: XdtsViewerSheet.fromJson(json['viewerSheet']),
    xdtsHalves: switch (json['xdtsHalves']) {
      final List<dynamic> named => {
        for (final name in named) ?XdtsSheetHalf.fromJson(name),
      },
      _ => allXdtsHalves,
    },
    tdtsAsTab: json['tdtsAsTab'] as bool? ?? false,
    // Absent means the DEFAULT (cut-fitted), not the enum's own fallback.
    envelopePaper: json['envelopePaper'] == null
        ? CutEnvelopePaperMode.cut
        : CutEnvelopePaperMode.fromJson(json['envelopePaper']),
    envelopeImage: paperDocumentFormatFromJson(json['envelopeImage']),
    // A film is a movie: whatever kind the word holds, it is read as one.
    videoFormat: switch (json['videoFormat']) {
      final Map<String, dynamic> format => ExportFormatSelection.fromJson(
        format,
      ).copyWith(kind: ExportMediaKind.video),
      _ => const ExportFormatSelection(),
    },
    videoAudio: json['videoAudio'] as bool? ?? true,
    videoSizeMode: ExportSizeMode.fromJson(json['videoSizeMode']),
    cameraLook: cameraLookFromJson(json['cameraLook']),
  );

  static bool _presetJsonWas(Map<String, dynamic> json, Set<String> names) =>
      names.contains(json['selection']);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CelsExportSpec &&
          other.format == format &&
          other.sizeMode == sizeMode &&
          other.layerFx == layerFx &&
          other.naming == naming &&
          setEquals(other.kinds, kinds) &&
          other.label == label &&
          other.take == take &&
          other.applyPaper == applyPaper &&
          other.base == base &&
          other.attach == attach &&
          other.sheetOnly == sheetOnly &&
          other.scope == scope &&
          other.sheetFormat == sheetFormat &&
          other.sheetImage == sheetImage &&
          other.sheetInk == sheetInk &&
          other.viewerSheet == viewerSheet &&
          setEquals(other.xdtsHalves, xdtsHalves) &&
          other.envelopePaper == envelopePaper &&
          other.envelopeImage == envelopeImage &&
          other.videoFormat == videoFormat &&
          other.videoAudio == videoAudio &&
          other.videoSizeMode == videoSizeMode &&
          other.cameraLook == cameraLook;

  @override
  int get hashCode => Object.hashAll([
    format,
    sizeMode,
    layerFx,
    naming,
    Object.hashAllUnordered(kinds),
    label,
    take,
    applyPaper,
    base,
    attach,
    sheetOnly,
    scope,
    sheetFormat,
    sheetImage,
    sheetInk,
    viewerSheet,
    Object.hashAllUnordered(xdtsHalves),
    envelopePaper,
    envelopeImage,
    videoFormat,
    videoAudio,
    videoSizeMode,
    cameraLook,
  ]);
}

/// The picture a PAPER DOCUMENT is written as — a timesheet page, a conte
/// page, a cut envelope: PNG, or JPG at a quality (F-289, 유저 2026-10-05:
/// 「시트 그리고 png말고 jpg도 추가」), and since I-117 every other still —
/// a PSD keeping its strata apart (유저 2026-10-21: 「타임시트는 알듯이 층
/// 나눠져있는대로 출력. 컷봉투도 마찬가지」).
///
/// The format module's own value ([ExportFormatSelection]), held to what a
/// sheet of paper can be: a still, opaque — the paper is its ground.
///
/// ↩️Each of the three carried a SCALE over its paper beside it (1x–4x,
/// `SheetImageScale`). 유저 2026-10-06 took the row out: 「시트 이미지는 배율
/// 없앰. 늘 용지 그대로. 콘티든 컷봉투든 똑같음. 필요하다면 해당 패널에
/// 용지크기 설정을 만들어서 용지 크기를 바꾸게할것임」 — a paper document goes
/// out at its paper's own pixels, what its panel shows at 100% (F-294).
const ExportFormatSelection paperDocumentFormat = ExportFormatSelection(
  kind: ExportMediaKind.still,
  channels: ExportChannels.rgb,
);

/// [json] read as a paper document's picture: [paperDocumentFormat] where
/// the file names none.
ExportFormatSelection paperDocumentFormatFromJson(Object? json) {
  if (json is! Map<String, dynamic>) {
    return paperDocumentFormat;
  }
  final read = ExportFormatSelection.fromJson(json);
  return paperDocumentFormat.copyWith(
    stillFormat: read.stillFormat,
    jpgQuality: read.jpgQuality,
  );
}

/// The Conte tab: the storyboard sheet as one vector PDF, or its pages as
/// images — as a Photoshop document, the pages all in one.
class ConteExportSpec extends ExportTabSpec {
  const ConteExportSpec({
    this.format = ExportConteFormat.pdf,
    this.image = paperDocumentFormat,
    this.cameraLook = cameraLookUnsaid,
  });

  final ExportConteFormat format;

  /// How the camera's picture lands in each cell of the book
  /// ([cameraLookUnsaid]) — the conte panel's on screen follows the
  /// screen's row instead (`Camera.shotLanding`).
  final PictureLanding cameraLook;

  /// The picture a page image is written as ([paperDocumentFormat]); the
  /// PDF is vector and does not ask it.
  final ExportFormatSelection image;

  /// The extension of the ONE file the conte is written as — the vector
  /// PDF, or a Photoshop document holding every page (I-117, 유저
  /// 2026-10-21: 「콘티용지탭 psd 출력시 페이지별로 하나의 그룹으로 묶어서
  /// … 한 파일안에 여러 페이지 그룹」) — or null where each page is a
  /// picture of its own.
  String? get documentExtension => switch ((format, image.stillFormat)) {
    (ExportConteFormat.pdf, _) => 'pdf',
    (_, ExportStillFormat.psd) => ExportStillFormat.psd.fileExtension,
    _ => null,
  };

  @override
  ExportTab get tab => ExportTab.conte;

  ConteExportSpec copyWith({
    ExportConteFormat? format,
    ExportFormatSelection? image,
    PictureLanding? cameraLook,
  }) => ConteExportSpec(
    format: format ?? this.format,
    image: image ?? this.image,
    cameraLook: cameraLook ?? this.cameraLook,
  );

  @override
  Map<String, dynamic> toJson() => {
    if (format != ExportConteFormat.pdf) 'format': format.jsonValue,
    if (image != paperDocumentFormat) 'image': image.toJson(),
    if (cameraLook != cameraLookUnsaid) 'cameraLook': cameraLook.name,
  };

  static ConteExportSpec fromJson(Map<String, dynamic> json) => ConteExportSpec(
    format: ExportConteFormat.fromJson(json['format']),
    image: paperDocumentFormatFromJson(json['image']),
    cameraLook: cameraLookFromJson(json['cameraLook']),
  );

  @override
  bool operator ==(Object other) =>
      other is ConteExportSpec &&
      other.format == format &&
      other.image == image &&
      other.cameraLook == cameraLook;

  @override
  int get hashCode => Object.hash(format, image, cameraLook);
}

/// The AE Script tab (ae-script-export): the rows' cels as the Cels tab
/// picks them, written raw beside a script that lays them out in After
/// Effects (`aeCompsOf`).
///
/// 🗣️ae-script-export-Q1 (유저 2026-10-15): 「셀 탭에서 내보내는게아니라 그냥 ae
/// 스크립트? 탭을 새로 만들어서 거기서 셀부분 선택하는 동작은 셀 탭 그대로
/// 사용하되, 용지 적용은 필요없으니 그런부분 없앤다던가? 아무튼 재사용할거
/// 재사용하되 해당 탭의 기능에 맞춰서 개조하는느낌?」 — so the picking is a
/// Cels spec's, this tab's own ([cels]), and what a delivery cel adds over
/// the drawing is not asked ([written]).
class AeScriptExportSpec extends ExportTabSpec {
  const AeScriptExportSpec({this.cels = defaultCels, this.guideCamera = true});

  /// The kinds of row a comp lays. A document is no row; a direction is
  /// laid over the shot as a guide (`AeLayer.guide` — Q3 「AE 가이드 레이어로
  /// 따로」), not as a cel of it.
  static const Set<ExportCelKind> rowKinds = {
    ExportCelKind.cel,
    ExportCelKind.conte,
    ExportCelKind.art,
    ExportCelKind.direction,
  };

  /// The cels and the art, and the directions over them as guides: what a
  /// comp is made of.
  static const CelsExportSpec defaultCels = CelsExportSpec(
    kinds: {ExportCelKind.cel, ExportCelKind.art, ExportCelKind.direction},
  );

  /// How the tab picks its cels — a Cels spec's picking, the rest left at
  /// its defaults ([picking]).
  final CelsExportSpec cels;

  /// Whether a cut whose camera moves gets its camera's path over its
  /// canvas comp, a guide — Q3 「AE 가이드 레이어로 따로」, never on a cel.
  final bool guideCamera;

  @override
  ExportTab get tab => ExportTab.aeScript;

  /// [cels] as the tab writes them: PNG keeping its alpha, the canvas
  /// whole — the canvas comp's size — no FX baked (Q2 「날것으로 — 이펙트
  /// 없이」; Q5 lays them as AE's own effects),
  /// no paper (Q1), and of the kinds the rows' alone.
  CelsExportSpec get written => cels.copyWith(
    format: const ExportFormatSelection(kind: ExportMediaKind.still),
    sizeMode: ExportSizeMode.canvas,
    layerFx: ExportLayerFx.off,
    applyPaper: false,
    kinds: cels.kinds.intersection(rowKinds),
  );

  /// [spec]'s picking — its kinds, its label and take, its filters, its
  /// scope and its naming — the rest of it left at the defaults: what this
  /// tab keeps of a Cels spec.
  static CelsExportSpec picking(CelsExportSpec spec) =>
      const CelsExportSpec().copyWith(
        naming: spec.naming,
        kinds: spec.kinds,
        label: spec.label,
        take: spec.take,
        base: spec.base,
        attach: spec.attach,
        sheetOnly: spec.sheetOnly,
        scope: spec.scope,
      );

  AeScriptExportSpec copyWith({CelsExportSpec? cels, bool? guideCamera}) =>
      AeScriptExportSpec(
        cels: picking(cels ?? this.cels),
        guideCamera: guideCamera ?? this.guideCamera,
      );

  @override
  Map<String, dynamic> toJson() => {
    if (cels != defaultCels) 'cels': picking(cels).toJson(),
    if (!guideCamera) 'guideCamera': false,
  };

  static AeScriptExportSpec fromJson(Map<String, dynamic> json) =>
      AeScriptExportSpec(
        cels: switch (json['cels']) {
          final Map<String, dynamic> cels => picking(
            CelsExportSpec.fromJson(cels),
          ),
          _ => defaultCels,
        },
        guideCamera: json['guideCamera'] as bool? ?? true,
      );

  @override
  bool operator ==(Object other) =>
      other is AeScriptExportSpec &&
      other.cels == cels &&
      other.guideCamera == guideCamera;

  @override
  int get hashCode => Object.hash(cels, guideCamera);
}

/// The Simple Cels tab (I-220): each drawing of the layer in hand, at the
/// frame it first shows, as the screen shows that frame — every row it
/// shows, not the layer alone — a file each, named as a cel is (`A1`).
///
/// 🗣️I-220 (유저 2026-12-12): the intent of their TVPaint script
/// (ExportCel), not the script — 「우리식에 맞게 개선/단순화/필요한건
/// 옵션에서」; Q1 「지금 레이어 하나」 and Q2 「타임라인의 선택 범위」, both
/// with 「심플한게 포인트라 최대한 심플해야」. So it asks the format and the
/// names alone: the picture is the image tab's ([picture]).
class SimpleCelsExportSpec extends ExportTabSpec {
  const SimpleCelsExportSpec({
    this.format = defaultFormat,
    this.naming = const ExportCelNaming(),
  });

  /// A PNG on white with no alpha: what the script writes until its
  /// transparency is switched on.
  static const ExportFormatSelection defaultFormat = ExportFormatSelection(
    kind: ExportMediaKind.still,
    channels: ExportChannels.rgb,
    backgroundArgb: 0xFFFFFFFF,
  );

  final ExportFormatSelection format;

  /// How the files are named and foldered — the Cels tab's naming.
  final ExportCelNaming naming;

  /// What each file is a picture of, as the image tab writes its one
  /// frame: the canvas whole, as the script's (my call — I-220 asks no
  /// size), through the layer FX the screen shows.
  ImageExportSpec get picture =>
      ImageExportSpec(format: format, sizeMode: ExportSizeMode.canvas);

  @override
  ExportTab get tab => ExportTab.simpleCels;

  SimpleCelsExportSpec copyWith({
    ExportFormatSelection? format,
    ExportCelNaming? naming,
  }) => SimpleCelsExportSpec(
    format: format ?? this.format,
    naming: naming ?? this.naming,
  );

  @override
  Map<String, dynamic> toJson() => {
    'format': format.toJson(),
    if (naming != const ExportCelNaming()) 'naming': naming.toJson(),
  };

  static SimpleCelsExportSpec fromJson(Map<String, dynamic> json) =>
      SimpleCelsExportSpec(
        format: json['format'] == null
            ? defaultFormat
            : ExportFormatSelection.fromJson(
                json['format'] as Map<String, dynamic>,
              ),
        naming: json['naming'] == null
            ? const ExportCelNaming()
            : ExportCelNaming.fromJson(json['naming'] as Map<String, dynamic>),
      );

  @override
  bool operator ==(Object other) =>
      other is SimpleCelsExportSpec &&
      other.format == format &&
      other.naming == naming;

  @override
  int get hashCode => Object.hash(format, naming);
}

/// The dialog's last-used spec per tab (app state, persisted with the
/// presets in the export settings file).
class ExportTabSpecs {
  const ExportTabSpecs({
    this.sequence = const SequenceExportSpec(),
    this.image = const ImageExportSpec(),
    this.cels = const CelsExportSpec(),
    this.simpleCels = const SimpleCelsExportSpec(),
    this.conte = const ConteExportSpec(),
    this.aeScript = const AeScriptExportSpec(),
  });

  final SequenceExportSpec sequence;
  final ImageExportSpec image;
  final CelsExportSpec cels;
  final SimpleCelsExportSpec simpleCels;
  final ConteExportSpec conte;
  final AeScriptExportSpec aeScript;

  ExportTabSpec specFor(ExportTab tab) => switch (tab) {
    ExportTab.sequence => sequence,
    ExportTab.image => image,
    ExportTab.cels => cels,
    ExportTab.simpleCels => simpleCels,
    ExportTab.conte => conte,
    ExportTab.aeScript => aeScript,
  };

  ExportTabSpecs withSpec(ExportTabSpec spec) => switch (spec) {
    SequenceExportSpec() => copyWith(sequence: spec),
    ImageExportSpec() => copyWith(image: spec),
    CelsExportSpec() => copyWith(cels: spec),
    SimpleCelsExportSpec() => copyWith(simpleCels: spec),
    ConteExportSpec() => copyWith(conte: spec),
    AeScriptExportSpec() => copyWith(aeScript: spec),
  };

  ExportTabSpecs copyWith({
    SequenceExportSpec? sequence,
    ImageExportSpec? image,
    CelsExportSpec? cels,
    SimpleCelsExportSpec? simpleCels,
    ConteExportSpec? conte,
    AeScriptExportSpec? aeScript,
  }) => ExportTabSpecs(
    sequence: sequence ?? this.sequence,
    image: image ?? this.image,
    cels: cels ?? this.cels,
    simpleCels: simpleCels ?? this.simpleCels,
    conte: conte ?? this.conte,
    aeScript: aeScript ?? this.aeScript,
  );

  Map<String, dynamic> toJson() => {
    'sequence': sequence.toJson(),
    'image': image.toJson(),
    'cels': cels.toJson(),
    'simpleCels': simpleCels.toJson(),
    'conte': conte.toJson(),
    'aeScript': aeScript.toJson(),
  };

  static ExportTabSpecs fromJson(Map<String, dynamic> json) => ExportTabSpecs(
    sequence: json['sequence'] == null
        ? const SequenceExportSpec()
        : SequenceExportSpec.fromJson(json['sequence'] as Map<String, dynamic>),
    image: json['image'] == null
        ? const ImageExportSpec()
        : ImageExportSpec.fromJson(json['image'] as Map<String, dynamic>),
    cels: json['cels'] == null
        ? const CelsExportSpec()
        : CelsExportSpec.fromJson(json['cels'] as Map<String, dynamic>),
    simpleCels: json['simpleCels'] == null
        ? const SimpleCelsExportSpec()
        : SimpleCelsExportSpec.fromJson(
            json['simpleCels'] as Map<String, dynamic>,
          ),
    conte: json['conte'] == null
        ? const ConteExportSpec()
        : ConteExportSpec.fromJson(json['conte'] as Map<String, dynamic>),
    aeScript: json['aeScript'] == null
        ? const AeScriptExportSpec()
        : AeScriptExportSpec.fromJson(
            json['aeScript'] as Map<String, dynamic>,
          ),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExportTabSpecs &&
          other.sequence == sequence &&
          other.image == image &&
          other.cels == cels &&
          other.simpleCels == simpleCels &&
          other.conte == conte &&
          other.aeScript == aeScript;

  @override
  int get hashCode =>
      Object.hash(sequence, image, cels, simpleCels, conte, aeScript);
}
