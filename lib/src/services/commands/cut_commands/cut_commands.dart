part of '../cut_command_coordinator.dart';

/// THE CUT COMMANDS — creating, naming, resizing, reordering, duplicating
/// and deleting a cut, its note, thumbnail frame and duration drag — as
/// their own object. Each is a command over the repository, recorded in
/// history; the coordinator stays the facade that names them.
///
/// 🚨A collaborator carved out of `CutCommandCoordinator` (the audit's SRP
/// cut, 2026-09-02). Measured before cutting: the repository, the
/// history manager and the cut lookup shared, nothing else. It reaches
/// the coordinator through `_coordinator`.
class _CutCommands {
  _CutCommands(this._coordinator);

  final CutCommandCoordinator _coordinator;

  void createCut({
    required TrackId trackId,
    CanvasSize? canvasSize,
    // #18 — an EXPLICIT landing (gap parking, range selection): the index
    // to insert at, the walk-in distance into the gap as the new cut's
    // own leading gap, and an optional duration (a range names its own
    // length, the way the transition span's selection does). Null keeps
    // the classic anchor: right of the active cut, else the track's end.
    ({int? index, int leadingGapFrames, int? duration})? placement,
    CutId? cutId,
    String? name,
  }) => _coordinator.historyManager.execute(
    createCutCommand(
      trackId: trackId,
      canvasSize: canvasSize,
      placement: placement,
      cutId: cutId,
      name: name,
    ),
  );

  /// The command [createCut] runs, not run: its cut is the cut it makes.
  /// [cutId] names that cut ahead — the conte's next cut is drawn into
  /// before it exists (H44). [name] is the one the new cut window gave it
  /// (I-100); none takes the one where it lands ([nextCutNameAfter]).
  ///
  /// [canvasSize] unsaid is the open cut's, and with no cut open the
  /// default. 🗣️F-537 (유저 2026-11-02): 「새 컷 만들때 크기, 현재 컷 기준으로
  /// 만듬. 너비랑 크기. 현재컷 없이 갭에 서있으면 지금처럼 기본값으로」.
  /// ↩️I-100 offered A4 200dpi whatever was open. The conte's next cut kept
  /// the open cut's all along (I-100-Q2): a stroke makes that cut, and no
  /// window can ask in the middle of one.
  CreateCutCommand createCutCommand({
    required TrackId trackId,
    CanvasSize? canvasSize,
    ({int? index, int leadingGapFrames, int? duration})? placement,
    CutId? cutId,
    String? name,
  }) {
    final project = _coordinator.repository.requireProject();
    final anchor = placement == null
        ? _insertionAnchorFor(project, trackId)
        : (
            index: placement.index,
            referenceName: _referenceNameAt(project, trackId, placement.index),
          );
    return CreateCutCommand(
      repository: _coordinator.repository,
      editingSession: _coordinator.editingSession,
      trackId: trackId,
      // The run's own id, unless one was named ahead ([mintCutId] says why
      // not the project's first free one). ↩️A plan stood between, which
      // named a layer id as well — for the blank layer A a new cut was
      // born with. A new cut is bare now (F-211), and its id is all there
      // is to name.
      cutId: cutId ?? mintCutId(),
      name: name ?? nextCutNameAfter(project, anchor.referenceName),
      index: anchor.index,
      leadingGapFrames: placement?.leadingGapFrames ?? 0,
      duration: placement?.duration,
      canvasSize: canvasSize ?? _openCanvas(project) ?? defaultCutCanvasSize,
    );
  }

  /// The canvas of the cut open now, or null in a gap, where none is.
  CanvasSize? _openCanvas(Project project) {
    final open = _coordinator.editingSession.activeCutId;
    return open == null ? null : cutPositionOf(project, open)?.cut.canvasSize;
  }

  /// The name an EXPLICIT landing counts from: the cut in front of it —
  /// the same "to the right of" reading the classic anchor gives.
  String? _referenceNameAt(Project project, TrackId trackId, int? index) {
    for (final track in project.tracks) {
      if (track.id != trackId) {
        continue;
      }
      if (track.cuts.isEmpty) {
        return null;
      }
      if (index == null || index > track.cuts.length) {
        return track.cuts.last.name;
      }
      return index == 0 ? null : track.cuts[index - 1].name;
    }
    return null;
  }

  /// Where a cut told no place lands on [trackId] — a new one, or a paste
  /// (I-150): [_insertionAnchorFor]'s slot, null at the track's end.
  int? newCutIndexOn(TrackId trackId) => _insertionAnchorFor(
    _coordinator.repository.requireProject(),
    trackId,
  ).index;

  /// Where a new cut lands on [trackId], and which name it counts from: to
  /// the RIGHT of the active cut when the active cut is on this track (the
  /// user's working position), the track's end otherwise.
  ({int? index, String? referenceName}) _insertionAnchorFor(
    Project project,
    TrackId trackId,
  ) {
    for (final track in project.tracks) {
      if (track.id != trackId) {
        continue;
      }
      final activeIndex = track.cuts.indexWhere(
        (cut) => cut.id == _coordinator.editingSession.activeCutId,
      );
      if (activeIndex != -1) {
        return (
          index: activeIndex + 1,
          referenceName: track.cuts[activeIndex].name,
        );
      }
      return (
        index: null,
        referenceName: track.cuts.isEmpty ? null : track.cuts.last.name,
      );
    }
    return (index: null, referenceName: null);
  }

  /// The name a new cut takes when it lands after [referenceName].
  ///
  /// The cut NAME is the cut number (UI-R7 #3: bare numbers, the sheet
  /// convention) — a free string the user may rename to anything, so this
  /// never computes a number, it OFFERS candidates and takes the first one
  /// nobody holds:
  ///
  /// 1. the reference's trailing digits, incremented (`39A` → `40`);
  /// 2. failing that — which is exactly the moment a cut is being slipped
  ///    BETWEEN two numbered ones — a letter suffix on the reference
  ///    (`39` → `39A` → `39B`), the split-cut convention Japanese sheets
  ///    use and Storyboard Pro's naming preferences generate;
  /// 3. past `Z`, the suffix takes a number (`39Z` → `39A1`).
  ///
  /// Offering candidates rather than computing is what keeps hand-written
  /// names (`39ハ`, `オープニング`) from breaking it: a name the rule cannot
  /// read is simply not a candidate it would have proposed.
  static String nextCutNameAfter(Project project, String? referenceName) {
    final taken = <String>{
      for (final track in project.tracks)
        for (final cut in track.cuts) cut.name.trim(),
    };

    final reference = referenceName?.trim() ?? '';

    // The number is the reference's FIRST digit run; whatever trails it is
    // a split marker, not part of the count ('39A' counts as 39).
    final number = RegExp(r'^(\D*)(\d+)').firstMatch(reference);
    if (number != null) {
      final candidate = '${number.group(1)!}${int.parse(number.group(2)!) + 1}';
      if (!taken.contains(candidate)) {
        return candidate;
      }
    }

    if (reference.isEmpty) {
      // Nothing to hang a suffix on (an empty track): count up from 1.
      for (var next = 1; ; next += 1) {
        final candidate = '$next';
        if (!taken.contains(candidate)) {
          return candidate;
        }
      }
    }

    // The number is spoken for, so this is a split: suffix the reference.
    // A reference that already carries a single-letter suffix continues
    // ITS series ('39A' → '39B') rather than growing a second one.
    final suffixed = RegExp(r'^(.*?)([A-Za-z])$').firstMatch(reference);
    final root = suffixed?.group(1) ?? reference;
    final firstLetter = suffixed == null
        ? 0
        : suffixed.group(2)!.toUpperCase().codeUnitAt(0) - 64;

    for (var letter = firstLetter; letter < 26; letter += 1) {
      final candidate = '$root${String.fromCharCode(65 + letter)}';
      if (!taken.contains(candidate)) {
        return candidate;
      }
    }
    // Past Z the suffix takes a number, the way Storyboard Pro's Auto
    // suffix cycles into numbered variants.
    for (var round = 1; ; round += 1) {
      for (var letter = 0; letter < 26; letter += 1) {
        final candidate = '$root${String.fromCharCode(65 + letter)}$round';
        if (!taken.contains(candidate)) {
          return candidate;
        }
      }
    }
  }

  /// [cutId]'s canvas at [canvasSize], its picture where [place] puts it
  /// ([ResizeCutCanvasCommand.place]) — no step when that changes nothing.
  ///
  /// ⚠️The offset is part of the question: a canvas whose edges were
  /// dragged can keep its size and still move the picture. A fit to the
  /// canvas the cut is on changes nothing, as a resize to it by an anchor
  /// does not.
  void placeCutCanvas({
    required CutId cutId,
    required CanvasSize canvasSize,
    required CanvasPicturePlace place,
  }) {
    _requirePositive(canvasSize);
    final step = _resize(cutId, canvasSize, place);
    _coordinator._executeIfChanged(
      subject: _coordinator._requireCut(cutId),
      value: _placing(step),
      read: _placed,
      command: (_) => step,
    );
  }

  /// What [placeCutCanvas] will make of the cut's pictures, worked out ahead
  /// — the very work its redo has ahead of it
  /// ([ResizeCutCanvasCommand.workAhead]): for a wait window to hold up
  /// while it runs, hearing through [report] how much is done — nothing
  /// where the place changes nothing, as no step is taken there.
  Future<void> placeCutCanvasAhead({
    required CutId cutId,
    required CanvasSize canvasSize,
    required CanvasPicturePlace place,
    void Function(double done)? report,
  }) async {
    final step = _resize(cutId, canvasSize, place);
    if (_placed(_coordinator._requireCut(cutId)) == _placing(step)) {
      return;
    }
    await step.workAhead(undo: false)?.call(report ?? (_) {});
  }

  /// The step [placeCutCanvas] takes — and asks what it works out ahead.
  ResizeCutCanvasCommand _resize(
    CutId cutId,
    CanvasSize canvasSize,
    CanvasPicturePlace place,
  ) => ResizeCutCanvasCommand(
    repository: _coordinator.repository,
    cutId: cutId,
    canvasSize: canvasSize,
    place: place,
    brushFrameStore: _coordinator.brushFrameStore,
    setText: _coordinator.setCelText,
  );

  /// What [placeCutCanvas]'s [step] asks of a cut, in whole pixels — and
  /// [_placed], what a cut already answers: the step is taken where the two
  /// differ.
  _CanvasPlace _placing(ResizeCutCanvasCommand step) {
    final project = _coordinator.repository.requireProject();
    final offset = step.contentOffsetOn(project);
    return (
      size: step.canvasSize,
      dx: offset.dx.roundToDouble(),
      dy: offset.dy.roundToDouble(),
    );
  }

  static _CanvasPlace _placed(Cut cut) =>
      (size: cut.canvasSize, dx: 0.0, dy: 0.0);

  static void _requirePositive(CanvasSize canvasSize) {
    if (canvasSize.width <= 0 || canvasSize.height <= 0) {
      throw ArgumentError.value(
        canvasSize,
        'canvasSize',
        'Canvas size must be positive.',
      );
    }
  }

  /// Names each cut of [names] as ONE undo step — the rename's one body,
  /// which 자동 이름 지정 (I-18) hands a whole run of cuts. A cut already
  /// wearing its name adds nothing, and a press that changes nothing adds
  /// no step ([HistoryManager.executeAsOneStep]).
  void renameCuts(Map<CutId, String> names) =>
      _coordinator.historyManager.executeAsOneStep('Rename cuts', [
        for (final MapEntry(key: cutId, value: name) in names.entries)
          ?_renameOf(cutId, name),
      ]);

  /// [cutId]'s scene, as ONE undo step — none where it is already that.
  void setCutScene({required CutId cutId, required String scene}) =>
      _coordinator.historyManager.executeAsOneStep('Set cut scene', [
        ?_sceneOf(cutId, scene),
      ]);

  /// [cutId] named [name] — and, from the cut rename window (F-291), put in
  /// scene [scene], each cut of [withIt] beside it — as ONE undo step, each
  /// only where it changed.
  void nameCut({
    required CutId cutId,
    required String name,
    String? scene,
    List<CutId> withIt = const [],
  }) => _coordinator.historyManager.executeAsOneStep('Name cut', [
    ?_renameOf(cutId, name),
    if (scene != null)
      for (final cut in {cutId, ...withIt}) ?_sceneOf(cut, scene),
  ]);

  Command? _renameOf(CutId cutId, String name) =>
      _coordinator._requireCut(cutId).name == name
      ? null
      : RenameCutCommand(
          repository: _coordinator.repository,
          cutId: cutId,
          newName: name,
        );

  Command? _sceneOf(CutId cutId, String scene) =>
      _coordinator._requireCut(cutId).metadata.scene == scene
      ? null
      : UpdateCutSceneCommand(
          repository: _coordinator.repository,
          cutId: cutId,
          scene: scene,
        );

  /// Commits a storyboard edge drag as one undoable step: durations (end
  /// trims) and leading gaps (start slides / gap consumption) together.
  /// The fade re-anchor rewrites are gone (R4: the V lanes' keys are TRACK
  /// data on the global axis — a trim moves none of them). The transition
  /// row's spans ride their front cut inside the command itself
  /// ([UpdateCutDurationsCommand]).
  void commitCutDurationDrag({
    required Map<CutId, int> beforeDurations,
    required Map<CutId, int> afterDurations,
    Map<CutId, int> beforeGaps = const {},
    Map<CutId, int> afterGaps = const {},
  }) {
    _coordinator.historyManager.execute(
      UpdateCutDurationsCommand(
        repository: _coordinator.repository,
        before: beforeDurations,
        after: afterDurations,
        beforeGaps: beforeGaps,
        afterGaps: afterGaps,
      ),
    );
  }

  void updateCutNote({
    required CutId cutId,
    required String note,
    SheetMemoSide side = SheetMemoSide.left,
  }) => _coordinator._executeIfChanged(
    subject: _coordinator._requireCut(cutId),
    value: note,
    read: (cut) => cut.metadata.memoOn(side),
    command: (_) => UpdateCutNoteCommand(
      repository: _coordinator.repository,
      cutId: cutId,
      note: note,
      side: side,
    ),
  );

  /// 컷 스태프: each stage of [names] named on [cutIds] and their 겸용
  /// siblings, as ONE undo step — the stages it does not name keep each
  /// cut's own, and a stage every cut already has so is no step at all —
  /// with, where the window was saved with them, the folds it opens on
  /// ([openFolds], F-291-Q4: each of [cutIds]' own).
  void saveCutStaff({
    required List<CutId> cutIds,
    required Map<LayerMark, String> names,
    Set<LayerProcess>? openFolds,
  }) {
    final project = _coordinator.repository.requireProject();
    final cuts = [
      for (final cutId in LinkedCutFieldCommand.linkedCutsOf(project, cutIds))
        requireCut(project, cutId),
    ];
    _coordinator.historyManager.executeAsOneStep('Set cut staff', [
      for (final MapEntry(key: mark, value: name) in names.entries)
        if (cuts.any((cut) => cut.metadata.staffNameFor(mark) != name))
          UpdateCutStaffNameCommand(
            repository: _coordinator.repository,
            cutIds: cutIds,
            mark: mark,
            name: name,
          ),
      if (openFolds != null &&
          cutIds.any(
            (cutId) => !setEquals(
              requireCut(project, cutId).metadata.openStaffFolds,
              openFolds,
            ),
          ))
        UpdateCutStaffFoldsCommand(
          repository: _coordinator.repository,
          cutIds: cutIds,
          open: openFolds,
        ),
    ]);
  }

  /// Sets the 색 라벨 of [cutIds] — and of each one's 겸용 siblings — as ONE
  /// undo step ([UpdateCutMarkCommand]); nothing at all when every one of
  /// them already wears [mark].
  void setCutMark({required List<CutId> cutIds, required LayerMark mark}) {
    final project = _coordinator.repository.requireProject();
    if (LinkedCutFieldCommand.linkedCutsOf(project, cutIds).every(
      (cutId) => requireCut(project, cutId).metadata.mark == mark,
    )) {
      return;
    }
    _coordinator.historyManager.execute(
      UpdateCutMarkCommand(
        repository: _coordinator.repository,
        cutIds: cutIds,
        mark: mark,
      ),
    );
  }

  /// Commits a move drag's REORDER as one undo step: the track's new
  /// sequence plus the position gaps its cuts took over (the gaps stay
  /// with the position, R5 #13 — each cut carries its own leading gap, so
  /// a bare permutation would let the gaps travel with the cuts). On a
  /// packed track the gaps map is empty and the step is the order alone.
  /// A drag that reached into a neighbour commits here (a run may carry
  /// several cuts across at once).
  void commitCutMoveReorder({
    required TrackId trackId,
    required List<CutId> order,
    required Map<CutId, int> beforeGaps,
    required Map<CutId, int> afterGaps,
  }) {
    _coordinator.historyManager.executeAsOneStep('Move cut', [
      SetCutOrderCommand(
        repository: _coordinator.repository,
        trackId: trackId,
        order: order,
      ),
      if (afterGaps.isNotEmpty)
        UpdateCutDurationsCommand(
          repository: _coordinator.repository,
          before: const {},
          after: const {},
          beforeGaps: beforeGaps,
          afterGaps: afterGaps,
        ),
    ]);
  }

  /// R28 #14: deleting the LAST cut leaves the track empty rather than
  /// conjuring a replacement.
  ///
  /// "컷도 1개도 없는 상황 허용" — the empty track is the same state the
  /// editor already shows over a storyboard GAP (no active cut): the
  /// canvas paints its blank paper and every `requireActiveCut` consumer
  /// is behind a guard. Auto-replacing meant a delete could not actually
  /// clear the track, and the replacement was indistinguishable from a
  /// real cut in the undo stack.
  void deleteCut({required CutId cutId}) {
    final steps = deletionOf([cutId]);
    _coordinator.historyManager.executeAsOneStep(
      steps.first.description,
      steps,
    );
  }

  /// Deletes a batch of cuts as ONE undo step; emptying the track is
  /// allowed (R28 #14).
  void deleteCuts({required List<CutId> cutIds}) => _coordinator
      .historyManager
      .executeAsOneStep('Delete cuts', deletionOf(cutIds));

  /// What deleting [cutIds] runs — [deleteCut]'s and [deleteCuts]' step,
  /// and a lead edge's when it is pulled back past whole cuts (I-179),
  /// which deletes them inside its own.
  List<Command> deletionOf(List<CutId> cutIds) => [
    for (final cutId in cutIds)
      DeleteCutCommand(
        repository: _coordinator.repository,
        editingSession: _coordinator.editingSession,
        cutId: cutId,
        brushFrameStore: _coordinator.brushFrameStore,
        sheetInkStores: _coordinator.sheetInkStores,
      ),
    ?_partingLinksOf(cutIds.toSet()),
  ];

  /// A 동기컷 deleted leaves its sync, so a 겸용 it had where it stood parts
  /// from the sync's other cuts ([PartLinksAcrossTimelinesCommand]).
  Command? _partingLinksOf(Set<CutId> leaving) =>
      PartLinksAcrossTimelinesCommand.forLeaving(
        repository: _coordinator.repository,
        brushFrameStore: _coordinator.brushFrameStore,
        leaving: leaving,
      );

  /// Copies [source] onto [placed]'s landing as a cut of its own, its room
  /// kept clear behind it ([cutLandingInBlock]): a cut this project holds,
  /// or one a board holds (I-150), which may be gone from it since, or
  /// never have been this project's.
  ///
  /// The copies of the rows linked with each other in it are linked with
  /// each other, as the 겸용 cuts of a block are (F-720) and a copied
  /// timeline's rows (I-150-Q2). ↩️A linked paste's alone were (01-01); any other copy's came
  /// down apart, and what was drawn on the one showed on the other no more.
  DuplicatedCut copyCut(
    CutCopied copied, {
    required CutInBlock placed,
    String? newName,
  }) {
    final (cut: source, :linkedRows) = copied;
    final landing = placed.landing;
    final plan = planDuplicateCutCommandInput(
      project: _coordinator.repository.requireProject(),
      sourceCut: source,
    );

    _coordinator.historyManager.execute(
      DuplicateCutCommand(
        repository: _coordinator.repository,
        editingSession: _coordinator.editingSession,
        source: source,
        targetTrackId: landing.trackId,
        newCutId: plan.newCutId,
        newName: newName ?? '${source.name} Copy',
        layerIdMap: plan.layerIdMap,
        frameIdMap: plan.frameIdMap,
        index: landing.index,
        leadingGapFrames: landing.leadingGapFrames,
        roomAfter: placed.roomAfter,
      ),
    );
    _linkRows([
      for (final rows in linkedRows)
        if (rows.length > 1)
          [
            for (final row in rows)
              LayerLinkMember(
                trackId: landing.trackId,
                cutId: plan.newCutId,
                layerId: plan.layerIdMap[row]!,
              ),
          ],
    ]);
    return (
      cutId: plan.newCutId,
      rows: plan.layerIdMap,
      minted: plan.frameIdMap,
    );
  }

  /// Makes each of [layers], the rows that are one, a link of its own.
  void _linkRows(List<List<LayerLinkMember>> layers) {
    if (layers.isEmpty) {
      return;
    }
    final links = _coordinator.repository.requireProject().linkRegistry;
    final taken = {for (final group in links.groups) group.id};
    final made = <LayerLinkGroup>[];
    for (final members in layers) {
      final id = firstUnusedName(taken, (index) => 'link-$index');
      taken.add(id);
      made.add(LayerLinkGroup(id: id, members: members));
    }
    _coordinator.historyManager.execute(
      SetCutsLayersCommand(
        repository: _coordinator.repository,
        layers: const {},
        links: links.copyWith(groups: [...links.groups, ...made]),
        description: 'Link rows',
      ),
    );
  }
}

/// A cut's canvas size and how far its picture is moved on it, in whole
/// pixels ([_CutCommands.placeCutCanvas]).
typedef _CanvasPlace = ({CanvasSize size, double dx, double dy});
