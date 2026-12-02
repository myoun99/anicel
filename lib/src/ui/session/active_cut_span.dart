import 'dart:math' as math;

import '../../controllers/layer_controller.dart' show LayerController;
import '../../models/cut.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/project.dart';
import '../../models/track_transitions.dart';
import '../../models/transition_geometry.dart';
import 'camera.dart';
import 'editor_app_settings.dart';
import 'session_roles.dart';
import 'track_se_display.dart';
import 'transitions.dart';

/// HOW MUCH FILM THE ACTIVE CUT IS, and which rows it shows — the derived
/// read-model of the cut the user is standing in. Read-only: nothing here
/// commands, so nothing here notifies.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (G3 of the
/// god-object decomposition, round 8). It names the roles it needs in its
/// constructor plus the three siblings that supply the material the
/// numbers are made of — the track-owned rows, the transitions that
/// lengthen the drawn count, and the camera's instruction set that names
/// them.
class ActiveCutSpan {
  ActiveCutSpan({
    required ProjectAccess project,
    required EditorAppSettings appSettings,
    required Camera camera,
    required TrackSeDisplay trackSe,
    required Transitions transitions,
  }) : _project = project,
       _appSettings = appSettings,
       _camera = camera,
       _trackSe = trackSe,
       _transitions = transitions;

  final ProjectAccess _project;
  final EditorAppSettings _appSettings;
  final Camera _camera;
  final TrackSeDisplay _trackSe;
  final Transitions _transitions;

  /// Every row the ACTIVE cut SHOWS — the cut's own layers plus the
  /// TRACK-owned rows that join them, which is exactly what
  /// `LayerController.layers` composes.
  ///
  /// 🚨H17 (유저 2026-08-22): 「**트랜지션 레이어에 서있을때 엔드라인 드래그로
  /// 조작하면 액티브레이어가 액션레이어로 바뀜.** 또 통일안하고 멋대로 이상한
  /// 규칙 만들어낸흔적」.
  ///
  /// ⛔`activeCutHasLayer` USED TO RE-DERIVE THIS MEMBERSHIP BY KIND, and
  /// had been told about only two of the three sources: the cut's layers,
  /// and track-SE rows (a hand-written arm added by W4). The track
  /// TRANSITION row joined the composed list later 「on the same terms as
  /// the SE rows」 and this predicate was never told — so standing on it and
  /// committing ANY cut command answered "that layer is gone", the rebuilt
  /// controller started with no preference, and `_activeLayerId ??=
  /// layers.first.id` handed the active row to the bottom of the raw list:
  /// the action layer.
  ///
  /// 🧪Measured, not reasoned: the transition row is still in `layers` the
  /// whole time, and `currentRow` never moved — only the ACTIVE layer did,
  /// and only for this one row kind (camera and SE both survive the same
  /// drag). A fourth row kind must join HERE, next to the composition it
  /// mirrors, rather than buying another arm on a predicate.
  ///
  /// ↩️It wrote the three sources out beside the composition it mirrors; it
  /// reads that composition now ([LayerController.rowsTheTimelineShows]),
  /// which a cut not yet stood on is asked through too ([cutHasLayer]).
  List<Layer> get activeCutRowLayers {
    final cut = _project.activeCutOrNull;
    return cut == null ? const [] : _rowsOf(cut);
  }

  /// Whether the active cut SHOWS [layerId] — one of [activeCutRowLayers],
  /// whose note is this predicate's own H17 story.
  ///
  /// ↩️It lived on the session: [ActiveCutControllers] asks it, and this
  /// span reads the track-owned rows those controllers build, so handing
  /// the span to them would close a construction cycle. The askers take the
  /// QUESTION instead — a closure the session hands them, the way the
  /// controllers already take [activeCutPlaybackFrameCount]
  /// (ARCH-session-state's ninth family, 2026-09-27).
  bool activeCutHasLayer(LayerId? layerId) {
    final cut = _project.activeCutOrNull;
    return cut != null && cutHasLayer(cut, layerId);
  }

  /// Whether [cut] SHOWS [layerId] — [activeCutHasLayer] asked of a cut of
  /// the selected track that need not be the active one: its SE and
  /// transition rows are the track's.
  bool cutHasLayer(Cut cut, LayerId? layerId) =>
      layerId != null && _rowsOf(cut).any((layer) => layer.id == layerId);

  /// The row a cut switch to [cut] lands on (`ActiveCutControllers.rebuild`):
  /// [seat] where [cut] shows it, else the first row the timeline shows —
  /// as shown, an attached row's timeline the one it mirrors. Asked of the
  /// cut switched to, and of a cut beside the active one by the warm that
  /// thaws the cel a step lands on ahead
  /// (stepping-into-another-cut-stalls-the-ui-a-third-of-a-second-Q1).
  Layer? rowACutSwitchLandsOn(Cut cut, LayerId? seat) {
    final rows = _rowsOf(cut);
    for (final row in rows) {
      if (row.id == seat) {
        return row;
      }
    }
    return rows.firstOrNull;
  }

  List<Layer> _rowsOf(Cut cut) => LayerController.rowsTheTimelineShows(
    cut,
    _trackSe.trackSeDisplayLayers,
    _transitions.trackTransitionDisplayLayer,
  );

  int get activeCutPlaybackFrameCount =>
      _playbackFrameCountOf(_project.activeCutOrNull);

  /// The active cut's rows whose frame 0 carries a block over from an
  /// earlier cut, each with how far into that block it already is: the SE
  /// rows' sounds ([TrackSeDisplay.trackSeSpillInLeadFrames]) and the
  /// transition row's span ([Transitions.transitionSpillInLeadFrames]).
  ///
  /// The one map every surface mounting the cut's rows reads — the
  /// timeline and the canvas's folded rows — so a block carried over is
  /// laid out from where it starts in both (F-358). ↩️The timeline host
  /// merged the two inline, and the folded rows read neither.
  Map<LayerId, int> get activeCutSpillInLeadFrames => {
    ..._trackSe.trackSeSpillInLeadFrames,
    ..._transitions.transitionSpillInLeadFrames,
  };

  /// How many frames the active cut is DRAWN for: its conte 尺 plus the
  /// のりしろ every transition span crossing one of its boundaries asks for.
  /// Equal to [activeCutPlaybackFrameCount] whenever nothing crosses.
  ///
  /// ★The same number the sheet pages by and prints in parentheses
  /// (`2+0 (2+12)`), read from the same derivation — the ruler's blue line and
  /// the sheet's row count cannot disagree about how much there is to draw.
  ///
  /// Its のりしろ is the cut's as a drag in flight lays it
  /// ([Transitions.activeCutPlaceShown]), beside its committed 尺: the drawn
  /// end adds a dragged end itself (`timelineDrawnEndPreviewFrameCount`).
  int get activeCutDrawnFrameCount {
    final cut = _project.activeCutOrNull;
    final place = _transitions.activeCutPlaceShown;
    if (cut == null || place == null) {
      return activeCutPlaybackFrameCount;
    }
    return drawnFrameCountOf(
      cut,
      cutTransitionHandles(
        cutStart: place.start,
        cutEnd: place.end,
        spans: _transitions.activeTrackTransitionSpans,
      ),
    );
  }

  /// What the ruler writes across that margin: the TERM that asked for it, then
  /// the word — "O.L のりしろ", "O.L 여백" (user 2026-08-10, "그럼 뭐때문에 여백
  /// 길이가 생겼는지 아니까"). Empty when nothing crosses this cut.
  ///
  /// Every span that FIRES on this cut is named, not just one: head and tail
  /// handles add up, so with a transition at each boundary no single term set
  /// the length and claiming one would be a half-truth.
  ///
  /// Of the cut as a drag in flight lays it, with the spans the drag
  /// carries ([Transitions.activeCutPlaceShown]).
  String get activeCutNoriShiroLabel {
    final place = _transitions.activeCutPlaceShown;
    if (place == null) {
      return '';
    }
    final terms = <String>[];
    for (final entry
        in _transitions.activeTrackTransitionRowShown.instructions.entries) {
      if (!transitionSpanFires(
        span: _transitions.transitionSpanOf(entry),
        cutStart: place.start,
        cutEnd: place.end,
      )) {
        continue;
      }
      final term = entry.value.displayLabel(
        entry.value.defIn(_camera.cameraInstructionSet.defById),
      );
      if (term.isNotEmpty && !terms.contains(term)) {
        terms.add(term);
      }
    }
    if (terms.isEmpty) {
      return '';
    }
    return '${terms.join('/')} ${_appSettings.uiStrings.tlNoriShiro}';
  }

  /// [activeCutDrawnFrameCount] and [activeCutNoriShiroLabel] as a timeline
  /// surface asks for them: together, and afresh wherever it hears a drag —
  /// both read the one row a drag shows, so the blue line and the name
  /// across the margin ride a transition span dragged over the cut's
  /// boundary before the release.
  ({int drawnFrameCount, String label}) activeCutNoriShiro() => (
    drawnFrameCount: activeCutDrawnFrameCount,
    label: activeCutNoriShiroLabel,
  );

  /// R27 #31: the cut an EXPORT anchors on. Parking the playhead in a gap
  /// leaves no active cut, but that is a playhead position — not "no
  /// film" — so the export window must still open (it used to throw
  /// `requireActiveCut` straight through the dialog's build and take the
  /// whole app down with it). Falls back to the first cut on the axis;
  /// null only when the project genuinely has no cuts at all, which is
  /// what disables the Export entry point.
  Cut? get exportAnchorCutOrNull {
    final active = _project.activeCutOrNull;
    if (active != null) {
      return active;
    }
    for (final track in _project.repository.requireProject().tracks) {
      if (track.cuts.isNotEmpty) {
        return track.cuts.first;
      }
    }
    return null;
  }

  /// Whether an export would run off [exportAnchorCutOrNull]'s FALLBACK
  /// rather than a live selection — the window then defaults its scope to
  /// the whole project instead of silently exporting a cut the user is
  /// not standing on.
  bool get exportAnchorIsFallback =>
      _project.activeCutOrNull == null && exportAnchorCutOrNull != null;
}

/// [cut]'s 尺, one frame at least — where its end line stands
/// ([ActiveCutSpan.activeCutPlaybackFrameCount] of the open one).
int _playbackFrameCountOf(Cut? cut) => math.max(1, cut?.duration ?? 1);

/// How many frames of [cut]'s OWN a playhead stands on: its 尺 and the
/// のりしろ an O.L asks on either side of it ([cutDrawnFrameCount]) —
/// counted from its own frame 0, a のりしろ before its conte first
/// (`TrackFrameAxis.leadOf`) — else its 尺, one frame at least.
///
/// 🗣️F-636 (유저 2026-12-01: 「OL이 있는 컷에서 OL여백끝에서 레이어 변형으로
/// 키 조절할때 … 언두누르면 엔드라인으로 헤드가 이동해버림」). ↩️The 尺 alone
/// answered: it was every frame a cut had until the のりしろ came (F-227,
/// 09-30), and since then an undo that rebuilt the cut put a playhead on
/// one back on the end line — and, in a cut an O.L arrives into, the last
/// frames of its conte back by the のりしろ before it.
int ownFrameCountOf(Project project, Cut? cut) => cut == null
    ? 1
    : cutDrawnFrameCount(project, cut.id) ?? _playbackFrameCountOf(cut);
