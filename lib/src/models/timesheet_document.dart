import '../core/frozen_collections.dart';
import 'camera_instruction.dart';
import 'camera_moves.dart';
import 'camera_work_marks.dart' show cameraKeyLabel;
import 'cut.dart';
import 'cut_edges.dart';
import 'cut_id.dart';
import 'exposure_instruction.dart' show StrengthWords;
import 'frame.dart'
    show DrawingHead, InbetweenMark, defaultUnnamedDrawingMark, drawingHeadOf;
import 'frame_id.dart';
import 'key_range_move.dart' show transformKeyAgreedNames;
import 'layer.dart';
import 'layer_id.dart';
import 'layer_mark.dart';
import 'layer_process.dart';
import 'project_frame_rate.dart' show secondsPlusFramesLabel;
import 'dialogue_reading.dart';
import 'se_dialogue_spacing.dart';
import 'se_line_type.dart';
import 'sheet_fixed_lines.dart' show SheetLine;
import 'sheet_memo_side.dart';
import 'sheet_paint_layer.dart' show SheetPaintLayer;
import 'sheet_sources.dart';
import 'timeline_exposure.dart';
import 'timeline_repeat.dart';
import 'timesheet_info.dart';
import 'timesheet_sheet_kind.dart';
import 'track_se_window.dart';
import 'transition_geometry.dart';
import 'xdts_sheet_form.dart';

/// The colour label whose worker on the cut a sheet's 作業者 box names —
/// 러프원화 (유저 2026-10-05, F-291: 「타임시트에 적히는 이름 기준이
/// 원화이름인데, 그게아니라 레이아웃 아니면 러프원화의 이름임. 기본적으로
/// 러프원화이름이면 될거같고」). ↩️It was the 원화 (09-25: 「…스태프의 원화
/// 이름 인식하게하고」).
const LayerMark sheetArtistMark = LayerMark(process: LayerProcess.roughKey);

/// The pages a cut's sheet lays: how many, how many frames to a page, and how
/// many frames the cut draws on them.
typedef SheetPages = ({int count, int frames, int drawnFrames});

/// How many paper pages [drawnFrameCount] rows fill at [pageFrameCount]
/// rows a page — always at least one, and capped so junk data cannot ask
/// for a million sheets.
///
/// 🚨ONE arithmetic. The document is BUILT with it and the header's page
/// readout asks it again mid-drag with the live length (F-88), so the two
/// can never disagree about when a trim adds a sheet.
int timesheetPageCount(int drawnFrameCount, int pageFrameCount) =>
    pageFrameCount <= 0
    ? 1
    : ((drawnFrameCount + pageFrameCount - 1) ~/ pageFrameCount).clamp(
        1,
        1 << 20,
      );

/// What a timesheet column represents on the paper form.
enum TimesheetColumnKind {
  /// A column of the form's left ACTION block — the animation layers land
  /// here in order, headed by their real names; slots without a backing
  /// layer stay blank handwriting space (no placeholder letters).
  action,

  /// A CELL block form column — blank paper space with no printed letters;
  /// its role (cel re-assignment) is still user-undecided.
  cel,

  /// A dialogue/SE column (the S1/S2 slots between the rail and CELL).
  se,

  /// A camera-instruction column.
  camera;

  /// The stratum that prints this kind's column title
  /// ([TimesheetColumn.label]): a cel row's name — A, B — is a value the
  /// film holds and prints with the values, while an S slot's and a camera
  /// slot's letters are the form's own (F-485, 유저 2026-10-27: 「서식은
  /// 진짜 서식만 있어야함. 그래서 A같은 셀 이름은 텍스트 층에 넣도록. S1이나
  /// S2 이런 글자는 서식에 있어도 됨」). ↩️Every title printed with the
  /// form, and a Photoshop document's form row carried the cels' names.
  SheetPaintLayer get titleLayer => switch (this) {
    action || cel => SheetPaintLayer.content,
    se || camera => SheetPaintLayer.form,
  };

  /// The part of the values a column of this kind prints in.
  TimesheetContentPart get contentPart => switch (this) {
    action => TimesheetContentPart.action,
    cel => TimesheetContentPart.cel,
    se => TimesheetContentPart.se,
    camera => TimesheetContentPart.camera,
  };
}

/// Where on the sheet a value its CONTENT stratum
/// ([SheetPaintLayer.content]) prints stands — every value in exactly one,
/// so a print can hand some of them over alone.
///
/// 🗣️I-161-Q3 · Q4 (유저 2026-11-05: 「채운다(잉크 PNG 에도 싣는다)」 ·
/// 「우리 서식에서 하는거처럼 컷번호밑에 겸용컷 써준다」): the XDTS
/// viewer prints the cel columns itself and leaves the dialogue and camera
/// columns blank for the hand, so the ink page an export lays over it
/// carries the SE and CAM columns and the 겸용 line, and none of what the
/// viewer prints. Which parts those are is the export's to say; the sheet
/// answers for each one.
enum TimesheetContentPart {
  /// The header band's values — the drawn length under the duration too.
  header,

  /// The company logo an XDTS sheet prints in the viewer's logo place
  /// ([TimesheetDocument.printedLogo], I-162-Q5).
  logo,

  /// The cuts the cut is 겸용 with, under its name (F-558).
  linkedCuts,

  /// The memo band: each page's memos and the lines it writes of itself.
  memo,

  /// The ACTION block: its rows' names and their cells.
  action,

  /// The CELL block: its rows' names and their cells.
  cel,

  /// The books the ACTION block marks between its columns.
  books,

  /// The SE block: its entries, and the `~` where a sound crosses the cut.
  se,

  /// The CAM block: the camera's keys and the instructions.
  camera,

  /// The O.L an XDTS sheet draws of the cut as the viewer does — its marks
  /// over the camera block, and the lengths the Ponoc sheet writes — which
  /// the viewer prints itself from what its ink folder tells it
  /// (`xdtsViewerOverlaps`, I-162-Q7).
  overlaps,

  /// The cut's end line.
  cutEnd,
}

/// One cell of a timesheet column (one frame row).
enum TimesheetCellKind {
  /// Nothing on this row (paper stays blank).
  empty,

  /// First row of an uncovered run inside the playback range — the sheet
  /// "X" cell (same rule as the timeline grids: marks continue a run).
  emptyRunStart,

  /// The rest of that run, past its ×: [TimesheetCell.spanOffset] counts
  /// from the ×, so the block's stretch line runs down it as down a held
  /// drawing (유저 2026-10-21, F-430: 「이 늘림 선은 x부분 이후도 늘림선
  /// 긋는것임. 진짜 어디던 긋는느낌」). ↩️These rows were [empty].
  emptyRunSpan,

  /// A drawing exposure starts here; [TimesheetCell.label] carries the cel
  /// number ([Frame.celNumber] — the cel export files by the same rule) or
  /// the in-between mark for an unnamed drawing.
  drawing,

  /// Covered by the drawing above (the hold line runs through this row).
  held,

  /// An in-between mark (the sheet draws it as a filled dot).
  mark,

  /// First row of a REPEAT ghost chain (UI-R10 #6): the painter prints
  /// the notation-language repeat word here instead of re-listing cel
  /// numbers. Display only — the underlying timeline keeps the expanded
  /// 1,2,3,1,2,3 (XDTS/TDTS read that, never these cells).
  repeatStart,

  /// Inside a repeat ghost chain (the repeat guide line runs through).
  repeatSpan,

  /// First row of an END-hold ghost chain on a layer whose display is ONE
  /// cel held from row 1 (UI-R11 #15): prints the notation hold word
  /// (止め) vertically, like [repeatStart].
  holdStart,

  /// A camera keyframe row (camera column only).
  cameraKey,

  /// Between two camera keyframes (the camera column's motion line).
  cameraSpan,

  /// A camera-work instruction span starts here (instruction CAM columns);
  /// [TimesheetCell.label] carries the writing (event text or vocabulary
  /// name), [TimesheetCell.valueA] the A endpoint.
  instructionStart,

  /// Inside an instruction span (the duration line runs through this row).
  instructionSpan,

  /// The instruction span's last covered row (line end tick + B endpoint).
  instructionEnd,
}

class TimesheetCell {
  const TimesheetCell(
    this.kind, {
    this.label,
    this.mark,
    this.ring,
    this.spanLength,
    this.spanOffset,
    this.markType,
    this.valueA,
    this.valueB,
    this.seName,
    this.seType,
    this.seSpacing,
    this.seReading,
    this.keyLabel,
  });

  static const TimesheetCell blank = TimesheetCell(TimesheetCellKind.empty);

  /// This cell over [spanLength] rows, everything else as it prints — so a
  /// run that grows keeps every field without naming each one.
  TimesheetCell withSpanLength(int spanLength) => TimesheetCell(
    kind,
    label: label,
    mark: mark,
    ring: ring,
    spanLength: spanLength,
    spanOffset: spanOffset,
    markType: markType,
    valueA: valueA,
    valueB: valueB,
    seName: seName,
    seType: seType,
    seSpacing: seSpacing,
    seReading: seReading,
    keyLabel: keyLabel,
  );

  final TimesheetCellKind kind;

  /// Cel number for [TimesheetCellKind.drawing] cells — empty when the
  /// drawing has none and wears its [mark] instead; the writing for
  /// [TimesheetCellKind.instructionStart] cells; the camera's move on the
  /// rows of a stretch it makes in the camera column.
  final String? label;

  /// The in-between mark the cell wears: a [TimesheetCellKind.mark] row's
  /// dot, and a drawing's head when it has no cel number ([drawingHeadOf]) —
  /// one mark, drawn one way (유저 2026-09-24).
  final InbetweenMark? mark;

  /// The ring a drawing's head draws round its [label] — the mark a hand
  /// gave the drawing (I-185, [drawingHeadOf]): mark 1 a circle, mark 2 a
  /// triangle — or null where none did.
  final InbetweenMark? ring;

  /// Rows the span covers. Drawing spans set it on the start cell only
  /// (vertical text fitting); instruction spans set it on EVERY covered
  /// row — the painter re-derives the whole mark per row so spans crossing
  /// page halves keep painting.
  final int? spanLength;

  /// This row's distance from its instruction span's start row (instruction
  /// cells, and a camera move's rows) — with [spanLength] it places the row
  /// inside the span's mark geometry.
  final int? spanOffset;

  /// The span's mark shape ([InstructionEvent.markIn] — instruction cells
  /// only); null paints no mark, the span that has none (「(없음)」).
  /// ↩️Null painted as [CameraInstructionMarkType.bar], the dangling mark's
  /// fallback, which `markIn` gives now.
  final CameraInstructionMarkType? markType;

  /// The sheet's A → B endpoint values (instruction start cells only; the
  /// painter prints A at the start and B at the end row).
  final String? valueA;
  final String? valueB;

  /// SE drawing start cells only: the entry's speaker/effect name — method
  /// A prints it across the whole start row (accent box + underline, Toei
  /// style) with the dialogue distributing below.
  final String? seName;

  /// SE drawing start cells only: the line's delivery (I-20) — the sheet
  /// prints it over the name when [SeLineType.writtenOut] says so.
  final SeLineType? seType;

  /// SE drawing start cells only: where the dialogue's glyphs stand down
  /// the block's rows (F-496 ③), as the timeline lays them.
  final SeDialogueSpacing? seSpacing;

  /// SE drawing start cells only: the reading a hand wrote for the dialogue
  /// (I-217-Q2), which the sheet writes in place of its draft.
  final SeReading? seReading;

  /// What a [TimesheetCellKind.cameraKey] row writes for its key: the key's
  /// name, else the frame it stands on — as every surface labels a camera
  /// key ([cameraKeyLabel]; I-89 ⑤, 유저 2026-10-10: 「헤더이름따라서 이름
  /// 적고, 없거나 하면 아까 정한대로 12f 이런식으로 프레임 번호」).
  /// ↩️The row was a dot (유저 2026-10-13: 「아직도 타임시트 용지패널에
  /// 카메라 키가 동그란 점을 찍거든?」). ⛔Not [label]: on a key row that is
  /// the move the stretch from it makes.
  final String? keyLabel;

  /// Equal cells print the same — what lets the sheet tell a drag that
  /// re-prints a column from one that only moves a value it does not print
  /// (sheet-prints-only-its-drags).
  @override
  bool operator ==(Object other) =>
      other is TimesheetCell &&
      other.kind == kind &&
      other.label == label &&
      other.mark == mark &&
      other.ring == ring &&
      other.spanLength == spanLength &&
      other.spanOffset == spanOffset &&
      other.markType == markType &&
      other.valueA == valueA &&
      other.valueB == valueB &&
      other.seName == seName &&
      other.seType == seType &&
      other.seSpacing == seSpacing &&
      other.seReading == seReading &&
      other.keyLabel == keyLabel;

  @override
  int get hashCode => Object.hash(
    kind,
    label,
    mark,
    ring,
    spanLength,
    spanOffset,
    markType,
    valueA,
    valueB,
    seName,
    seType,
    seSpacing,
    seReading,
    keyLabel,
  );
}

/// One sheet column: the printed column header plus one cell per document
/// row. Slots without a backing layer hold blank cells — the paper form
/// always shows them.
class TimesheetColumn {
  const TimesheetColumn({
    required this.kind,
    required this.label,
    required this.cells,
    this.layerName,
    this.layerId,
    this.previewCellsBuilder,
    this.crossesCutEnd = false,
    this.spillInLeadFrames,
    this.cutEdges = CutEdges.none,
  });

  final TimesheetColumnKind kind;

  /// The printed column header: the backing layer's REAL name for
  /// layer-backed slots, 'S1'/'S2'/camera indices for form slots, and empty
  /// for unbacked slots (nothing prints — no placeholder letters).
  final String label;

  /// The backing layer's name (action/SE slots only); null for empty slots.
  final String? layerName;

  /// The backing layer's id (action/SE/instruction slots) — the timeline
  /// drag preview overlay matches its per-layer previews to columns by
  /// this (UI-R9 #7).
  final LayerId? layerId;

  final List<TimesheetCell> cells;

  /// Re-derives this column's cells from a substituted layer — the
  /// timeline drag-preview path (UI-R18 #7): baked at document build so
  /// the painter can preview ANY layer-backed column kind (action, SE,
  /// camera instruction) without knowing each kind's cell recipe. Null
  /// for unbacked slots.
  final List<TimesheetCell> Function(Layer layer)? previewCellsBuilder;

  /// SE columns: whether a sound starting inside this cut runs past the
  /// line it is drawn to — its 尺 plus the のりしろ — the timeline's `~`
  /// continuation mark, printed on the sheet at that end line (SE
  /// globalization round; F-358). Pure display.
  final bool crossesCutEnd;

  /// SE columns: how far into a sound from an earlier cut row 0 already is
  /// — the block there began that many frames before the cut — or null
  /// when none spills in ([TrackSeWindow.spillInLeadFrames]). The sheet
  /// lays its words out from that head and shows its own part (F-358).
  final int? spillInLeadFrames;

  /// SE columns: where the track's cuts begin and end on the sheet's rows,
  /// which a line crossing them is shared out at (F-729).
  final CutEdges cutEdges;

  /// SE columns: whether a sound from an earlier cut spills into row 0 —
  /// the timeline's start-side `~`, printed at the column's first row.
  bool get spillsInAtStart => spillInLeadFrames != null;
}

/// One paper page: [frameCount] rows starting at [startFrame], laid out in
/// two side-by-side halves of [TimesheetDocument.halfFrameCount] rows.
class TimesheetPage {
  const TimesheetPage({
    required this.index,
    required this.startFrame,
    required this.frameCount,
  });

  final int index;
  final int startFrame;
  final int frameCount;
}

/// The timesheet as a pure document view-model: what the sheet painter
/// draws and what the sheet exporters (XDTS, auto-sheet, ...) read. Built
/// from the cut's unified timeline model; carries no widget or session
/// references, so a snapshot can cross windows/isolates later.
///
/// The column set follows the Japanese paper form: the ACTION block carries
/// the onTimesheet animation layers (headed by their real names, leftover
/// slots blank), then the frame rail, S1/S2 dialogue-SE slots, the CELL
/// block — the 動画 layers, which the ACTION block does not carry (F-406)
/// — and the camera columns: fixed slots that stay blank when unbacked,
/// with no placeholder letters anywhere.
class TimesheetDocument {
  TimesheetDocument._({
    required this.title,
    required this.episode,
    required this.artist,
    required this.printedLogo,
    required this.memo,
    required this.rightMemo,
    required this.pageFixedLines,
    required this.visibleHeaderFields,
    required this.exposureBarThreshold,
    required this.cellExposureBarThreshold,
    required this.cutName,
    required this.linkedCuts,
    required this.scene,
    required this.fps,
    required this.playbackFrameCount,
    this.transitionHandles = CutTransitionHandles.none,
    required this.sheetKind,
    required this.xdtsForm,
    required this.xdtsColumns,
    this.unprintedCelRows = 0,
    required this.pageFrameCount,
    required this.columns,
    required this.books,
    required this.pages,
  });

  factory TimesheetDocument.fromCut({
    required Cut cut,
    required String projectName,
    required int fps,
    TimesheetInfo info = TimesheetInfo.empty,
    // Rows a page holds, in seconds: the cut's sheet's ([sheetKind]) —
    // a test lays shorter pages with it.
    int? pageSeconds,
    CameraInstructionDef? Function(String instructionId)? instructionDefById,
    // The words a direction block's strength prints as after its name, in
    // the notation language (I-225-Q3) — `cutSheetDocument`'s; none prints
    // the name alone.
    StrengthWords? strengthWords,
    // TRACK-owned SE rows (global-frame timelines) shown windowed to this
    // cut; [cutStartFrame] is the cut's global start on its track.
    List<Layer> trackSeLayers = const [],
    int cutStartFrame = 0,
    // Where that track's cuts begin and end, on its own frames: what a line
    // crossing them is shared out at (F-729).
    CutEdges cutEdges = CutEdges.none,
    // The track's transition spans on the GLOBAL axis. Only the ones that
    // CROSS one of this cut's boundaries matter, and what they buy the
    // sheet is のりしろ: the frames drawn outside the conte 尺 so the two
    // ramps of an O.L have something to cross-fade.
    List<TransitionSpan> transitionSpans = const [],
    // D31: the transition row PROJECTED into this cut (the session's
    // cut-view clone — spans re-keyed to cut-local starts, a crossing
    // span at full length on its own side). Non-null prints it as one
    // more CAM column through the instruction recipe; the caller gates on
    // the row's own onTimesheet flag, so a toggled-off row stays blank
    // form space like every other unbacked slot.
    Layer? transitionLayer,
    // DATA-sheet cells (UI-R24 #1): print the EXPORT-SOURCE data instead
    // of the notation shorthand — every ghost chain (repeat word, 止め,
    // front-hold relocation) renders verbatim as the concrete per-entry
    // cel labels XDTS/TDTS write. Holds stay holds (labels never tile
    // down held rows). The ACTION and SE blocks follow it; the CELL block
    // prints data always (F-453, below).
    bool dataSheet = false,
    // The mark a drawing with no name wears (Preferences ▸ Display, F-489)
    // — the app's pick, which `cutSheetDocument` hands every sheet.
    InbetweenMark unnamedMark = defaultUnnamedDrawingMark,
    // What each page writes of itself in its memo band (F-542), asked of its
    // caller as the pages stand: `cutSheetDocument` gathers it, the sheet's
    // geometry stays here.
    List<List<SheetLine>> Function(SheetPages pages)? fixedLinesOfPages,
    // The cuts it is 겸용 with, by name ([linkedCuts]) — the work's, which
    // `cutSheetDocument` reads.
    List<String> linkedCuts = const [],
  }) {
    if (fps <= 0) {
      throw ArgumentError.value(fps, 'fps', 'fps must be positive.');
    }
    if (pageSeconds != null && pageSeconds <= 0) {
      throw ArgumentError.value(
        pageSeconds,
        'pageSeconds',
        'pageSeconds must be positive.',
      );
    }

    final sources = SheetSources.of(
      cut: cut,
      trackSeLayers: trackSeLayers,
      cutEdges: cutEdges,
      cutStartFrame: cutStartFrame,
      transitionSpans: transitionSpans,
    );
    final playbackFrameCount = sources.playbackFrameCount;
    final drawnFrameCount = sources.drawnFrameCount;
    final sheetKind = printedSheetKindOf(cut, sources, fps: fps);
    // Every sheet keeps each row in its block (F-406) — an XDTS sheet too,
    // where the viewer prints our 原画 file's in the ACTION block and our
    // 動画 file's in the CELL block (I-162-Q6, [XdtsSheetForm]).
    final actionLayers = sources.actionLayers;
    final cellLayers = sources.cellLayers;
    final seColumnCount = sheetKind.seColumns;
    final cameraColumnCount = sheetKind.cameraColumns;
    final xdtsColumns = sources.celColumnsAcross;
    final xdtsForm = sheetKind.xdtsFormFor(columns: xdtsColumns);
    final celBlocks = sheetKind.celBlockColumns(
      actions: actionLayers.length,
      cells: cellLayers.length,
    );
    final pageFrameCount = pageSeconds == null
        ? sheetKind.pageFramesAt(fps)
        : pageSeconds * fps;
    final pageCount = timesheetPageCount(drawnFrameCount, pageFrameCount);
    final rowCount = pageCount * pageFrameCount;

    final seSlots = sources.seLayers;
    final instructionLayers = sources.instructionLayers;
    // The CAM keyframe column obeys the camera layer's timesheet toggle
    // (unified layer controls); toggled off it stays printed blank form
    // space, like an unbacked slot.
    final cameraOnSheet = cut.layers.cameraOnSheet;
    // CAM slots: the camera-keyframe column, one per instruction row, and
    // — when a transition rides the sheet (D31) — one more for it. Spare
    // fixed slots absorb them first; a crowded cut grows the block, the
    // way instruction rows already do.
    final backedCameraSlots =
        1 + instructionLayers.length + (transitionLayer == null ? 0 : 1);
    final cameraSlotCount = backedCameraSlots > cameraColumnCount
        ? backedCameraSlots
        : cameraColumnCount;
    // 🚨A5-4 (유저 2026-08-22): 「위에서부터 카메라/트랜지션/디렉션 고정 …
    // **타임시트에도 이 위치관계 반영**」.
    //
    // ⛔The sheet used to print camera → directions → transition, which was
    // a THIRD answer to the same question: the rail said camera, transition,
    // direction, and the sheet GRID (which reads `sectionedLayerOrder`) said
    // whatever a stray drag had left behind. One relationship, three
    // renderings — so the transition takes the slot right after the camera
    // here too, and the directions follow it.
    final transitionSlot = transitionLayer == null ? -1 : 1;
    final firstInstructionSlot = transitionLayer == null ? 1 : 2;

    final cameraColumns = _CameraColumns(
      transitionSlot: transitionSlot,
      transitionLayer: transitionLayer,
      firstInstructionSlot: firstInstructionSlot,
      instructionLayers: instructionLayers,
      cameraOnSheet: cameraOnSheet,
      cut: cut,
      rowCount: rowCount,
      instructionDefById: instructionDefById,
      strengthWords: strengthWords,
    );
    final actionSlots = celBlocks.action;
    final seColumnSlots = _slotCount(seColumnCount, seSlots);
    final columns = <TimesheetColumn>[
      // The cel rows fill the ACTION block in order, headed by their real
      // names — but the 動画 and 仕上げ ones, which fill the CELL block by
      // the same law (F-406 · F-431); unbacked slots stay blank
      // handwriting space.
      // I-162-Q1 (유저 2026-11-05): 「XDTS 서식에서만 뷰어 표기」 — an XDTS
      // sheet writes the block as the viewer does, from its data
      // ([xdtsViewerNotation]): its 止メ and リピート, never our words.
      for (var slot = 0; slot < actionSlots; slot += 1)
        _celRowColumn(
          TimesheetColumnKind.action,
          slot,
          actionLayers,
          rowCount,
          playbackFrameCount,
          dataSheet || (xdtsForm?.writesAsTheViewer ?? false),
          unnamedMark,
        ),
      for (var slot = 0; slot < seColumnSlots; slot += 1)
        _seColumn(
          slot,
          seSlots,
          rowCount,
          playbackFrameCount,
          dataSheet,
          sources.clipToSheet,
          cutEdges: sources.cutEdges,
          drawnFrameCount: drawnFrameCount,
          sheetOf: cut.id,
          unnamedMark: unnamedMark,
        ),
      // 🗣️F-453 (유저 2026-10-23): 「타임시트패널의 셀란은 항상 데이터시트임.
      // 데이터시트 표기시트를 따르지않음. 데이터시트 고정이 업계 기본이기때문」 —
      // the CELL block prints its data whichever way the sheet reads.
      for (var slot = 0; slot < celBlocks.cel; slot += 1)
        _celRowColumn(TimesheetColumnKind.cel, slot, cellLayers, rowCount, playbackFrameCount, true, unnamedMark),
      // CAM block: slot 0 keeps the camera transform keyframes; the
      // instruction rows (CAM 2 …) follow in layer order, growing the block
      // past the fixed count when a cut carries more.
      for (var slot = 0; slot < cameraSlotCount; slot += 1)
        cameraColumns.column(slot),
    ];

    return TimesheetDocument._(
      title: info.titleOr(projectName),
      episode: info.episode,
      artist: cut.metadata.staffNameFor(sheetArtistMark),
      printedLogo: xdtsForm == null ? null : info.logoAssetPath,
      memo: cut.metadata.memo,
      rightMemo: cut.metadata.rightMemo,
      pageFixedLines:
          fixedLinesOfPages?.call((
            count: pageCount,
            frames: pageFrameCount,
            drawnFrames: drawnFrameCount,
          )) ??
          const [],
      visibleHeaderFields: frozenList(info.visibleFields),
      exposureBarThreshold: info.exposureBarThreshold,
      cellExposureBarThreshold: info.cellExposureBarThreshold,
      cutName: cut.name,
      linkedCuts: frozenList(linkedCuts),
      scene: cut.metadata.scene,
      fps: fps,
      playbackFrameCount: playbackFrameCount,
      transitionHandles: sources.handles,
      sheetKind: sheetKind,
      xdtsForm: xdtsForm,
      xdtsColumns: xdtsColumns,
      unprintedCelRows: sheetKind.celRowsLeftOff(sources.celRows),
      pageFrameCount: pageFrameCount,
      columns: frozenList(columns),
      books: frozenList(
        sources.actionBookTags(shortened: info.sheetBookNamesShortened),
      ),
      pages: frozenList([
        for (var page = 0; page < pageCount; page += 1)
          TimesheetPage(
            index: page,
            startFrame: page * pageFrameCount,
            frameCount: pageFrameCount,
          ),
      ]),
    );
  }

  static TimesheetColumn _seColumn(
    int slot,
    List<({Layer layer, int? spillInLeadFrames})> seSlots,
    int rowCount,
    int playbackFrameCount,
    bool dataSheet,
    Layer Function(Layer displayClone) clipToSheet, {
    required CutEdges cutEdges,
    required int drawnFrameCount,
    required CutId sheetOf,
    required InbetweenMark unnamedMark,
  }) {
    return TimesheetColumn(
      kind: TimesheetColumnKind.se,
      // The layer's stored name — the same label the timeline and
      // storyboard rows show (W3 ordering unification).
      label: slot < seSlots.length
          ? seSlots[slot].layer.name
          : 'S${slot + 1}',
      layerName: slot < seSlots.length ? seSlots[slot].layer.name : null,
      layerId: slot < seSlots.length ? seSlots[slot].layer.id : null,
      // The `~` at the line the cut is DRAWN to, as the timeline's rows
      // mark it (F-358, [seSoundRunsPast]).
      crossesCutEnd:
          slot < seSlots.length &&
          seSoundRunsPast(seSlots[slot].layer, drawnFrameCount),
      spillInLeadFrames: slot < seSlots.length
          ? seSlots[slot].spillInLeadFrames
          : null,
      cutEdges: cutEdges,
      cells: slot < seSlots.length
          ? timesheetLayerCells(
              layer: seSlots[slot].layer,
              rowCount: rowCount,
              playbackFrameCount: playbackFrameCount,
              // SE columns stay blank between entries on paper — no X;
              // the speaker name rides along for the method-A name row.
              markEmptyRuns: false,
              seWritingOf: sheetOf,
              dataSheet: dataSheet,
              unnamedMark: unnamedMark,
            )
          : _blankCells(rowCount),
      // SE drags preview live (UI-R18 #7): the timeline publishes
      // the DISPLAY clone under the same id — open-ended now, so the
      // sheet's own end clip applies before the recipe.
      previewCellsBuilder: slot < seSlots.length
          ? (layer) => timesheetLayerCells(
              layer: clipToSheet(layer),
              rowCount: rowCount,
              playbackFrameCount: playbackFrameCount,
              markEmptyRuns: false,
              seWritingOf: sheetOf,
              dataSheet: dataSheet,
              unnamedMark: unnamedMark,
            )
          : null,
    );
  }

  static TimesheetColumn _celRowColumn(TimesheetColumnKind kind, int slot, List<Layer> animationLayers, int rowCount, int playbackFrameCount, bool dataSheet, InbetweenMark unnamedMark) {
    final layer = slot < animationLayers.length ? animationLayers[slot] : null;
    List<TimesheetCell> cellsOf(Layer layer) => timesheetLayerCells(
      layer: layer,
      rowCount: rowCount,
      playbackFrameCount: playbackFrameCount,
      dataSheet: dataSheet,
      unnamedMark: unnamedMark,
    );
    return TimesheetColumn(
      kind: kind,
      label: layer?.name ?? '',
      layerName: layer?.name,
      layerId: layer?.id,
      cells: layer == null ? _blankCells(rowCount) : cellsOf(layer),
      previewCellsBuilder: layer == null ? null : cellsOf,
    );
  }

  /// Sheet-header text: the work's title (the project's name while it has
  /// none) and episode from [TimesheetInfo], and the sheet's 作業者 — the
  /// cut's 러프원화 worker ([sheetArtistMark]).
  final String title;
  final String episode;
  final String artist;

  /// The logo this sheet prints, a media pool path: the work's, the one the
  /// conte and the envelope print ([TimesheetInfo.logoAssetPath]), on an
  /// XDTS sheet (I-162-Q5); none on one of our own or in a work with none.
  final String? printedLogo;

  /// The Direction memo printed in the first page's memo band
  /// ([CutMetadata.memo]) — editable in place on the sheet, the person's
  /// alone. ↩️A new direction wrote its shorthand into it (R5-⑥) until I-72
  /// took that out.
  final String memo;

  /// The memo on the right of the first page's band
  /// ([CutMetadata.rightMemo]).
  final String rightMemo;

  /// Whether page [page] holds the memos: the first alone. The pages after
  /// it keep their band — its fixed lines and the ink on it — with no memo
  /// to print or type (🗣️F-740, [CutMetadata.memo]).
  static bool holdsMemos(int page) => page == 0;

  /// The memo on [side] of page [page], empty on a page that holds none
  /// ([holdsMemos]).
  String memoTextOf(int page, {SheetMemoSide side = SheetMemoSide.left}) =>
      !holdsMemos(page)
      ? ''
      : switch (side) {
          SheetMemoSide.left => memo,
          SheetMemoSide.right => rightMemo,
        };

  /// What each page writes of itself over its memos, by page: a conte cell's
  /// fixed lines (`SheetFixedLines`, F-542), never in a memo.
  final List<List<SheetLine>> pageFixedLines;

  /// The fixed lines on page [page], none where it writes none.
  List<SheetLine> fixedLinesOf(int page) =>
      page >= 0 && page < pageFixedLines.length
      ? pageFixedLines[page]
      : const [];

  /// The ACTION and CELL blocks' stretch lines, mirrored from
  /// [TimesheetInfo] (null = off, N = down a run longer than N, from the
  /// cell after its head) — each block its own ([stretchLineOver]).
  final int? exposureBarThreshold;
  final int? cellExposureBarThreshold;

  /// The run length past which a run in a column of [kind] draws its
  /// stretch line (F-647 ①), or null for none: the ACTION block's and the
  /// CELL block's each their own (유저 2026-10-21, F-430: 「액션란이랑 셀란
  /// 늘림선 따로따로」), and no other column draws one.
  int? stretchLineOver(TimesheetColumnKind kind) => switch (kind) {
    TimesheetColumnKind.action => exposureBarThreshold,
    TimesheetColumnKind.cel => cellExposureBarThreshold,
    TimesheetColumnKind.se || TimesheetColumnKind.camera => null,
  };

  /// The header boxes the form prints, in printing order (the user hides
  /// boxes per project via [TimesheetInfo.hiddenFields]).
  final List<TimesheetHeaderField> visibleHeaderFields;

  final String cutName;

  /// The cuts this one is 겸용 with, by name, in track order — the header
  /// prints them under [cutName] (F-558).
  final List<String> linkedCuts;

  /// The cut's scene, empty where none is written (`CutMetadata.scene`).
  final String scene;
  final int fps;

  /// The cut's playback length — its CONTE 尺. Rows beyond
  /// [drawnFrameCount] (page padding) stay blank.
  final int playbackFrameCount;

  /// The のりしろ this cut owes to the transitions that cross its
  /// boundaries. Empty unless a transition span straddles one.
  final CutTransitionHandles transitionHandles;

  /// How many rows the animator actually fills: the conte 尺 plus のりしろ.
  /// This is the parenthesised number on the sheet — `2+0 (2+12)` — and the
  /// row the blue のりしろ end line is drawn at.
  ///
  /// 撮ま!: 「シートは必ずここまで記入する（止めやリピートでも省略しては
  /// いけない）」. Leaving it at the conte 尺 is the documented way to end up
  /// with 尺変更 retakes.
  int get drawnFrameCount =>
      transitionHandles.drawnFrames(playbackFrameCount);

  /// The paper the sheet prints on — the cut's, or the 3-second sheet
  /// when the cut's cel layers outgrow the 6-second one ([sheetKindFor]).
  final TimesheetSheet sheetKind;

  /// The XDTS Viewer's sheet the cut prints on, laid out for its columns —
  /// null on one of our own ([TimesheetSheet.xdtsFormFor]).
  final XdtsSheetForm? xdtsForm;

  /// The wider block's cel rows ([SheetSources.celColumnsAcross]): what the
  /// viewer widens both blocks to, under the sheet and its ink.
  final int xdtsColumns;

  /// The cel rows the paper has no column for
  /// ([TimesheetSheetRowsLeftOff.celRowsLeftOff]): on a company's paper,
  /// which does not widen, those past its blocks' columns — printed nowhere
  /// and warned of. 🗣️I-197-Q6 (유저 2026-12-09): 「넘친 행은 안 찍고
  /// 경고」. None on any other paper: its blocks grow for its rows.
  final int unprintedCelRows;

  /// Rows per paper page ([TimesheetSheet.pageFramesAt]).
  final int pageFrameCount;

  final List<TimesheetColumn> columns;

  /// The books tagged over the ACTION block, left to right — each at a
  /// boundary of its columns, as a column index ([SheetBook]). The CELL
  /// block marks none (F-430, [SheetSources.actionBooks]).
  final List<SheetBook> books;

  final List<TimesheetPage> pages;

  /// Rows per strip: a page lays [TimesheetSheet.strips] side-by-side
  /// strips of this many rows — two HALVES on the 6-second sheet, the last
  /// taking any odd remainder, and one on the 3-second sheet.
  int get halfFrameCount => pageFrameCount ~/ sheetKind.strips;

  /// Total document rows (pages × pageFrameCount).
  int get rowCount => pages.length * pageFrameCount;

  /// The cut duration in the sheet's `초+コマ` notation (e.g. '2+12').
  ///
  /// This is the CONTE 尺 — the number that sums to the running time, and
  /// the one 撮ま! insists goes in the 尺 column: 「O.Lの中心までの尺を記入
  /// する（のりしろを含むと総尺計算の際に間違いのもとになる）」.
  String get durationLabel => frameLabel(playbackFrameCount);

  /// What the animator actually draws, in the same notation — the
  /// parenthesised half of `2+0 (2+12)`. Null when there is no のりしろ, so
  /// a sheet without transitions prints one number as it always did.
  String? get drawnDurationLabel =>
      transitionHandles.isEmpty ? null : frameLabel(drawnFrameCount);

  /// Any frame count in this sheet's `초+コマ` notation — the conte's own
  /// spelling ([secondsPlusFramesLabel]), asked with the sheet's fps.
  ///
  /// ⛔It used to spell the division out again here. The paint asks this
  /// with the LIVE length while a cut-length drag is in flight (F-88), and
  /// a second spelling is how the header and the conte would print one
  /// number two ways.
  String frameLabel(int frames) => secondsPlusFramesLabel(frames, fps);

  static int _slotCount(int fixedSlots, List<Object> layers) {
    return layers.length > fixedSlots ? layers.length : fixedSlots;
  }

  static List<TimesheetCell> _blankCells(int rowCount) {
    return List<TimesheetCell>.filled(rowCount, TimesheetCell.blank);
  }

  /// Derives one layer's column cells from the unified timeline model:
  /// drawing starts carry the cel number, covered rows hold, block-owned
  /// inbetween dots (breakdownMarks) show their marks on their held rows, and
  /// the FIRST row of each uncovered run inside the playback range gets the X
  /// (same rule as the timeline grids). Public as [timesheetLayerCells]
  /// so the drag preview overlay derives one column from a preview layer
  /// without rebuilding the document (UI-R9 #7).
  static List<TimesheetCell> _layerCells({
    required Layer layer,
    required int rowCount,
    required int playbackFrameCount,
    required InbetweenMark unnamedMark,
    bool markEmptyRuns = true,
    CutId? seWritingOf,
    bool dataSheet = false,
  }) {
    final pass = _LayerCellsPass(
      layer: layer,
      rowCount: rowCount,
      seWritingOf: seWritingOf,
      dataSheet: dataSheet,
      unnamedMark: unnamedMark,
    );
    pass.writeBlocks();
    if (markEmptyRuns) {
      pass.markEmptyRuns(playbackFrameCount);
    }
    return pass.cells;
  }

  /// An instruction row's CAM column: each event prints its writing (free
  /// text, vocabulary-name fallback) at the start with the A endpoint, its
  /// def's mark through the covered rows (straight duration line, FI/FO
  /// wedge or O.L bowtie) and the B endpoint on the last one — the paper
  /// sheet's camera-work notation. Every covered row carries the span's
  /// mark geometry so the painter can re-derive it row by row.
  static List<TimesheetCell> _instructionCells({
    required Layer layer,
    required int rowCount,
    CameraInstructionDef? Function(String instructionId)? defById,
    StrengthWords? strengthWords,
  }) {
    final cells = List<TimesheetCell>.filled(rowCount, TimesheetCell.blank);
    for (final entry in layer.instructions.entries) {
      final start = entry.key;
      if (start >= rowCount) {
        continue;
      }
      final event = entry.value;
      final endExclusive = (start + event.length).clamp(0, rowCount);
      final spanLength = endExclusive - start;
      final markType = event.markIn(defById);
      cells[start] = TimesheetCell(
        TimesheetCellKind.instructionStart,
        label: event.displayLabel(
          event.defIn(defById),
          strengthWords: strengthWords,
        ),
        spanLength: spanLength,
        spanOffset: 0,
        markType: markType,
        valueA: event.valueA,
        valueB: event.valueB,
      );
      for (var row = start + 1; row < endExclusive; row += 1) {
        cells[row] = TimesheetCell(
          row == endExclusive - 1
              ? TimesheetCellKind.instructionEnd
              : TimesheetCellKind.instructionSpan,
          // The writing rides EVERY covered row (like the mark geometry):
          // the painter prints it on the span's middle row, which may sit
          // in another page half than the start.
          label: cells[start].label,
          spanLength: spanLength,
          spanOffset: row - start,
          markType: markType,
          valueB: row == endExclusive - 1 ? event.valueB : null,
        );
      }
    }
    return cells;
  }

  /// The first camera column: keyframe rows, and over each stretch the
  /// camera moves along ([cameraMoves], I-73 ⑤) a line from its key to the
  /// next with its move's name — on the stretch's rows with their place in
  /// it, as an instruction column carries a span's name, to be written once
  /// on its middle row (「타임시트 CAM 첫 칸에도 같은 이름」). The key that
  /// ends a stretch begins the next, so it carries the next one. A key's
  /// row writes the key as every surface does ([TimesheetCell.keyLabel]).
  ///
  /// 🗣️유저 2026-12-01: 「카메라지시란에 6f랑 15f랑 선이 이어져있거든?
  /// 멈춘구간은 선 안긋도록」 · 「타임라인행도 끊도록 통일하자」 — a stretch
  /// it stands still along has its keys and nothing between them, the line
  /// asking what the name asks, as the camera row's does
  /// (`PropertyLaneRow.keyLineStretches`).
  /// ↩️Every two keys in a row were joined, whether it moved or not.
  static List<TimesheetCell> _cameraCells({
    required Cut cut,
    required int rowCount,
    CameraInstructionDef? Function(String instructionId)? defById,
  }) {
    final cells = List<TimesheetCell>.filled(rowCount, TimesheetCell.blank);
    final names = transformKeyAgreedNames(cut.camera.track);
    for (final row in cut.camera.keyframes.keys) {
      if (row < rowCount) {
        cells[row] = TimesheetCell(
          TimesheetCellKind.cameraKey,
          keyLabel: cameraKeyLabel(names[row], row),
        );
      }
    }
    for (final move in cameraMoves(cut.camera.track)) {
      if (move.to >= rowCount) {
        continue; // Its line is not on the sheet either.
      }
      final word = cameraMoveWord(move, (id) => defById?.call(id));
      for (var row = move.from; row < move.to; row += 1) {
        cells[row] = TimesheetCell(
          row == move.from ? cells[row].kind : TimesheetCellKind.cameraSpan,
          label: word,
          spanLength: move.to - move.from + 1,
          spanOffset: row - move.from,
          keyLabel: cells[row].keyLabel,
        );
      }
    }
    return cells;
  }
}

/// One layer's sheet-column cells, derived straight from the (possibly
/// PREVIEW) layer — the drag overlay's per-column source (UI-R9 #7). The
/// same derivation [TimesheetDocument.fromCut] uses for its action/SE
/// columns.
List<TimesheetCell> timesheetLayerCells({
  required Layer layer,
  required int rowCount,
  required int playbackFrameCount,
  required InbetweenMark unnamedMark,
  bool markEmptyRuns = true,
  CutId? seWritingOf,
  bool dataSheet = false,
}) {
  return TimesheetDocument._layerCells(
    layer: layer,
    rowCount: rowCount,
    playbackFrameCount: playbackFrameCount,
    unnamedMark: unnamedMark,
    markEmptyRuns: markEmptyRuns,
    seWritingOf: seWritingOf,
    dataSheet: dataSheet,
  );
}

/// [TimesheetDocument._layerCells]'s working state — the column's cells
/// being written, the coverage they leave, the layer's entries and
/// labels — so each chain shape the sheet prints is a named step. (The
/// audit's 2026-09-03 restructure of one 270-line function; every rule
/// and its comment moved verbatim.)
class _LayerCellsPass {
  _LayerCellsPass({
    required this.layer,
    required this.rowCount,
    required this.dataSheet,
    required this.seWritingOf,
    required InbetweenMark unnamedMark,
  }) : cells = List<TimesheetCell>.filled(rowCount, TimesheetCell.blank),
       covered = List<bool>.filled(rowCount, false),
       entries = layer.timeline.entries.toList(growable: false),
       headsByFrameId = <FrameId, DrawingHead>{
         // The sheet writes the cel NUMBER verbatim; unnamed cels wear the
         // in-between division mark — never an invented number (R5-④, the
         // mark the mark rows wear, as data since 2026-09-24).
         // [drawingHeadOf] is the one place that decides which is which;
         // the cel export reads the same answer through [Frame.celNumber].
         for (final frame in layer.frames)
           frame.id: drawingHeadOf(
             frame.name,
             kind: layer.kind,
             unnamedMark: unnamedMark,
             headMark: frame.headMark,
           ),
       },
       seEntriesByFrameId = <FrameId, SeEntryFields>{
         if (seWritingOf != null)
           for (final frame in layer.frames)
             frame.id: (
               seName: frame.seName,
               seTypes: frame.seTypes,
               spacing: frame.seSpacing,
               reading: frame.seReading,
             ),
       };

  final Layer layer;
  final int rowCount;

  /// The cut whose sheet an SE column prints — its blocks' writing rides
  /// along, each line in its delivery in that cut (F-386); null for every
  /// other column.
  final CutId? seWritingOf;
  final bool dataSheet;
  final List<TimesheetCell> cells;

  /// Drawing coverage straight from the timeline entries; the block's
  /// breakdown marks overlay their held rows as mark cells. GHOST chains
  /// print simplified (UI-R10 #6/#11): repeat = the notation repeat word
  /// once + a guide line, END holds print nothing, FRONT holds print the
  /// held cel on their first row only — the timeline keeps the expanded
  /// data (XDTS/TDTS export reads that, never these display cells).
  final List<bool> covered;
  final List<MapEntry<int, TimelineExposure>> entries;
  final Map<FrameId, DrawingHead> headsByFrameId;
  /// An SE row's blocks' own fields — the speaker and the delivery (I-20) —
  /// by drawing; empty for every other row. One record, so the sheet's
  /// writers pass the block's SE writing on as one thing.
  final Map<FrameId, SeEntryFields> seEntriesByFrameId;

  /// The cell a drawing's head writes: its cel number or its mark
  /// ([headsByFrameId]) — `?` for a frame the layer does not hold.
  TimesheetCell _headCell(
    TimesheetCellKind kind,
    FrameId? frameId, {
    required int spanLength,
    SeEntryFields? se,
  }) {
    final head =
        headsByFrameId[frameId] ?? (word: '?', mark: null, ring: null);
    return TimesheetCell(
      kind,
      label: head.word,
      mark: head.mark,
      ring: head.ring,
      spanLength: spanLength,
      seName: se?.seName,
      seType: se?.seTypes.inCut(seWritingOf),
      seSpacing: se?.spacing,
      seReading: se?.reading,
    );
  }

  /// A covered row after a drawing's head: the block's in-between dot where
  /// it has one, wearing its own [mark] (I-130), a plain hold elsewhere.
  static TimesheetCell _coveredRow({
    required InbetweenMark? mark,
    required int spanLength,
    required int spanOffset,
  }) => TimesheetCell(
    mark == null ? TimesheetCellKind.held : TimesheetCellKind.mark,
    mark: mark,
    spanLength: spanLength,
    spanOffset: spanOffset,
  );

  /// Front-hold relocation (UI-R11 #6 → UI-R12 #17): the sheet's DATA
  /// moves the cel to the chain's first row FOR REAL — chain + anchor
  /// block fuse into ONE run, and the block's own start stops being a
  /// drawing cell entirely (XDTS-style output reads these cells; the
  /// TIMELINE keeps the authored position untouched).
  final mergedBlockStarts = <int>{};

  /// The 止め condition (UI-R11 #15): the layer DISPLAYS as one cel held
  /// from row 1 — a single authored block whose visual start is frame 0
  /// (its own start, or a front-hold lead-in reaching 0).
  late final bool singleCelDisplay = () {
    var authoredBlockCount = 0;
    for (final entry in entries) {
      if (!entry.value.ghost) {
        authoredBlockCount += 1;
      }
    }
    final displaysFromRowZero = entries.isNotEmpty && entries.first.key == 0;
    return authoredBlockCount == 1 && displaysFromRowZero;
  }();

  /// Every entry in row order: a ghost chain prints as one shape, a
  /// merged block prints nothing of its own, an authored block prints its
  /// cel and its held rows.
  void writeBlocks() {
    for (var index = 0; index < entries.length; index += 1) {
      final start = entries[index].key;
      if (start >= rowCount) {
        continue;
      }
      final exposure = entries[index].value;

      // DATA sheet (UI-R24 #1): ghost REPEAT chains skip the notation
      // shorthand and fall through to the plain-block path below — every
      // derived entry prints its concrete cel label at its own start,
      // the value-change data XDTS/TDTS write.
      //
      // HOLD chains do NOT (R26 #26): a hold is the SAME cel exposed
      // longer, so its real data is one drawing at the run's first row
      // and held rows after it. Printing the label again per ghost entry
      // made one cel look like two (or three, with a front + end hold).
      final ghostHold = exposure.ghostOf?.mode == TimelineRunEdgeMode.hold;
      if (exposure.ghost && (!dataSheet || ghostHold)) {
        index = _writeGhostChain(index);
        continue;
      }

      // A front-hold merge already wrote this block's rows as the tail of
      // its relocated run (UI-R12 #17) — no second drawing start.
      if (mergedBlockStarts.contains(start)) {
        continue;
      }

      _writeDrawingRun(
        start,
        exposure,
        se: seEntriesByFrameId[exposure.frameId],
      );
    }
  }

  /// The contiguous chain the same behavior owns, from [index]: printed
  /// as the shape its behavior means. Returns the chain's last entry
  /// index, which the block walk resumes after.
  int _writeGhostChain(int index) {
    final start = entries[index].key;
    final exposure = entries[index].value;
    // The contiguous chain the same edge owns — two edges' ghosts only
    // touch when their sides differ (see `TimelineRunEdgeGhost`).
    final owner = exposure.ghostOf;
    var chainEndExclusive = start + exposure.length!;
    var last = index;
    while (last + 1 < entries.length &&
        entries[last + 1].value.ghost &&
        entries[last + 1].value.ghostOf == owner &&
        entries[last + 1].key == chainEndExclusive) {
      last += 1;
      chainEndExclusive = entries[last].key + entries[last].value.length!;
    }
    final rowsEnd = chainEndExclusive.clamp(0, rowCount);
    for (var row = start; row < rowsEnd; row += 1) {
      covered[row] = true; // Ghost coverage suppresses the X run.
    }
    if (owner?.mode == TimelineRunEdgeMode.hold) {
      if (owner!.side == TimelineRunEdgeSide.start) {
        _writeFrontHold(
          start,
          exposure,
          chainEndExclusive: chainEndExclusive,
          rowsEnd: rowsEnd,
        );
      } else if (singleCelDisplay && !dataSheet) {
        _writeHoldWord(rowsEnd: rowsEnd);
      } else {
        // 🗣️F-647 ③ (유저 2026-12-04): the NOTATION sheet held a layer's
        // last cel of many on blank paper — no stretch line past it — where
        // the DATA sheet held it. A hold is the same cel exposed longer on
        // either sheet; 止め notates the one cel held from row 1 alone.
        _stretchOwnerOverEndHold(start, rowsEnd: rowsEnd);
      }
    } else if (owner?.side == TimelineRunEdgeSide.start) {
      _writeFrontRepeatFrames(index, last);
    } else {
      _writeRepeatWord(start, exposure, rowsEnd: rowsEnd);
    }
    return last;
  }

  /// Front hold: the cel moves to the first row FOR REAL (UI-R12 #17) —
  /// one run from here through the anchor block's last frame, held
  /// straight across the authored position (breakdown marks keep their
  /// absolute rows).
  void _writeFrontHold(
    int start,
    TimelineExposure exposure, {
    required int chainEndExclusive,
    required int rowsEnd,
  }) {
    final blockIndex = entries.indexWhere(
      (entry) => !entry.value.ghost && entry.key == chainEndExclusive,
    );
    final block = blockIndex == -1 ? null : entries[blockIndex].value;
    final mergedEndExclusive = block == null
        ? rowsEnd
        : (chainEndExclusive + block.length!).clamp(0, rowCount);
    final runLength = mergedEndExclusive - start;
    cells[start] = _headCell(
      TimesheetCellKind.drawing,
      exposure.frameId,
      spanLength: runLength,
    );
    for (var row = start + 1; row < mergedEndExclusive; row += 1) {
      final blockOffset = row - chainEndExclusive;
      cells[row] = _coveredRow(
        mark: blockOffset < 0 ? null : block?.breakdownMarks[blockOffset],
        spanLength: runLength,
        spanOffset: row - start,
      );
      covered[row] = true;
    }
    if (block != null) {
      mergedBlockStarts.add(chainEndExclusive);
    }
  }

  /// END hold (R26 #26 — on the NOTATION sheet too since F-647 ③, but for
  /// the one cel 止め notates): no second cel — the owning run
  /// simply runs longer. Find the drawing cell that owns these rows (a
  /// front-hold merge may have relocated it) and stretch its span across
  /// the held rows.
  void _stretchOwnerOverEndHold(int start, {required int rowsEnd}) {
    var runStart = start - 1;
    while (runStart > 0 && cells[runStart].kind != TimesheetCellKind.drawing) {
      runStart -= 1;
    }
    if (cells[runStart].kind != TimesheetCellKind.drawing) {
      runStart = start;
    }
    final runLength = rowsEnd - runStart;
    final owner = cells[runStart];
    if (owner.kind == TimesheetCellKind.drawing) {
      cells[runStart] = owner.withSpanLength(runLength);
    }
    for (var row = runStart + 1; row < rowsEnd; row += 1) {
      final prior = cells[row];
      // Breakdown dots already written for the block's own
      // rows keep their mark; the hold rows are plain holds.
      final keepsDot = row < start && prior.kind == TimesheetCellKind.mark;
      cells[row] = TimesheetCell(
        keepsDot ? TimesheetCellKind.mark : TimesheetCellKind.held,
        mark: keepsDot ? prior.mark : null,
        spanLength: runLength,
        spanOffset: row - runStart,
      );
      covered[row] = true;
    }
  }

  /// One cel held from row 1: the hold word prints RIGHT AFTER the cel's
  /// first row (UI-R25 #1) — 1止め, never 1--止め: the word's span
  /// swallows the block's own held rows (already written by the block
  /// pass; row order puts the block first) and runs to the cut end, the
  /// rest staying blank paper.
  void _writeHoldWord({required int rowsEnd}) {
    const wordStart = 1;
    if (wordStart < rowsEnd) {
      cells[wordStart] = TimesheetCell(
        TimesheetCellKind.holdStart,
        spanLength: rowsEnd - wordStart,
      );
      for (var row = wordStart + 1; row < rowsEnd; row += 1) {
        cells[row] = TimesheetCell.blank;
      }
    }
  }

  /// FRONT repeats write their GHOST FRAMES verbatim (UI-R14 #3): the
  /// repeat word never notates a front repeat — the lead-in prints its
  /// expanded cel numbers exactly like authored cells.
  void _writeFrontRepeatFrames(int index, int last) {
    for (var chainIndex = index; chainIndex <= last; chainIndex += 1) {
      final ghostStart = entries[chainIndex].key;
      if (ghostStart >= rowCount) {
        continue;
      }
      final ghostExposure = entries[chainIndex].value;
      // VERBATIM means the same writer: the lead-in prints its cel, its
      // held rows and its speaker name exactly as the authored block does.
      _writeDrawingRun(
        ghostStart,
        ghostExposure,
        se: seEntriesByFrameId[ghostExposure.frameId],
      );
    }
  }

  /// An END repeat: the notation repeat word once + a guide line.
  void _writeRepeatWord(
    int start,
    TimelineExposure exposure, {
    required int rowsEnd,
  }) {
    // The convention (UI-R13 #4): the repeat's first row writes
    // the CEL it restarts on; the word begins on the next row.
    cells[start] = _headCell(
      TimesheetCellKind.repeatStart,
      exposure.frameId,
      spanLength: rowsEnd - start,
    );
    for (var row = start + 1; row < rowsEnd; row += 1) {
      cells[row] = TimesheetCell(
        TimesheetCellKind.repeatSpan,
        spanLength: rowsEnd - start,
        spanOffset: row - start,
      );
    }
  }

  /// One drawing run: its cel at [start], its held rows after it.
  ///
  /// Written by the authored blocks and, verbatim, by a FRONT repeat's
  /// lead-in ghosts — [se] is the only value the two sites differ on,
  /// and `covered[…]` is idempotent on the ghost path (the chain walk sets
  /// it before dispatching).
  ///
  /// The span is the run's TRUE length even where the sheet's rows end
  /// first: a sound running on past them lays its words over all of it, as
  /// the track does, and closes nowhere on this sheet (F-358). ↩️It was cut
  /// to the rows, so the words spread over what was left and the last row
  /// drew the closing bar.
  void _writeDrawingRun(
    int start,
    TimelineExposure exposure, {
    required SeEntryFields? se,
  }) {
    final spanLength = exposure.length!;
    final endExclusive = (start + spanLength).clamp(0, rowCount);
    cells[start] = _headCell(
      TimesheetCellKind.drawing,
      exposure.frameId,
      spanLength: spanLength,
      se: se,
    );
    covered[start] = true;
    for (var row = start + 1; row < endExclusive; row += 1) {
      // Held rows know their place in the span so the painter can gate
      // the hold bar per the exposure-bar setting (drawn down runs longer
      // than N only, from the row after the head).
      cells[row] = _coveredRow(
        mark: exposure.breakdownMarks[row - start],
        spanLength: spanLength,
        spanOffset: row - start,
      );
      covered[row] = true;
    }
  }

  /// X only at the first uncovered row of each run, only inside the
  /// playback range — and the run's rest counted from it
  /// ([TimesheetCellKind.emptyRunSpan]), each row knowing how long the run
  /// is: a stretch line runs down a run longer than its N (F-647 ①).
  void markEmptyRuns(int playbackFrameCount) {
    final end = playbackFrameCount < rowCount ? playbackFrameCount : rowCount;
    var runStart = 0;
    while (runStart < end) {
      if (covered[runStart]) {
        runStart += 1;
        continue;
      }
      var runEnd = runStart + 1;
      while (runEnd < end && !covered[runEnd]) {
        runEnd += 1;
      }
      final length = runEnd - runStart;
      cells[runStart] = TimesheetCell(
        TimesheetCellKind.emptyRunStart,
        spanLength: length,
      );
      for (var row = runStart + 1; row < runEnd; row += 1) {
        cells[row] = TimesheetCell(
          TimesheetCellKind.emptyRunSpan,
          spanLength: length,
          spanOffset: row - runStart,
        );
      }
      runStart = runEnd;
    }
  }
}

/// The camera-side columns of one sheet — the camera column, the transition
/// column and the instruction columns — each addressed by its slot.
///
/// ONE object for what used to travel as eight loose arguments beside the
/// slot (Round 0's extraction debt, repaid in Round 2 of the audit,
/// 2026-09-03).
class _CameraColumns {
  const _CameraColumns({
    required this.transitionSlot,
    required this.transitionLayer,
    required this.firstInstructionSlot,
    required this.instructionLayers,
    required this.cameraOnSheet,
    required this.cut,
    required this.rowCount,
    required this.instructionDefById,
    required this.strengthWords,
  });

  final int transitionSlot;
  final Layer? transitionLayer;
  final int firstInstructionSlot;
  final List<Layer> instructionLayers;
  final bool cameraOnSheet;
  final Cut cut;
  final int rowCount;
  final CameraInstructionDef? Function(String instructionId)? instructionDefById;
  final StrengthWords? strengthWords;

  /// The row whose instructions [slot] shows: the transition row on its
  /// slot, an instruction row on the slots after it, nothing elsewhere.
  Layer? _instructionLayerAt(int slot) {
    if (slot == transitionSlot) {
      return transitionLayer!;
    }
    final index = slot - firstInstructionSlot;
    return index >= 0 && index < instructionLayers.length
        ? instructionLayers[index]
        : null;
  }

  TimesheetColumn column(int slot) {
    final instructionLayer = _instructionLayerAt(slot);
    return TimesheetColumn(
      kind: TimesheetColumnKind.camera,
      label: '${slot + 1}',
      layerName: instructionLayer?.name,
      layerId: instructionLayer?.id,
      cells: slot == 0
          ? (cameraOnSheet
                ? TimesheetDocument._cameraCells(
                    cut: cut,
                    rowCount: rowCount,
                    defById: instructionDefById,
                  )
                : TimesheetDocument._blankCells(rowCount))
          : instructionLayer != null
          ? TimesheetDocument._instructionCells(
              layer: instructionLayer,
              rowCount: rowCount,
              defById: instructionDefById,
              strengthWords: strengthWords,
            )
          : TimesheetDocument._blankCells(rowCount),
      previewCellsBuilder: instructionLayer == null
          ? null
          : (layer) => TimesheetDocument._instructionCells(
              layer: layer,
              rowCount: rowCount,
              defById: instructionDefById,
              strengthWords: strengthWords,
            ),
    );
  }
}
