import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/cut_id.dart';
import '../../models/label_words.dart';
import '../../models/pasteboard_bounds.dart' show PasteboardSize;
import '../../models/project_background.dart';
import '../../models/project_frame_rate.dart';
import '../../models/stage_planes.dart';
import '../../models/storyboard_timeline_layout.dart';
import '../../models/track_frame_axis.dart';
import '../../models/track_id.dart';
import '../../models/track_transitions.dart' show transitionHandlesByCut;
import '../../services/command.dart';
import '../../services/commands/update_project_frame_rate_command.dart';
import '../timeline/timeline_drag_preview.dart'
    show StagePlanesPreview, TimelineDragPreview, stagePlanesUnder;
import 'editor_app_settings.dart';
import 'session_roles.dart';
import '../../core/identity_memo.dart';

/// The PROJECT SETTINGS — the project's frame rate, backdrop, background,
/// pasteboard, and the storyboard timeline layout memo — as their own
/// object. The media and file settings stay where they are: they belong
/// to another lane. The AUDIO settings landed in [ProjectAudio] (G3), and
/// they share this class's [commitProjectSetting].
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Dry-run before cutting: two memo fields of its own, and
/// the rest reads it in four places (the track axis and the flip asking
/// for the layout).
class ProjectSettings {
  ProjectSettings({
    required ProjectAccess project,
    required ChangeSink changes,
    required EditorAppSettings appSettings,
    required ValueNotifier<TimelineDragPreview?> dragPreview,
  }) : _project = project,
       _changes = changes,
       _appSettings = appSettings,
       _dragPreview = dragPreview;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final EditorAppSettings _appSettings;

  /// The session's preview channel, where a colour window's planes ride
  /// while it is open ([StagePlanesPreview]).
  final ValueNotifier<TimelineDragPreview?> _dragPreview;

  /// The three stage planes as the screen shows them: a colour window's in
  /// flight ([StagePlanesPreview]), else as the project holds them. ⛔Not
  /// what is written — a file, an export and a picture saved read the
  /// project.
  StagePlanes get shownPlanes => stagePlanesUnder(
    _dragPreview.value,
    stagePlanesOf(_project.repository.requireProject()),
  );

  /// [paper] shown, not written — a colour its window's wheel passes.
  void showPaper(ProjectBackground paper) {
    final shown = shownPlanes;
    _show((
      paper: paper,
      backdrop: shown.backdrop,
      pasteboard: shown.pasteboard,
    ));
  }

  /// [backdrop] shown, not written.
  void showBackdrop(StagePlaneSetting backdrop) {
    final shown = shownPlanes;
    _show((
      paper: shown.paper,
      backdrop: backdrop,
      pasteboard: shown.pasteboard,
    ));
  }

  /// [pasteboard] shown, not written.
  void showPasteboard(StagePlaneSetting pasteboard) {
    final shown = shownPlanes;
    _show((
      paper: shown.paper,
      backdrop: shown.backdrop,
      pasteboard: pasteboard,
    ));
  }

  void _show(StagePlanes planes) =>
      _dragPreview.value = StagePlanesPreview(planes: planes);

  /// The planes a colour window showed, written once it closes — the plane
  /// it was opened for, one undo — and let go of. Nothing shown, nothing
  /// written.
  void writeShownPlanes() {
    final preview = _dragPreview.value;
    if (preview is! StagePlanesPreview) {
      return;
    }
    final shown = preview.planes;
    final held = stagePlanesOf(_project.repository.requireProject());
    if (shown.paper != held.paper) {
      setProjectBackground(shown.paper);
    }
    // Each plane written whole — its colour and whether it is there — the
    // three by one shape (the-pasteboard-and-backdrop-drop-the-colour-
    // picked-before-none).
    if (shown.backdrop != held.backdrop) {
      setProjectBackdrop(shown.backdrop);
    }
    if (shown.pasteboard != held.pasteboard) {
      setPasteboard(shown.pasteboard);
    }
    _dragPreview.value = null;
  }

  /// One undo step; no-op when unchanged. Writes the PROJECT's pasteboard
  /// (R3b promotion) — and remembers a colour picked as the app-level
  /// default for the NEXT project, which is all that remains of the old
  /// app-state pasteboard. The absence stays this project's (F-114).
  void setPasteboard(StagePlaneSetting pasteboard) {
    _project.cutCommandCoordinator.setProjectPasteboard(pasteboard);
    _changes.notifyChanged();
    if (!pasteboard.none) {
      _appSettings.rememberPasteboardDefault(pasteboard.argb);
    }
  }

  /// One undo step; no-op when unchanged (I-109): the pasteboard's size,
  /// every picture past its new wall cut with it.
  void setPasteboardSize(PasteboardSize size) {
    _project.cutCommandCoordinator.setProjectPasteboardSize(size);
    _changes.notifyChanged();
  }

  /// One undo step; no-op when unchanged (I-109): whether the pasteboard is
  /// there at all — off, nothing reaches past the paper.
  void setPasteboardInUse(bool inUse) {
    _project.cutCommandCoordinator.setProjectPasteboardInUse(inUse);
    _changes.notifyChanged();
  }

  /// Whether this project's SE blocks show their lines in kana
  /// ([Project.seLinesRead], I-223-Q3).
  bool get seLinesRead => _project.repository.requireProject().seLinesRead;

  /// One undo step; no-op when unchanged (I-223-Q3).
  void setSeLinesRead(bool read) {
    _project.cutCommandCoordinator.setProjectSeLinesRead(read);
    _changes.notifyChanged();
  }

  /// This work's own words for its colour labels ([Project.labelWords]).
  LabelWords get labelWords =>
      _project.repository.requireProject().labelWords;

  /// One undo step; no-op when unchanged — what the colour labels'
  /// settings window saves, and what a label words file brings in.
  void setLabelWords(LabelWords words) {
    _project.cutCommandCoordinator.setProjectLabelWords(words);
    _changes.notifyChanged();
  }

  /// What [setPasteboardSize] to [size] or [setPasteboardInUse] to [inUse]
  /// will cut of the pictures kept in files, worked out ahead on the
  /// machine's workers — what a wait window holds up first (F-432).
  Future<void> cutPasteboardAhead({
    PasteboardSize? size,
    bool? inUse,
    void Function(double done)? report,
  }) => _project.cutCommandCoordinator.cutProjectPasteboardAhead(
    size: size,
    inUse: inUse,
    report: report,
  );

  /// One undo step; no-op when unchanged. The BACKDROP (R3b): the stage's
  /// floor — what a translucent picture reveals (never a fade's screen,
  /// F-192) and what an opaque export bakes where nothing covers. Its alpha
  /// is real since F-114, like the other planes'; and it may be left out,
  /// its colour kept.
  void setProjectBackdrop(StagePlaneSetting backdrop) {
    _project.cutCommandCoordinator.setProjectBackdrop(backdrop);
    _changes.notifyChanged();
  }

  /// The exact rate, for the surfaces that convert frames to REAL TIME
  /// (playback clock, audio placement, export). Everything that merely
  /// COUNTS frames wants [projectFps] instead.
  ProjectFrameRate get projectFrameRate =>
      _project.repository.requireProject().frameRate;

  int get projectFps => _project.repository.requireProject().fps;

  void setProjectFrameRate(ProjectFrameRate frameRate) {
    if (frameRate.numerator < 1 ||
        frameRate.denominator < 1 ||
        frameRate.countingBase < 1 ||
        frameRate == projectFrameRate) {
      return;
    }
    commitProjectSetting(
      UpdateProjectFrameRateCommand(
        repository: _project.repository,
        frameRate: frameRate,
      ),
      _changes.warmActiveCut,
    );
  }

  /// ⛔THE ONE WAY A PROJECT-WIDE SETTING LANDS (G3, 2026-09-07): the
  /// command goes through history, then whatever this particular setting
  /// made stale is re-warmed, then the session notifies ONCE. Three
  /// setters had spelled this out — the frame rate, the frame rate with an
  /// audio pull, and the audio sample rate — and a second spelling is how
  /// one of them comes to notify while another does not.
  ///
  /// [invalidates] is the only difference between them, and it is a
  /// STRATEGY, not a flag: the frame rate re-warms the active cut, the
  /// audio settings re-warm the conforms, and the pull does both.
  void commitProjectSetting(Command command, void Function() invalidates) {
    _project.historyManager.execute(command);
    invalidates();
    _changes.notifyChanged();
  }

  /// Whole-number convenience for the callers that only ever mean an
  /// integer rate (the custom-rate dialog, tests).
  void setProjectFps(int fps) {
    if (fps < 1) {
      return;
    }
    setProjectFrameRate(ProjectFrameRate.integer(fps));
  }

  /// The project's paper/background (R10-⑥): canvas paper, playback gap
  /// fill and export backing.
  ProjectBackground get projectBackground =>
      _project.repository.requireProject().background;

  /// One undo step; no-op when unchanged. Composites are untouched — the
  /// background paints at display/export time, never baked (the camera
  /// rule).
  void setProjectBackground(ProjectBackground background) {
    _project.cutCommandCoordinator.setProjectBackground(background);
    _changes.notifyChanged();
  }

  /// The whole-project layout, memoized on PROJECT IDENTITY: scrubs ask
  /// per MOVE and all-cuts playback per TICK, and the project only changes
  /// identity on an edit — rebuilding the whole cross-track layout each
  /// call was a fixed per-move tax (the same memo the storyboard host
  /// keeps).
  ///
  /// Also the memoized layout for surfaces outside this class that need
  /// the same cut ranges — the flip HUD's gap window reads the track's
  /// cuts through here rather than rebuilding a second layout that could
  /// disagree with the one the flip walks.
  List<StoryboardTimelineLayoutEntry> projectLayout() {
    final project = _project.repository.requireProject();
    return _layout.resolve(
      identity: project,
      build: () => buildStoryboardTimelineLayout(project),
    );
  }

  final _layout = IdentityMemo<List<StoryboardTimelineLayoutEntry>>();

  /// The global frame axis of ONE track: [projectLayout] narrowed to its
  /// cuts. Asked per playback tick, per scrub move and per repaint of the
  /// storyboard ruler's green bar (R12-⑥), so each track's axis is built
  /// once per layout and kept beside the layout it narrows.
  ///
  /// ⛔THE narrowing (the session-state audit's twenty-second family,
  /// 2026-09-29): the session's selected-track axis, its any-track axis and
  /// the panel flip each filtered the layout by track for themselves — the
  /// second from a layout it rebuilt on every call, past this memo.
  TrackFrameAxis axisForTrack(TrackId trackId) {
    final layout = _layoutForAxes();
    return _axes.putIfAbsent(
      trackId,
      () => TrackFrameAxis([
        for (final entry in layout)
          if (entry.trackId == trackId) entry,
      ], leads: _leadsForAxes()),
    );
  }

  /// Every track's cuts on one axis — the selected track's axis when that
  /// track has none (the session's own fallback since #723 kept the answer
  /// the old whole-layout axis gave).
  TrackFrameAxis projectAxis() {
    final layout = _layoutForAxes();
    return _projectAxis ??= TrackFrameAxis(layout, leads: _leadsForAxes());
  }

  /// Each cut's のりしろ before its conte ([TrackFrameAxis.leadOf]) — read
  /// off the project the layout was built from, once, and kept beside the
  /// axes it is handed to.
  Map<CutId, int> _leadsForAxes() => _axesLeads ??= {
    for (final MapEntry(key: cutId, value: handles) in transitionHandlesByCut(
      _project.repository.requireProject(),
    ).entries)
      if (handles.head > 0) cutId: handles.head,
  };

  /// [projectLayout], letting go of every axis built on an older one.
  List<StoryboardTimelineLayoutEntry> _layoutForAxes() {
    final layout = projectLayout();
    if (!identical(layout, _axesLayout)) {
      _axesLayout = layout;
      _axes.clear();
      _projectAxis = null;
      _axesLeads = null;
    }
    return layout;
  }

  List<StoryboardTimelineLayoutEntry>? _axesLayout;
  Map<CutId, int>? _axesLeads;
  final Map<TrackId, TrackFrameAxis> _axes = {};
  TrackFrameAxis? _projectAxis;
}
