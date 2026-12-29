import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../../services/project_lookup.dart'
    show projectLayersWithOwners, requireCut, requireLayerAnywhere;
import '../../models/block_row_swap.dart' show LandingPushesThem;
import '../../models/conte_group.dart' show contePanelsOf;
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/dialogue_reading.dart';
import '../../models/drawing_block_move.dart' show planDrawingRangeMove;
import '../../models/layer.dart' show Layer, layerPrintsSheetLines;
import '../../models/se_dialogue_spacing.dart';
import '../../models/se_line_type.dart';
import '../../models/timeline_coverage.dart'
    show coveringDrawingBlockAt, drawingBlocksOver;
import '../../models/track.dart';
import '../../models/track_frame_axis.dart';
import '../../models/track_transform_lane_carrier.dart' show trackWearing;
import '../../models/track_transitions.dart' show cutDrawnFrameCount;
import '../../services/camera_projection_matrix.dart' show shotPlacement;
import '../../services/layer_pose_matrix.dart'
    show LayerPlacement, placedCorners;
import '../../services/playback/still_stretches.dart' show stillStretchesOf;
import '../../services/se_name_tag_plan.dart';
import '../text/se_name_tag_paint.dart' show seNameTagBoxBounds;
import '../timeline/timeline_drag_preview.dart'
    show
        TimelineDragPreview,
        globalLayersShowingDragPreview,
        timelineDragPreviewTrackRowFor;
import 'active_cut_controllers.dart';
import 'session_roles.dart';
import 'camera.dart';
import 'frame_verbs.dart';
import 'opacity_verbs.dart' show layersShowingOpacityPreview;
import 'project_settings.dart';

/// Where a line of dialogue stands on its track's frames, and how long it
/// is.
typedef SeLineAt = ({int start, int length});

/// The SE ENTRIES AND NAME TAGS — creating and updating an SE entry, and
/// the name tags an SE row puts on the canvas at a frame — as their own
/// object.
///
/// ⛔The name tag SETTERS are gone (F-102, 2026-09-15). `setSeNameTagForLayer`
/// took a tag edited against the cut-local clone and converted its keys
/// through the cut window, which lost every key the clone had dropped — a
/// lane edit writes the tag through `LaneVerbs` now, on the row the project
/// holds. `setActiveSeNameTag` and `canEditActiveSeNameTag` had no caller
/// left in the app.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: nothing of its own; the rest
/// reads none of it. It names the roles it needs in its constructor.
class SeEntries {
  SeEntries({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required FrameIds frameIds,
    required ActiveCutControllers controllers,
    required Camera camera,
    required FrameVerbs frameVerbs,
    required ProjectSettings projectSettings,
    required void Function(void Function() edit) followTheBand,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _frameIds = frameIds,
       _controllers = controllers,
       _camera = camera,
       _frameVerbs = frameVerbs,
       _projectSettings = projectSettings,
       _followTheBand = followTheBand;

  final Camera _camera;
  final FrameVerbs _frameVerbs;

  /// Where each cut's own frames stand on its track
  /// ([ProjectSettings.projectAxis]) — the name tags' one question of it.
  final ProjectSettings _projectSettings;

  /// Runs an edit that can push the blocks a band holds with the band
  /// following them (`RangeSelections.followTheBandThrough`, F-619-Q1).
  final void Function(void Function() edit) _followTheBand;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final FrameIds _frameIds;
  final ActiveCutControllers _controllers;

  /// The ON-CANVAS name tags for a cut's local frame (R5b, §6-z15) — the
  /// one resolution every drawing surface asks (editing canvas, playback,
  /// the parked stack, export), so none of them can disagree. Works for
  /// ANY cut, not just the active one: it reads the owning track's global
  /// SE rows at the frame of the track the cut's own frame shows — and the V
  /// row's burn-in over them ([resolveBurnInAt]).
  ///
  /// [preview] is a drag in flight — an SE row's tag or pose scrubbed, its
  /// handle dragged (F-195), its lines moved or stretched
  /// (canvas-follows-block-moves) — which the EDITING canvas shows as it
  /// goes, and [opacityPreview] an opacity slider in flight (F-605). The
  /// routes that render a committed film pass neither.
  List<ResolvedSeNameTag> seNameTagsForCutFrame(
    Cut cut,
    int localFrameIndex, {
    TimelineDragPreview? preview,
    ({Set<LayerId> layerIds, double opacity})? opacityPreview,
  }) {
    final axis = _projectSettings.projectAxis();
    final on = _onItsTrack(cut, localFrameIndex, axis);
    if (on == null) {
      return const [];
    }
    final (:track, :shown) = on;
    final row = timelineDragPreviewTrackRowFor(preview, track.id);
    final worn = row == null ? track : trackWearing(track, row);
    // Most tracks hold no SE writing at all, and this runs per painted
    // frame per covered track.
    if (track.seLayers.isEmpty && !worn.burnsIn) {
      return const [];
    }
    final shot = shotForCutFrame(cut, localFrameIndex);
    return [
      ...resolveSeNameTagsAt(
        trackSeLayers: layersShowingOpacityPreview(
          globalLayersShowingDragPreview(track.seLayers, preview),
          opacityPreview,
        ),
        shown: (
          globalFrame: shown,
          rate: _projectSettings.projectFrameRate,
          cutId: cut.id,
        ),
        cameraFrame: _camera.cameraFrameSize,
        shot: shot,
      ),
      if (_burnInMomentOf(worn, cut, shown, axis) case final at?)
        ?resolveBurnInAt(
          worn,
          at,
          cameraFrame: _camera.cameraFrameSize,
          shot: shot,
        ),
    ];
  }

  /// The first frame of [cut] whose name tags stand in the shot as those of
  /// its [localFrameIndex] do, every frame between the two with it
  /// ([seNameTagsForCutFrame], [ResolvedSeNameTag.inItsShot]): where the
  /// stretch the track's SE rows draw alike over starts
  /// ([stillStretchesOf]) — the frame itself where a burn-in, which counts
  /// the frames, stands with them.
  int nameTagsAlikeFrom(Cut cut, int localFrameIndex) {
    final axis = _projectSettings.projectAxis();
    final on = _onItsTrack(cut, localFrameIndex, axis);
    if (on == null || on.track.burnsIn) {
      return localFrameIndex;
    }
    final (:track, :shown) = on;
    final stood = shown - stillStretchesOf(track.seLayers).startAt(shown);
    final from = math.max(0, localFrameIndex - stood);
    // Told by the track's frames, so only where the cut shows them one by
    // one: a runway holds the cut's last.
    return _trackFrameShownBy(cut, from, axis) ==
            shown - (localFrameIndex - from)
        ? from
        : localFrameIndex;
  }

  /// Where [cut]'s burn-in stands in its shot, where the camera carries it:
  /// the corners of its box, in shares of the camera's frame. None while
  /// its row burns none in.
  ///
  /// As it stands on the cut's first frame: its words change with every
  /// frame and are as long.
  List<Offset> burnInOnTheShotOf(Cut cut) {
    final axis = _projectSettings.projectAxis();
    final on = _onItsTrack(cut, 0, axis);
    if (on == null) {
      return const [];
    }
    final (:track, :shown) = on;
    final frame = _camera.cameraFrameSize;
    return [
      if (_burnInMomentOf(track, cut, shown, axis) case final at?)
        if (resolveBurnInAt(
              track,
              at,
              cameraFrame: frame,
              shot: const LayerPlacement.identity(),
            )
            case final tag?)
          for (final corner in placedCorners(
            tag.placement,
            seNameTagBoxBounds(tag, canvasSize: frame),
          ))
            Offset(corner.x / frame.width, corner.y / frame.height),
    ];
  }

  /// The track [cut] stands on and the frame of it that the cut's own frame
  /// [localFrameIndex] shows, or null where it stands on none.
  ({Track track, int shown})? _onItsTrack(
    Cut cut,
    int localFrameIndex,
    TrackFrameAxis axis,
  ) {
    final shown = _trackFrameShownBy(cut, localFrameIndex, axis);
    final trackId = axis.entryFor(cut.id)?.trackId;
    final track = trackId == null ? null : _project.trackById(trackId);
    return shown == null || track == null
        ? null
        : (track: track, shown: shown);
  }

  /// The frame of its track [cut]'s own frame [localFrameIndex] shows, or
  /// null where the cut stands on none.
  int? _trackFrameShownBy(Cut cut, int localFrameIndex, TrackFrameAxis axis) {
    // A frame the film PLAYS — the cut's place and the のりしろ an O.L asks
    // before and after it — shows what is heard then: in a margin, the
    // other cut's speaker (I-73-ol-index-space-Q1, 유저 2026-10-09: 「그 칸이
    // 재생되는 시각의 것」), so an O.L played through carries one tag on.
    // The runway past that is a CLIPPED VIEW of the cut (UI-R9 #4): a
    // playhead there must never address the NEIGHBOUR cut's SE window and
    // put the next speaker over this picture, so it is held to the cut
    // ([TrackFrameAxis.clampedToCutGlobalOf]), as before.
    //
    // ↩️The margins were held to the cut too — the storyboard's playhead
    // clamp, which they shared — until Q1.
    //
    // ↩️The cut's frame was added to the cut's PLACE on the track. A cut
    // an O.L arrives into counts its own frames from its のりしろ before
    // that, so every tag in it stood that margin early — on the editing
    // canvas, in playback and in an export alike (I-73-ol-index-space,
    // 🧪2026-10-09: with a 12-frame O.L the speaker of the track's frame
    // 30 showed on the cut's frame 6, which plays at 24, and was gone by
    // the frame that plays at 30).
    final drawn = cutDrawnFrameCount(
      _project.repository.requireProject(),
      cut.id,
    );
    final plays =
        drawn != null && localFrameIndex >= 0 && localFrameIndex < drawn;
    return plays
        ? axis.globalOf(cut.id, localFrameIndex)
        : axis.clampedToCutGlobalOf(cut.id, localFrameIndex);
  }

  /// When [track]'s burn-in is read at its frame [shown], for the picture of
  /// [cut] there: the cut it says is the one whose place holds that frame —
  /// in the のりしろ of an O.L the other's, as the speaker heard there is
  /// (I-73-ol-index-space-Q1), so the two pictures an O.L lays over each
  /// other say one place.
  BurnInMoment? _burnInMomentOf(
    Track track,
    Cut cut,
    int shown,
    TrackFrameAxis axis,
  ) {
    for (final said in [cut, ...track.cuts]) {
      final entry = axis.entryFor(said.id);
      if (entry != null &&
          entry.startFrame <= shown &&
          shown < entry.endFrame) {
        return (
          cut: said,
          intoCut: shown - entry.startFrame,
          intoFilm: shown,
          framesPerSecond: _projectSettings.projectFrameRate.countingBase,
        );
      }
    }
    return null;
  }

  /// Where [cut]'s SHOT lies on its canvas at its frame [localFrameIndex] —
  /// the space its SE rows' name tags stand in ([ResolvedSeNameTag.shot]),
  /// through the camera that frame is shown through
  /// ([Camera.cameraPoseShowingCut]). The canvas's handle on a tag stands
  /// in it too.
  LayerPlacement shotForCutFrame(Cut cut, int localFrameIndex) =>
      shotPlacement(
        _camera.cameraPoseShowingCut(cut, localFrameIndex),
        _camera.cameraFrameSize,
      );

  /// SE rows: the selected entry's speaker/effect name (the accent box).
  String? get selectedFrameSeName => _selection.selectedFrame?.seName;

  /// The selected entry's delivery in each cut (I-20, F-386) — what the SE
  /// dialog opens on.
  SeLineTypes get selectedFrameSeTypes =>
      _selection.selectedFrame?.seTypes ?? SeLineTypes.allOn;

  /// Where the selected entry's glyphs stand (F-496) — what the SE dialog
  /// opens on.
  SeDialogueSpacing get selectedFrameSeSpacing =>
      _selection.selectedFrame?.seSpacing ?? SeDialogueSpacing.standard;

  /// The reading a hand wrote for the selected entry's dialogue (I-217-Q2)
  /// — null where none did.
  SeReading? get selectedFrameSeReading => _selection.selectedFrame?.seReading;

  /// The cuts the block of the SE row [layerId] over its track's frame
  /// [globalFrame] plays in, in the track's order — the cuts the SE dialog
  /// sets the line's delivery for (F-386) — and the one whose place holds
  /// that frame. No cuts when no block covers the frame, and for a block
  /// that lies between cuts.
  ({List<Cut> cuts, CutId? atFrame}) seLineCutsAt(
    LayerId layerId,
    int globalFrame,
  ) {
    final row = _owned(layerId);
    final block = row == null
        ? null
        : coveringDrawingBlockAt(row.layer.timeline, globalFrame);
    if (row == null || block == null) {
      return (cuts: const [], atFrame: null);
    }
    return (
      cuts: _cutsUnder(row.track, block.startIndex, block.endIndexExclusive),
      atFrame: _cutsUnder(
        row.track,
        globalFrame,
        globalFrame + 1,
      ).firstOrNull?.id,
    );
  }

  /// The cuts a line of the SE row [layerId] would play in, there [at].
  List<Cut> seLineCutsUnder(LayerId layerId, SeLineAt at) =>
      switch (_trackOf(layerId)) {
        final track? => _cutsUnder(track, at.start, at.start + at.length),
        null => const [],
      };

  List<Cut> _cutsUnder(Track track, int start, int endExclusive) {
    final project = _project.repository.requireProject();
    return [
      for (final cutId in _projectSettings
          .axisForTrack(track.id)
          .cutsIn(start, endExclusive))
        requireCut(project, cutId),
    ];
  }

  /// Where the conte panel that plays at frame [frame] of the track of the
  /// SE row [layerId] starts on it — what a line's start is counted from
  /// where its window gives it: a cut with no conte is one panel
  /// ([contePanelsOf]), and where no cut plays it is the track's start.
  int panelStartOf(LayerId layerId, int frame) {
    final track = _trackOf(layerId);
    final entry = track == null
        ? null
        : _projectSettings
              .axisForTrack(track.id)
              .entries
              .where((entry) => entry.lays(frame))
              .firstOrNull;
    if (entry == null) {
      return 0;
    }
    final intoCut = frame - entry.startFrame;
    final panel = contePanelsOf(
      entry.cut,
    ).where((panel) => panel.covers(intoCut)).firstOrNull;
    return entry.startFrame + (panel?.startIndex ?? 0);
  }

  /// The line a press on the conte paper opens where a panel of [track] —
  /// its frames from [start] to [end] — writes none: a block of a row that
  /// prints on the paper with nothing to read in it there, or, with none,
  /// the room for a new one, from the panel's start as far as the panel or
  /// the next line goes. ⚖️Mine: on the first such row; null where the track
  /// has none.
  ({LayerId row, SeLineAt at, bool there})? seLineSeatIn(
    Track track, {
    required int start,
    required int end,
  }) {
    final rows = track.seLayers.where(layerPrintsSheetLines);
    for (final row in rows) {
      final block = drawingBlocksOver(
        row.timeline,
        start: start,
        endExclusive: end,
      ).firstOrNull;
      if (block != null) {
        return (
          row: row.id,
          at: (start: block.startIndex, length: block.length),
          there: true,
        );
      }
    }
    final first = rows.firstOrNull;
    return first == null
        ? null
        : (
            row: first.id,
            at: (start: start, length: end - start),
            there: false,
          );
  }

  /// Makes a line on the SE row [layerId], there [at] on its track's frames,
  /// and answers its cel — null where the room is taken.
  FrameId? createSeLine(LayerId layerId, SeLineAt at) {
    final cel = _frameIds.mintFrameId(layerId);
    // ⚠️The fills funnel puts the row's axis offset on what it is handed, as
    // `TrackSeDisplay.createTrackSeEntriesForRange` says: taken off here, or
    // the line lands double-shifted.
    final commands = _controllers.timelineController
        .drawingFramesCommandsForLayers({
          layerId: [
            (
              startIndex: at.start - _project.rowAxisOffset(layerId),
              length: at.length,
              frameId: cel,
              name: '',
            ),
          ],
        });
    if (commands.isEmpty) {
      return null;
    }
    _project.historyManager.executeAsOneStep('Create SE entry', commands);
    _changes.notifyChanged();
    return cel;
  }

  /// Stands the line there [at] on the SE row [layerId] — in the track's
  /// frames — at [start], [length] long: slid along its row as a hand
  /// slides it ([planDrawingRangeMove]) and timed as its comma is. One
  /// undo, and none where it stands so already.
  void placeSeLine(
    LayerId layerId,
    SeLineAt at, {
    required int start,
    required int length,
  }) {
    final before = _owned(layerId)?.layer;
    if (before == null) {
      return;
    }
    final controller = _controllers.timelineController;
    Layer timed(Layer row, int at) =>
        controller.retimedLayerForBlocks(
          layer: row,
          newLengthByStart: {at: length},
        ) ??
        row;
    // The shorter of its two lengths is the one it slides at, so the lines
    // beside it stop it no sooner than they have to.
    final shorter = length < at.length;
    final slid = _slidTo(
      shorter ? timed(before, at.start) : before,
      from: at.start,
      length: math.min(length, at.length),
      to: start,
    );
    final after = shorter ? slid.row : timed(slid.row, slid.start);
    if (after == before) {
      return;
    }
    _followTheBand(
      () => controller.commitLayerTimelineDrags([
        (before: before, after: after),
      ], description: 'Time SE line'),
    );
    _changes.notifyChanged();
  }

  /// [row] with the block [length] long at [from] slid to [to], as far as
  /// the lines beside it let it go — and where that is.
  ({Layer row, int start}) _slidTo(
    Layer row, {
    required int from,
    required int length,
    required int to,
  }) {
    final plan = planDrawingRangeMove(
      source: row,
      target: row,
      rangeStartIndex: from,
      rangeEndIndexExclusive: from + length,
      frameDelta: to - from,
      sourceBank: _controllers.timelineController.bankLanesOf(row.id),
      // Along its own row it lands on nothing.
      landing: const LandingPushesThem(),
    );
    return plan == null
        ? (row: row, start: from)
        : (row: plan.sourceAfter, start: plan.destinationStartIndex);
  }

  ({Track track, Layer layer})? _owned(LayerId layerId) =>
      projectLayersWithOwners(_project.repository.requireProject())
          .where((owned) => owned.layer.id == layerId)
          .map((owned) => (track: owned.track, layer: owned.layer))
          .firstOrNull;

  Track? _trackOf(LayerId layerId) => _owned(layerId)?.track;

  /// Creates an SE entry at the current cell carrying [name] (the sheet's
  /// dialogue text) and the optional [seName] (speaker/effect, the accent
  /// box) in ONE undo step. The entry takes [lengthFrames] (the dialog's
  /// length input); null falls back to filling to the cut end (legacy).
  ///
  /// The cut end no longer clamps the length (SE globalization): a sound
  /// may run past it — the `~` crossing mark says so — and the NEXT
  /// entry bounds the length in the controller, on the global axis, so
  /// the neighbouring cuts' sounds count as walls too.
  void createSeEntryAtCurrentFrame({
    required String name,
    String? seName,
    int? lengthFrames,
  }) {
    final layer = _selection.activeLayer;
    if (layer == null ||
        layer.kind != LayerKind.se ||
        !_frameVerbs.canCreateDrawingAtCurrentFrame) {
      return;
    }

    final remaining =
        _project.requireActiveCut.duration -
        _controllers.timelineController.currentFrameIndex;
    final toCutEnd = remaining < 1 ? 1 : remaining;
    final requested = lengthFrames ?? toCutEnd;
    // At an entry's head the new one pushes it and the ones glued after it.
    _followTheBand(
      () => _controllers.timelineController.createDrawingFrameForLayer(
        layerId: layer.id,
        frameId: _frameIds.mintFrameId(layer.id),
        length: requested < 1 ? 1 : requested,
        name: name,
        seName: seName,
      ),
    );
    _changes.notifyChanged();
  }

  /// SE rows: updates the selected entry's dialogue (Frame.name) and its
  /// own fields — speaker name, delivery in each cut, glyph spacing (I-20,
  /// F-386, F-496) — in ONE undo step. Duplicates are allowed — the same
  /// dialogue can legitimately repeat on a sheet.
  void updateSelectedSeEntry({
    required String dialogue,
    required SeEntryFields fields,
  }) {
    final layer = _selection.activeLayer;
    final frame = _selection.selectedFrame;
    if (layer == null ||
        frame == null ||
        !_frameVerbs.canRenameFrameAtCurrentFrame) {
      return;
    }
    updateSeEntryForLayer(
      layer.id,
      frame.id,
      dialogue: dialogue,
      fields: fields,
    );
  }

  /// The same edit addressed by ROW + ENTRY instead of by standing (B6
  /// 2026-08-17): the storyboard's SE editor commits here, because that
  /// rail's standing row never moves the drawing target (유저 2026-07-27)
  /// and so [_selection.activeLayer]/[_selection.selectedFrame] cannot carry its answer. The
  /// timeline's [updateSelectedSeEntry] funnels into this too — one commit
  /// body, two addressings.
  void updateSeEntryForLayer(
    LayerId layerId,
    FrameId frameId, {
    required String dialogue,
    required SeEntryFields fields,
  }) {
    final layer = requireLayerAnywhere(
      _project.repository.requireProject(),
      layerId,
    );
    if (layer.kind != LayerKind.se) {
      return;
    }
    _controllers.timelineController.renameFrameForLayer(
      layerId: layerId,
      frameId: frameId,
      name: dialogue,
      allowDuplicateName: true,
      seEntry: fields,
    );
    _changes.notifyChanged();
  }
}
