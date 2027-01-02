import 'dart:async' show FutureOr;

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/sheet_memo_side.dart';
import '../../models/canvas_picture_place.dart';
import '../../models/canvas_resize_anchor.dart';
import '../../models/canvas_size.dart';
import '../../models/conte/conte_camera_room.dart';
import '../../models/cut.dart';
import '../../models/drawing_guide.dart';
import '../../models/cut_id.dart';
import '../../models/cut_metadata.dart';
import '../../models/layer.dart' show LayerStackQueries;
import '../../models/layer_id.dart';
import '../../models/layer_mark.dart';
import '../../models/layer_process.dart';
import '../../models/media_asset.dart' show MediaFitMode;
import '../../models/track_id.dart';
import '../../models/timesheet_document.dart' show sheetArtistMark;
import '../../models/timesheet_info.dart';
import '../../services/command.dart' show Command, WorkAhead;
import '../../services/commands/convert_to_linked_cut_plan.dart';
import '../../services/commands/cut_command_coordinator.dart'
    show CelsByRow, DuplicatedCut, asTheirSourcesWere;
import '../../services/commands/cut_insertion.dart'
    show CutInBlock, cutLandingInBlock;
import '../../services/commands/link_mirror.dart'
    show LinkWithinBlock, linkedCutsBeyondItsSync, linksWithinBlock;
import '../../services/project_lookup.dart' show cutPositionOf;
import '../../services/commands/set_cut_guides_command.dart';
import '../../services/wait_window.dart' show drawingsOf;
import '../text/place_lines.dart'
    show
        cutPlaceLine,
        drawingPlaceLines,
        rowEffectLines,
        rowKeyNameLines,
        rowSettingLines,
        syncPartnerLines;
import 'active_cut_edits.dart';
import 'cut_copies.dart';
import 'cut_placement.dart';
import 'render_caches.dart';
import 'session_roles.dart';
import 'storyboard_rows.dart';

/// The CUT VERBS — creating, deleting, duplicating and renaming
/// the active cut, linking it, resizing its canvas, its note and guides —
/// as their own object. Each is a command over the repository; the session
/// stays the facade that names them.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: nothing of its own and twelve
/// session members touched; the rest reads none of it. It names the
/// roles it needs in its constructor.
class CutVerbs {
  CutVerbs({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required TimelineAccess timeline,
    required StoryboardRows storyboardRows,
    required ActiveCutEdits activeCut,
    required CutPlacement placement,
    required RenderCaches renderCaches,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _timeline = timeline,
       _storyboardRows = storyboardRows,
       _activeCut = activeCut,
       _placement = placement,
       _renderCaches = renderCaches;

  /// Where a duplicated cut's pictures are, and go.
  final RenderCaches _renderCaches;

  final ActiveCutEdits _activeCut;

  final CutPlacement _placement;

  final StoryboardRows _storyboardRows;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final TimelineAccess _timeline;

  /// The cut [createCut] makes when it is told nothing — what the new cut
  /// window offers (I-100): the name the cut takes where it lands, and the
  /// open cut's canvas (F-537, [CutCommandCoordinator.plannedCut]). Null
  /// where the ＋ has no place for one.
  Cut? get plannedNewCut {
    final plan = _placement.cutCreationPlan;
    if (plan == null) {
      return null;
    }
    return _project.cutCommandCoordinator.plannedCut(
      trackId: plan.trackId,
      placement: _landingOf(plan),
    );
  }

  /// Makes a cut where the ＋ has its place ([CutPlacement.cutCreationPlan]),
  /// named [name] at [canvasSize] — what the new cut window confirms.
  ///
  /// 🗣️I-100 (유저 2026-10-14): 「새 컷 만들때, 지금 현재컷? 기준으로 크기
  /// 정하는데, 그게아니라 앞으로는 컷 만들기 버튼 누르면 컷 생성창 열려서,
  /// 거기서 이름(기본값 넣어줌), 캔버스 사이즈(기본값 a4 200dpi) 정하도록.
  /// 거기서 정한값으로 만들어짐」. ↩️A new cut took the active cut's canvas,
  /// as new scenes in TVPaint/Clip Studio take the project's. ↩️↩️And the
  /// window offers that canvas again: the size is the open cut's where one
  /// is open (F-537), and the window stays.
  void createCut({String? name, CanvasSize? canvasSize}) {
    final plan = _placement.cutCreationPlan;
    if (plan == null) {
      return;
    }
    _project.cutCommandCoordinator.createCut(
      trackId: plan.trackId,
      canvasSize: canvasSize,
      placement: _landingOf(plan),
      name: name,
    );
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  static ({int? index, int leadingGapFrames, int? duration})? _landingOf(
    ({TrackId trackId, int? index, int leadingGapFrames, int? duration}) plan,
  ) => plan.index == null
      ? null
      : (
          index: plan.index,
          leadingGapFrames: plan.leadingGapFrames,
          duration: plan.duration,
        );

  /// The canvases of the cuts the cut button's picks are about
  /// ([addressedCutIds]) at [canvasSize], each picture placed as [anchor]
  /// says from its own cut's size — as ONE undo step.
  ///
  /// 🗣️F-624 (유저 2026-11-19): 「여러 컷블록 같이 선택하고 캔버스 크기 변경시
  /// 일괄변경가능하게」 — the cut stood in is a pick of one (CLAUDE.md
  /// 절대명령 2). ↩️It resized the active cut alone.
  void resizeActiveCutCanvas(
    CanvasSize canvasSize, {
    CanvasResizeAnchor anchor = CanvasResizeAnchor.center,
    MediaFitMode fit = MediaFitMode.born,
  }) => _placeAddressedCanvases(
    canvasSize,
    CanvasPicturePlace.under(fit, PictureKeptTo(anchor)),
  );

  /// What [resizeActiveCutCanvas] will make of the pictures kept in files,
  /// worked out ahead on the machine's workers — what its wait window holds
  /// up first.
  Future<void> resizeActiveCutCanvasAhead(
    CanvasSize canvasSize, {
    CanvasResizeAnchor anchor = CanvasResizeAnchor.center,
    MediaFitMode fit = MediaFitMode.born,
    void Function(double done)? report,
  }) => _placeAddressedCanvasesAhead(
    canvasSize,
    CanvasPicturePlace.under(fit, PictureKeptTo(anchor)),
    report,
  );

  /// The addressed cuts' canvases at [canvasSize], each picture moved by
  /// [contentOffset] — what a canvas adjusted on the canvas lands (I-79) —
  /// or fitted to it by [fit] (I-180-Q6 a), as ONE undo step
  /// ([resizeActiveCutCanvas]).
  void placeActiveCutCanvas(
    CanvasSize canvasSize, {
    required ({double dx, double dy}) contentOffset,
    MediaFitMode fit = MediaFitMode.born,
  }) => _placeAddressedCanvases(
    canvasSize,
    CanvasPicturePlace.under(fit, PictureMovedBy(contentOffset)),
  );

  /// What [placeActiveCutCanvas] will make of the pictures kept in files,
  /// worked out ahead on the machine's workers — what its wait window holds
  /// up first.
  Future<void> placeActiveCutCanvasAhead(
    CanvasSize canvasSize, {
    required ({double dx, double dy}) contentOffset,
    MediaFitMode fit = MediaFitMode.born,
    void Function(double done)? report,
  }) => _placeAddressedCanvasesAhead(
    canvasSize,
    CanvasPicturePlace.under(fit, PictureMovedBy(contentOffset)),
    report,
  );

  void _placeAddressedCanvases(
    CanvasSize canvasSize,
    CanvasPicturePlace place,
  ) => _onAddressedCanvases(
    (cutId) => _project.cutCommandCoordinator.placeCutCanvas(
      cutId: cutId,
      canvasSize: canvasSize,
      place: place,
    ),
  );

  Future<void> _placeAddressedCanvasesAhead(
    CanvasSize canvasSize,
    CanvasPicturePlace place,
    void Function(double done)? report,
  ) => _aheadOfAddressedCanvases(
    report,
    (cutId, report) => _project.cutCommandCoordinator.placeCutCanvasAhead(
      cutId: cutId,
      canvasSize: canvasSize,
      place: place,
      report: report,
    ),
  );

  /// [place] on each addressed cut's canvas as ONE undo step, and the
  /// rebuild a cut's new shape asks for.
  void _onAddressedCanvases(void Function(CutId cutId) place) {
    final cutIds = addressedCutIds;
    if (cutIds.isEmpty) {
      return;
    }
    _project.historyManager.runAsOneStep('Canvas size', () {
      for (final cutId in cutIds) {
        place(cutId);
      }
    });
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// What [_onAddressedCanvases] will make of the pictures kept in files,
  /// worked out [ahead] a cut at a time — [report] hearing how much of all
  /// of them is done.
  ///
  /// ⚠️The step's redo shares its report out the same way, a child at a
  /// time (`CompositeCommand.workAhead`): two of them, kept apart till a
  /// third (CLAUDE.md 절대명령 1, the rule of three).
  Future<void> _aheadOfAddressedCanvases(
    void Function(double done)? report,
    Future<void> Function(CutId cutId, void Function(double done) report)
    ahead,
  ) async {
    final cutIds = addressedCutIds;
    for (final (index, cutId) in cutIds.indexed) {
      await ahead(
        cutId,
        (done) => report?.call((index + done) / cutIds.length),
      );
    }
  }

  /// ⑰'s law, applied to 복제: the selected cuts, else the cut you stand
  /// on — copied as ONE block right after the last of them, in the order
  /// they stand, in ONE undo, standing on the last copy.
  ///
  /// 🗣️F-455-Q1 (유저 2026-10-23): 「선택한 컷 전부」 — 「레이어랑 똑같이
  /// 선택한 묶음 뒤에 차례로」. The cut you stand on is a block of one and
  /// goes the same way (CLAUDE.md 절대명령 2: no law split by how much is
  /// selected). ↩️It copied the active cut alone, onto the track's end.
  ///
  /// The edit is the cuts in hand's, stood in or not: a band begun between
  /// cuts — whose empty ends its copy carries (its -Q1, 「양 끝도 싣는다」)
  /// — stands the playhead in the gap. ↩️It ran in the cut stood in, and
  /// such a band duplicated nothing.
  void duplicateActiveCut() {
    final block = cutsInHand;
    if (block.isEmpty) {
      return;
    }
    _activeCut.onCut(block.last, (_) => _duplicateBlock(block));
  }

  void _duplicateBlock(List<CutId> block) {
    if (cutsHoldUnreadRows(block)) {
      return;
    }
    final last = cutPositionOf(
      _project.repository.requireProject(),
      block.last,
    );
    if (last == null) {
      return;
    }
    final landing = (
      trackId: last.trackId,
      index: last.cutIndex + 1,
      leadingGapFrames: 0,
    );
    final partners = linksWithinBlock(
      _project.repository.requireProject(),
      block,
    );
    final edges = _storyboardRows.storyboardBandEdges;
    final sources = [for (final cutId in block) _project.cutById(cutId)!];
    _project.historyManager.runAsOneStep('Duplicate cuts', () {
      final made = <DuplicatedCut>[];
      for (final (at, source) in sources.indexed) {
        made.add(
          _duplicateCut(
            source,
            cutLandingInBlock(
              landing,
              at: at,
              block: sources,
              edges: edges,
            ),
            linkedTo: switch (partners[at]) {
              final link? => (link: link, earlier: made[link.at]),
              null => null,
            },
          ),
        );
      }
    });
  }

  /// The drawings every row of the cuts [cutIds] names holds — the wait
  /// window's measure for a verb that takes cuts whole
  /// (`reachesManyBlocks`).
  Iterable<Object> drawingsOfCuts(Iterable<CutId> cutIds) => drawingsOf([
    for (final cutId in cutIds) ...?_project.cutById(cutId)?.layers,
  ]);

  /// The drawings [unlinkCuts] frees of the cuts [cutIds] — the linked
  /// ones' — the wait window's measure (`reachesManyBlocks`).
  Iterable<Object> drawingsUnlinkedOf(Iterable<CutId> cutIds) =>
      drawingsOfCuts(cutIds.where(cutIsLinked));

  /// The drawings [duplicateActiveCut] copies — of the cuts in hand — the
  /// wait window's measure (`reachesManyBlocks`).
  Iterable<Object> get drawingsDuplicated => drawingsOfCuts(cutsInHand);

  /// THE CUTS IN HAND: the selected ones — a band's, in track order — else
  /// the cut you stand in. What a duplicate copies (F-455-Q1), a delete
  /// lifts ([deleteActiveCut]) and the board takes (I-150, `CutClipboard`).
  List<CutId> get cutsInHand {
    final chosen = _storyboardRows.storyboardSelectedCutIds;
    final standing = _timeline.editingSession.activeCutId;
    return chosen.isNotEmpty ? chosen : [?standing];
  }

  /// Whether [deleteActiveCut] lifts the cuts in hand: the selection only
  /// while the project keeps a cut ([canDeleteSelectedCuts]), the cut you
  /// stand in whenever you stand in one.
  bool get canDeleteActiveCut =>
      _storyboardRows.storyboardSelectedCutIds.isNotEmpty
      ? canDeleteSelectedCuts
      : _timeline.editingSession.activeCutId != null;

  /// Duplicates [source] onto [placed]'s landing, pictures and all
  /// ([CutCopies]), its room kept clear behind it — made a 겸용 of
  /// [linkedTo]'s earlier copy where it was one of that one's source (F-720,
  /// `linksWithinBlock`); the copy made.
  DuplicatedCut _duplicateCut(
    Cut source,
    CutInBlock placed, {
    ({LinkWithinBlock link, DuplicatedCut earlier})? linkedTo,
  }) {
    final coordinator = _project.cutCommandCoordinator;
    final copy = coordinator.copyCut(
      coordinator.copied(source),
      placed: placed,
    );
    void carry(DuplicatedCut landed, CelsByRow replaced) =>
        _copies.duplicate(source, onto: landed, replaced: replaced);
    switch (linkedTo) {
      case (:final link, :final earlier):
        coordinator.linkAsItStands(
          copy,
          source: asTheirSourcesWere(link, earlier: earlier, landed: copy),
          carry: carry,
        );
      case null:
        carry(copy, const {});
    }
    return copy;
  }

  late final CutCopies _copies = CutCopies(
    project: _project,
    renderCaches: _renderCaches,
  );

  void deleteActiveCut() {
    // With a cut RANGE selection live, the delete command acts on the
    // whole run instead of the active cut (UI-R18 #1).
    if (_storyboardRows.storyboardSelectedCutIds.isNotEmpty) {
      deleteSelectedCuts();
      return;
    }
    _activeCut.onActiveCut(
      (cutId) => _project.cutCommandCoordinator.deleteCut(cutId: cutId),
    );
  }

  /// Names [cutId]'s [stage] worker — the one a paper's box prints: the
  /// timesheet's name box the 러프원화 ([sheetArtistMark]), an envelope's
  /// staff box its own stage (I-127-Q1) — on it and its 겸용 siblings, as
  /// 컷 스태프 names a stage (I-112: the box and the window are one name).
  /// The cut is the one the paper prints (I-127). A name changes no cut's
  /// shape, so — as there — the repaint is the whole of the reaction.
  void setCutStaffName(CutId cutId, LayerMark stage, String name) =>
      _activeCut.onCutQuietly(
        cutId,
        (cutId) => _project.cutCommandCoordinator.saveCutStaff(
          cutIds: [cutId],
          names: {stage: name},
        ),
      );

  /// [cutId]'s scene, typed into the box a paper prints it in (F-291).
  void setCutScene(CutId cutId, String scene) => _activeCut.onCutQuietly(
    cutId,
    (cutId) =>
        _project.cutCommandCoordinator.setCutScene(cutId: cutId, scene: scene),
  );

  /// [cutId]'s memo on [side] of its timesheet — the cut the paper prints
  /// (I-127).
  void updateCutNote({
    required CutId cutId,
    required String note,
    SheetMemoSide side = SheetMemoSide.left,
  }) => _activeCut.onCut(
    cutId,
    (cutId) => _project.cutCommandCoordinator.updateCutNote(
      cutId: cutId,
      note: note,
      side: side,
    ),
  );

  /// The cuts a pick in the cut button is about: the ones the storyboard's
  /// range covers, or — with no range up — the active cut. ONE list either
  /// way, so the pick runs the same code with or without a selection (유저
  /// 2026-09-26: 「선택범위 한상태로 조작가능한거 물론이고」).
  List<CutId> get addressedCutIds {
    final selected = _storyboardRows.storyboardSelectedCutIds;
    if (selected.isNotEmpty) {
      return selected;
    }
    final active = _timeline.editingSession.activeCutId;
    return active == null ? const [] : [active];
  }

  /// The cuts a press on [cutId] is about: every one the storyboard's range
  /// covers where it is one of them, itself alone where it is not — as a
  /// row's press is asked ([RowSelectionVerbs.rowsActedOnBy]).
  List<CutId> cutsActedOnBy(CutId cutId) =>
      addressedCutIds.contains(cutId) ? addressedCutIds : [cutId];

  /// The 색 라벨 the cut button shows: the first addressed cut's.
  LayerMark get addressedCutMark {
    final cutIds = addressedCutIds;
    return cutIds.isEmpty
        ? LayerMark.none
        : _project.cutById(cutIds.first)?.metadata.mark ?? LayerMark.none;
  }

  /// Sets the 색 라벨 of every addressed cut — and of each one's 겸용
  /// siblings — as ONE undo step. A label changes no cut's shape, so the
  /// repaint is the whole of the reaction.
  void setAddressedCutMark(LayerMark mark) {
    final cutIds = addressedCutIds;
    if (cutIds.isEmpty) {
      return;
    }
    _project.cutCommandCoordinator.setCutMark(cutIds: cutIds, mark: mark);
    _changes.notifyChanged();
  }

  /// The first addressed cut's metadata — its own staff names and the folds
  /// 컷 스태프 opens on, what that window shows, as the cut button shows the
  /// first addressed cut's 색 라벨 — or null with no cut to address, so the
  /// window stands down (the gap state).
  CutMetadata? get addressedCutMetadata => addressedCut?.metadata;

  /// The first addressed cut — what the canvas size window opens on, as 컷
  /// 스태프 opens on its metadata ([addressedCutMetadata]) — or null with no
  /// cut to address (the gap state).
  Cut? get addressedCut {
    final cutIds = addressedCutIds;
    return cutIds.isEmpty ? null : _project.cutById(cutIds.first);
  }

  /// Names each stage of [names] on every addressed cut — and on each one's
  /// 겸용 siblings — and opens [openFolds] on every addressed cut's own, as
  /// ONE undo step; every other stage keeps each cut's own (컷 스태프's save).
  void saveAddressedCutStaff(
    Map<LayerMark, String> names, {
    Set<LayerProcess>? openFolds,
  }) {
    final cutIds = addressedCutIds;
    if (cutIds.isEmpty) {
      return;
    }
    _project.cutCommandCoordinator.saveCutStaff(
      cutIds: cutIds,
      names: names,
      openFolds: openFolds,
    );
    _changes.notifyChanged();
  }

  /// The 콘티 용지 서식 window's save: the work's [info], and [cameraRoom]
  /// on every addressed cut — and on each one's 겸용 siblings — where one
  /// was picked, as ONE undo step. In the gap, the work's alone.
  ///
  /// [fontsJoining] — the files of the family the work's words are set in
  /// joining the project (`ProjectFonts.joiningOf`, I-215) — is the same
  /// step: the Ctrl+Z that takes the family back takes its files out.
  void saveConteFormat(
    TimesheetInfo info, {
    ({ConteCameraRoom? to})? cameraRoom,
    ({bool? to})? fixedText,
    Command? fontsJoining,
  }) {
    final history = _project.historyManager;
    history.runAsOneStep('Set conte format', () {
      _project.cutCommandCoordinator.setConteFormat(
        info: info,
        cutIds: addressedCutIds,
        cameraRoom: cameraRoom,
        fixedText: fixedText,
      );
      if (fontsJoining != null) {
        history.execute(fontsJoining);
      }
    });
    _changes.notifyChanged();
  }

  /// The active cut named [newName] — and put in [scene] where one is given,
  /// as the cut rename window gives it (F-291) — as ONE undo step.
  void renameActiveCut(String newName, {String? scene}) =>
      _activeCut.onActiveCut(_naming(newName, scene));

  /// [cutId] named as [renameActiveCut] names the active one — a row of the
  /// timeline panel's cut list names a cut that may not be (I-154).
  ///
  /// The scene is given to the cuts of [withIt] too: a name is one cut's,
  /// and a scene is of as many as are picked (F-574: 「복수선택이면
  /// 복수선택에 적용이 기본」).
  void renameCut(
    CutId cutId,
    String newName, {
    String? scene,
    List<CutId> withIt = const [],
  }) => _activeCut.onCut(cutId, _naming(newName, scene, withIt: withIt));

  void Function(CutId cutId) _naming(
    String name,
    String? scene, {
    List<CutId> withIt = const [],
  }) =>
      (cutId) => _project.cutCommandCoordinator.nameCut(
        cutId: cutId,
        name: name,
        scene: scene,
        withIt: withIt,
      );

  /// Names each cut of [names] — ONE undo step. 자동 이름 지정's cuts (I-18,
  /// targets-Q4 「컷마다 따로 연번」): every cut takes a number of its own, a
  /// 겸용 cut too — a name does not travel along a link.
  void renameCuts(Map<CutId, String> names) {
    _project.cutCommandCoordinator.renameCuts(names);
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// The active cut's drawing guides — empty when parked in a gap.
  ///
  /// ⛔What is WRITTEN: what the brush snaps to and what is saved. A drag in
  /// flight is not in it ([activeCutGuidesForDisplay]) — two questions, two
  /// getters.
  CutGuides get activeCutGuides =>
      _project.activeCutOrNull?.guides ?? CutGuides.empty;

  /// 🚨★★★THE GUIDE DRAG IN FLIGHT — shown, not written.
  ///
  /// 유저 (guide-sym): 「대칭자나 퍼스자 등 해당 자에 대한 위치이동 등 **편집도
  /// 전부 언두 기록**」. 🧪Measured, it was the opposite of a missing entry:
  /// ONE drag of the settings panel's line-count slider pushed ELEVEN,
  /// because every sample committed.
  ///
  /// ★The law the canvas's handle layer already kept and the opacity bars
  /// keep (`OpacityVerbs`): a drag PREVIEWS and a release COMMITS. The
  /// handle layer's preview lived in the canvas area's own State, so the
  /// panel — another subtree — had nowhere to preview to and committed
  /// instead. It is here now, one of it, for both.
  final ValueNotifier<CutGuides?> guidesDragPreview =
      ValueNotifier<CutGuides?>(null);

  /// What the guides look like right now, a drag in flight included — what
  /// the overlay draws and nothing else reads.
  CutGuides get activeCutGuidesForDisplay =>
      guidesDragPreview.value ?? activeCutGuides;

  /// Which guide the guide tool is editing.
  ///
  /// UI state, like the active layer — the CUT stores the guides, not which
  /// one is under the hand. It lives here rather than in a widget because
  /// two of them need it (the tool panels and the canvas overlay), and two
  /// copies of a selection are two answers waiting to disagree. (It moved
  /// here from the session with the guides it points into — the audit's
  /// twentieth family, 2026-09-29.)
  GuideId? get selectedGuideId => _selectedGuideId;
  GuideId? _selectedGuideId;

  set selectedGuideId(GuideId? id) {
    if (_selectedGuideId == id) return;
    _selectedGuideId = id;
    _changes.notifyChanged();
  }

  /// Shows [guides] without writing anything: a drag in flight.
  void previewActiveCutGuides(CutGuides guides) =>
      guidesDragPreview.value = guides;

  /// Writes the active cut's guides, fanning out to its 겸용 siblings in one
  /// undoable step (see [SetCutGuidesCommand]).
  ///
  /// A drag calls this once, at release; its samples went to
  /// [previewActiveCutGuides].
  void setActiveCutGuides(CutGuides guides) {
    // ⚠️The preview goes either way — also when the drag ended on the value
    // it began from and nothing is written: left up, it would pin the
    // canvas to a picture nothing ever replaces.
    guidesDragPreview.value = null;
    final cut = _project.activeCutOrNull;
    if (cut == null || cut.guides == guides) {
      return;
    }
    _project.historyManager.execute(
      SetCutGuidesCommand(
        repository: _project.repository,
        cutId: cut.id,
        guides: guides,
      ),
    );
    _changes.notifyChanged();
  }

  /// What the new cut window offers for a 겸용 cut of the active cut
  /// (🗣️I-100-Q1, [CutCommandCoordinator.plannedLinkedCut]) — null with no
  /// active cut.
  ({String name, CanvasSize canvasSize})? get plannedLinkedCut =>
      switch (_timeline.editingSession.activeCutId) {
        null => null,
        final cutId => _project.cutCommandCoordinator.plannedLinkedCut(
          sourceCutId: cutId,
        ),
      };

  /// 겸용컷 생성: a new cut whose drawing layers are all LINKED to the
  /// active cut's (empty timelines — same pictures, own timing), named
  /// [name] — what the new cut window confirms.
  void createLinkedCutFromActiveCut({String? name}) =>
      _activeCut.onActiveCut((cutId) {
        if (cutsHoldUnreadRows([cutId])) {
          return;
        }
        _project.cutCommandCoordinator.createLinkedCut(
          sourceCutId: cutId,
          name: name,
        );
      });

  /// Whether any of [cutIds] holds a row of a kind this build has no word
  /// for ([Cut.holdsUnreadRows]): none of them is made again by a 겸용, a
  /// copy or a duplicate — each such verb stands down, and the window
  /// that pressed it tells why (`refuseForUnreadRows`).
  bool cutsHoldUnreadRows(Iterable<CutId> cutIds) => cutIds.any(
    (cutId) => _project.cutById(cutId)?.holdsUnreadRows ?? false,
  );

  /// Cuts the active cut can 겸용-convert WITH (every other cut, all
  /// tracks — dialog picker data).
  List<({CutId id, String name})> get convertToLinkedCutCandidates {
    final activeCutId = _timeline.editingSession.activeCutId;
    if (activeCutId == null) {
      return const [];
    }
    return [
      for (final track in _project.repository.requireProject().tracks)
        for (final cut in track.cuts)
          if (cut.id != activeCutId) (id: cut.id, name: cut.name),
    ];
  }

  /// 겸용 변경 preview: what linking the active cut with [targetCutId] would
  /// do, spelled for the confirmation dialog's 안내문 — a future where it
  /// has to read drawings to say it (`convertToLinkedCutNotice`). Null when
  /// there is no active cut or the target is the active cut itself.
  FutureOr<ConvertToLinkedCutPreviewData?> convertToLinkedCutPreviewData(
    CutId targetCutId,
  ) {
    final originCut = _project.activeCutOrNull;
    final targetCut = _project.cutById(targetCutId);
    if (originCut == null ||
        targetCut == null ||
        originCut.id == targetCut.id) {
      return null;
    }
    final told = _project.cutCommandCoordinator.convertToLinkedCutNotice(
      originCutId: originCut.id,
      targetCutId: targetCut.id,
    );
    return told is Future<ConvertToLinkedCutPlan>
        ? told.then((plan) => _spelled(plan, originCut, targetCut))
        : _spelled(told, originCut, targetCut);
  }

  ConvertToLinkedCutPreviewData _spelled(
    ConvertToLinkedCutPlan plan,
    Cut originCut,
    Cut targetCut,
  ) {
    final project = _project.repository.requireProject();
    String layerName(Cut cut, LayerId layerId) =>
        cut.layers.byId(layerId)!.name;
    return ConvertToLinkedCutPreviewData(
      targetCutName: targetCut.name,
      linkingLayerNames: [
        for (final pair in plan.layerPairs)
          layerName(originCut, pair.originLayerId),
      ],
      layerNamesAppearingInTarget: [
        for (final id in plan.originOnlyLayerIds) layerName(originCut, id),
      ],
      layerNamesAppearingInOrigin: [
        for (final id in plan.targetOnlyLayerIds) layerName(targetCut, id),
      ],
      replacedDrawings: [
        for (final MapEntry(key: layerId, value: frames)
            in plan.replacedFrames.entries)
          ...drawingPlaceLines(
            project,
            layerId,
            frames,
            framePlace: _project.framePlaceLabel,
          ),
      ],
      replacedSettings: [
        for (final MapEntry(key: layerId, value: settings)
            in plan.replacedSettings.entries)
          ...rowSettingLines(project, layerId, settings),
      ],
      replacedEffects: [
        for (final MapEntry(key: layerId, value: effects)
            in plan.replacedEffects.entries)
          ...rowEffectLines(project, layerId, effects),
      ],
      replacedKeys: [
        for (final MapEntry(key: layerId, value: names)
            in plan.replacedKeys.entries)
          ...rowKeyNameLines(project, layerId, names),
      ],
      joiningFrameCount: plan.joiningFrameCount,
      linksAnything: plan.linksAnything,
      canvasSizesDiffer: originCut.canvasSize != targetCut.canvasSize,
    );
  }

  /// 겸용 변경: links the active cut (origin — 원본 승리) with
  /// [targetCutId]. Callers confirm through the preview dialog first.
  void convertActiveCutToLinked(CutId targetCutId) {
    final originCutId = _timeline.editingSession.activeCutId;
    if (originCutId == null ||
        originCutId == targetCutId ||
        cutsHoldUnreadRows([originCutId, targetCutId])) {
      return;
    }
    _project.cutCommandCoordinator.convertCutToLinked(
      originCutId: originCutId,
      targetCutId: targetCutId,
    );
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// What [convertActiveCutToLinked] works out ahead — the active cut's
  /// canvas taken by [targetCutId]
  /// ([CutCommandCoordinator.convertCutToLinkedAhead]); null when nothing.
  WorkAhead? convertActiveCutToLinkedAhead(CutId targetCutId) {
    final originCutId = _timeline.editingSession.activeCutId;
    if (originCutId == null ||
        originCutId == targetCutId ||
        cutsHoldUnreadRows([originCutId, targetCutId])) {
      return null;
    }
    return _project.cutCommandCoordinator.convertCutToLinkedAhead(
      originCutId: originCutId,
      targetCutId: targetCutId,
    );
  }

  /// Whether the selection can delete: cuts selected AND at least one
  /// cut survives (the project never empties).
  bool get canDeleteSelectedCuts {
    // ★The selection needs no filtering for cuts that still EXIST:
    // [StoryboardRows.storyboardSelectedCutIds] reads the CURRENT layout,
    // so a cut another command deleted since the drag painted the range
    // is simply not in it.
    final selection = _storyboardRows.storyboardSelectedCutIds;
    if (selection.isEmpty) {
      return false;
    }
    var total = 0;
    for (final track in _project.repository.requireProject().tracks) {
      total += track.cuts.length;
    }
    return total > selection.length;
  }

  /// Deletes every selected cut as ONE undo step (UI-R18 #1: the cut
  /// delete button acts on the selection).
  void deleteSelectedCuts() {
    if (!canDeleteSelectedCuts) {
      return;
    }
    _project.cutCommandCoordinator.deleteCuts(
      cutIds: _storyboardRows.storyboardSelectedCutIds,
    );
    _selection.clearStoryboardCutSelection();
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// Whether any row of [cutId] shares its pictures through a link — what
  /// the link-independent button asks of a cut (I-45: 「프레임 독립시키거나
  /// 레이어나 컷이나」). A 동기컷's rows in its other cuts are no such link:
  /// they are the row itself (I-150-Q3,
  /// [LayerLinkRegistry.linkedBeyondItsSync]), and only 동기 해제 takes them
  /// apart.
  bool cutIsLinked(CutId cutId) {
    final cut = _project.cutById(cutId);
    if (cut == null) {
      return false;
    }
    final registry = _project.repository.requireProject().linkRegistry;
    return cut.layers.any(
      (layer) => registry
          .linkedBeyondItsSync(cutId: cutId, layerId: layer.id)
          .isNotEmpty,
    );
  }

  /// The LINKED cuts — linked to a cut beyond their own 동기컷
  /// ([linkedCutsBeyondItsSync]) — which wear the link icon on their blocks
  /// (I-25: 「링크컷이 발생해있는 경우, 모든 컷에 적용」).
  Set<CutId> get linkedCutIds {
    final project = _project.repository.requireProject();
    return {
      for (final track in project.tracks)
        for (final cut in track.cuts)
          if (linkedCutsBeyondItsSync(project, cutId: cut.id).isNotEmpty)
            cut.id,
    };
  }

  /// The 동기컷 among the open timeline's cuts (I-150-Q3): their blocks wear
  /// the sync's own button, apart from a 겸용's link — 「배지에도 겸용이란
  /// 이름이아니라 동기컷? 뭐 그런식으로 따로 표시」, 「버튼나누자」.
  Set<CutId> get syncedCutIds {
    final project = _project.repository.requireProject();
    final registry = project.linkRegistry;
    return {
      for (final track in project.tracks)
        for (final cut in track.cuts)
          if (registry.syncOf(cut.id) != null) cut.id,
    };
  }

  /// The cuts [cutId] is linked with, named as a place line names them —
  /// the link window's list (I-25). The cut it is in the other timelines is
  /// listed apart ([syncedCutLines]).
  List<String> linkedCutLines(CutId cutId) {
    final project = _project.repository.requireProject();
    return [
      for (final siblingId in linkedCutsBeyondItsSync(project, cutId: cutId))
        ?cutPlaceLine(project, siblingId),
    ];
  }

  /// The cut [cutId] is in the other timelines — its 동기컷's other cuts
  /// (I-150-Q3) — the link window's 동기 list. Empty for a cut of its own.
  List<String> syncedCutLines(CutId cutId) =>
      syncPartnerLines(_project.repository.requireProject(), cutId: cutId);

  /// 동기 해제 (I-150-Q6): [cutId] leaves its 동기컷 and every link — an
  /// independent cut. ONE undo step.
  void unsyncCut(CutId cutId) {
    _project.cutCommandCoordinator.unsyncCut(cutId);
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// 독립시키기 for every linked row of every cut in [cutIds] — ONE undo
  /// step. A row's whole attach group forks at once, so the members after it
  /// find nothing left and stand down (the coordinator's own guard).
  void unlinkCuts(Iterable<CutId> cutIds) {
    final linked = [
      for (final cutId in cutIds)
        if (cutIsLinked(cutId)) cutId,
    ];
    if (linked.isEmpty) {
      return;
    }
    _project.historyManager.runAsOneStep('Unlink cuts', () {
      for (final cutId in linked) {
        final layers = _project.cutById(cutId)?.layers ?? const [];
        for (final layer in layers) {
          _project.cutCommandCoordinator.unlinkLayer(
            cutId: cutId,
            layerId: layer.id,
          );
        }
      }
    });
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// Releases the guide drag preview; the session's teardown calls it.
  void dispose() => guidesDragPreview.dispose();
}
