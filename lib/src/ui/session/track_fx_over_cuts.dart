import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/layer_effect.dart'
    show ResolvedLayerEffect, effectsAsTheyAct;
import '../../services/playback/still_stretches.dart' show stillStretchesOf;
import '../timeline/timeline_drag_preview.dart'
    show TimelineDragPreview, timelineDragPreviewTrackRowFor;
import '../track_effect_paint_policy.dart' show trackEffectsAt;
import 'effects_and_fx.dart';
import 'row_spans.dart';
import 'session_roles.dart';
import 'transitions.dart';

/// THE V ROW'S FX OVER THE CUTS OF ITS TRACK, as the canvas lays them: over
/// any cut as they are written, and over the open one as a drag in flight
/// shows them.
///
/// One subject, because a chain is only ever read somewhere: its keys stand
/// on the track's frames, so what a cut is under is the chain AND where the
/// cut lies, and a drag moves either.
class TrackFxOverCuts {
  TrackFxOverCuts({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ValueNotifier<TimelineDragPreview?> dragPreview,
    required EffectsAndFx effectsAndFx,
    required RowSpans rowSpans,
    required Transitions transitions,
  }) : _project = project,
       _selection = selection,
       _dragPreview = dragPreview,
       _effectsAndFx = effectsAndFx,
       _rowSpans = rowSpans,
       _transitions = transitions;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ValueNotifier<TimelineDragPreview?> _dragPreview;
  final EffectsAndFx _effectsAndFx;
  final RowSpans _rowSpans;
  final Transitions _transitions;

  /// The V row's fx over [cutId]'s finished picture at its own frame
  /// [frameIndex], bypassed by the row's fx switch — the one chain playback,
  /// the track stack and the file filter the cut through.
  List<ResolvedLayerEffect> writtenOver(CutId cutId, int frameIndex) =>
      trackEffectsAt(
        _effectsAndFx.trackEffectsForCut(cutId),
        _rowSpans.trackGlobalFrameOf(cutId, frameIndex),
        enabled: _effectsAndFx.isCutFxEnabled(cutId),
        track: _project.trackOwningCut(cutId)?.id,
      );

  /// The first frame of [cut] that plays as its [frameIndex] does, every
  /// frame between the two with it (`EditingCanvas.playedStackAt`, no
  /// ghosts in place): where the stretch its rows draw alike over starts
  /// ([stillStretchesOf]), under a chain that draws alike over the cut.
  ///
  /// The track's SE rows, which join the open cut's frames, move none of
  /// them: they take no pen, and a row of nothing drawn is no part of a
  /// picture (`FramePictures.keyOfStack`).
  int playedAlikeFrom(Cut cut, int frameIndex) =>
      !_effectsAndFx.isCutFxEnabled(cut.id) ||
          effectsAsTheyAct(
            _effectsAndFx.trackEffectsForCut(cut.id),
          ).every((effect) => effect.drawsAlike)
      ? stillStretchesOf(cut.layers).startAt(frameIndex)
      : frameIndex;

  /// The same over the open cut as it is shown: the chain with the keys and
  /// values under the hand, read where the drag lays the cut
  /// ([Transitions.activeCutPlaceShown]).
  ///
  /// F-195 (유저 2026-09-27 「fx든 다 편집이 실시간으로 화면에 보이도록」).
  /// ↩️The canvas read both as they were written, and changed at the release
  /// (2026-12-22).
  List<ResolvedLayerEffect> shownOverTheOpenCut(int frameIndex) {
    final cutId = _project.activeCutId;
    final place = _transitions.activeCutPlaceShown;
    if (cutId == null || place == null) {
      return const [];
    }
    final track = _selection.activeTrack;
    final row = timelineDragPreviewTrackRowFor(_dragPreview.value, track.id);
    return trackEffectsAt(
      row?.effects ?? track.effects,
      place.mediaStart + frameIndex,
      enabled: _effectsAndFx.isCutFxEnabled(cutId),
      track: track.id,
    );
  }
}
