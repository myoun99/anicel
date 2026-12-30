import 'package:collection/collection.dart'
    show IterableExtension, compareAsciiLowerCaseNatural;

import '../../models/attached_layer_resolve.dart';
import '../../models/camera_instruction.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/drawing_guide.dart' show DrawingGuide;
import '../../models/export_overrides.dart';
import '../../models/export_spec.dart';
import '../../models/exposure_instruction.dart' show StrengthWords;
import '../../models/first_appearance_names.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_process.dart' show LayerRevise;
import '../../models/project.dart';
import '../../models/revise_letters.dart';
import '../../models/timeline_coverage.dart';
import '../../models/xdts_sheet_half.dart';
import '../../services/commands/link_mirror.dart'
    show linkCounterpartIn, linkedCutGroupInTrackOrder;
import '../../services/cut_frame_composite_plan.dart' show exposedCelIdAt;
import '../../services/project_lookup.dart' show cutPositionOf;
import '../envelope/cut_envelope_builder.dart' show cutEnvelopeInkOwner;
import 'export_cels_selection.dart';
import 'export_document_sheet.dart';
import 'export_list_sheet.dart';
import 'export_plan.dart';

export 'export_document_sheet.dart' show ExportDocumentSheet;
export 'export_list_sheet.dart' show ExportCelRefusal, ExportListSheet;

/// The Cels unit: one BUNDLE (a base drawing layer and the parts riding
/// it) × one cel number → ONE composited file. A delivery cel is the stack,
/// not a per-layer piece.
///
/// v3 (유저 2026-09-09): the bundle's frame AXIS is the base layer — every
/// member contributes what it shows at the base cel — with one exception:
/// when a FREE attach row is the bundle's only picture, that row is the
/// axis (its own frames, its own name). 「여럿이면 기준을 따르고, 프리 부속
/// 단독이면 단독 기준」.
class ExportCelGroupTask {
  const ExportCelGroupTask({
    required this.cut,
    required this.baseLayer,
    required this.members,
    required this.memberFrames,
    required this.baseFrame,
    required this.celName,
    required this.fileName,
    this.skipped = false,
    this.listedUnder,
    this.overlays = const [],
    this.cameraLaid = false,
    this.guidesLaid = false,
  });

  /// The cut this cel is COMPOSITED in — the one that SHOWS it: its rows
  /// are the [members], its timeline says what each of them contributes,
  /// and its camera and effects are sampled where the cel first shows
  /// there ([celGroupFirstExposure]).
  ///
  /// 🚨F-300 (유저 2026-10-05): in a 겸용 group that is not always the cut
  /// the export window stands on. The cel bank is the GROUP's, so the
  /// window's cut holds cels only a sibling shows; laid from the window's
  /// cut alone, such a cel had no place on the timeline — no paper under
  /// it, a camera and effects read at frame 0 — and which cels those were
  /// changed with the cut that happened to be open (「현재 컷에 BG1이면 용지
  /// 적용되고 현재컷이아닌 BG2쪽은 용지가 빠짐 … 렌더에 현재컷 관련 로직
  /// 있는건 이상하니 근본/구조적으로 해결」).
  final Cut cut;

  /// The bundle's AXIS layer, in [cut]: the base whose frames number the
  /// cels — or the lone free attach row (see the class doc). Its name is
  /// the label on the file.
  final Layer baseLayer;

  /// Where the export WINDOW lists this cel, when that is not where it is
  /// composited: a 겸용 group's cel shown by a sibling (F-300), or a row of
  /// a stack the AE Script tab lays by itself (`AeCelPlan`) — the cut the
  /// plan was laid from and the bundle's axis there. Null where [cut] and
  /// [baseLayer] are those themselves.
  ///
  /// The window thinks in the cut it stands on (유저: 「출력창은 현재컷을
  /// 기준으로 생각하긴한다만」) — its list is one cut's rows, a tick answers
  /// for a row of that cut — and the PICTURE does not: two answers to two
  /// questions, so the task carries both.
  final ({Cut cut, Layer axis})? listedUnder;

  /// The cut the window lists this cel in ([listedUnder]).
  Cut get listedCut => listedUnder?.cut ?? cut;

  /// The row the window lists this cel on — the one its block stands on
  /// ([listedUnder]).
  Layer get bundleAxis => listedUnder?.axis ?? baseLayer;

  /// The user turned this drawing off in the list: planned and previewable,
  /// but not written ([ExportCelGroupPlan.writtenCels]). Kept in the plan
  /// rather than dropped so the list still shows its block, hollow.
  final bool skipped;

  /// The stack slice this cel composites, bottom-up in cut order: the
  /// selected pictures of the bundle plus the applied paper rows.
  final List<Layer> members;

  /// The member cel per [members] index; null = that member has nothing
  /// for this cel (a dangling link, a row exposing nothing there).
  final List<Frame?> memberFrames;

  /// The axis frame this cel is numbered by.
  final Frame baseFrame;

  /// The printed cel number — [Frame.celNumber] of [baseFrame]. An axis
  /// frame without one is the in-between mark and never becomes a task —
  /// but on a row whose unnamed cel is the layer's own picture it is one,
  /// and this is empty ([_fileCelName]); on a conte row it is the number
  /// the export hands it ([exportCelNamesOf], I-178). A direction row's drawing
  /// is not numbered: this is what its block SAYS ([directionCelName]).
  final String celName;

  /// Relative to the export directory; may contain `/` subfolders. Empty
  /// on a picture that is no file ([ExportCelSheet.look] of a refusal).
  final String fileName;

  /// The direction drawings laid over this cel, bottom-up, above every
  /// member ([ExportCelsCutDelta.directionOver]).
  final List<ExportCelOverlay> overlays;

  /// Whether the camera's work is laid over this cel, above every member
  /// and direction ([ExportCelsCutDelta.cameraOver]) — the camera of
  /// [listedCut], the cut the hand laid it in, as a direction is.
  final bool cameraLaid;

  /// Whether the cut's guides are laid over this cel, above every member
  /// and direction ([ExportCelsCutDelta.guidesOver]) — the guides of
  /// [listedCut], the cut the hand laid them in, as the camera's work is.
  final bool guidesLaid;
}

/// The guides a drawing of [cut] wears where the hand lays them
/// ([ExportCelGroupTask.guidesLaid]): the perspective guides the canvas
/// shows, in the order the cut keeps them.
///
/// 🗣️I-105-Q1 (유저 2026-10-16): 「캔버스에 보이는 가이드 전부」 — 「다만
/// 대칭 가이드는 무시. 퍼스가이드만 그림에 얹음」.
List<DrawingGuide> exportLaidGuidesOf(Cut cut) => [
  for (final guide in cut.guides.perspectiveGuides)
    if (guide.visible) guide,
];

/// A direction drawing laid over a cel: the direction row's drawing, in the
/// cut it was picked in — the one the window lists the cel in, where its
/// direction rows are.
typedef ExportCelOverlay = ({Cut cut, Layer layer, Frame frame});

/// ONE DRAWING of a listed row, as the plan answers for it: the cel it
/// writes, or why it writes none. The window's list is these, a block each
/// ([ExportListSheet]) — beside the cut's documents ([ExportDocumentSheet]).
///
/// ⛔The plan answers for EVERY drawing — the list does not ask again. A
/// list that worked out for itself which drawings go would be the planner
/// written twice, and the second copy is the one that drifts.
class ExportCelSheet extends ExportListSheet {
  const ExportCelSheet({
    required this.cut,
    required this.row,
    required this.frame,
    required this.celName,
    required this.word,
    required this.look,
    this.refused,
  });

  /// The cut the window lists it in.
  final Cut cut;

  /// The row its block stands on, in [cut]: its bundle's axis — a base, or
  /// a free attach row that is the only picture of its base's stack.
  final Layer row;

  /// The row's drawing.
  final Frame frame;

  /// What it is called on its file ([ExportCelGroupTask.celName]): its
  /// number, a direction's whole name (`T.U_A-B`) — or nothing, for a
  /// picture that goes out under its row's name alone.
  final String celName;

  /// What its BLOCK reads: its number, and of a direction's drawing what its
  /// block says alone (`T.U`) — a block is one cell wide (drawn so in the
  /// F-289 mock, and of the band's buttons 유저 2026-10-06: 「버튼엔 지시이름만
  /// 넣자. T.U 이렇게하고 툴팁으로 T.U_A-B 이렇게」). Nothing where it has no
  /// name.
  ///
  /// 🗣️F-395 (유저 2026-10-18): 「이미지레이어등 프레임이름없으면 스샷처럼
  /// 블록에 레이어이름을 적는데, 그게아니라 이름 없는건 없는거니까 블록도 이름
  /// 없는상태이도록」. ↩️It read its row's name.
  @override
  final String word;

  @override
  String get fullName => celName.isEmpty ? row.name : celName;

  @override
  final ExportCelRefusal? refused;

  /// The picture: the cel that is written, for a planned drawing — or, for
  /// one that is [refused], the bare drawing, drawn nowhere: it carries what
  /// the hand did to it ([skipped], [directionLaid], [cameraLaid],
  /// [guidesLaid]).
  ///
  /// ↩️It was the drawing by itself over its cut's paper — what the preview
  /// showed of a row that was off, while a row whose files can be none was
  /// in the list.
  final ExportCelGroupTask look;

  /// Its picture's own answer, so the list and the run cannot say two
  /// things.
  @override
  bool get skipped => look.skipped;

  @override
  String get fileName => look.fileName;

  @override
  bool get directionLaid => look.overlays.isNotEmpty;

  @override
  bool get cameraLaid => look.cameraLaid;

  @override
  bool get guidesLaid => look.guidesLaid;

  @override
  String get idValue => frame.id.spelling;

  /// What the hand did to a drawing is kept with the cut that lists it.
  @override
  CutId get deltaCut => cut.id;

  ExportCelRef get ref => (row: row.id, cel: frame.id);

  /// The base of the stack its row of the list is ([exportCelsStackOf]).
  LayerId get _stack => exportCelsStackOf(row, cut.layers);

  @override
  bool isOffIn(ExportCelsCutDelta delta) => delta.skippedCels.contains(ref);

  @override
  ExportCelsCutDelta offIn(ExportCelsCutDelta delta, {required bool off}) =>
      delta.withCelSkipped(ref, off);

  @override
  bool isRowOffIn(ExportCelsCutDelta delta) => delta.offRows.contains(_stack);

  @override
  ExportCelsCutDelta rowOffIn(ExportCelsCutDelta delta, {required bool off}) =>
      delta.withRowOff(_stack, off);
}

/// The preview cache key for [task]: everything its picture depends on.
///
/// ⛔Not the file name alone. 「원화 上がり」 and 「LO」 both name their cel
/// on base A `A1.png`, and a key of the name handed the first label's
/// picture back for the second (유저 2026-09-09: 「LO로 고르고 나니까
/// 미리보기화면이 갱신안되서 여전히 작감수정그림있던데」). The members and
/// the frame each contributes ARE the picture, so they are the key — with
/// what the renderer reads off the tab's row [spec] (the size, the FX and
/// the camera's look) and the background.
String celGroupPreviewKey(
  ExportCelGroupTask task,
  CelsExportSpec spec, {
  required int backgroundKey,
}) {
  final members = [
    for (var i = 0; i < task.members.length; i += 1)
      '${task.members[i].id.value}='
          '${task.memberFrames[i]?.id.value ?? '-'}',
  ].join(',');
  final overlays = [
    for (final over in task.overlays)
      '${over.cut.id.value}/${over.layer.id.value}/${over.frame.id.value}',
  ].join(',');
  final camera = task.cameraLaid ? task.listedCut.id.value : '-';
  final guides = task.guidesLaid ? task.listedCut.id.value : '-';
  return 'celgroup:${task.cut.id.value}:${task.baseLayer.id.value}:'
      '${task.baseFrame.id.value}:$members:$overlays:$camera:$guides:'
      '${spec.sizeMode.jsonValue}:$backgroundKey:${spec.layerFx.jsonValue}:'
      '${spec.cameraLook.name}';
}

class ExportCelGroupPlan {
  ExportCelGroupPlan({
    required this.sheets,
    this.documents = const [],
    this.writesSheetInk = false,
    Map<CutId, Iterable<ExportCelSheet> Function()> leftOut = const {},
    Map<CutId, Map<LayerId, int> Function()> unnamed = const {},
  }) : _leftOut = leftOut,
       _unnamed = unnamed,
       cels = [
        for (final sheet in sheets)
          if (sheet.planned) sheet.look,
      ];

  /// Every drawing of every listed row, in the order the walk meets them —
  /// what the window lists.
  final List<ExportCelSheet> sheets;

  /// The drawings of the stacks of [cut] the files hold no picture of: what
  /// each would write with its row switched on — its base's cels — every
  /// one of them off.
  ///
  /// 🗣️F-751 (유저 2026-12-25): 「셀출력시 행이 off인상태로 셀출력탭 켜면,
  /// 블록들이 비어있어서 그 행 한번 on해야 등장하는데, 등장해있게
  /// 할수있나? 이상한 규칙 두지않고 규칙 통일해서」 — a row's switch says
  /// whether its files are written, and never whether they are there.
  ///
  /// ⛔Not among [sheets]: what lays the files — the run, the AE script's
  /// comps — asks nothing of a row the rules leave out. Read a cut at a
  /// time, as the list shows one: made as it is read.
  Iterable<ExportCelSheet> leftOutOf(CutId cut) =>
      _leftOut[cut]?.call() ?? const [];

  final Map<CutId, Iterable<ExportCelSheet> Function()> _leftOut;

  /// How many drawings of each stack of [cut], by its base, hold a picture
  /// and wear no name — so are no file ([_fileCelName]), whichever way the
  /// row's switch is ([_unnamedIn]). Read a cut at a time, as [leftOutOf]
  /// is.
  ///
  /// 🗣️I-153-Q5 (유저 2026-12-18): 「흐린 줄에 경고」 — a row is born with
  /// an unnamed cel, so a new project drawn in and exported stood as a dim
  /// row of no file, and nothing said why.
  Map<LayerId, int> unnamedOf(CutId cut) => _unnamed[cut]?.call() ?? const {};

  final Map<CutId, Map<LayerId, int> Function()> _unnamed;

  /// The cuts the list can show: every one with a file in it, a drawing's
  /// or a document's, whether or not its row's switch is on
  /// ([leftOutOf]).
  ///
  /// 🔎F-415 (검증 2026-11-16 ②): a 겸용 pair with nothing drawn yet, under
  /// the project scope, listed no drawing, so the list stood on the cut the
  /// window opened on — and the pair's timesheets, listed in the cut the
  /// export walks the pair from, stood in no row. A document is a file the
  /// list shows as a drawing is. F-751: and a cut whose every row was off
  /// was no cut of the list, with no way there to switch one on. I-153-Q5:
  /// nor one whose only drawings want a name ([unnamedOf]), with no way
  /// there to be told.
  late final Set<CutId> listedCuts = _cutsListed();

  Set<CutId> _cutsListed() {
    final withFiles = {
      for (final sheet in sheets) sheet.cut.id,
      for (final document in documents) document.listedIn.id,
    };
    return {
      ...withFiles,
      for (final cut in _leftOut.keys)
        if (!withFiles.contains(cut) &&
            (leftOutOf(cut).isNotEmpty || unnamedOf(cut).isNotEmpty))
          cut,
    };
  }

  /// Every file of the documents the export writes beside the cels — each
  /// cut's timesheet, its cut envelope — in the order the walk meets them:
  /// what the window lists under the rows ([_documentsOf]).
  final List<ExportDocumentSheet> documents;

  /// Every planned cel, on or turned off, in WRITE order — the namer's
  /// de-dup suffix rides on it.
  final List<ExportCelGroupTask> cels;

  /// The cels that will be written: the planned ones that are on.
  List<ExportCelGroupTask> get writtenCels => [
    for (final task in cels)
      if (!task.skipped) task,
  ];

  /// The documents' files that will be written.
  List<ExportDocumentSheet> get writtenDocuments => [
    for (final sheet in documents)
      if (sheet.written) sheet,
  ];

  /// Whether the run writes its digital sheets' ink
  /// ([CelsExportSpec.writesSheetInk]), in the project the plan is of.
  final bool writesSheetInk;

  /// The written documents that lay their cut's ink folder beside them
  /// (`xdtsInkFolderName`) — none where the run writes no ink: a cut's
  /// digital sheet, the first of its two files the run writes, the two
  /// sharing one folder.
  ///
  /// 🐞ONE answer for the run that lays the folders and for the count of
  /// what it writes (card
  /// a-lone-sheet-with-its-ink-folder-is-counted-as-one-file, 11-30): the
  /// run alone asked it, and a lone sheet written with its ink was asked a
  /// save window — a folder no list names went out beside the one file the
  /// window was asked for.
  Set<ExportDocumentSheet> get inkingSheets {
    if (!writesSheetInk) {
      return const {};
    }
    final inkedCuts = <CutId>{};
    return {
      for (final sheet in writtenDocuments)
        if (sheet.kind == ExportCelKind.timesheet &&
            inkedCuts.add(sheet.of.id))
          sheet,
    };
  }

  /// The files the export writes, in WRITE order: the cels, then the
  /// documents.
  List<String> get writtenFileNames => [
    for (final task in writtenCels) task.fileName,
    for (final sheet in writtenDocuments) sheet.fileName,
  ];

  /// How many files the export writes.
  int get length => writtenCels.length + writtenDocuments.length;
}

/// Whether [member]'s cels are [axis]'s, one for one: [axis] itself, or a
/// SYNCED attach row riding it. Any other row of a stack keeps a time of its
/// own — a cel of [axis] may be up through several of its drawings.
bool celsRideTheAxis(Layer member, Layer axis) =>
    member.id == axis.id ||
    isSyncedAttachedLayer(member) && member.attachedToLayerId == axis.id;

/// The frame [member] contributes to the cel numbered by [baseFrame] of
/// the axis layer [base]:
/// - the axis itself is the frame;
/// - a SYNCED attach row riding the axis follows its cell link (axis frame
///   id → own id);
/// - anything else — a FREE attach row, an applied paper row — has no link,
///   so the honest correspondence is whatever it EXPOSES where the axis cel
///   first shows (what you see when that cel is up). 유저 2026-09-09: 「1이랑
///   2에는 프리 부속 레이어의 같은 그림이 적용되있도록」.
///
/// 🐞EXPOSES AS [cut]'s PICTURE READS IT ([exposedCelIdAt]) — a synced attach
/// row through its own base's exposure and its cell links. Till 2026-11-16
/// this read the member's OWN timeline, which a synced attach row keeps
/// empty, so a 용지-작감 riding 용지-LO laid nothing under the LO 작감
/// filter (F-594 ②, 유저 2026-11-15: 「코드대로 작동해야하는 상황에서
/// 그러지 않았음」).
Frame? celGroupMemberFrame({
  required Cut cut,
  required Layer base,
  required Layer member,
  required Frame baseFrame,
}) {
  if (identical(member, base) || member.id == base.id) {
    return baseFrame;
  }
  Frame? byId(Layer layer, FrameId? id) {
    if (id == null) {
      return null;
    }
    return layer.frameById(id);
  }

  if (celsRideTheAxis(member, base)) {
    return byId(member, member.baseFrameLinks[baseFrame.id]);
  }
  final firstExposure = firstExposureOf(base, baseFrame.id);
  if (firstExposure == null) {
    // The axis cel never shows on the timeline — an unlinked row has no
    // defined counterpart for it.
    return null;
  }
  return byId(
    member,
    exposedCelIdAt(cut: cut, layerId: member.id, frameIndex: firstExposure),
  );
}

/// The frame of its cut [frameId] FIRST shows on [axis]'s timeline, or null
/// when it never does. A cel has no time of its own: where it first shows
/// is the honest frame, for what a row with no link to it contributes
/// ([celGroupMemberFrame]) and for the camera and the effects its picture
/// is sampled at ([celGroupFirstExposure]).
///
/// ↩️The planner and the renderer each walked the blocks for themselves.
int? firstExposureOf(Layer axis, FrameId frameId) {
  for (final block in drawingBlocks(axis.timeline)) {
    if (block.frameId == frameId) {
      return block.startIndex;
    }
  }
  return null;
}

/// The frame of [task]'s cut its cel is sampled at: where the cel first
/// shows there. A planned cel is always shown by its cut ([_axisSheets]),
/// so the fallback is for a task built by hand.
int celGroupFirstExposure(ExportCelGroupTask task) =>
    firstExposureOf(task.baseLayer, task.baseFrame.id) ?? 0;

/// One cut as this export run sees it: the cut itself, the name its files
/// carry (a 겸용 group's joined name), the run's namer, what the hand did
/// to this cut and which of its cels show anything ([CelDrawn]) — and
/// whether the walk is of the stacks the files hold no picture of
/// ([ExportCelGroupPlan.leftOutOf]). They travel together because every step
/// of the walk needs them.
typedef _CutRun = ({
  Cut cut,
  String cutName,
  _NamingRun run,
  ExportCelsCutDelta? delta,
  CelDrawn drawn,
  bool ofLeftOut,
});

/// Whether [row]'s cel [cel] in [cut] holds a picture — the timeline's own
/// question, the one that greys an unworked block
/// (`LayerStack.celHoldsAPicture`): a cel this list calls 「그림 없음」 is a
/// block the timeline draws grey.
///
/// 🐞The plan answered with the FRAME alone until 2026-10-30. A frame with
/// no ink stood in the list as a file to write, and the run skipped it and
/// said so after (「N개 비어서 건너뜀」) — the count the list showed was not
/// the count written. The user's answer
/// (cels-tab-lists-a-blank-cel-as-written-Q1, 2026-10-30): 「목록에서 미리
/// 뺀다」.
typedef CelDrawn = bool Function(Cut cut, LayerId row, FrameId cel);

/// One sheet per drawing of every bundle's AXIS in [cut] — the rows whose
/// drawings are files.
///
/// A bundle exists for every base whose stack holds a selected picture —
/// the base itself, or an attach row riding it (어태치 preset: the base is
/// OFF and its parts are ON). A cel is planned only where some picture
/// member has a frame: 「그림이 존재하는 영역만 출력」 — paper alone is not a
/// picture. A drawing that is not planned is still answered for, with why
/// ([ExportCelRefusal]).
///
/// ↩️The other rows of a stack — a free attach row its base's cels carry,
/// a row that is off — were answered for too, every drawing refused, while
/// the list showed every layer. It shows the files now (export-four-tabs
/// ②, 유저 2026-10-09: 「결국 나가는건 파일 하나니까 파일기준 행」).
Iterable<ExportCelSheet> _celSheetsFor(
  _CutRun cut,
  ExportCelsSelection selection,
) sync* {
  final unnamedFiled = <String>{};
  for (final bundle in _celBundlesOf(cut, selection)) {
    yield* _axisSheets(bundle, cut, unnamedFiled: unnamedFiled);
  }
}

/// How many drawings of each stack of [cut] hold a picture and wear no
/// name ([ExportCelGroupPlan.unnamedOf]) — of the stacks the files hold a
/// picture of, or of those left out, as [cut] says.
///
/// An image row's that is the layer itself is a file ([_fileCelName]); the
/// one a 겸용 cut shows of its own beside it is none, and counted: the
/// group is walked once. ⛔Not a direction row's: its block names it
/// ([_celsOf]).
Map<LayerId, int> _unnamedIn(_CutRun cut, ExportCelsSelection selection) {
  final counted = <LayerId, int>{};
  for (final bundle in _celBundlesOf(cut, selection)) {
    final axis = bundle.axis;
    if (axis.kind == LayerKind.instruction) {
      continue;
    }
    final nameOf = exportCelNamesOf(axis);
    final group = _bundleAcrossTheGroup(cut, bundle);
    final unnamed = axis.frames.where((frame) {
      final placed = nameOf(frame) == null ? _placedIn(group, frame) : null;
      return placed != null && _holdsAPicture(placed, cut.drawn);
    }).length;
    if (unnamed > 0) {
      counted[exportCelsStackOf(axis, cut.cut.layers)] = unnamed;
    }
  }
  return counted;
}

/// One bundle before its cels are counted: the layer whose frames number
/// them, the name its files are filed under, the stack slice each cel
/// composites (pictures + applied paper, bottom-up), and which of those
/// members are PICTURES — paper is not one, which is why it cannot keep a
/// cel alive by itself.
///
/// 🗣️H88 (유저 2026-11-26): 「기준레이어 이름 따라가도록. 즉 A3」 — Q1
/// 「기준 이름 + 셀 이름」: [filedAs] is the stack's base's name, whichever
/// row [axis] is. ↩️It was the axis's, so a lone free attach row `A+3`
/// filed its cel 3 as `A+33`.
typedef _CelBundle = ({
  Layer axis,
  String filedAs,
  List<Layer> members,
  Set<LayerId> pictureIds,
});

/// The bundle the selection makes of every listed base's stack, in stack
/// order: of the stacks it keeps a picture of — or, on a walk of the ones
/// left out ([_CutRun]'s `ofLeftOut`), of the others, each the bundle it is
/// with its base put back in. A base of a kind the export does not write is
/// not listed, so it is not here ([exportCelsListsRow]).
Iterable<_CelBundle> _celBundlesOf(
  _CutRun cut,
  ExportCelsSelection selection,
) sync* {
  final layers = cut.cut.layers;
  final selectedIds = {for (final layer in selection.celLayers) layer.id};
  final paperIds = {for (final layer in selection.paperLayers) layer.id};
  for (final base in layers) {
    if (!exportCelsHeadsAStack(base, layers, cut.run.spec)) {
      continue;
    }
    final held = exportCelsStackPictures(cut.cut, base, selectedIds);
    if (held.isEmpty != cut.ofLeftOut) {
      continue;
    }
    final pictures = held.isEmpty ? [base] : held;
    yield _bundleOf(
      cut.cut,
      (
        axis: exportCelsAxisOf(
          pictures,
          base,
          picked: cut.delta?.axisPicks[base.id],
        ),
        filedAs: base.name,
      ),
      {for (final layer in pictures) layer.id},
      paperIds,
    );
  }
}

/// The bundle numbered by [named]'s axis and filed under its name whose
/// pictures are [pictureIds], over the paper rows [paperIds], bottom-up in
/// [cut]'s order.
_CelBundle _bundleOf(
  Cut cut,
  ({Layer axis, String filedAs}) named,
  Set<LayerId> pictureIds,
  Set<LayerId> paperIds,
) => (
  axis: named.axis,
  filedAs: named.filedAs,
  members: [
    for (final layer in cut.layers)
      if (pictureIds.contains(layer.id) || paperIds.contains(layer.id)) layer,
  ],
  pictureIds: pictureIds,
);

/// Whose correction [bundle]'s files are: the topmost of those its PICTURES
/// wear — null where every one of them is a material.
///
/// ⚠️Not the axis's: a correction rides its base and is numbered by it, so
/// the axis of a run of LO 연출 is the LO row ([exportCelsAxisOf]).
LayerRevise? _correctionIn(_CelBundle bundle) => [
  for (final row in bundle.members.reversed)
    if (bundle.pictureIds.contains(row.id)) ?row.mark.revise,
].firstOrNull;

/// A bundle as ONE cut of its 겸용 group has it: that cut, and the bundle's
/// rows there.
typedef _BundleIn = ({Cut cut, _CelBundle bundle});

/// [bundle] — laid from [from]'s cut — as each cut of that cut's 겸용 group
/// has it, in TRACK order: the cuts a cel of the bundle can be shown by.
/// [from]'s cut alone where it is linked to none.
List<_BundleIn> _bundleAcrossTheGroup(_CutRun from, _CelBundle bundle) => [
  for (final cut in linkedCutGroupInTrackOrder(
    from.run.project,
    cutId: from.cut.id,
  ))
    if (cut.id == from.cut.id)
      (cut: from.cut, bundle: bundle)
    else if (_bundleIn(from, bundle, cut) case final there?)
      (cut: cut, bundle: there),
];

/// [bundle] as [sibling] has it — the stack a cel [sibling] shows is
/// composited in: each picture row's counterpart there (its link), and the
/// paper rows of [sibling]'s OWN. Null when the axis does not reach
/// [sibling].
///
/// WHICH rows are pictures is the window's choice, made on the cut it
/// stands on, and the link carries it over; the paper is no choice — it is
/// whatever the cut that shows the cel lays under it.
_CelBundle? _bundleIn(_CutRun from, _CelBundle bundle, Cut sibling) {
  LayerId? there(LayerId id) => linkCounterpartIn(
    from.run.project,
    cutId: from.cut.id,
    layerId: id,
    targetCutId: sibling.id,
  );
  final axisId = there(bundle.axis.id);
  final axis = axisId == null ? null : sibling.layers.byId(axisId);
  if (axis == null) {
    return null;
  }
  final pictureIds = {for (final id in bundle.pictureIds) ?there(id)};
  final paperIds = {
    for (final layer in exportPaperRowsOf(sibling, from.run.spec)) layer.id,
  };
  return (
    axis: axis,
    filedAs: bundle.filedAs,
    members: [
      for (final layer in sibling.layers)
        if (pictureIds.contains(layer.id) || paperIds.contains(layer.id)) layer,
    ],
    pictureIds: pictureIds,
  );
}

/// The cut of [group] that SHOWS the cel [frameId]: the first, in track
/// order, whose axis has it on its timeline — or null when none does.
///
/// The first in TRACK order, not the cut the window stands on: two
/// siblings showing one cel under different papers would otherwise export
/// a different picture for each cut that happened to be open.
_BundleIn? _shownIn(List<_BundleIn> group, FrameId frameId) => group
    .firstWhereOrNull(
      (there) => firstExposureOf(there.bundle.axis, frameId) != null,
    );

/// [base]'s own stack, filtered to what the selection keeps: the base
/// itself and the rows attached to it, in cut order.
List<Layer> exportCelsStackPictures(
  Cut cut,
  Layer base,
  Set<LayerId> selectedIds,
) {
  final riderIds = {
    for (final rider in attachedLayersOf(base.id, cut.layers)) rider.id,
  };
  return [
    for (final layer in cut.layers)
      if (selectedIds.contains(layer.id) &&
          (layer.id == base.id || riderIds.contains(layer.id)))
        layer,
  ];
}

/// Whether [layer] can number a stack's cels: a row of frames of its own —
/// the base, or a FREE attach row. A synced attach row's cels are its
/// base's, one for one.
bool exportCelsCanNumber(Layer layer) => !isSyncedAttachedLayer(layer);

/// The row of [pictures] — the stack [base] heads, as the files hold it, in
/// cut order — that numbers its cels: the one [picked] for it, while it is
/// among them and can ([exportCelsCanNumber]); else the rules'
/// ([exportCelsAxisByTheRules]).
///
/// 🗣️H89 (유저 2026-11-26): 「출력창 셀탭 기준레이어 바꿀수있게」 — Q1
/// 「눌러 고르기 + 기본값도 고침」.
Layer exportCelsAxisOf(
  List<Layer> pictures,
  Layer base, {
  LayerId? picked,
}) =>
    pictures.firstWhereOrNull(
      (layer) => layer.id == picked && exportCelsCanNumber(layer),
    ) ??
    exportCelsAxisByTheRules(pictures, base);

/// The row of [pictures] that numbers the stack's cels where none is
/// picked: the base — but, the base not among them, the TOPMOST free attach
/// row that is, its own frames. A stack of synced rows alone is numbered by
/// its base, whose cels they are.
///
/// 유저 2026-09-09: 「여러개 선택되면 기준레이어 따라가고 프리부속 단독이면
/// 단독 기준」. 🗣️H89 (11-26): 「어태치 프리 두개 설정되있는데 타이밍기준이
/// 기준레이어인채로 정해져있는데 프리로 기준 바뀌도록」. ↩️Two free attach
/// rows with the base off were numbered by the base; a free row numbered
/// only when it was the one picture.
Layer exportCelsAxisByTheRules(List<Layer> pictures, Layer base) {
  if (pictures.any((layer) => layer.id == base.id)) {
    return base;
  }
  return pictures.lastWhereOrNull(
        (layer) => isAttachedLayer(layer) && exportCelsCanNumber(layer),
      ) ??
      base;
}

/// The drawings of [axis] that are cels, each with what it is called on its
/// file, in the order they are listed and written.
///
/// A DIRECTION row's are its blocks' drawings, in the order the timeline
/// shows them, each called by what its block says ([directionCelName]) —
/// 🗣️F-289 (유저 2026-10-05): 「디렉션레이어 출력시, 그림이 디렉션레이어의
/// 지시인데, 그게아니라 그림 그릴수있는 레이어니 거기 있는 그림 출력하도록」.
/// A drawing two blocks show is one cel, called by the first.
///
/// Every other row's are its NAMED frames ([exportCelNamesOf]), by name
/// ([_inCelOrder]).
Iterable<_RowCel> _celsOf(
  Layer axis,
  CameraInstructionSet terms, {
  StrengthWords? strengthWords,
}) sync* {
  if (axis.kind != LayerKind.instruction) {
    final nameOf = exportCelNamesOf(axis);
    for (final frame in _inCelOrder(axis.frames, nameOf)) {
      if (nameOf(frame) case final celName?) {
        yield (
          row: axis,
          frame: frame,
          celName: celName,
          word: celName,
        );
      }
    }
    return;
  }
  for (final (:frame, :says) in _directedDrawingsOf(axis)) {
    yield (
      row: axis,
      frame: frame,
      celName: directionCelName(says, terms, strengthWords: strengthWords),
      word: switch (says) {
        final says? => _directionWord(says, terms, strengthWords),
        null => '',
      },
    );
  }
}

/// ONE DRAWING of a row that is a cel: the row its block stands on, the
/// drawing, what it is called on its file and what its block reads
/// ([_celsOf]). They travel together because a sheet is made of all four.
typedef _RowCel = ({Layer row, Frame frame, String celName, String word});

/// A direction row's drawings in the order the timeline shows them, each
/// with what its block says — null where it says nothing. A drawing two
/// blocks show is one drawing, called by the first.
Iterable<({Frame frame, InstructionEvent? says})> _directedDrawingsOf(
  Layer row,
) sync* {
  final listed = <FrameId>{};
  for (final block in drawingBlocks(row.timeline)) {
    // A ghost shows again what its own block already listed, and says
    // nothing of its own.
    if (block.entry.ghost) {
      continue;
    }
    final frame = row.frameById(block.frameId);
    if (frame == null || !listed.add(frame.id)) {
      continue;
    }
    yield (frame: frame, says: row.instructions[block.startIndex]);
  }
}

/// A direction row's drawing as the window offers it to be laid over a cel:
/// which it is, what its button reads — what its block says (유저
/// 2026-10-06: 「버튼엔 지시이름만 넣자. T.U 이렇게하고 툴팁으로 T.U_A-B
/// 이렇게」), its row's name where the block says nothing — and its whole
/// name.
typedef ExportDirectionDrawing = ({
  ExportCelRef ref,
  String name,
  String fullName,
});

/// Every drawing of [cut]'s direction rows, in the order the cut stacks the
/// rows and each row's timeline shows its drawings — each strength written
/// in [strengthWords] ([directionCelName]).
List<ExportDirectionDrawing> exportDirectionDrawingsOf(
  Cut cut,
  CameraInstructionSet terms, {
  StrengthWords? strengthWords,
}) => [
  for (final row in cut.layers)
    if (row.kind == LayerKind.instruction)
      for (final drawing in _celsOf(row, terms, strengthWords: strengthWords))
        (
          ref: (row: row.id, cel: drawing.frame.id),
          // The button names what it lays, where its block reads nothing
          // (F-395 took the row's name off the BLOCK alone).
          name: drawing.word.isEmpty ? row.name : drawing.word,
          fullName: drawing.celName.isEmpty ? row.name : drawing.celName,
        ),
];

/// What a direction's block says: the name of what it directs, its
/// strength after it in [strengthWords] as the block and the sheets write
/// it (I-225-Q3).
String _directionWord(
  InstructionEvent says,
  CameraInstructionSet terms,
  StrengthWords? strengthWords,
) => says.displayLabel(
  says.defIn(terms.defById),
  strengthWords: strengthWords,
);

/// What a direction row's drawing is called: what its block says and the
/// two ends it runs between — `T.U_A-B` — or nothing for a block that says
/// nothing, whose file wears the row's name alone.
///
/// 🗣️유저 2026-10-06: 「디렉션 프레임 이름은 지시명으로 … 첫이름이 A고
/// 끝이름이 B고 지시이름이 T.U면, T.U_A-B」. An end that is not written is
/// left out, the dash with it when only one is.
///
/// 🗣️I-225-Q5 (유저 2026-12-16): 「세기까지 같아야 같은 링크」 — DF(強) and
/// DF(弱) between the same ends are two drawings, so two cels: each is
/// called with its strength, `DF(強)_A-B`, or the two would be one file.
String directionCelName(
  InstructionEvent? says,
  CameraInstructionSet terms, {
  StrengthWords? strengthWords,
}) {
  if (says == null) {
    return '';
  }
  final ends = [
    for (final end in [says.valueA, says.valueB])
      if (end != null && end.trim().isNotEmpty) end.trim(),
  ].join('-');
  final name = _directionWord(says, terms, strengthWords);
  return ends.isEmpty ? name : '${name}_$ends';
}

/// A drawing of a bundle where a cut of its 겸용 group SHOWS it: that cut's
/// bundle, the drawing as that cut's axis holds it, and what each member
/// contributes to it there.
typedef _PlacedCel = ({_BundleIn shown, Frame baseFrame, List<Frame?> frames});

/// [axisFrame] of the bundle [group] is of, where it is shown — or null
/// when no cut of the group shows it.
///
/// 🚨F-300: the cel is composited in the cut that SHOWS it.
_PlacedCel? _placedIn(List<_BundleIn> group, Frame axisFrame) {
  final shown = _shownIn(group, axisFrame.id);
  if (shown == null) {
    return null;
  }
  final baseFrame = shown.bundle.axis.frameById(axisFrame.id) ?? axisFrame;
  return (
    shown: shown,
    baseFrame: baseFrame,
    frames: [
      for (final member in shown.bundle.members)
        celGroupMemberFrame(
          cut: shown.cut,
          base: shown.bundle.axis,
          member: member,
          baseFrame: baseFrame,
        ),
    ],
  );
}

/// One sheet per cel of [bundle]'s axis ([_celsOf]): the task that writes
/// it, or why none does. [unnamedFiled] holds the labels whose unnamed cel
/// the cut has already filed.
Iterable<ExportCelSheet> _axisSheets(
  _CelBundle bundle,
  _CutRun cut, {
  required Set<String> unnamedFiled,
}) sync* {
  final group = _bundleAcrossTheGroup(cut, bundle);
  for (final drawing in _celsOf(
    bundle.axis,
    cut.run.project.cameraInstructions,
    strengthWords: cut.run.strengthWords,
  )) {
    final placed = _placedIn(group, drawing.frame);
    // 🗣️F-289 ⑥ (유저 2026-10-06): 「애초에 타임라인에 안놓은 셀은 출력에
    // 포함하지않음」 — a cel no cut of the group shows is no cel of this
    // export. ↩️It went out from the window's cut with nothing under it:
    // an unshown cel has no place on the timeline for the paper or a free
    // rider to answer at ([celGroupMemberFrame]).
    if (placed == null) {
      yield _refusedSheet(drawing, cut, ExportCelRefusal.notPlaced);
      continue;
    }
    final refused = !_holdsAPicture(placed, cut.drawn)
        ? ExportCelRefusal.noPicture
        : _unnamedIsFiledAlready(bundle, drawing.celName, unnamedFiled)
        ? ExportCelRefusal.sameName
        : null;
    if (refused != null) {
      yield _refusedSheet(drawing, cut, refused);
      continue;
    }
    yield _sheet(
      drawing,
      cut,
      look: _cel(
        placed,
        cut,
        drawing,
        fileName: cut.run.fileNameFor(
          cutName: cut.cutName,
          filed: (
            // A bundle is listed — so it has a kind: its axis's
            // ([exportCelKindOf]; a lone attach row answers with its base's).
            kind: exportCelKindOf(bundle.axis, cut.cut.layers)!,
            label: bundle.filedAs,
            correctedBy: _correctionIn(bundle),
          ),
          celName: drawing.celName,
        ),
      ),
    );
  }
}

/// [drawing] as [cut]'s list holds it: what it looks like, and why it is no
/// file where it is none.
ExportCelSheet _sheet(
  _RowCel drawing,
  _CutRun cut, {
  required ExportCelGroupTask look,
  ExportCelRefusal? refused,
}) => ExportCelSheet(
  cut: cut.cut,
  row: drawing.row,
  frame: drawing.frame,
  celName: drawing.celName,
  word: drawing.word,
  refused: refused,
  look: look,
);

/// [drawing] as one the export does not write: [why] — with what the hand
/// did to it kept beside it (turned off, a direction laid over it) for when
/// it can be a file again. Its picture is the bare drawing: no file is
/// written from it, and the preview turns through files alone.
///
/// ↩️It was the drawing laid by itself over the paper of the cut that shows
/// it — a walk across the 겸용 group a drawing — for the preview of a row
/// that was off, while such a row was in the list (export-four-tabs).
ExportCelSheet _refusedSheet(
  _RowCel drawing,
  _CutRun cut,
  ExportCelRefusal why,
) {
  final (:row, :frame, celName: _, word: _) = drawing;
  return _sheet(
    drawing,
    cut,
    refused: why,
    look: _cel(
      (
        shown: (
          cut: cut.cut,
          bundle: _bundleOf(
            cut.cut,
            (axis: row, filedAs: row.name),
            {row.id},
            {},
          ),
        ),
        baseFrame: frame,
        frames: <Frame?>[frame],
      ),
      cut,
      drawing,
      fileName: '',
    ),
  );
}

/// The cel [placed] is, listed as [listed] in [cut]'s cut: whether the hand
/// turned it off there, and what is laid over it.
ExportCelGroupTask _cel(
  _PlacedCel placed,
  _CutRun cut,
  _RowCel listed, {
  required String fileName,
}) {
  final ref = (row: listed.row.id, cel: listed.frame.id);
  final delta = cut.delta;
  // Whether the hand put it in one of [cut]'s list's sets: turned its block
  // off ([ExportCelsCutDelta.skippedCels]), or laid the camera's work
  // ([ExportCelsCutDelta.cameraOver]) or the guides
  // ([ExportCelsCutDelta.guidesOver]) over it.
  bool held(Set<ExportCelRef>? cels) => cels?.contains(ref) ?? false;
  return ExportCelGroupTask(
    cut: placed.shown.cut,
    baseLayer: placed.shown.bundle.axis,
    listedUnder: placed.shown.cut.id == cut.cut.id
        ? null
        : (cut: cut.cut, axis: listed.row),
    members: placed.shown.bundle.members,
    memberFrames: placed.frames,
    baseFrame: placed.baseFrame,
    celName: listed.celName,
    fileName: fileName,
    skipped:
        cut.ofLeftOut ||
        held(delta?.skippedCels) ||
        (delta?.offRows.contains(
              exportCelsStackOf(listed.row, cut.cut.layers),
            ) ??
            false),
    overlays: _overlaysOn(cut, listed.row, ref),
    cameraLaid: held(delta?.cameraOver),
    guidesLaid: held(delta?.guidesOver),
  );
}

/// The direction drawings laid over [cel] of [row]
/// ([ExportCelsCutDelta.directionOver]), in the order [cut]'s cut stacks
/// its direction rows and each row holds its drawings. A direction that is
/// no longer in the cut is not laid — and nothing is laid over a direction
/// row's own drawing.
List<ExportCelOverlay> _overlaysOn(_CutRun cut, Layer row, ExportCelRef cel) {
  final laid = cut.delta?.directionsOver(cel);
  if (laid == null || laid.isEmpty || row.kind == LayerKind.instruction) {
    return const [];
  }
  return [
    for (final layer in cut.cut.layers)
      if (layer.kind == LayerKind.instruction)
        for (final drawing in layer.frames)
          if (laid.contains((row: layer.id, cel: drawing.id)))
            (cut: cut.cut, layer: layer, frame: drawing),
  ];
}

/// Whether [bundle]'s unnamed cel — one called [celName], empty — is one
/// the cut has filed before under its name; [filed] holds the names that
/// have, and takes this one the first time it is asked.
///
/// 🗣️유저 2026-09-25: 「같은 이름 레이어가 존재하고 똑같이 이름없는게 존재하면
/// 거기서 순서상 첫 블록만. 하나만 출력되면되」. BOOK rows stack under one
/// name, so their unnamed cels are all `BOOK`: the first the walk meets is
/// the file, and the rest are no cel of this export — not `BOOK_2`, a name
/// nobody gave.
///
/// ⛔Not a direction row's: each of its drawings that says nothing is a cel
/// of its own, and the namer tells them apart (`Direction` ·
/// `Direction_2`).
bool _unnamedIsFiledAlready(
  _CelBundle bundle,
  String celName,
  Set<String> filed,
) =>
    bundle.axis.kind != LayerKind.instruction &&
    celName.isEmpty &&
    !filed.add(bundle.filedAs);

/// What each drawing of [axis] is called on its file, null where it writes
/// none ([_fileCelName]).
///
/// 🗣️I-178 (유저 2026-11-19): 「콘티레이어의 블록이름없으면 현재
/// 출력못하는데, 이름없으면 자동으로 이름 지정해서 출력할수있게. 이름없으면
/// 앞부터 1부터 시작. 중간에 2라고 있으면 2 건너뛰고」 — a CONTE row's
/// unnamed drawing is filed under a number: from 1, from the front of the
/// row, skipping every name the row's drawings wear — the numbering law of
/// 자동 이름 지정 ([namesByFirstAppearance]). The drawing keeps no name: the
/// number is the file's. ↩️It wrote no file, as an animation row's
/// unnamed drawing, the in-between mark, does not.
String? Function(Frame) exportCelNamesOf(Layer axis) {
  if (axis.kind != LayerKind.storyboard) {
    return (frame) => _fileCelName(axis, frame);
  }
  final numbered = namesByFirstAppearance(
    [
      for (final block in drawingBlocks(axis.timeline))
        if (axis.frameById(block.frameId) case final frame?
            when frame.celNumber == null)
          frame.id,
    ],
    from: 1,
    taken: {for (final frame in axis.frames) ?frame.celNumber},
  );
  return (frame) => frame.celNumber ?? numbered[frame.id];
}

/// What [frame] of [axis] is called on its file, or null when it writes no
/// file at all.
///
/// An unnamed drawing is the in-between mark, not a cel: no file. The sheet
/// prints the mark for the very same frame ([Frame.celNumber] decides for
/// both); numbering it by position here invented a cel the sheet never
/// listed (유저 2026-09-09).
///
/// 🗣️EXCEPT where the unnamed cel is the layer's own picture
/// ([LayerKind.unnamedCelIsTheLayer]) — 유저 2026-09-25: 「이름없어도 출력은
/// 이 규칙은 이미지레이어에만 적용. 애니메이션레이어는 이름없으면 출력안함」,
/// 「이름없이 BOOK 그대로 출력」. Its cel name is empty, so the file wears the
/// layer's name alone ([celGroupFileBase]).
///
/// ⚠️THE ONE THE ROW SHOWS, not any unnamed cel of its BANK (F-98, 유저
/// 2026-09-12: 「이름 안정해지면 별개것임」): the bank is the link group's
/// and holds every 겸용 cut's unnamed picture of the row — each of them 「the
/// layer」 in its own cut, and no cel of this one.
String? _fileCelName(Layer axis, Frame frame) =>
    frame.celNumber ??
    (axis.kind.unnamedCelIsTheLayer &&
            authoredBlockOf(axis)?.frameId == frame.id
        ? ''
        : null);

/// [frames] in the order their cels are listed and written: by the name
/// [nameOf] files each under (a conte row's unnamed ones too, I-178),
/// the way a file browser orders names — digits by value, letters without
/// case.
///
/// 🚨F-177 (유저 2026-09-22): 「셀 출력시 미리보기의 셀 정렬, 지금 C1,2,3이
/// 있다면 C2,3,1 이런식으로 되있거나 A1,2,2a,3 이렇게 됬으면하는게
/// A1,2,3,4,5,6,7,8,9,2a 이렇게 됨. 즉 정렬을 윈도우 기준? 으로 해줬으면함」.
/// The bank's order is the order the drawings were MADE in — 2a, drawn last,
/// came after 9.
///
/// ⚠️Stable where two names are equal: the namer hands out `A1` and `A1_2`
/// in the order it meets them, and the bank's order still decides that.
List<Frame> _inCelOrder(
  List<Frame> frames,
  String? Function(Frame) nameOf,
) {
  final indexed = [for (var i = 0; i < frames.length; i += 1) (frames[i], i)]
    ..sort((a, b) {
      final byName = compareAsciiLowerCaseNatural(
        nameOf(a.$1) ?? '',
        nameOf(b.$1) ?? '',
      );
      return byName != 0 ? byName : a.$2.compareTo(b.$2);
    });
  return [for (final (frame, _) in indexed) frame];
}

/// Whether this cel has anything to draw: 「그림이 존재하는 영역만 출력」 —
/// a picture member whose frame there [drawn] says shows something.
/// Applied paper does not count — a cel of paper alone is not a cel.
bool _holdsAPicture(_PlacedCel placed, CelDrawn drawn) {
  final (:shown, baseFrame: _, :frames) = placed;
  for (var i = 0; i < shown.bundle.members.length; i += 1) {
    final member = shown.bundle.members[i];
    final frame = frames[i];
    if (shown.bundle.pictureIds.contains(member.id) &&
        frame != null &&
        drawn(shown.cut, member.id, frame.id)) {
      return true;
    }
  }
  return false;
}

/// One export RUN's naming: the shared [ExportCelFileNamer] plus the two
/// things a label's base name is derived from. A record rather than a
/// class of its own — the uniqueness law lives in the namer, and this is
/// only what the group planner has to carry alongside it.
typedef _NamingRun = ({
  Project project,
  CelsExportSpec spec,
  ExportCelFileNamer namer,
  StrengthWords? strengthWords,
});

extension _NamingRunFiles on _NamingRun {
  String fileNameFor({
    required String cutName,
    required CelFiledAs filed,
    required String celName,
  }) => namer.uniqueFileName(
    projectName: project.name,
    cutName: cutName,
    layerName: filed.label,
    base: celGroupFileBase(
      projectName: project.name,
      cutName: cutName,
      filed: filed,
      celName: celName,
      naming: namer.naming,
      letters: project.labelWords.letters,
    ),
  );
}

/// The cut's name on files and folders.
///
/// 겸용 cuts are ONE cut to the export (유저 2026-09-09: 「겸용컷은 하나라는
/// 느낌이야 … 겸용컷 비포함이란게 불가능하도록」): the whole link group's
/// names join with '-' in track order — `C012-015` — and the group exports
/// once, from its owner cut (the envelope's rule, [cutEnvelopeInkOwner]).
String celGroupCutName(Project project, Cut cut) {
  final group = linkedCutGroupInTrackOrder(project, cutId: cut.id);
  return group.length <= 1
      ? cut.name
      : [for (final sibling in group) sibling.name].join('-');
}

/// Builds the bundle cel plan for the Cels tab: rules → delta per cut (the
/// resolver), one bundle per base whose stack holds a selected picture, one
/// sheet per drawing of every listed row — a task where it is a cel that
/// has a picture ([drawn]), a refusal where it is not ([_celSheetsFor]).
/// Under the project scope a 겸용 group is walked once, from its owner cut.
/// A direction drawing's strength is written in [strengthWords]
/// ([directionCelName]); none writes none.
ExportCelGroupPlan buildExportCelGroupPlan({
  required Project project,
  required CutId activeCutId,
  required CelsExportSpec spec,
  required CelDrawn drawn,
  ExportProjectOverrides? overrides,
  String fileExtension = 'png',
  int Function(Cut cut)? sheetPagesOf,
  StrengthWords? strengthWords,
}) {
  _NamingRun naming() =>
      _namingRun(project, spec, fileExtension, strengthWords);
  final run = naming();
  final projectScope = spec.scope == ExportScopeKind.project;
  final sheets = <ExportCelSheet>[];
  final leftOut = <CutId, Iterable<ExportCelSheet> Function()>{};
  final unnamed = <CutId, Map<LayerId, int> Function()>{};
  final documents = <ExportDocumentSheet>[];
  for (final cut in exportCutsInScope(
    project: project,
    activeCutId: activeCutId,
    scope: spec.scope,
    overrides: overrides,
  )) {
    if (projectScope && cutEnvelopeInkOwner(project, cut.id) != cut.id) {
      continue;
    }
    final delta = overrides?.deltaFor(cut.id);
    final selection = resolveExportCelsSelection(
      cut: cut,
      spec: spec,
      delta: delta,
    );
    _CutRun entryOf(_NamingRun run, {required bool ofLeftOut}) => (
      cut: cut,
      cutName: celGroupCutName(project, cut),
      run: run,
      delta: delta,
      drawn: drawn,
      ofLeftOut: ofLeftOut,
    );
    final entry = entryOf(run, ofLeftOut: false);
    sheets.addAll(_celSheetsFor(entry, selection));
    // A namer of its own at each reading: a file that is not written takes
    // no name from one that is.
    leftOut[cut.id] = () =>
        _celSheetsFor(entryOf(naming(), ofLeftOut: true), selection);
    unnamed[cut.id] = () => {
      for (final ofLeftOut in [false, true])
        ..._unnamedIn(entryOf(run, ofLeftOut: ofLeftOut), selection),
    };
    documents.addAll(
      _documentsOf(entry, overrides, sheetPagesOf ?? (cut) => 1),
    );
  }
  return ExportCelGroupPlan(
    sheets: sheets,
    leftOut: leftOut,
    unnamed: unnamed,
    documents: documents,
    writesSheetInk: spec.writesSheetInk(fps: project.fps),
  );
}

/// A naming of [project]'s cels that has given no name yet.
_NamingRun _namingRun(
  Project project,
  CelsExportSpec spec,
  String fileExtension,
  StrengthWords? strengthWords,
) => (
  project: project,
  spec: spec,
  namer: ExportCelFileNamer(
    naming: spec.namingInForce,
    fileExtension: fileExtension,
  ),
  strengthWords: strengthWords,
);

/// One of a cut's documents before its files are counted: which, the cut it
/// is of and the name it is called by ([ExportDocumentSheet.named]), how
/// many files it is written as, whether those are the digital sheet's
/// halves ([XdtsSheetHalf]) rather than pages, and the cuts whose sheets
/// each holds whole ([ExportDocumentSheet.holds]).
typedef _Document = ({
  ExportCelKind kind,
  Cut of,
  String named,
  int pages,
  bool halves,
  List<Cut> holds,
});

/// The documents the export writes beside the cels of [entry]'s cut
/// (F-289, 유저 2026-10-05: 「타임시트 탭을 그냥 셀 탭의 내부로 편입.
/// 컷봉투탭도 셀 내부로 편입 … 기존의 범위는 셀의 범위 규칙 따라가고」): the
/// timesheet of every cut the entry stands for, the cut envelope — ONE
/// for a 겸용 group, which shares it ([cutEnvelopeInkOwner]) — and the film
/// of every cut, which runs frames of its own there too (I-151, 「셀은 컷마다
/// 출력이니까 컷마다 영상 출력하는것임」).
Iterable<ExportDocumentSheet> _documentsOf(
  _CutRun entry,
  ExportProjectOverrides? overrides,
  int Function(Cut cut) sheetPagesOf,
) sync* {
  final kinds = entry.run.spec.kinds;
  for (final document in [
    if (kinds.contains(ExportCelKind.timesheet))
      ..._timesheetsOf(entry, sheetPagesOf),
    if (kinds.contains(ExportCelKind.envelope))
      _pictureOf(ExportCelKind.envelope, _ownerOf(entry)),
    if (kinds.contains(ExportCelKind.video))
      for (final of in _cutsOf(entry)) _pictureOf(ExportCelKind.video, of),
  ]) {
    yield* _filesOf(document, entry, overrides);
  }
}

/// The document of [kind] that is [pages] files of [of]'s own, none of them
/// a digital sheet's.
_Document _pictureOf(ExportCelKind kind, Cut of, {int pages = 1}) => (
  kind: kind,
  of: of,
  named: of.name,
  pages: pages,
  halves: false,
  holds: const [],
);

/// The timesheets of [entry]'s cuts: a file a page ([sheetPagesOf]) as
/// pictures, two files as the XDTS — its blocks' ([XdtsSheetHalf]), those
/// of them written ([CelsExportSpec.xdtsHalves]) — and one as the TDTS,
/// which holds both, and every cut of a 겸용 group a sheet of it: ONE file
/// for the group, of its owner as the envelope is, called by the group's
/// name ([celGroupCutName]) — 🗣️a-timesheet-exports-as-tdts-Q1 (유저
/// 2026-12-18): 「겸용컷도 있으니까 참고될거임」, the samples' `12-57.tdts`.
Iterable<_Document> _timesheetsOf(
  _CutRun entry,
  int Function(Cut cut) sheetPagesOf,
) {
  const kind = ExportCelKind.timesheet;
  final cuts = _cutsOf(entry);
  return switch (entry.run.spec.sheetFormat) {
    ExportTimesheetFormat.sheetImage => [
      for (final of in cuts) _pictureOf(kind, of, pages: sheetPagesOf(of)),
    ],
    ExportTimesheetFormat.xdts => [
      for (final of in cuts)
        (
          kind: kind,
          of: of,
          named: of.name,
          pages: XdtsSheetHalf.values.length,
          halves: true,
          holds: [of],
        ),
    ],
    ExportTimesheetFormat.tdts => [
      (
        kind: kind,
        of: _ownerOf(entry),
        named: entry.cutName,
        pages: 1,
        halves: false,
        holds: cuts,
      ),
    ],
  };
}

/// The cuts [entry] stands for: every cut of its 겸용 group, in track order,
/// under either scope — each keeps a timesheet of its own.
///
/// 🗣️F-415 (유저 2026-10-19): 「셀 소재는 정상적으로 겸용컷 다 등록되서
/// 출력되는데 타임시트는 현재컷 타임시트만 출력리스트에 올라가있음. 타임시트던
/// 컷봉투던 뭐던 다 겸용컷 다 소재 출력리스트에 올라가야함」. ↩️Under the cut
/// scope it was the cut stood on alone — a rule no one had asked for, which
/// split the group the export treats as one cut (2026-09-09: 「겸용컷은
/// 하나라는 느낌이야」).
List<Cut> _cutsOf(_CutRun entry) =>
    linkedCutGroupInTrackOrder(entry.run.project, cutId: entry.cut.id);

/// The cut a document [entry]'s 겸용 group holds one of is OF — the
/// envelope's owner ([cutEnvelopeInkOwner]).
Cut _ownerOf(_CutRun entry) {
  final project = entry.run.project;
  final owner = cutEnvelopeInkOwner(project, entry.cut.id);
  return cutPositionOf(project, owner)?.cut ?? entry.cut;
}

/// The files of [document], listed in [entry]'s cut. Each answers to the
/// delta of the cut the document is OF: the file turned off there, by its
/// block or with its row.
Iterable<ExportDocumentSheet> _filesOf(
  _Document document,
  _CutRun entry,
  ExportProjectOverrides? overrides,
) sync* {
  final (:kind, :of, :named, :pages, :halves, :holds) = document;
  final delta = overrides?.deltaFor(of.id);
  for (var page = 0; page < pages; page += 1) {
    final half = halves ? XdtsSheetHalf.values[page] : null;
    // A half that is not written is no file ([CelsExportSpec.xdtsHalves]);
    // the other keeps its page, so a file turned off stays turned off.
    if (half != null && !entry.run.spec.xdtsHalves.contains(half)) {
      continue;
    }
    yield ExportDocumentSheet(
      kind: kind,
      listedIn: entry.cut,
      of: of,
      named: named,
      page: page,
      pageCount: pages,
      half: half,
      holds: holds,
      skipped:
          delta != null &&
          (delta.offDocuments.contains(kind) ||
              delta.skippedPages.contains((
                document: kind,
                page: page,
                half: half,
              ))),
      fileName: entry.run.namer.uniqueDocumentName(
        projectName: entry.run.project.name,
        cutName: entry.cutName,
        base:
            '${entry.run.namer.naming.prefixOf(kind)}'
            '${exportDocumentBase(kind, named, page, pages, half: half)}',
        extension: exportDocumentExtension(kind, entry.run.spec),
      ),
    );
  }
}

/// What the file of a cel says of the row it stands on: the kind its name
/// is led by, the name it goes under, and whose correction its picture is —
/// null of a material.
typedef CelFiledAs = ({
  ExportCelKind kind,
  String label,
  LayerRevise? correctedBy,
});

/// `[prefix][proj_][cut_]<label><cel>[suffix]` — the bundle reading of the
/// CSP naming options ([ExportCelNaming.includeLayerName] switches the LABEL
/// text, the number always prints; a cel with no number keeps its label),
/// led by what its kind's files start with ([ExportCelNaming.prefixOf] —
/// `_BG1`).
///
/// A DIRECTION drawing is named, not numbered ([directionCelName]): the
/// name stands off the label by an underscore and is never padded —
/// `Direction_T.U_A-B` (유저 2026-10-06: 「디렉션레이어는 프레임이름이랑
/// 레이어이름사이에 _ 넣고, 지시랑 첫/끝이름 사이에 _ 넣는거지」).
///
/// The suffix is what was typed, or — where the naming asks the labels for
/// it ([ExportCelSuffix.label]) — the letters of whose correction the cel's
/// picture is by its label ([CelFiledAs.correctedBy]): `A1e` — in the
/// work's [letters], the same table its pictures are read back by.
String celGroupFileBase({
  required String projectName,
  required String cutName,
  required CelFiledAs filed,
  required String celName,
  required ExportCelNaming naming,
  required ReviseLetters letters,
}) {
  final joined = StringBuffer(naming.prefixOf(filed.kind));
  if (naming.includeProjectName) {
    joined.write('${sanitizeExportFileComponent(projectName)}_');
  }
  if (naming.includeCutName) {
    joined.write('${sanitizeExportFileComponent(cutName)}_');
  }
  // An unnamed image cel has no number to print: the layer's name is its
  // whole name (유저 2026-09-25: 「이름없이 BOOK 그대로 출력」), so it prints
  // with the label switched off too — else the file would have no name.
  final labelled = naming.includeLayerName || celName.isEmpty;
  if (labelled) {
    joined.write(sanitizeExportFileComponent(filed.label));
  }
  if (filed.kind != ExportCelKind.direction) {
    joined.write(padFrameNumber(celName, naming.frameDigits));
  } else if (celName.isNotEmpty) {
    joined
      ..write(labelled ? '_' : '')
      ..write(sanitizeExportFileComponent(celName));
  }
  joined.write(switch (naming.suffixFrom) {
    ExportCelSuffix.custom => naming.suffix,
    ExportCelSuffix.label => letters.of(filed.correctedBy),
  });
  return joined.toString();
}
