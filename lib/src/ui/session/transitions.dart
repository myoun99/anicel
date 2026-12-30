import 'dart:collection' show SplayTreeMap;
import 'package:flutter/foundation.dart' show ValueListenable;
import '../../core/identity_memo.dart';
import '../../models/camera_instruction.dart';
import '../../models/layer_folder.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart';
import '../../models/track.dart';
import '../../models/track_id.dart';
import '../../models/transition_geometry.dart';
import '../text/app_strings.dart';
import '../../models/storyboard_timeline_layout.dart';
import '../../models/track_transitions.dart';
import '../../models/cut_camera.dart';
import '../../models/cut_id.dart';
import '../../models/cut_position.dart' show cutPositionOnCurrentTimeline;
import '../../models/project.dart';
import '../../services/commands/track_transition_commands.dart';
import '../../services/project_tree_editor.dart' show updateTrackById;
import '../timeline/instruction_span_editing.dart';
import '../timeline/timeline_drag_preview.dart'
    show
        TimelineDragPreview,
        camerasAsReleased,
        projectWithTimelineDragPreview,
        timelineDragPreviewGlobalLayerFor,
        timelineDragPreviewLayerFor;
import 'session_roles.dart';
import 'camera.dart';
import 'transition_row_names.dart';

/// The TRANSITIONS — the spans a track carries between cuts, the display
/// layer they are drawn through, their instruction set and the warnings for
/// a cut edge that crosses one — as their own object.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: one field of its own and eight
/// session members touched, `activeTrack` above all. It names the roles
/// it needs in its constructor.
class Transitions {
  Transitions({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required Camera camera,
    required ValueListenable<TimelineDragPreview?> dragPreview,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _camera = camera,
       _dragPreview = dragPreview;

  final Camera _camera;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final ValueListenable<TimelineDragPreview?> _dragPreview;

  /// The two forms a drag of the transition row previews, in the track-SE
  /// rows' shape (`TrackSe.previewFormsOf`): [row] projected onto the active
  /// cut for the cut's rows, as [trackTransitionDisplayLayer] projects the
  /// committed one, and [row] itself for the storyboard's strip. Both ride
  /// the one drag-preview channel, so a mark follows the hand on either
  /// surface and the release commits once.
  ///
  /// ↩️The row had a channel of its own, global form only, and the cut's
  /// row stayed off the shared one because a global-keyed entry there
  /// would have leaked into its projection. The SE rows had already
  /// answered that with the second form (유저 2026-09-26: 「se블록이랑
  /// 똑같이 글로벌이 주인인 상태랑 똑같지않나? 그거 그대로 법 통일해서
  /// 적용해도 문제되나?」).
  ({Layer shown, Layer? global}) previewFormsOf(Layer row) =>
      (shown: _inFlightProjectionOf(row).display, global: row);

  /// [row] — a drag's in flight — projected onto the open cut, as
  /// [_openCutProjection] projects the committed row: walked once per row
  /// the drag hands over, so the row it shows and the warning it wears
  /// ([transitionCrossingWarningInCutAt]) are one walk's answers.
  _CutWalk _inFlightProjectionOf(Layer row) => _inFlight.resolve(
    identity: row,
    key: (_project.activeCutId, _selection.selectedTrackId, AppText.strings),
    build: () => _projectOntoCut(
      names.rowNamed(_selection.activeTrack, row),
      cutStart: _project.activeCutGlobalStartFrame,
      duration: _project.activeCutOrNull?.duration ?? 0,
      lead: _openCutLead,
    ),
  );

  final _inFlight = IdentityMemo<_CutWalk>();

  /// How many of the open cut's OWN frames come before its place on the
  /// track — its head のりしろ, as the session's lens counts it
  /// ([ProjectAccess.activeCutMediaStartFrame]).
  int get _openCutLead =>
      _project.activeCutGlobalStartFrame - _project.activeCutMediaStartFrame;

  /// The active track's transition spans on the GLOBAL frame axis — the one
  /// reader for every surface that has to answer where a transition lies
  /// (the sheet's のりしろ, the cut view's marks, where the open cut
  /// stands). They are plain records so nobody downstream has to know a
  /// layer is behind them — start, length and the TERM'S MARK, which is what
  /// says whether the span moves both cuts or only its own.
  ///
  /// ⚠️Eye-blind: these say where a cut LIES, which the row's eye does not
  /// change. What the composite takes is [activeTrackCompositedSpans].
  List<TransitionSpan> get activeTrackTransitionSpans =>
      _spansOfRow(activeTrackTransitionRowShown);

  /// The active track's transition spans as the COMPOSITE takes them — the
  /// editing canvas's fade and screens: [activeTrackTransitionSpans] with
  /// the row's eye asked, as [transitionSpansOfTrack] asks it of every
  /// track, so the canvas, a scrub and a cut's run agree with the film.
  ///
  /// 🗣️a-transition-row-turned-off-still-fades-in-the-cut (유저 2026-12-01):
  /// 「켰을때는 지금이랑 동일 … OL에서 자체적으로 FI FO 거는거같아서 그거
  /// 없애란거. 어디서보든 트랜지션 없는거처럼 맞음.」 The editing fade read
  /// the eye-blind spans, so with the row off an O.L still thinned each cut
  /// on its side of the boundary, and in a cut's のりしろ the share it
  /// thinned took the cut before it from the track stack. WHERE a cut
  /// stands — its のりしろ, the sheet's lead — stays eye-blind.
  List<TransitionSpan> get activeTrackCompositedSpans =>
      _compositedSpansOf(activeTrackTransitionRowShown);

  /// The active track's transition row as a drag in flight shows it, so the
  /// canvas's fade and the ruler's margin and name follow the hand
  /// (canvas-follows-block-moves) as `Camera.activeCutCameraTrack` follows its
  /// keys. Its readers display; a drag reads its row at its press.
  Layer get activeTrackTransitionRowShown {
    final row = _selection.activeTrack.transitionLayer;
    return timelineDragPreviewGlobalLayerFor(_dragPreview.value, row.id) ?? row;
  }

  /// Where the open cut stands on the active track as a drag in flight
  /// lays the cuts ([_projectShown]) — its place, its end and
  /// the track frame its own frame 0 shows — or null with no cut open
  /// there. Every answer that reads [activeTrackTransitionRowShown] against
  /// the cut reads it against this: a cut's trim or move carries the spans
  /// with the boundaries, and read against the cuts where they stood, an
  /// O.L carried with a trimmed end sat where the end used to be
  /// (transitions-follow-a-cut-drag-live).
  ({int start, int end, int mediaStart})? get activeCutPlaceShown {
    final cutId = _project.activeCutId;
    final place = cutId == null
        ? null
        : cutPositionOnCurrentTimeline(_projectShown, cutId);
    if (place == null) {
      return null;
    }
    final start = place.startFrame;
    final end = start + place.cut.duration;
    final lead = cutTransitionHandles(
      cutStart: start,
      cutEnd: end,
      spans: activeTrackTransitionSpans,
    ).head;
    return (start: start, end: end, mediaStart: start - lead);
  }

  /// The project as every view of a drag's step shows it
  /// ([projectWithTimelineDragPreview]).
  Project get _projectShown => projectWithTimelineDragPreview(
    _project.repository.requireProject(),
    _dragPreview.value,
  );

  /// The active track's cuts where a drag in flight lays them
  /// ([_projectShown]).
  Iterable<StoryboardTimelineLayoutEntry> get _activeCutsLaid => layoutOfTrack(
    buildStoryboardTimelineLayout(_projectShown),
    _selection.activeTrack.id,
  );

  /// The track that owns [layerId] as its TRANSITION row, on any track.
  Track? trackTransitionOwner(LayerId layerId) {
    for (final track in _project.repository.requireProject().tracks) {
      if (track.transitionLayer.id == layerId) {
        return track;
      }
    }
    return null;
  }

  bool isTrackTransitionLayerId(LayerId layerId) =>
      trackTransitionOwner(layerId) != null;

  /// Whether [row] — a track's transition row as a drag would leave it —
  /// leaves each of the track's cuts a frame for every camera key
  /// ([transitionRowKeepsCameraKeys], I-73-camera-row-Q7): the drags that
  /// make a のりしろ shorter stop where it does not.
  bool keepsCameraKeys(Layer row) => switch (trackTransitionOwner(row.id)) {
    final owner? => transitionRowKeepsCameraKeys(
      owner,
      row,
      _project.repository.requireProject().cameraInstructions,
    ),
    null => true,
  };

  /// The cameras [row] moves once written — the keys of each cut it draws
  /// for other frames (`cameraFollowingItsEnd`, I-73-camera-row-Q7) — so a
  /// drag shows them where its release leaves them.
  Map<CutId, CutCamera> camerasCarriedBy(Layer row) {
    final owner = trackTransitionOwner(row.id);
    if (owner == null) {
      return const {};
    }
    final project = _project.repository.requireProject();
    final draft = updateTrackById(
      project,
      owner.id,
      (track) => track.copyWith(transitionLayer: row),
    );
    return draft == null
        ? const {}
        : camerasAsReleased(_project.repository, draft);
  }

  /// The row as its readers SHOW it — every span named by the cuts it joins
  /// (F-229). ⛔Only for showing: this object's edits never read a name.
  late final names = TransitionRowNames(camera: _camera, selection: _selection);

  /// The track's TRANSITION row as a cut-local display clone — the camera
  /// section's third row.
  ///
  /// 🚨 Unlike the SE clones this is a PROJECTION, not a window
  /// ([transitionMarkInCut]): a span that crosses this cut's boundary shows
  /// at its FULL length on the side it belongs to, because half a bowtie
  /// says nothing to whoever is reading the row. The clone therefore does
  /// NOT describe where the span really is — the global row does that, and
  /// an edit made on this row is written THERE, to the span the mark was
  /// drawn from ([transitionSpanStartShownInCutAt]).
  Layer get trackTransitionDisplayLayer => _openCutProjection.display;

  /// [trackTransitionDisplayLayer] with what its walk found — the marks
  /// whose spans cross the cut, and where each came from — the one answer
  /// that row and the readers of its walk read.
  ///
  /// 🚨ONE PROJECTION PER STATE (I-57, 10-14): the project, the cut stood
  /// in, the track it stands on and the language its spans are named in
  /// are all it reads, so it is projected once for them and handed back
  /// until one changes ([IdentityMemo]). Projected per ask, it was asked
  /// 327 times a cut crossing on the AMMI OP — every `layers` the session
  /// composed asked it — and each ask named the row's spans by walking the
  /// track's cuts.
  _OpenCutProjection get _openCutProjection => _projection.resolve(
    identity: _project.repository.requireProject(),
    key: (_project.activeCutId, _selection.selectedTrackId, AppText.strings),
    build: _projectOntoTheOpenCut,
  );

  final _projection = IdentityMemo<_OpenCutProjection>();

  /// The walk behind [_openCutProjection], cached on the same terms as the
  /// SE clones: same source layer + same window = the same instance back,
  /// so identity-keyed row memos hold across the states that keep both.
  _OpenCutProjection _projectOntoTheOpenCut() {
    final track = _selection.activeTrack;
    final source = names.rowNamed(track, track.transitionLayer);
    final cutStart = _project.activeCutGlobalStartFrame;
    final duration = _project.activeCutOrNull?.duration ?? 0;
    final cached = _transitionDisplayClone;
    if (cached != null &&
        identical(cached.source, source) &&
        cached.cutStart == cutStart &&
        cached.duration == duration) {
      return cached;
    }
    final walk = _projectOntoCut(
      source,
      cutStart: cutStart,
      duration: duration,
      // The same row at the same place owes the same のりしろ: the key
      // above names both, and need not name this.
      lead: _openCutLead,
    );
    return _transitionDisplayClone = (
      source: source,
      cutStart: cutStart,
      duration: duration,
      display: walk.display,
      crossing: walk.crossing,
      origins: walk.origins,
    );
  }

  /// The projection walk onto the cut that stands on `[cutStart, cutStart
  /// + duration)` and whose own frames begin [lead] frames before that,
  /// with the projected keys of the one-sided spans that cross it, and
  /// where each projected mark came from — its span's GLOBAL start, by
  /// projected key.
  _CutWalk _projectOntoCut(
    Layer source, {
    required int cutStart,
    required int duration,
    required int lead,
  }) {
    final projected = SplayTreeMap<int, InstructionEvent>();
    // D26: the crossing answer is recorded under the PROJECTED key in the
    // same walk — the clone re-keys spans to cut-local starts, so a marker
    // bound by global key alone would miss or mis-mark projected blocks.
    final crossing = <int>{};
    final origins = <int, int>{};
    for (final entry in source.instructions.entries) {
      final span = transitionSpanOf(entry);
      final mark = transitionMarkInCut(
        span: span,
        cutStart: cutStart,
        cutEnd: cutStart + duration,
        cutLead: lead,
      );
      if (mark == null) {
        continue;
      }
      projected[mark.start] = entry.value;
      origins[mark.start] = entry.key;
      if (oneSidedSpanCrossesOwnCut(
        span: span,
        cutStart: cutStart,
        cutEnd: cutStart + duration,
      )) {
        crossing.add(mark.start);
      }
    }
    return (
      display: source.copyWith(instructions: projected),
      crossing: crossing,
      origins: origins,
    );
  }

  _OpenCutProjection? _transitionDisplayClone;

  /// The transition row in the SE rows' spill-in map
  /// (`TrackSe.trackSeSpillInLeadFrames`): its id, with how far into its
  /// span the cut starts, when the mark drawn at the cut's frame 0 is a span
  /// that began in an earlier cut.
  ///
  /// UI-R7 #6 is the SE rows' law for that block, and it is this mark's
  /// too: its head lives in the earlier cut, so its start grip stands down
  /// here (유저 2026-09-26: 「애초에 넘어온쪽 표시엔 머리그립이 없을텐데.
  /// se행이 그럴텐데」). The head is edited on the storyboard, the axis the
  /// span lives on — the earlier cut does not draw a fade that is not its
  /// own.
  Map<LayerId, int> get transitionSpillInLeadFrames {
    final projection = _openCutProjection;
    final start = projection.origins[0];
    final cutStart = _project.activeCutGlobalStartFrame;
    return start == null || start >= cutStart
        ? const {}
        : {projection.display.id: cutStart - start};
  }

  /// D26: the crossing-fade warning for the CUT-VIEW transition row, by
  /// the display clone's projected local start key. The answer is computed
  /// in [trackTransitionDisplayLayer]'s own projection walk with the SAME
  /// predicate the apply gate reads ([oneSidedSpanCrossesOwnCut]) — the
  /// T25 one-sentence law: the refusal and the warning cannot drift.
  ///
  /// 🗣️F-495 (유저 2026-10-28: 「컷 안에 넣고 나서 손 떼야 빨간줄 사라짐 …
  /// 뭐든 최대한 라이브로」): of the row as it is SHOWN — while a drag
  /// carries it, the walk that projected the drag's row
  /// ([_inFlightProjectionOf]). ↩️It read the committed row's walk only, so
  /// the line kept its answer until the release wrote one.
  ///
  /// Of the row the cut view shows, that is: a drag of the row's own spans
  /// hands the cut view its form ([previewFormsOf]); a cut's trim or move
  /// carries the row on the track's axis alone, and the cut view still
  /// shows the committed one (transitions-follow-a-cut-drag-live).
  String? transitionCrossingWarningInCutAt(int projectedStartKey) {
    final row = activeTrackTransitionRowShown;
    final shownThere =
        timelineDragPreviewLayerFor(_dragPreview.value, row.id) != null;
    final crossing = shownThere
        ? _inFlightProjectionOf(row).crossing
        : _openCutProjection.crossing;
    return crossing.contains(projectedStartKey)
        ? AppText.strings.tlTransitionCrossingWarning
        : null;
  }

  /// D31 × D26: the transition row the printed SHEET consumes — the
  /// cut-view projection MINUS the spans the apply gate refuses (the
  /// same crossing set the warning reads, so refusal, warning and the
  /// sheet cannot drift). A crossing one-sided fade is 미적용: it fires
  /// nowhere and contributes no のりしろ, and a sheet that printed it
  /// would have material shot for a fade the compositor never runs. The
  /// cut-view ROW keeps drawing it — the red warning needs the block to
  /// sit on; the sheet has no warning channel, so it prints only what
  /// applies.
  ///
  /// F-90: for the cut the sheet PRINTS — the cut under the playhead
  /// ([CutUnderPlayhead]). ↩️A scrub over another cut made it a different
  /// one from the cut open for editing until the scrub crossed into it
  /// (I-57 ②).
  ///
  /// [olWord] is the sheet's: it prints in the NOTATION language (F-229).
  /// With none the spans are as they are written on the track — a digital
  /// sheet's, which says an O.L by the Toei's word and not by its cuts' names.
  Layer trackTransitionSheetLayerFor({
    required int cutStart,
    required int duration,
    String? olWord,
  }) {
    final track = _selection.activeTrack;
    final (:display, :crossing, origins: _) = _projectOntoCut(
      olWord == null
          ? track.transitionLayer
          : names.rowNamed(track, track.transitionLayer, olWord: olWord),
      cutStart: cutStart,
      duration: duration,
      // 🗣️I-73-ol-sheet-columns: the sheet's rows are the cut's own frames,
      // as the cut view's columns are — from the のりしろ an O.L arriving
      // into it asks, the one its rows and sound columns count from
      // (`SheetSources`, over the same spans). Not [_openCutLead]: the
      // sheet may print another cut (F-90). ↩️It counted from the cut's
      // place, as the sound columns did — both the のりしろ above the
      // pictures they go with.
      lead: cutTransitionHandles(
        cutStart: cutStart,
        cutEnd: cutStart + duration,
        spans: activeTrackTransitionSpans,
      ).head,
    );
    if (crossing.isEmpty) {
      return display;
    }
    final applied = SplayTreeMap<int, InstructionEvent>();
    for (final entry in display.instructions.entries) {
      if (!crossing.contains(entry.key)) {
        applied[entry.key] = entry.value;
      }
    }
    return display.copyWith(instructions: applied);
  }

  /// D26: the same warning for the GLOBAL authoring row (the storyboard's
  /// transition row), by the span's global start key. Walks the cuts the
  /// storyboard's own way (gap, then duration) to find the owning cut; a
  /// gap-anchored fade has no owner, is already inert today, and stays
  /// quietly unmarked.
  ///
  /// Of the row as it is shown, as the cut view's is (F-495) — over the
  /// cuts as they are shown, which a cut's drag lays with the row
  /// ([activeCutPlaceShown]).
  String? transitionCrossingWarningAtGlobalKey(int globalStartKey) {
    final event = activeTrackTransitionRowShown.instructions[globalStartKey];
    if (event == null) {
      return null;
    }
    final span = transitionSpanOf(MapEntry(globalStartKey, event));
    if (transitionSidesOf(span.mark) == TransitionSides.both) {
      return null;
    }
    for (final placed in _activeCutsLaid) {
      if (oneSidedSpanOwnsCut(
        span: span,
        cutStart: placed.startFrame,
        cutEnd: placed.endFrame,
      )) {
        return oneSidedSpanCrossesOwnCut(
              span: span,
              cutStart: placed.startFrame,
              cutEnd: placed.endFrame,
            )
            ? AppText.strings.tlTransitionCrossingWarning
            : null;
      }
    }
    return null;
  }

  /// The terms a transition span may carry: F.I, F.O, W.I, W.O, O.L. The
  /// camera-work terms (PAN, T.U, …) stay on the cut's direction row.
  List<CameraInstructionDef> get transitionInstructionDefs => [
    for (final def in _camera.cameraInstructionSet.defs)
      if (cameraInstructionIsTransition(def)) def,
  ];

  /// Whether a transition span can start at the playhead: there has to be a
  /// vocabulary to draw from and no span there already.
  ///
  /// The playhead is [_selection.editingGlobalFrame] — the ONE track-global reader — and
  /// not "cut start + local index". A parked playhead sits in a GAP with no
  /// active cut, and a gap is a legitimate transition partner (a fade out to
  /// black, or the のりしろ an animator gets by opening a gap in front of the
  /// only cut they were given), so the arithmetic that needs a cut answers
  /// wrong in precisely the case this row exists for.
  /// 🚨★★ 유저 #17 (2026-08-15): 「스토리보드패널의 **트랜지션레이어**,
  /// 선택범위로 프레임생성누르면 **선택범위만큼 생성되는게 일반적인데 이
  /// 레이어만 다름.** 대체 왜? **왜 이렇게 규칙을 가끔가다 통일안하는거지?**」
  ///
  /// WHERE a new span starts and HOW LONG it is: the selection when the
  /// selection covers this row, the playhead and one frame otherwise. Null
  /// when there is nowhere to put one.
  ///
  /// ★One sentence, read by both the gate below and the verb under it (T25:
  /// 「버튼이 켜지는 근거와 눌렀을 때 도는 근거는 같은 문장 하나여야 한다.
  /// 둘이면 반드시 갈라진다」). The length hard-coded to 1 was this row's
  /// whole difference from every other row — everywhere else the count comes
  /// from the range, so this was a special case with no rule behind it.
  ///
  /// ⛔A long range is not refused when something is already in the way:
  /// [instructionMapWithEventAdded] clamps to the next span's start, so "the
  /// room ran out" answers with a shorter span, never with a lit button that
  /// does nothing.
  ({int startFrame, int length})? get transitionSpanCreationOrNull {
    if (transitionInstructionDefs.isEmpty) {
      return null;
    }
    final track = _selection.activeTrack;
    final row = LayerRowAddress(track.transitionLayer.id);
    final onTrack = _selection.trackFrameRangeSelection.value;
    final inCut = _selection.frameRangeSelection.value;
    // The cut view's own range counts too (F-180): a cut-local range over
    // the row's projection starts where its first cell stands globally.
    final ({int startFrame, int length}) wanted;
    if (onTrack != null &&
        onTrack.trackId == track.id &&
        onTrack.coversRow(row)) {
      wanted = (startFrame: onTrack.startFrame, length: onTrack.lengthFrames);
    } else if (inCut != null && inCut.coversRow(row)) {
      wanted = (
        startFrame: _project.activeCutMediaStartFrame + inCut.startIndex,
        length: inCut.endIndexExclusive - inCut.startIndex,
      );
    } else {
      wanted = (startFrame: _selection.editingGlobalFrame, length: 1);
    }
    if (wanted.startFrame < 0 || wanted.length < 1) {
      return null;
    }
    final covering = instructionSpanCovering(
      track.transitionLayer.instructions,
      wanted.startFrame,
    );
    return covering == null ? wanted : null;
  }

  bool get canCreateTransitionSpanAtPlayhead =>
      transitionSpanCreationOrNull != null;

  /// [transitionSpanCreationOrNull] as the CUT VIEW asks it: the same plan,
  /// refused where the cut's own row already SHOWS a mark.
  ///
  /// 🚨F-180 (유저 2026-09-25): 「타임라인패널에서 트랜지션레이어에
  /// 서있을떄 +버튼이 활성화안되서 생성안됨. 스토리보드만 됨 …
  /// 타임라인패널(로컬)에서도 가능하도록」 — and I-9 had asked the same of the
  /// double tap on 08-29 (「타임라인의 se행이랑 트랜지션행 … 새로만들자」).
  /// The cut row was read-only by the 08-09 law 「글로벌 ↔ 로컬은 다르게
  /// 보인다, 로컬은 읽기 전용 — 그립 없음, 엣지 편집 없음」, whose reason is
  /// moving positions and edges from inside a later cut. Creating moves
  /// neither: it writes the global row at a global frame, through the verb
  /// the storyboard's ＋ presses. The rest of that law went the same day
  /// (transition-row-open-in-the-cut — see
  /// [transitionSpanStartShownInCutAt]).
  ///
  /// ⚠️The extra refusal is the projection's ([transitionMarkInCut]): a
  /// span crossing into this cut is drawn from local 0 at its full length,
  /// so its mark can stand over frames the global row has free. A ＋ lit
  /// there would stack a second span under a mark the user is looking at.
  ({int startFrame, int length})? get transitionSpanCreationInCutOrNull {
    final plan = transitionSpanCreationOrNull;
    if (plan == null) {
      return null;
    }
    final local = plan.startFrame - _project.activeCutMediaStartFrame;
    return transitionShownInCutAt(local) ? null : plan;
  }

  /// Whether the cut's transition row SHOWS a mark on [localFrame] — the
  /// cell as the cut view draws it, which is what 「empty」 means to a
  /// double tap there.
  bool transitionShownInCutAt(int localFrame) =>
      transitionSpanStartShownInCutAt(localFrame) != null;

  /// The GLOBAL start of the span whose mark the cut's row shows on
  /// [localFrame], or null where it shows none — the one way back from the
  /// projection to the span it draws.
  ///
  /// 🚨transition-row-open-in-the-cut (유저 2026-09-25): 「편집은 동일하게
  /// 타임라인에서 다 할수있고, 원본 데이터는 글로벌에서 가지고있음. 일방적인
  /// 투영만 하되 편집은 가능하게」. Every edit the cut view makes of a mark
  /// — open it, delete it, drag its edges — is an edit of THIS span, on the
  /// global row, through the verb the storyboard presses. ⚠️Not
  /// `cutStart + localFrame`: a span crossing in from the cut before is
  /// drawn from this cut's frame 0 at its full length, so the frame under
  /// the hand need not be one of its own.
  int? transitionSpanStartShownInCutAt(int localFrame) {
    final projection = _openCutProjection;
    final shown = instructionSpanCovering(
      projection.display.instructions,
      localFrame,
    );
    return shown == null ? null : projection.origins[shown.key];
  }

  /// [transitionSpanStartShownInCutAt] for the verbs that EDIT — open, delete,
  /// drag an edge: null on an O.L's mark, which the cut draws but does not
  /// edit ([transitionEditableInCut], 유저 2026-09-26).
  ///
  /// ⚠️Not the question [transitionShownInCutAt] answers. A ＋ and a double
  /// tap ask whether a mark stands there at all — an O.L's does, so nothing
  /// is made under it — and those two keep asking that.
  int? transitionSpanStartEditableInCutAt(int localFrame) {
    final start = transitionSpanStartShownInCutAt(localFrame);
    final event = start == null
        ? null
        : _selection.activeTrack.transitionLayer.instructions[start];
    return event != null &&
            transitionEditableInCut(
              transitionSpanOf(MapEntry(start!, event)).mark,
            )
        ? start
        : null;
  }

  /// The GLOBAL frame of the cell the cut's row shows on [localFrame], in a
  /// span the cut may edit ([transitionSpanStartEditableInCutAt]) — the cell
  /// a marker there stands on, on the track's row (I-186) — or null.
  int? transitionCellEditableInCutAt(int localFrame) {
    final start = transitionSpanStartEditableInCutAt(localFrame);
    final shown = instructionSpanCovering(
      _openCutProjection.display.instructions,
      localFrame,
    );
    return start == null || shown == null
        ? null
        : start + localFrame - shown.key;
  }

  /// Starts a transition span on the GLOBAL axis, where and as long as
  /// [transitionSpanCreationOrNull] says.
  ///
  /// Dialog-free like its direction-row twin (UI-R25 #2): it takes the first
  /// transition term and the Edit Instance dialog changes it afterwards. The
  /// grips own the length from then on — and an O.L only DOES anything once
  /// it has been dragged across a cut boundary (a one-sided fade, D26, only
  /// inside its cut), which is the rule the geometry enforces rather than
  /// this verb.
  void createTransitionSpanAtPlayhead() =>
      _execute(_spanCreationCommand(transitionSpanCreationOrNull));

  /// The cut view's ＋ — [createTransitionSpanAtPlayhead] on
  /// [transitionSpanCreationInCutOrNull]'s plan.
  void createTransitionSpanInCut() =>
      _execute(transitionSpanCreationInCutCommand());

  /// The cut view's span as a command, for a caller that composes it into
  /// a larger step (a cut-local range fills every row it spans at once).
  UpdateTrackTransitionLayerCommand? transitionSpanCreationInCutCommand() =>
      _spanCreationCommand(transitionSpanCreationInCutOrNull);

  UpdateTrackTransitionLayerCommand? _spanCreationCommand(
    ({int startFrame, int length})? plan,
  ) {
    if (plan == null) {
      return null;
    }
    final track = _selection.activeTrack;
    final before = track.transitionLayer;
    final next = instructionMapWithEventAdded(
      before.instructions,
      startIndex: plan.startFrame,
      event: InstructionEvent(
        instructionId: transitionInstructionDefs.first.id,
        length: plan.length,
      ),
    );
    if (next == null) {
      return null;
    }
    return UpdateTrackTransitionLayerCommand(
      repository: _project.repository,
      trackId: track.id,
      before: before,
      after: before.copyWith(instructions: next),
      debugLabel: 'Add transition',
    );
  }

  void _execute(UpdateTrackTransitionLayerCommand? command) {
    if (command == null) {
      return;
    }
    _project.historyManager.execute(command);
    _transitionDisplayClone = null;
    _changes.notifyChanged();
  }

  /// Replaces the whole transition span map in one undo step — the writer
  /// behind the edge grips and the edit dialog.
  void updateTransitionInstructions(
    Map<int, InstructionEvent> instructions, {
    String description = 'Edit transition',
  }) => writeTransitionRow(
    _selection.activeTrack,
    instructions,
    description: description,
  );

  /// [updateTransitionInstructions] for whichever track owns the row.
  void writeTransitionRow(
    Track track,
    Map<int, InstructionEvent> instructions, {
    required String description,
  }) {
    final before = track.transitionLayer;
    _project.historyManager.execute(
      UpdateTrackTransitionLayerCommand(
        repository: _project.repository,
        trackId: track.id,
        before: before,
        after: before.copyWith(
          instructions: SplayTreeMap<int, InstructionEvent>.from(instructions),
        ),
        debugLabel: description,
      ),
    );
    _transitionDisplayClone = null;
    _changes.notifyChanged();
  }

  /// The vocabulary a transition dialog picks from — the same set object the
  /// picker already takes, holding only the 場面転換 terms. The vocabulary
  /// EDITOR is not offered from here: it commits the whole set, so editing a
  /// filtered copy would delete every camera-work term.
  CameraInstructionSet get transitionInstructionSet =>
      CameraInstructionSet(defs: transitionInstructionDefs);

  /// The transition span covering [globalFrame] on the active track, as
  /// (startIndex, event); null on an empty cell. Frames are GLOBAL — this
  /// row's axis is the track's.
  MapEntry<int, InstructionEvent>? transitionSpanAt(int globalFrame) =>
      instructionSpanCovering(
        _selection.activeTrack.transitionLayer.instructions,
        globalFrame,
      );

  /// Replaces the event of the span covering [globalFrame], keeping its start
  /// and length (the grips own those). No-op on an empty cell — creation is
  /// [createTransitionSpanAtPlayhead]'s job, so the dialog can never move a
  /// span by re-picking its term.
  void replaceTransitionEventAt(int globalFrame, InstructionEvent event) {
    final covering = transitionSpanAt(globalFrame);
    if (covering == null) {
      return;
    }
    final next = instructionMapWithEventReplaced(
      _selection.activeTrack.transitionLayer.instructions,
      spanStartIndex: covering.key,
      event: event,
    );
    if (next == null) {
      return;
    }
    updateTransitionInstructions(next, description: 'Edit transition');
  }

  /// Removes the transition span covering [globalFrame]; one undo step.
  void removeTransitionSpanAt(int globalFrame) {
    final covering = transitionSpanAt(globalFrame);
    if (covering == null) {
      return;
    }
    final next = instructionMapWithEventRemoved(
      _selection.activeTrack.transitionLayer.instructions,
      spanStartIndex: covering.key,
    );
    if (next == null) {
      return;
    }
    updateTransitionInstructions(next, description: 'Delete transition');
  }

  /// One track's transition spans on its own global axis. Falls back to no
  /// spans for a track id the project no longer holds.
  ///
  /// A hidden transition row contributes NOTHING (B5③ 2026-08-17: 「비지블
  /// = 해당 합성 반영/미반영」) — the composite plan's own visibility law,
  /// said of the one row whose contribution is fades instead of pixels.
  /// The row still draws its spans; only the composite stops fading — the
  /// film, the export and the editing canvas
  /// ([activeTrackCompositedSpans]). Asked as
  /// `rowVisible` (the hidden-folder law's one door, ratcheted by
  /// `hidden_folder_is_hidden_test`); the fixture lives in no folder, so
  /// the singleton stack it stands in is its own.
  ///
  /// Read once a track while the project stands ([IdentityMemo]): the
  /// row, its eye and the vocabulary its marks read are the project's.
  /// 🔬Read anew at every asking, the spans were 5.7% of the UI isolate's
  /// samples while the conte played the Surface's 1500-cut test file — the
  /// budget's walks ask every track at each of some 6,000 steps a lay
  /// (2026-12-04, card conte-view-playback-costs-three-times-the-cpu-on-a-
  /// 1500-cut-file).
  List<TransitionSpan> transitionSpansOfTrack(TrackId trackId) =>
      _spansOfTracks
          .resolve(
            identity: _project.repository.requireProject(),
            build: () => {},
          )
          .putIfAbsent(
            trackId,
            () => List.unmodifiable(
              compositedSpansOfTrack(_project.trackById(trackId)),
            ),
          );

  final _spansOfTracks = IdentityMemo<Map<TrackId, List<TransitionSpan>>>();

  /// [track]'s spans as the composite takes them ([transitionSpansOfTrack])
  /// — none for no track. A film that is not the one standing asks with
  /// its own track, its row's eye as that film has it: an export's, the
  /// file's (`VisibilitySolo.projectAsSaved`, a-solo-redraws-the-conte-
  /// panel-pictures-Q2 — the solo turns a track's transition row too).
  List<TransitionSpan> compositedSpansOfTrack(Track? track) {
    final transition = track?.transitionLayer;
    return transition == null ? const [] : _compositedSpansOf(transition);
  }

  /// [row]'s spans as the composite takes them: none with its eye shut.
  List<TransitionSpan> _compositedSpansOf(Layer row) =>
      <Layer>[row].rowVisible(row) ? _spansOfRow(row) : const [];

  List<TransitionSpan> _spansOfRow(Layer row) => [
    for (final entry in row.instructions.entries) transitionSpanOf(entry),
  ];

  /// One instruction event as a geometry span, WITH its term's mark — the
  /// project's one reading ([transitionSpanOfEvent], whose note says why the
  /// mark is load-bearing), in the project's vocabulary.
  TransitionSpan transitionSpanOf(MapEntry<int, InstructionEvent> entry) =>
      transitionSpanOfEvent(entry, _camera.cameraInstructionSet);
}

/// A transition row's walk onto a cut ([Transitions._projectOntoCut]): the
/// clone, the projected keys of the one-sided spans that cross the cut, and
/// where each projected mark came from.
typedef _CutWalk = ({Layer display, Set<int> crossing, Map<int, int> origins});

/// The transition row projected onto the open cut ([Transitions]): the
/// row it was projected from, the cut's place and length it was projected
/// onto, the clone, the projected keys of the one-sided spans that cross
/// the cut, and where each projected mark came from.
typedef _OpenCutProjection = ({
  Layer source,
  int cutStart,
  int duration,
  Layer display,
  Set<int> crossing,
  Map<int, int> origins,
});
