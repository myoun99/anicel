part of '../cut_command_coordinator.dart';

/// THE PROJECT SETTING COMMANDS — the project's background, backdrop,
/// pasteboard, timesheet info and its sheets' formats — as their own object.
///
/// 🚨A collaborator carved out of `CutCommandCoordinator` (the audit's SRP
/// cut, 2026-09-02). Measured before cutting: the repository and the
/// history manager shared, nothing else. It reaches the coordinator
/// through `_coordinator`.
class _ProjectSettingCommands {
  _ProjectSettingCommands(this._coordinator);

  final CutCommandCoordinator _coordinator;

  /// The subject every setter here reads its field off.
  Project get _project => _coordinator.repository.requireProject();

  /// Project-level sheet-header text; one undo step, no-op when unchanged.
  void setTimesheetInfo(TimesheetInfo info) => _coordinator._executeIfChanged(
    subject: _project,
    value: info,
    read: (project) => project.timesheetInfo,
    command: (_) => UpdateTimesheetInfoCommand(
      repository: _coordinator.repository,
      info: info,
    ),
  );

  /// The 타임시트 서식 window's save: the work's sheet format and the paper
  /// of the cut the sheet shows ([cutId]; none in the gap) and, where one was
  /// picked, whether it writes its fixed lines ([fixedText] — its `to` null
  /// for the format's, F-542) — each only if it changed, ONE undo step
  /// together ([HistoryManager.runAsOneStep]).
  void setTimesheetFormat({
    required TimesheetInfo info,
    CutId? cutId,
    TimesheetSheet? kind,
    ({bool? to})? fixedText,
  }) {
    final repository = _coordinator.repository;
    final history = _coordinator.historyManager;
    final project = repository.requireProject();
    history.runAsOneStep('Set timesheet format', () {
      if (project.timesheetInfo != info) {
        history.execute(
          UpdateTimesheetInfoCommand(repository: repository, info: info),
        );
      }
      if (cutId != null &&
          kind != null &&
          LinkedCutFieldCommand.linkedCutsOf(project, [cutId]).any(
            (id) => requireCut(project, id).metadata.sheetKind != kind,
          )) {
        history.execute(
          UpdateCutSheetKindCommand(
            repository: repository,
            cutIds: [cutId],
            kind: kind,
          ),
        );
      }
      if (fixedText case (:final to)
          when cutId != null &&
              LinkedCutFieldCommand.linkedCutsOf(project, [cutId]).any(
                (id) => requireCut(project, id).metadata.sheetFixedText != to,
              )) {
        history.execute(
          UpdateCutSheetFixedTextCommand(
            repository: repository,
            cutIds: [cutId],
            on: to,
          ),
        );
      }
    });
  }

  /// The 콘티 용지 서식 window's save: the work's format and, where one was
  /// picked, the room [cutIds]' conte cells take ([cameraRoom] — its `to`
  /// null for the format's, I-82-Q1) and whether they write their fixed
  /// lines ([fixedText], F-542), on the 겸용 pair as one — each only if it
  /// changed, ONE undo step together.
  void setConteFormat({
    required TimesheetInfo info,
    required List<CutId> cutIds,
    ({ConteCameraRoom? to})? cameraRoom,
    ({bool? to})? fixedText,
  }) {
    final repository = _coordinator.repository;
    final history = _coordinator.historyManager;
    final project = repository.requireProject();
    history.runAsOneStep('Set conte format', () {
      if (project.timesheetInfo != info) {
        history.execute(
          UpdateTimesheetInfoCommand(repository: repository, info: info),
        );
      }
      if (cameraRoom case (:final to)
          when LinkedCutFieldCommand.linkedCutsOf(project, cutIds).any(
            (id) => requireCut(project, id).metadata.conteCameraRoom != to,
          )) {
        history.execute(
          UpdateCutConteCameraRoomCommand(
            repository: repository,
            cutIds: cutIds,
            room: to,
          ),
        );
      }
      if (fixedText case (:final to)
          when LinkedCutFieldCommand.linkedCutsOf(project, cutIds).any(
            (id) => requireCut(project, id).metadata.conteFixedText != to,
          )) {
        history.execute(
          UpdateCutConteFixedTextCommand(
            repository: repository,
            cutIds: cutIds,
            on: to,
          ),
        );
      }
    });
  }

  /// One undo step; no-op when unchanged (R10-⑥).
  void setProjectBackground(ProjectBackground background) =>
      _coordinator._executeIfChanged(
        subject: _project,
        value: background,
        read: (project) => project.background,
        command: (_) => UpdateProjectBackgroundCommand(
          repository: _coordinator.repository,
          background: background,
        ),
      );

  /// One undo step; no-op when unchanged. The backdrop as ONE value — its
  /// colour and whether it is there (F-114: 「없음」 keeps the colour for the
  /// next pick) — as the paper is written ([setProjectBackground]).
  /// ↩️(the-pasteboard-and-backdrop-drop-the-colour-picked-before-none,
  /// 12-04) A colour and a none were two setters, and a window that picked
  /// a colour and then 「없음」 wrote the none alone: the colour it showed
  /// was lost, where the paper's was kept.
  ///
  /// 🚨The backdrop was opaque by contract (R3b): the alpha byte was forced
  /// here so no caller could thin the stage's final answer. F-114 (유저
  /// 2026-09-15) gave it the opacity the other planes have —
  /// 「페이스트보드, 백그라운드 설정에도 동일적용」.
  void setProjectBackdrop(StagePlaneSetting backdrop) =>
      _coordinator._executeIfChanged(
        subject: _project,
        value: backdrop,
        read: (project) => stagePlanesOf(project).backdrop,
        command: (_) => UpdateProjectStageColorsCommand(
          repository: _coordinator.repository,
          backdropArgb: backdrop.argb,
          backdropNone: backdrop.none,
        ),
      );

  /// One undo step; no-op when unchanged. RGBA — a thinned pasteboard
  /// reveals the backdrop (R3b; project data since the promotion, R28 #9
  /// reversed). One value, as the backdrop's.
  void setProjectPasteboard(StagePlaneSetting pasteboard) =>
      _coordinator._executeIfChanged(
        subject: _project,
        value: pasteboard,
        read: (project) => stagePlanesOf(project).pasteboard,
        command: (_) => UpdateProjectStageColorsCommand(
          repository: _coordinator.repository,
          pasteboardArgb: pasteboard.argb,
          pasteboardNone: pasteboard.none,
        ),
      );

  /// The pasteboard's size (I-109) — one undo step with every picture its
  /// wall cuts ([SetProjectPasteboardCommand]); no-op when unchanged.
  void setProjectPasteboardSize(PasteboardSize size) =>
      _coordinator._executeIfChanged(
        subject: _project,
        value: size,
        read: (project) => project.pasteboardSize,
        command: (_) => _pasteboard(size: size),
      );

  /// What the pasteboard at [size] or [inUse] — the setters' — will cut of
  /// the pictures, worked out ahead as the step itself asks
  /// ([SetProjectPasteboardCommand.workAhead]): for a wait window to hold up
  /// while it runs, hearing through [report] how much is done (F-432).
  Future<void> cutProjectPasteboardAhead({
    PasteboardSize? size,
    bool? inUse,
    void Function(double done)? report,
  }) async {
    await _pasteboard(
      size: size,
      inUse: inUse,
    ).workAhead(undo: false)?.call(report ?? (_) {});
  }

  SetProjectPasteboardCommand _pasteboard({
    PasteboardSize? size,
    bool? inUse,
  }) => SetProjectPasteboardCommand(
    repository: _coordinator.repository,
    brushFrameStore: _coordinator.brushFrameStore,
    cacheInvalidationSink: _coordinator.cacheInvalidationSink,
    size: size,
    inUse: inUse,
  );

  /// Whether the pasteboard is there at all (I-109) — off, nothing reaches
  /// past the paper; one undo step, no-op when unchanged.
  void setProjectPasteboardInUse(bool inUse) => _coordinator._executeIfChanged(
    subject: _project,
    value: inUse,
    read: (project) => project.pasteboardInUse,
    command: (_) => _pasteboard(inUse: inUse),
  );

  /// Whether the project's SE blocks show their lines in kana (I-223-Q3);
  /// one undo step, no-op when unchanged.
  void setProjectSeLinesRead(bool read) => _coordinator._executeIfChanged(
    subject: _project,
    value: read,
    read: (project) => project.seLinesRead,
    command: (_) => UpdateProjectSeLinesReadCommand(
      repository: _coordinator.repository,
      read: read,
    ),
  );

  /// The work's own words for its colour labels ([Project.labelWords]);
  /// one undo step, no-op when unchanged.
  void setProjectLabelWords(LabelWords words) => _coordinator._executeIfChanged(
    subject: _project,
    value: words,
    read: (project) => project.labelWords,
    command: (_) => UpdateProjectLabelWordsCommand(
      repository: _coordinator.repository,
      words: words,
    ),
  );
}
