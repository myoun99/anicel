import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart' show StringCharacters;

import '../../core/signed_memo.dart';
import '../../models/camera_instruction.dart'
    show CameraInstructionSet, InstructionEvent;
import '../../models/canvas_size.dart';
import '../../models/camera_moves.dart'
    show CameraMove, cameraMoves, cameraMovesRunTogether;
import '../../models/camera_work_marks.dart'
    show CameraKeyRole, cameraKeyLabel;
import '../../models/conte_group.dart' show contePanelsOf;
import '../../models/conte/conte_camera_lines.dart';
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/conte/conte_sheet_source.dart';
import '../../models/cut.dart';
import '../../models/cut_edges.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/key_range_move.dart' show transformKeyAgreedNames;
import '../../models/layer.dart';
import '../../models/layer_mark.dart';
import '../../models/layer_process.dart';
import '../../models/project.dart';
import '../../models/sheet_fixed_lines.dart';
import '../../models/timesheet_document.dart' show SheetPages;
import '../../models/storyboard_coverage.dart';
import '../../models/timeline_coverage.dart';
import '../../models/track.dart';
import '../../models/track_id.dart';
import '../../models/track_transitions.dart'
    show drawnFrameCountOf, transitionHandlesByCut, transitionSpanOfEvent;
import '../../models/transition_geometry.dart'
    show
        CutTransitionHandles,
        TransitionSides,
        oneSidedSpanAppliesToCut,
        transitionSidesOf;
import '../../models/transition_names.dart'
    show transitionCutsJoined, transitionRowNamedByItsCuts, writtenCutName;
import '../text/app_strings.dart';
import '../../services/camera_frame_corners.dart'
    show cameraFramesBounds, cameraFramesShown;
import '../../services/camera_path.dart' show CameraPath;
import '../../services/commands/link_mirror.dart'
    show LinkedCutGroups;
import '../storyboard_layer_policy.dart';
import '../text/dialogue_fit_layout.dart'
    show DialogueGlyphSlot, dialogueGlyphSlots, dialogueGlyphsShownIn;
import '../../models/storyboard_timeline_layout.dart';

/// The words a paper form writes its fixed lines in, the conte's and the
/// timesheet's alike: what an O.L prints as (F-229) and what follows a
/// camera move that runs the whole cut ([sheetCameraLine], F-542 · F-622).
typedef PaperWords = ({String ol, String wholeCut});

/// Reads a project as a conte sheet.
///
/// Everything here is a READING, never a second copy of the data: the cells
/// are the coverage rule's, the action text is the exposure's memo, the
/// dialogue is the SE blocks', the number is the cut's name, and the times
/// are the storyboard layout's global frames. Nothing on the sheet is
/// authored anywhere but where it already lived.
///
/// [words] are the words it writes its fixed lines in — the sheet's, in
/// the notation language (`paperWords`, F-229); the program's where none
/// are given.
ConteSheetSource buildConteSheetSource(Project project, {PaperWords? words}) {
  final written = words ?? _programsWords();
  final layout = buildStoryboardTimelineLayout(project);
  final panels = _panelsOnTheirTracks(layout);
  final groups = LinkedCutGroups(project);
  final transitions = _transitionsOf(project, olWord: written.ol);
  final noriShiro = transitionHandlesByCut(project);
  final cuts = <ConteCutSource>[];
  for (final (index, entry) in layout.indexed) {
    final track = project.tracks.firstWhere(
      (candidate) => candidate.id == entry.trackId,
    );
    cuts.add(
      _cutSource(
        entry,
        dialogue: _dialogueOf(track, (
          id: entry.cut.id,
          start: entry.startFrame,
          panels: panels[index],
        )),
        transitions: _transitionsWrittenOn(
          entry.cut,
          contePanelsOf(entry.cut).length,
          transitions[track.id]!,
          olWrittenOn: _OlWrittenOn.theCutItLeaves,
        ),
        linkedCuts: _othersOfItsGroup(entry.cut, groups),
        project: project,
        noriShiro: noriShiro[entry.cut.id]!,
        wholeCut: written.wholeCut,
      ),
    );
  }
  return _sheetOf(cuts, project);
}

/// The sheet of [cuts] in [project]'s own words, read where every paper
/// form reads them — the envelope's rule: an unnamed work prints the
/// project's name.
ConteSheetSource _sheetOf(List<ConteCutSource> cuts, Project project) {
  final info = project.timesheetInfo;
  return ConteSheetSource(
    cuts: cuts,
    title: info.titleOr(project.name),
    episode: info.episode,
    logoAssetPath: info.logoAssetPath,
    coverImagePath: info.coverImagePath,
    conteStaffName: info.staffNameFor(
      const LayerMark(process: LayerProcess.conte),
    ),
    framesPerSecond: project.frameRate.countingBase,
    cover: info.conteCover,
    blankPage: info.conteBlankPage,
    wordsSize: info.conteWordsSize,
    fontFamily: info.conteFontFamily,
  );
}

/// The program's words, where no paper's are given.
PaperWords _programsWords() => (
  ol: AppText.strings.tlTransitionCutOl,
  wholeCut: AppText.strings.cnWholeCut,
);

/// What each of [cut]'s timesheet [pages] writes in its memo band: a conte
/// cell's lines, the page for the cell (🗣️F-542, 유저 2026-11-02: 「똑같이 법
/// 재사용/통일하면서」), each as a page writes it ([sheetCameraLine] ·
/// [sheetTransitionLine]) in [words] — none where the cut or the work leaves
/// them out, or the cut is on no track — but the 겸용 cuts, which its header
/// prints (F-558).
///
/// 🗣️F-542 (유저 2026-11-02): 「고정텍스트 카메라지시 써주는거, 첫페이지에만
/// 쓰는것임」 · 「지금 2페이지넘는 카메라 움직임 컷에 걸칠때 페이지마다 지시
/// 쓰는데 안그러도록」: the cut's camera is written once, whole, on its first
/// page. ⚠️Mine: a move that starts on a later page with it. ↩️Each page wrote
/// the moves of its own frames, as a conte cell still does: a cell has no
/// rows to say how long, so it writes what it holds of each.
List<SheetFixedLines> sheetPageFixedLines(
  Project project,
  Cut cut, {
  required SheetPages pages,
  required PaperWords words,
}) {
  final writes =
      cut.metadata.sheetFixedText ?? project.timesheetInfo.sheetFixedText;
  final entry = writes
      ? buildStoryboardTimelineLayout(
          project,
        ).where((entry) => entry.cut.id == cut.id).firstOrNull
      : null;
  if (entry == null) {
    return const [];
  }
  final defById = project.cameraInstructions.defById;
  final keyNames = transformKeyAgreedNames(cut.camera.track);
  // A sheet's rows are the cut's own frames, the のりしろ before its conte
  // among them.
  final cameraLines = [
    for (final stretch in conteCameraStretches(
      _movesWrittenOn(cut),
      from: 0,
      to: pages.count * pages.frames,
    ))
      if (stretch.move case final move?)
        sheetCameraLine(
          move,
          defById: defById,
          keyNames: keyNames,
          wholeCut:
              cameraMoveRunsTheCut(move, drawnFrames: pages.drawnFrames)
              ? words.wholeCut
              : null,
        ),
  ];
  return _linesOfStretches(
    // A line to each move: the sheet runs them on, one after another
    // (`SheetFixedLines.runOnIn`, F-632).
    cameraLinesOf: (page) => page == 0 ? cameraLines : const [],
    transitions: _transitionsWrittenOn(
      cut,
      pages.count,
      _transitionsOf(project, olWord: words.ol)[entry.trackId]!,
      olWrittenOn: _OlWrittenOn.bothItsCuts,
    ),
    transitionLineOf: (event) => sheetTransitionLine(event, defById: defById),
    // 🗣️F-558 (유저 2026-11-04): 「겸용컷은 고정텍스트 위치가 이게아님. 그리고
    // 고정텍스트 on이든 off이든 연관없음. 항상 보여줌」 — the sheet prints its
    // 겸용 cuts in its header (`TimesheetDocument.linkedCuts`). ↩️The memo
    // wrote them with the conte cell's other lines.
    linkedCuts: const [],
  );
}

/// What each stretch of a cut writes: its camera's lines ([cameraLinesOf]),
/// the joins each writes, the 겸용 cuts and the fade on its head on the first
/// and the fade on its tail on the last, the transitions as [transitionLineOf]
/// writes them.
List<SheetFixedLines> _linesOfStretches({
  required List<String> Function(int stretch) cameraLinesOf,
  required _CutTransitions transitions,
  required String Function(InstructionEvent event) transitionLineOf,
  required List<String> linkedCuts,
}) {
  final count = transitions.joins.length;
  List<String> written(List<InstructionEvent> events) => [
    for (final event in events) transitionLineOf(event),
  ];
  return [
    for (var stretch = 0; stretch < count; stretch += 1)
      SheetFixedLines(
        cutHead: stretch == 0 ? written(transitions.head) : const [],
        camera: cameraLinesOf(stretch),
        transitions: written(transitions.joins[stretch]),
        linkedCuts: stretch == 0 ? linkedCuts : const [],
        cutTail: stretch == count - 1 ? written(transitions.tail) : const [],
      ),
  ];
}

/// Where the pages of [project]'s conte book begin on its track — its first
/// on frame 0, and each after it on its first cell: the pages the
/// storyboard's ruler counts by under the page view.
///
/// 🗣️I-81-Q3 (유저 2026-10-30): 「콘티용지패널의 페이지 기준」. The book is
/// laid here as the conte panel lays it, on the camera's [aspect].
///
/// A film has one track (전제 8); a file carrying more has its first's
/// pages read, the book's front, since every track starts on frame 0 and
/// one ruler cannot count two.
List<int> contePageHeadsOf(Project project, {required double aspect}) {
  final starts = {
    for (final entry in buildStoryboardTimelineLayout(project))
      if (entry.trackIndex == 0) entry.cutId.value: entry.startFrame,
  };
  final pages = layoutConteSheet(
    buildConteSheetSource(project),
    metrics: ConteSheetMetrics.ofWork(
      project.timesheetInfo,
      cameraAspect: aspect,
    ),
  );
  return [
    0,
    for (final page in pages.skip(1))
      for (final cell in page.cells.take(1))
        if (starts[cell.cutId] case final start?)
          start + cell.source.startFrame,
  ];
}

ConteCutSource _cutSource(
  StoryboardTimelineLayoutEntry entry, {
  required List<ConteDialogueLine> dialogue,
  required _CutTransitions transitions,
  required List<String> linkedCuts,
  required Project project,
  required CutTransitionHandles noriShiro,
  required String wholeCut,
}) {
  final cells = contePanelsOf(entry.cut);
  final page = (
    drawnFrames: drawnFrameCountOf(entry.cut, noriShiro),
    wholeCut: wholeCut,
  );
  final cameras = _cellCameras.resolve(
    entry.cut,
    (
      frameSize: project.cameraSize,
      glossary: project.cameraInstructions,
      framesPerSecond: project.frameRate.countingBase,
      page: page,
    ),
    () => _cellCamerasOf(entry.cut, cells, project, page: page),
  );
  final writes =
      entry.cut.metadata.conteFixedText ?? project.timesheetInfo.conteFixedText;
  final fixedLines = _linesOfStretches(
    cameraLinesOf: (index) => cameras[index].lines,
    transitions: transitions,
    transitionLineOf: (event) => conteTransitionLine(
      event,
      defById: project.cameraInstructions.defById,
      framesPerSecond: project.frameRate.countingBase,
    ),
    linkedCuts: linkedCuts,
  );
  return ConteCutSource(
    cutId: entry.cut.id,
    name: entry.cut.name,
    durationFrames: entry.cut.duration,
    cumulativeEndFrames: entry.endFrame,
    cells: [
      for (final (index, cell) in cells.indexed)
        _cellSource(
          cut: entry.cut,
          cell: cell,
          camera: cameras[index],
          fixedLines: writes ? fixedLines[index] : SheetFixedLines.none,
        ),
    ],
    dialogue: dialogue,
    // I-82-Q1: the cut's own room, or the format window's.
    cameraRoom:
        entry.cut.metadata.conteCameraRoom ??
        project.timesheetInfo.conteCameraRoom,
    noriShiro: noriShiro,
  );
}

/// The cuts [cut] is 겸용 with, as a line writes them: every other of its
/// group, in the group's order — none where it stands alone.
///
/// 🗣️F-531 (유저 2026-11-01): 「c100의 칸에는 겸용 c98,c102 이런식. 다른
/// 겸용컷 전부 보여줌」.
List<String> _othersOfItsGroup(Cut cut, LinkedCutGroups groups) => [
  for (final other in groups.of(cut))
    if (other.id != cut.id) writtenCutName(other),
];

/// What a cut's camera does on one of its cells: the work drawn on the
/// picture ([_cameraWorkIn]), the lines written beside it ([_cameraLinesIn]).
typedef _CellCamera = ({ConteCameraWork? work, List<String> lines});

/// All [_CellCamera] asks of the work beyond the cut itself.
typedef _CameraReading = ({
  CanvasSize frameSize,
  CameraInstructionSet glossary,
  int framesPerSecond,
  _CutOnItsPaper page,
});

/// What a cut's paper reads of it that the cut does not carry: how many
/// frames it is drawn for — the のりしろ its neighbours' O.L ask among them
/// ([drawnFrameCountsOf]) — and the word a move that runs them all wears.
typedef _CutOnItsPaper = ({int drawnFrames, String wholeCut});

/// Each cut's cameras, kept on the cut: any edit lays the whole book again,
/// and a camera that moves is the book's dearest reading (a 400-cut work
/// spent 1000ms here of its 1080ms, measured 2026-10-31), while only the cut
/// an edit touched comes back a new object. A cut's cells are its own
/// timeline's, so the cut's identity answers for them.
final SignedMemo<_CameraReading, List<_CellCamera>> _cellCameras =
    SignedMemo('conte cell cameras');

/// What every cell of a cut reads off its camera, read once.
typedef _CutCamera = ({
  int conteStart,
  CameraPath? path,
  Map<int, String> names,
  List<CameraMove> moves,
});

/// [cells]' cameras, a [_CellCamera] to each, off [cut]'s [_CutCamera].
///
/// A cut of one cell writes a move that runs the whole cut as its sheet
/// does — the same line, (全尺) and all ([sheetCameraLine]) — where a cut
/// of more writes the part of it each cell holds, with its length.
///
/// 🗣️F-622 (유저 2026-11-19): 「컷 양 끝에 걸쳐 키가 하나씩 있으면
/// 타임시트용지패널이랑 똑같이 대상-대상 T.B (全尺) 이런식으로 … 지금은
/// 양끝키여도 3+0이런식으로 표시되니」 · 「혹시나 패널마다 전체라고
/// 쓰면안됨. 패널마다가 아니라 컷 전체를 기준으로 전체라고 쓰는것이니」.
List<_CellCamera> _cellCamerasOf(
  Cut cut,
  List<StoryboardCoverageCell> cells,
  Project project, {
  required _CutOnItsPaper page,
}) {
  final camera = (
    conteStart: storyboardConteStart(storyboardLayerForCut(cut)?.timeline),
    path: CameraPath.of(cut, project.cameraSize),
    names: transformKeyAgreedNames(cut.camera.track),
    moves: _movesWrittenOn(cut),
  );
  final runsTheCut = cells.length == 1
      ? camera.moves
            .where(
              (move) =>
                  cameraMoveRunsTheCut(move, drawnFrames: page.drawnFrames),
            )
            .firstOrNull
      : null;
  return [
    for (final cell in cells)
      (
        work: _cameraWorkIn(cut, cell, project.cameraSize, camera),
        lines: runsTheCut == null
            // Over the cut's frames the cell shows — the span its camera
            // work is read over.
            ? _cameraLinesIn(
                camera,
                project,
                from: camera.conteStart + cell.startIndex,
                to: camera.conteStart + cell.endIndexExclusive,
              )
            : [
                sheetCameraLine(
                  runsTheCut,
                  defById: project.cameraInstructions.defById,
                  keyNames: camera.names,
                  wholeCut: page.wholeCut,
                ),
              ],
      ),
  ];
}

/// Where a cut writes a transition of its track: at the end it leaves by or
/// the head it is entered by, for an O.L ([transitionCutsJoined]), and on
/// its head or its tail, for a fade.
enum _WrittenAt { leaving, entering, head, tail }

typedef _TransitionOnACut = ({_WrittenAt at, InstructionEvent event});

/// A track's transitions by the cuts that write them, each cut's in the
/// order they start, named as the sheet prints them
/// ([transitionRowNamedByItsCuts]).
///
/// 🔬Laid out once for the track, and a cut asks for its own. ↩️Each cut
/// read every transition of its track, and for an O.L every cut of it: a
/// 1500-cut film with an O.L to every ten cuts spent 2.1 s on every write
/// while its conte paper was open (test VM, 2026-12-24, card
/// a-cut-hand-still-walks-every-cut-of-a-long-film).
typedef _TrackTransitions = Map<CutId, List<_TransitionOnACut>>;

/// Each of [project]'s tracks' transitions ([_TrackTransitions]), by track.
Map<TrackId, _TrackTransitions> _transitionsOf(
  Project project, {
  required String olWord,
}) => {
  for (final track in project.tracks)
    track.id: _transitionsByCut(track, project, olWord: olWord),
};

/// [track]'s transitions on the cuts that write them: an O.L on the two it
/// joins, and a fade, which only applies inside its own cut
/// ([oneSidedSpanAppliesToCut]), on the end of the cut its side says.
_TrackTransitions _transitionsByCut(
  Track track,
  Project project, {
  required String olWord,
}) {
  final placed = cutSpansOf(track).toList();
  final vocabulary = project.cameraInstructions;
  final row = transitionRowNamedByItsCuts(
    row: track.transitionLayer,
    cuts: placed,
    vocabulary: vocabulary,
    olWord: olWord,
  );
  final byCut = <CutId, List<_TransitionOnACut>>{};
  for (final entry in row.instructions.entries) {
    void writes(Cut cut, _WrittenAt at) =>
        (byCut[cut.id] ??= []).add((at: at, event: entry.value));
    final span = transitionSpanOfEvent(entry, vocabulary);
    final sides = transitionSidesOf(span.mark);
    if (sides == TransitionSides.both) {
      final (:leaving, :entering) = transitionCutsJoined(
        placed,
        start: span.start,
        end: span.start + span.length,
      );
      if (leaving != null) {
        writes(leaving, _WrittenAt.leaving);
      }
      // One cut lying whole inside the O.L is left by it and entered by it:
      // it writes it once, where it leaves.
      if (entering != null && entering.id != leaving?.id) {
        writes(entering, _WrittenAt.entering);
      }
      continue;
    }
    for (final (:cut, :startFrame, :endFrame) in placed) {
      if (oneSidedSpanAppliesToCut(
        span: span,
        cutStart: startFrame,
        cutEnd: endFrame,
      )) {
        writes(
          cut,
          sides == TransitionSides.fadesIn ? _WrittenAt.head : _WrittenAt.tail,
        );
      }
    }
  }
  return byCut;
}

/// Which of the two cuts an O.L joins ([transitionCutsJoined]) write it on
/// their paper.
enum _OlWrittenOn {
  /// The cut it leaves, on its last cell — the conte's (I-93-Q1: 「앞
  /// 컷에만」).
  theCutItLeaves,

  /// The cut it leaves, on its last page, and the cut it enters, on its
  /// first — the timesheet's. 🗣️유저 2026-12-01: 「콘티에는 앞컷에 컷ol
  /// 적고 뒤에는 안적지만 타임시트는 다르도록. 타임시트는 앞컷도 뒤컷도
  /// 고정텍스트 적음」. ⚠️Mine: the same line on both, and the entering cut's
  /// first page, where its のりしろ lies.
  bothItsCuts,
}

/// The transitions a cut writes: the fades on its head and on its tail, and
/// the joins each of its cells writes.
typedef _CutTransitions = ({
  List<InstructionEvent> head,
  List<List<InstructionEvent>> joins,
  List<InstructionEvent> tail,
});

/// The transitions [track] writes on [cut]'s [stretches] — its conte cells
/// or its sheet's pages (I-93-Q1) — in the order they start: an O.L on the
/// cuts [olWrittenOn] says ([_OlWrittenOn]), and a fade on the end of the
/// cut its side says.
///
/// 🗣️F-540 (유저 2026-11-02): 「FI나 FO같은건 컷 앞이랑 뒤에 고정적으로
/// 붙는것임」. ⚠️Mine: W.I and W.O with them, and a fade that starts inside
/// its cut too. ↩️A fade was written on the cell it started in.
///
/// ⚠️Mine: an O.L out of a gap leaves no cut, so no conte writes it — the
/// sheet of the cut it enters does ([_OlWrittenOn.bothItsCuts]).
_CutTransitions _transitionsWrittenOn(
  Cut cut,
  int stretches,
  _TrackTransitions track, {
  required _OlWrittenOn olWrittenOn,
}) {
  final lines = (
    head: <InstructionEvent>[],
    joins: [
      for (var index = 0; index < stretches; index += 1) <InstructionEvent>[],
    ],
    tail: <InstructionEvent>[],
  );
  if (stretches == 0) {
    return lines;
  }
  for (final (:at, :event) in track[cut.id] ?? const <_TransitionOnACut>[]) {
    switch (at) {
      case _WrittenAt.leaving:
        lines.joins.last.add(event);
      case _WrittenAt.entering:
        if (olWrittenOn == _OlWrittenOn.bothItsCuts) {
          lines.joins.first.add(event);
        }
      case _WrittenAt.head:
        lines.head.add(event);
      case _WrittenAt.tail:
        lines.tail.add(event);
    }
  }
  return lines;
}

ConteCellSource _cellSource({
  required Cut cut,
  required StoryboardCoverageCell cell,
  required _CellCamera camera,
  required SheetFixedLines fixedLines,
}) {
  // The cell counts the conte's frames; the row, the camera and the picture
  // count the cut's, which begin that much earlier in a cut an O.L arrives
  // into (F-227).
  final storyboard = storyboardLayerForCut(cut);
  final conteStart = storyboardConteStart(storyboard?.timeline);
  final exposure = storyboard?.timeline[conteStart + cell.startIndex];
  return ConteCellSource(
    startFrame: cell.startIndex,
    endFrameExclusive: cell.endIndexExclusive,
    pictureFrame: storyboardCellPictureFrame(cell, conteStart: conteStart),
    frameId: cell.frameId,
    inkId: switch (exposure?.memo?.inkId) {
      final inkId? when inkId.isNotEmpty => inkId,
      _ => null,
    },
    action: storyboardCellWords(
      storyboard?.timeline,
      cell,
      conteStart: conteStart,
    ),
    camera: camera.work,
    fixedLines: fixedLines,
  );
}

/// The moves [cut]'s camera writes on its cells, each as it is called
/// ([cameraMovesRunTogether]): none off the sheet
/// ([LayerStackQueries.cameraOnSheet], I-93).
///
/// ⚠️Mine: a camera whose work is bypassed stands still — the camera row's
/// switch shows the canvas centred — so it writes what a camera with no
/// key does (I-93: 「값이 동일해서 안움직이고 있거나 키가 없는 부분」).
List<CameraMove> _movesWrittenOn(Cut cut) =>
    cut.layers.cameraWorkBypassed || !cut.layers.cameraOnSheet
    ? const <CameraMove>[]
    : cameraMovesRunTogether(cameraMoves(cut.camera.track), cut.camera.track);

/// What [camera] does over the frames [from] to [to], a line to each stretch
/// ([conteCameraStretches]) in [project]'s glossary and count.
List<String> _cameraLinesIn(
  _CutCamera camera,
  Project project, {
  required int from,
  required int to,
}) => [
  for (final stretch in conteCameraStretches(
    camera.moves,
    from: from,
    to: to,
  ))
    conteCameraLine(
      stretch,
      defById: project.cameraInstructions.defById,
      keyNames: camera.names,
      framesPerSecond: project.frameRate.countingBase,
    ),
];

/// What the camera does while [cell] is on screen: its frame at the cell's
/// first and last frames and at each key between, as playback shows them
/// (`cameraFramesShown`, H54), the trail each corner draws between them as
/// the canvas draws it ([CameraPath.cornerTrailsBetween]) and the canvas
/// they sweep, trails and all — a turn's corners and a bent path run out
/// past the frames they leave and reach. Null while it holds still (every
/// one of those frames framing one place) or its work is bypassed (the
/// camera row's switch shows the canvas centred).
///
/// A window shows the widest of those frames whole ([_widestFrame]): a
/// frame is what the camera shows, so each frame of a pan takes a window
/// whatever the zoom, and a push-in's closer frame lies inside the wider.
///
/// A key's label is its NAME — the name the camera row's header shows for
/// it (`transformKeyAgreedNames`): its lanes agree on it — else the frame
/// it stands on, as every surface labels a key ([cameraKeyLabel], 유저
/// 2026-10-12); a key whose lanes disagree («...») is unnamed (유저
/// 2026-09-30: 「레인끼리 달라서 헤더가 ...으로 표시되는 경우 … 이름
/// 안정해진거랑 같은 규칙으로」).
ConteCameraWork? _cameraWorkIn(
  Cut cut,
  StoryboardCoverageCell cell,
  CanvasSize cameraFrameSize,
  _CutCamera camera,
) {
  if (cut.layers.cameraWorkBypassed) {
    return null;
  }
  final frames = cameraFramesShown(
    cut,
    cameraFrameSize,
    first: camera.conteStart + cell.startIndex,
    last: camera.conteStart + cell.endIndexExclusive - 1,
  );
  final corners = [for (final frame in frames) frame.corners];
  if (corners.every((frame) => listEquals(frame, corners.first))) {
    return null;
  }
  final (first, last) = (frames.first.frameIndex, frames.last.frameIndex);
  final path = camera.path;
  final trails =
      path?.cornerTrailsBetween(first, last) ?? const <List<Offset>>[];
  return ConteCameraWork(
    screen: _widestFrame(corners),
    field: _wholePixelsAround(cameraFramesBounds([...corners, ...trails])),
    keys: [
      for (final (index, frame) in frames.indexed)
        _cameraKey(
          frame.corners,
          CameraKeyRole.at(index, frames.length),
          camera.names[frame.frameIndex],
          frame.frameIndex,
        ),
    ],
    trails: trails,
    moves: [
      if (path != null)
        for (final move in path.moves) ?path.stretchOf(move, first, last),
    ],
  );
}

/// The size of the widest of [frames] — by its sides, not its bounds: a
/// frame is no wider for being turned.
Size _widestFrame(List<List<Offset>> frames) {
  var widest = frames.first;
  for (final frame in frames.skip(1)) {
    if ((frame[1] - frame[0]).distance > (widest[1] - widest[0]).distance) {
      widest = frame;
    }
  }
  return Size(
    (widest[1] - widest[0]).distance,
    (widest[3] - widest[0]).distance,
  );
}

/// [region] grown out to whole canvas pixels — the swept canvas is
/// rendered pixel for pixel, and a render has no half pixels to give.
///
/// An edge a hair off a whole pixel is on it: the corners are poses run
/// through a matrix and back, and a hair past 0 must not cost a pixel.
Rect _wholePixelsAround(Rect region) {
  const hair = 1e-6;
  return Rect.fromLTRB(
    (region.left + hair).floorToDouble(),
    (region.top + hair).floorToDouble(),
    (region.right - hair).ceilToDouble(),
    (region.bottom - hair).ceilToDouble(),
  );
}

/// A key [named] or not, on [frameIndex], as every surface labels it.
ConteCameraKey _cameraKey(
  List<Offset> corners,
  CameraKeyRole role,
  String? named,
  int frameIndex,
) => ConteCameraKey(
  corners: corners,
  role: role,
  label: cameraKeyLabel(named, frameIndex),
);

/// Frames of a track, `[start, end)`.
typedef _FrameSpan = ({int start, int end});

/// A panel next to another on its track: its frames and the cut it is in.
typedef _Neighbour = ({_FrameSpan span, CutId cut});

/// One panel on its track's frames, and the panels either side of it — the
/// one holding the frame before it and the one holding the frame after —
/// or null where the track has none there: its ends, a gap between cuts.
typedef _Panel = ({_FrameSpan span, _Neighbour? before, _Neighbour? after});

/// A cut as its dialogue column reads it: its id, the track frame it
/// starts on, and its panels.
typedef _CutPanels = ({CutId id, int start, List<_Panel> panels});

/// The panels of each cut of [layout] on its track's frames
/// ([contePanelsOf]) — a cut's first panel stands next to the one before it
/// on the track, in the cut before.
List<List<_Panel>> _panelsOnTheirTracks(
  List<StoryboardTimelineLayoutEntry> layout,
) {
  // Every panel in the order the layout lays them, track by track.
  final all = [
    for (final (cut, entry) in layout.indexed)
      for (final cell in contePanelsOf(entry.cut))
        (
          cut: cut,
          track: entry.trackId,
          span: (
            start: entry.startFrame + cell.startIndex,
            end: entry.startFrame + cell.endIndexExclusive,
          ),
        ),
  ];
  _Neighbour? holding(int at, TrackId track, int frame) {
    if (at < 0 || at >= all.length || all[at].track != track) {
      return null;
    }
    final span = all[at].span;
    return span.start <= frame && frame < span.end
        ? (span: span, cut: layout[all[at].cut].cut.id)
        : null;
  }

  final panels = [for (final _ in layout) <_Panel>[]];
  for (final (at, panel) in all.indexed) {
    panels[panel.cut].add((
      span: panel.span,
      before: holding(at - 1, panel.track, panel.span.start - 1),
      after: holding(at + 1, panel.track, panel.span.end),
    ));
  }
  return panels;
}

/// The cut's lines, read off the track's SE rows that print on paper
/// ([layerPrintsSheetLines], F-345) — each in its delivery in [cutId]
/// (F-386) — PANEL by panel.
///
/// The SE block's frame NAME is the line and its `seName` is the speaker
/// (design G) — the sheet reads them straight, which is why typing dialogue
/// into the conte later writes an SE entry rather than a second field.
///
/// 🗣️F-501 (유저 2026-10-29): 「콘티용지패널에 들어가는 se는 컷별로 구분하는게
/// 아니라 통일해서 패널별로 … 컷1 패널에 이름「ab / 컷2 패널에 cd」 즉
/// 이어지면 앞의 이름이랑 대사 표시 글자가 안적힘 … 글자가 위치할때만임.
/// 만약 블록 자체가 이어져있는데 해당 패널의 부분에만 띄어쓰기같은거로 인해
/// 글자가 없으면 안적히고, 다음 패널에서 이름「 이게 다시 들어감. 왜냐
/// 이전패널에서 한번 끊겼으니까」. A line is laid out ONCE over its whole
/// block ([dialogueGlyphSlots], F-496 ③) and each panel is a window on it
/// ([dialogueGlyphsShownIn]) — the cut by cut, half by half window the
/// timesheet's SE column paints through (F-358). A panel writes the glyphs
/// whose frame it holds; it opens on the speaker where the panel before
/// wrote none of the line, and closes where the panel after writes none.
/// ↩️Every cut the block reached wrote the whole line, in its first panel.
///
/// 🗣️F-386-Q1 (유저 2026-12-18): 「타입이 바뀌면 대사를 새로 연다」 — a
/// panel whose cut reads the line in another delivery than the panel next
/// to it is cut off from it too: `A子「ab」` in cut 1, `A子(OFF)「cd」` in
/// cut 2. A carried-on part has no speaker to write `(OFF)` after.
List<ConteDialogueLine> _dialogueOf(Track track, _CutPanels cut) {
  if (cut.panels.isEmpty) {
    return const [];
  }
  return [
    for (final layer in track.seLayers)
      if (layerPrintsSheetLines(layer))
        for (final block in drawingBlocksOver(
          layer.timeline,
          start: cut.panels.first.span.start,
          endExclusive: cut.panels.last.span.end,
        ))
          ..._partsOf(layer, block, cut, CutEdges.of(track.cuts)),
  ]..sort((a, b) => a.startFrame.compareTo(b.startFrame));
}

/// A line over its whole block: its glyphs, and where each stands.
typedef _LaidLine = ({List<String> glyphs, List<DialogueGlyphSlot> slots});

/// [frame]'s line laid over a block of [frames], shared out at the cut
/// [edges] inside it — kept on the frame, which an edit elsewhere in the
/// film leaves the object it was: the book is laid at every write, and every
/// line of the film with it.
_LaidLine _lineLaid(
  Frame frame, {
  required int frames,
  required List<int> edges,
}) => _linesLaid.resolve(frame, (frames: frames, edges: edges), () {
  final glyphs = (frame.name ?? '').characters.toList(growable: false);
  return (
    glyphs: glyphs,
    slots: dialogueGlyphSlots(
      glyphCount: glyphs.length,
      frames: frames,
      mainExtent: frames.toDouble(),
      spacing: frame.seSpacing,
      edges: edges,
    ),
  );
});

final SignedMemo<({int frames, List<int> edges}), _LaidLine> _linesLaid =
    SignedMemo(
      'conte lines laid',
      same: (kept, asked) =>
          kept.frames == asked.frames && listEquals(kept.edges, asked.edges),
    );

/// What [cut]'s panels write of the line [block] of [layer] carries — each
/// the glyphs whose frame it holds, at the frame its first one stands on:
/// where the panels that show the block have them, shared out at
/// [cutEdges] (F-729).
Iterable<ConteDialogueLine> _partsOf(
  Layer layer,
  TimelineDrawingBlock block,
  _CutPanels cut,
  CutEdges cutEdges,
) sync* {
  final frame = layer.frameById(block.frameId);
  if (frame == null) {
    return;
  }
  final (:glyphs, :slots) = _lineLaid(
    frame,
    frames: block.length,
    edges: cutEdges.within(block.startIndex, block.endIndexExclusive),
  );
  if (glyphs.isEmpty) {
    return;
  }
  final delivery = frame.seTypes.inCut(cut.id);

  /// The glyphs [span] holds, or null where none of them shows.
  ({int first, String text})? partIn(_FrameSpan span) {
    final shown = dialogueGlyphsShownIn(
      slots,
      from: (span.start - block.startIndex).toDouble(),
      to: (span.end - block.startIndex).toDouble(),
    );
    final text = glyphs.sublist(shown.first, shown.end).join();
    return text.trim().isEmpty ? null : (first: shown.first, text: text);
  }

  /// Whether the line runs on through [next] as this cut reads it — the
  /// panel writes some of it, in the same delivery.
  bool runsOnThrough(_Neighbour? next) =>
      next != null &&
      frame.seTypes.inCut(next.cut) == delivery &&
      partIn(next.span) != null;

  for (final panel in cut.panels) {
    final part = partIn(panel.span);
    if (part == null) {
      continue;
    }
    final first = slots[part.first];
    yield ConteDialogueLine(
      // The frame its centre stands on: the one the panel holds it by.
      startFrame:
          (block.startIndex + first.cellStart + first.cellExtent / 2).floor() -
          cut.start,
      text: part.text,
      speaker: frame.seName ?? '',
      delivery: delivery,
      opens: !runsOnThrough(panel.before),
      closes: !runsOnThrough(panel.after),
    );
  }
}
