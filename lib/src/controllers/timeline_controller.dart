import 'dart:collection';
import 'dart:math' as math;

import '../core/mapped_or_same.dart';
import '../core/sparse_map.dart';
import '../models/attached_layer_resolve.dart'
    show
        attachedBaseOf,
        attachedRowAsShown,
        baseWithMirrorMarkersOf,
        isSyncedAttachedLayer;
import '../models/audio_clip.dart';
import '../models/block_marker.dart';
import '../models/block_run_lead_edge.dart';
import '../models/block_run_move.dart';
import '../models/cel_bank_lanes.dart';
import '../models/cut.dart';
import '../models/cut_id.dart';
import '../models/cut_position.dart';
import '../models/frame.dart';
import '../models/frame_id.dart';
import '../models/layer.dart';
import '../models/layer_id.dart';
import '../models/media_reference.dart';
import '../models/movie_cel.dart';
import '../models/row_block_markers.dart';
import '../models/ruler_marker.dart' show RulerMarkerColor;
import '../models/se_line_type.dart';
import '../models/storyboard_coverage.dart' show storyboardConteStart;
import '../models/timeline_coverage.dart';
import '../services/editing/cut_deletion_helpers.dart' show CutsLeaving;
import '../services/editing/cut_duplicate_helpers.dart' show duplicateFrameContent;
import '../models/timeline_exposure.dart';
import '../models/timeline_repeat.dart';
import '../models/track_transitions.dart';
import '../models/timeline_splice.dart';
import '../services/command.dart';
import '../services/commands/update_cut_durations_command.dart';
import '../services/commands/update_layer_timeline_command.dart';
import '../services/commands/update_project_trailing_frames_command.dart';
import '../services/history_manager.dart';
import '../services/project_lookup.dart'
    show
        celBankLanesOfRow,
        cutWritingRow,
        layerAnywhereOrNull,
        leavingWhatTheyOrphaned,
        stackWritingRow;
import '../services/project_repository.dart';

part 'timeline/timeline_marks.dart';
part 'timeline/timeline_exposure_edge.dart';
part 'timeline/timeline_blank_spans.dart';
part 'timeline/timeline_paste.dart';
part 'timeline/timeline_frame_names.dart';
part 'timeline/timeline_drawing_frames.dart';
part 'timeline/timeline_retime.dart';
part 'timeline/timeline_delete.dart';

/// A row that RIDES a spliced row and keeps no timeline of its own: the cels
/// it gains and the base links that name them (F-275 — a synced attach row's
/// mirrors of its base's new cels). See
/// [TimelineController.spliceRunsForLayers].
typedef SpliceRider = ({
  LayerId layerId,
  List<Frame> bornFrames,
  Map<FrameId, FrameId> bornBaseLinks,
});

/// One row of THE ONE SPLICE ([TimelineController.spliceRunsForLayers]):
/// [liftCount] cells lifted at [index] and [clip] put in their place, with
/// the cels and the sounds the paste mints ([bornFrames] · [bornSounds]).
typedef SpliceRun = ({
  LayerId layerId,
  int index,
  int liftCount,
  TimelineClipRow? clip,
  List<Frame> bornFrames,
  List<AudioClip> bornSounds,
});

/// Timeline queries and editing commands over the unified timeline model
/// (drawing blocks with explicit lengths + inbetween marks; emptiness is
/// the absence of coverage).
///
/// All coverage lookups go through `timeline_coverage.dart` (SplayTreeMap
/// navigation, O(log n)) so the controller, playback compositing and UI
/// mapping always agree.
class TimelineController {
  TimelineController({
    required ProjectRepository repository,
    required CutId? cutId,
    HistoryManager? historyManager,
    int initialFrameIndex = 0,
    int Function(LayerId layerId)? frameOffsetForLayer,
    List<Layer> Function()? trackSeLayers,
  }) : _repository = repository,
       _historyManager = historyManager,
       _cutId = cutId,
       _frameOffsetForLayer = frameOffsetForLayer,
       _trackSeLayers = trackSeLayers {
    selectFrameIndex(initialFrameIndex);
  }

  final ProjectRepository _repository;
  final HistoryManager? _historyManager;

  /// NULL = the session has no active cut (gap state, UI-R9 #3): queries
  /// resolve against no cut and mutations are unreachable (the UI stands
  /// down); [_requireLayer] still throws as the defensive backstop.
  final CutId? _cutId;

  /// Track-owned SE support: SE timelines live on the track's GLOBAL frame
  /// axis while this controller's playhead is cut-local. [_requireLayer]
  /// falls back to these GLOBAL layers, and every index-based mutation
  /// shifts by [_frameOffsetForLayer] (the active cut's global start for
  /// track-SE ids, 0 otherwise). Read-side `can*` gates keep taking the
  /// cut-local DISPLAY clones + local indexes — the same coverage answer.
  final int Function(LayerId layerId)? _frameOffsetForLayer;
  final List<Layer> Function()? _trackSeLayers;

  int _currentFrameIndex = 0;

  /// The frame an edit of [layerId] lands on: the playhead, on the row's
  /// own axis ([_frameOffsetForLayer]).
  int editFrameIndexFor(LayerId layerId) => _editFrameIndexFor(layerId);

  int _editFrameIndexFor(LayerId layerId) =>
      _currentFrameIndex + (_frameOffsetForLayer?.call(layerId) ?? 0);

  int get currentFrameIndex => _currentFrameIndex;

  void selectFrameIndex(int frameIndex) {
    if (frameIndex < 0) {
      throw ArgumentError.value(
        frameIndex,
        'frameIndex',
        'Timeline frame index cannot be negative.',
      );
    }

    _currentFrameIndex = frameIndex;
  }

  // --- Queries -------------------------------------------------------------

  /// The drawing block covering [frameIndex] (or the current frame).
  TimelineDrawingBlock? blockForLayerAt({
    required Layer layer,
    int? frameIndex,
  }) {
    final targetIndex = frameIndex ?? _currentFrameIndex;
    if (targetIndex < 0) {
      return null;
    }
    return coveringDrawingBlockAt(layer.timeline, targetIndex);
  }

  Frame? resolveFrameForLayer({required Layer layer, int? frameIndex}) {
    final frameId = blockForLayerAt(
      layer: layer,
      frameIndex: frameIndex,
    )?.frameId;
    if (frameId == null) {
      return null;
    }
    return _frameOrNull(layer: layer, frameId: frameId);
  }

  FrameId? resolveFrameIdForLayer({required Layer layer, int? frameIndex}) {
    return blockForLayerAt(layer: layer, frameIndex: frameIndex)?.frameId;
  }

  Frame? getSelectedFrameForLayer(Layer layer) {
    return resolveFrameForLayer(layer: layer);
  }

  FrameId? getSelectedFrameIdForLayer(Layer layer) {
    return getSelectedFrameForLayer(layer)?.id;
  }

  bool hasSelectedFrameForLayer(Layer layer) {
    return getSelectedFrameForLayer(layer) != null;
  }

  // ── the drawing frames: their own object ────────────────────────────
  //
  // A collaborator (controllers/timeline/timeline_drawing_frames.dart, a part of this
  // library). The controller keeps the public verbs as forwarders.
  late final _TimelineDrawingFrames _drawings = _TimelineDrawingFrames(this);

  bool hasDrawingAtCurrentFrame({required Layer layer}) =>
      _drawings.hasDrawingAtCurrentFrame(layer: layer);
  bool canCreateDrawingAt({required Layer layer, required int frameIndex}) =>
      _drawings.canCreateDrawingAt(layer: layer, frameIndex: frameIndex);
  void createDrawingFrameForLayer({
    required LayerId layerId,
    required FrameId frameId,
    int length = 1,
    String? name,
    String? seName,
  }) => _drawings.createDrawingFrameForLayer(
    layerId: layerId,
    frameId: frameId,
    length: length,
    name: name,
    seName: seName,
  );
  Command createDrawingFrameCommandForLayer({
    required LayerId layerId,
    required FrameId frameId,
    int length = 1,
    String? name,
    String? seName,
  }) => _drawings.createDrawingFrameCommandForLayer(
    layerId: layerId,
    frameId: frameId,
    length: length,
    name: name,
    seName: seName,
  );
  void createDrawingFramesForLayers(
    Map<
      LayerId,
      List<({int startIndex, int length, FrameId frameId, String? name})>
    >
    fillsByLayer, {
    String description = 'Create selected cells',
  }) => _drawings.createDrawingFramesForLayers(
    fillsByLayer,
    description: description,
  );
  List<Command> drawingFramesCommandsForLayers(
    Map<
      LayerId,
      List<({int startIndex, int length, FrameId frameId, String? name})>
    >
    fillsByLayer,
  ) => _drawings.drawingFramesCommandsForLayers(fillsByLayer);

  // ── the marks: their own object, in their own file ──────────────────
  //
  // A collaborator (controllers/timeline/timeline_marks.dart, a part of this
  // library). The controller keeps the public verbs as forwarders.
  late final _TimelineMarks _marks = _TimelineMarks(this);

  bool hasMarkAt({required Layer layer, required int frameIndex}) =>
      _marks.hasMarkAt(layer: layer, frameIndex: frameIndex);
  bool canToggleMarkAt({required Layer layer, required int frameIndex}) =>
      _marks.canToggleMarkAt(layer: layer, frameIndex: frameIndex);
  void toggleMarkForLayer({
    required LayerId layerId,
    required InbetweenMark mark,
  }) => _marks.toggleMarkForLayer(layerId: layerId, mark: mark);
  Map<LayerId, List<int>> markableFramesInBand({
    required Iterable<LayerId> layerIds,
    required int startIndex,
    required int endIndexExclusive,
  }) => _marks.markableFramesInBand(
    layerIds: layerIds,
    startIndex: startIndex,
    endIndexExclusive: endIndexExclusive,
  );
  bool bandFramesAreAllMarked(
    Map<LayerId, List<int>> framesByLayer,
    InbetweenMark mark,
  ) => _marks.bandFramesAreAllMarked(framesByLayer, mark);
  void setMarksForFrames(
    Map<LayerId, List<int>> framesByLayer, {
    required InbetweenMark? mark,
  }) => _marks.setMarksForFrames(framesByLayer, mark: mark);
  bool canHoldMarkerAt({required Layer layer, required int frameIndex}) =>
      _marks.canHoldMarkerAt(layer: _marks.shown(layer), frameIndex: frameIndex);
  BlockMarker? markerAt({required Layer layer, required int frameIndex}) =>
      _marks.markerAt(layer: _marks.shown(layer), frameIndex: frameIndex);
  bool canHoldMarkerOnRowAt(LayerId layerId, int frameIndex) => _marks
      .canHoldMarkerAt(layer: _marks._rowOf(layerId), frameIndex: frameIndex);
  void toggleMarkerForLayer({
    required LayerId layerId,
    required int frameIndex,
    required RulerMarkerColor color,
  }) => _marks.toggleMarkerForLayer(
    layerId: layerId,
    frameIndex: frameIndex,
    color: color,
  );
  BlockMarker? markerOnRowAt(LayerId layerId, int frameIndex) =>
      _marks.markerOnRowAt(layerId, frameIndex);
  void replaceMarkerOnRowAt(
    LayerId layerId,
    int frameIndex, {
    required BlockMarker? marker,
  }) => _marks.replaceMarkerOnRowAt(layerId, frameIndex, marker: marker);
  Map<LayerId, Layer>? rowsWithMarkerMoved({
    required RowCell from,
    required RowCell to,
  }) => _marks.rowsWithMarkerMoved(from: from, to: to);
  void moveMarker({required RowCell from, required RowCell to}) =>
      _marks.moveMarker(from: from, to: to);
  Map<LayerId, List<int>> markerFramesInBand({
    required Iterable<LayerId> layerIds,
    required int startIndex,
    required int endIndexExclusive,
  }) => _marks.markerFramesInBand(
    layerIds: layerIds,
    startIndex: startIndex,
    endIndexExclusive: endIndexExclusive,
  );
  bool bandFramesAllHoldMarker(
    Map<LayerId, List<int>> framesByLayer,
    RulerMarkerColor color,
  ) => _marks.bandFramesAllHoldMarker(framesByLayer, color);
  void setMarkersForFrames(
    Map<LayerId, List<int>> framesByLayer, {
    required RulerMarkerColor? color,
  }) => _marks.setMarkersForFrames(framesByLayer, color: color);

  int? exposureStartIndexForLayer({
    required Layer layer,
    required FrameId frameId,
  }) {
    for (final entry in layer.timeline.entries) {
      if (entry.value.isDrawing && entry.value.frameId == frameId) {
        return entry.key;
      }
    }
    return null;
  }

  int? effectiveDurationForLayerFrame({
    required Layer layer,
    required FrameId frameId,
  }) {
    final startIndex = exposureStartIndexForLayer(
      layer: layer,
      frameId: frameId,
    );
    if (startIndex == null) {
      return null;
    }
    return layer.timeline[startIndex]!.length;
  }

  int? effectiveDurationForLayerAt({required Layer layer, int? frameIndex}) {
    return blockForLayerAt(layer: layer, frameIndex: frameIndex)?.length;
  }

  int linkedUseCountForLayerFrame({
    required Layer layer,
    required FrameId frameId,
  }) {
    return layer.timeline.values
        .where((entry) => entry.isDrawing && entry.frameId == frameId)
        .length;
  }

  // --- Drawing creation ------------------------------------------------------

  // --- Cut exposure (the timesheet "X here" action) -------------------------

  /// Ends the covering block's hold just before [frameIndex] so the cell
  /// (and the rest of the old hold) becomes empty. Only meaningful on held
  /// cells — cutting at a block start would leave a zero-length block.
  bool canCutExposureAt({required Layer layer, required int frameIndex}) {
    if (frameIndex < 0) {
      return false;
    }
    final block = coveringDrawingBlockAt(layer.timeline, frameIndex);
    return block != null && frameIndex > block.startIndex;
  }

  void cutExposureForLayer({required LayerId layerId}) =>
      _editCoveringBlockAtEditFrame(
        layerId,
        canEdit: (layer, frameIndex) =>
            canCutExposureAt(layer: layer, frameIndex: frameIndex),
        edit: (entry, offset) => entry.copyWith(length: offset),
      );

  // --- Marks (block-owned inbetween dots) --------------------------------------

  // ── the blank spans: their own object ───────────────────────────────
  //
  // A collaborator (controllers/timeline/timeline_blank_spans.dart, a part of this
  // library). The controller keeps the public verbs as forwarders.
  late final _TimelineBlankSpans _blank = _TimelineBlankSpans(this);

  Map<LayerId, ({int start, int endExclusive})> blankableSpanInBand({
    required Iterable<LayerId> layerIds,
    required int startIndex,
    required int endExclusive,
  }) => _blank.blankableSpanInBand(
    layerIds: layerIds,
    startIndex: startIndex,
    endExclusive: endExclusive,
  );
  void blankSpansForLayers(
    Map<LayerId, ({int start, int endExclusive})> spansByLayer,
  ) => _blank.blankSpansForLayers(spansByLayer);

  // --- Cell deletion ----------------------------------------------------------

  // ── deleting: its own object, in its own file ───────────────────────
  //
  // A collaborator (controllers/timeline/timeline_delete.dart, a part of this
  // library). The controller keeps the public verbs as forwarders.
  late final _TimelineDelete _delete = _TimelineDelete(this);

  bool canDeleteCellAt({required Layer layer, required int frameIndex}) =>
      _delete.canDeleteCellAt(layer: layer, frameIndex: frameIndex);
  bool blockStandsOn(LayerId layerId, {required int at}) =>
      _delete.blockStandsOn(layerId, at: at);
  void deleteCellForLayer({required LayerId layerId}) =>
      _delete.deleteCellForLayer(layerId: layerId);
  void deleteBlocksForLayer({
    required LayerId layerId,
    required List<int> blockStartIndexes,
  }) => _delete.deleteBlocksForLayer(
    layerId: layerId,
    blockStartIndexes: blockStartIndexes,
  );
  void deleteBlocksForLayers(Map<LayerId, List<int>> blockStartsByLayer) =>
      _delete.deleteBlocksForLayers(blockStartsByLayer);

  /// [layerLeavingWhatItOrphaned] in this row's bank.
  Layer _leavingWhatItOrphaned(Layer before, Layer after) =>
      layerLeavingWhatItOrphaned(before, after, bank: bankLanesOf(before.id));

  // --- Bulk retime (UI-R17 #3/#7) --------------------------------------------

  // ── retiming: its own object, in its own file ───────────────────────
  //
  // A collaborator (controllers/timeline/timeline_retime.dart, a part of this
  // library). The controller keeps the public verbs as forwarders.
  late final _TimelineRetime _retime = _TimelineRetime(this);

  Layer? retimedLayerForBlocks({
    required Layer layer,
    required Map<int, int> newLengthByStart,
  }) => _retime.retimedLayerForBlocks(
    layer: layer,
    newLengthByStart: newLengthByStart,
  );

  /// A band's lead edge pulled forward at layer level: [reach] blocks in
  /// front of the one it is the edge of are packed (I-21).
  Layer? packedLayerForBlock({
    required Layer layer,
    required int blockStartIndex,
    required int pull,
    required int reach,
  }) => _edge.packedLayerForBlock(
    layer: layer,
    blockStartIndex: blockStartIndex,
    pull: pull,
    reach: reach,
  );

  /// A band's lead edge pulled back at layer level: its blocks on [layer]
  /// thinned out (I-179-Q1).
  Layer? thinnedLayerForBlocks({
    required Layer layer,
    required Iterable<int> blockStarts,
    required int pull,
  }) => _edge.thinnedLayerForBlocks(
    layer: layer,
    blockStarts: blockStarts,
    pull: pull,
  );
  void retimeBlocksForLayer({
    required LayerId layerId,
    required Map<int, int> newLengthByStart,
  }) => _retime.retimeBlocksForLayer(
    layerId: layerId,
    newLengthByStart: newLengthByStart,
  );
  void retimeBlocksForLayers(Map<LayerId, Map<int, int>> newLengthsByLayer) =>
      _retime.retimeBlocksForLayers(newLengthsByLayer);
  void spliceRunsForLayers({
    required List<SpliceRun> runs,
    required String description,
    List<SpliceRider> riders = const [],
  }) => _retime.spliceRunsForLayers(
    runs: runs,
    description: description,
    riders: riders,
  );
  List<({Layer before, Layer after})> splicedLayers({
    required List<SpliceRun> runs,
    List<SpliceRider> riders = const [],
  }) => _retime.splicedLayers(runs: runs, riders: riders);
  void commitLayerTimelineDragsWithCutDurations({
    required List<({Layer before, Layer after})> edits,
    required Map<CutId, int> beforeDurations,
    required Map<CutId, int> afterDurations,
    Map<CutId, int> beforeGaps = const {},
    Map<CutId, int> afterGaps = const {},
    CutsLeaving? leaving,
    required String description,
  }) => _retime.commitLayerTimelineDragsWithCutDurations(
    edits: edits,
    beforeDurations: beforeDurations,
    afterDurations: afterDurations,
    beforeGaps: beforeGaps,
    afterGaps: afterGaps,
    leaving: leaving,
    description: description,
  );

  /// Commits several layers' already-previewed drags as ONE undo step
  /// (the cross-layer bulk edge drag's release) — or a splice's rows
  /// ([splicedLayers]) under its own [description].
  void commitLayerTimelineDrags(
    List<({Layer before, Layer after})> edits, {
    String description = 'Adjust selected exposures',
  }) {
    final commands = <Command>[
      for (final edit in edits)
        if (edit.before != edit.after)
          _layerEditCommand(before: edit.before, after: edit.after),
    ];
    _executeCommands(commands, description: description);
  }

  /// THE one-step cross-layer edit (UI-R17 #8): [edit] turns each layer
  /// and its value in [byLayer] into the layer after the verb — or null
  /// when the verb changes nothing on that row — and every changed row
  /// composes into ONE undo step under [description]. Blank, delete,
  /// mark and retime are this with their own [edit]; nothing changed
  /// anywhere adds no step at all.
  void _editLayersAsOneStep<V>(
    Map<LayerId, V> byLayer, {
    required Layer? Function(Layer before, V value) edit,
    required String description,
  }) {
    final commands = <Command>[];
    for (final entry in byLayer.entries) {
      final before = _requireLayer(entry.key);
      final after = edit(before, entry.value);
      if (after != null) {
        commands.add(_layerEditCommand(before: before, after: after));
      }
    }
    _executeCommands(commands, description: description);
  }

  void _executeCommands(List<Command> commands, {required String description}) {
    final command = oneStepOf(description, commands);
    if (command != null) {
      _runCommand(command);
    }
  }

  /// THE dispatch: through the history when there is one (undoable), run
  /// directly when there is none. Every mutation ends here, whether it is
  /// one command, a folded batch, or a hand-composed step.
  void _runCommand(Command command) {
    final historyManager = _historyManager;
    if (historyManager == null) {
      command.execute();
    } else {
      historyManager.execute(command);
    }
  }

  // --- Linked paste ------------------------------------------------------------

  // ── copy and paste: their own object ────────────────────────────────
  //
  // A collaborator (controllers/timeline/timeline_paste.dart, a part of this
  // library). The controller keeps the public verbs as forwarders.
  late final _TimelinePaste _paste = _TimelinePaste(this);

  bool canPasteLinkedFrameAt({
    required Layer layer,
    required int frameIndex,
    required FrameId copiedFrameId,
  }) => _paste.canPasteLinkedFrameAt(
    layer: layer,
    frameIndex: frameIndex,
    copiedFrameId: copiedFrameId,
  );
  void pasteLinkedFrameForLayer({
    required LayerId layerId,
    required FrameId frameId,
  }) => _paste.pasteLinkedFrameForLayer(layerId: layerId, frameId: frameId);
  void pasteIndependentFrameForLayer({
    required LayerId layerId,
    required FrameId frameId,
    required FrameId newFrameId,
  }) => _paste.pasteIndependentFrameForLayer(
    layerId: layerId,
    frameId: frameId,
    newFrameId: newFrameId,
  );
  TimelineClipRow copyRunForLayer({
    required LayerId layerId,
    required int index,
    required int count,
  }) => _paste.copyRunForLayer(layerId: layerId, index: index, count: count);
  ({int index, int count}) runAtPlayheadForLayer(LayerId layerId) =>
      _paste.runAtPlayheadForLayer(layerId);
  ({int index, int count}) runAtForLayer(LayerId layerId, int index) =>
      _paste.runAtForLayer(layerId, index);

  // --- The one splice ----------------------------------------------------------

  // --- Frame rename / link -------------------------------------------------------

  // ── the frame names: their own object ───────────────────────────────
  //
  // A collaborator (controllers/timeline/timeline_frame_names.dart, a part of this
  // library). The controller keeps the public verbs as forwarders.
  late final _TimelineFrameNames _names = _TimelineFrameNames(this);

  bool canRenameFrameAt({required Layer layer, required int frameIndex}) =>
      _names.canRenameFrameAt(layer: layer, frameIndex: frameIndex);
  Map<FrameId, FrameId> nameConflicts(
    Layer layer,
    Map<FrameId, String?> names,
  ) => _names.nameConflicts(layer, names);
  void nameFramesForLayer({
    required LayerId layerId,
    Map<FrameId, String?> names = const {},
    Map<FrameId, FrameId> joins = const {},
  }) => _names.nameFramesForLayer(
    layerId: layerId,
    names: names,
    joins: joins,
  );
  void renameFrameForLayer({
    required LayerId layerId,
    required FrameId frameId,
    required String? name,
    bool allowDuplicateName = false,
    SeEntryFields? seEntry,
  }) => _names.renameFrameForLayer(
    layerId: layerId,
    frameId: frameId,
    name: name,
    allowDuplicateName: allowDuplicateName,
    seEntry: seEntry,
  );

  // --- Comma adjustment (TVPaint-style edge shift) ------------------------------

  // ── the exposure edge: its own object, in its own file ──────────────
  //
  // A collaborator (controllers/timeline/timeline_exposure_edge.dart, a part of this
  // library). The controller keeps the public verbs as forwarders.
  late final _TimelineExposureEdge _edge = _TimelineExposureEdge(this);

  bool canShiftExposureEdge({
    required Layer layer,
    required int blockStartIndex,
    required TimelineBlockEdge edge,
    required int delta,
  }) => _edge.canShiftExposureEdge(
    layer: layer,
    blockStartIndex: blockStartIndex,
    edge: edge,
    delta: delta,
  );
  Layer? shiftedLayerForEdge({
    required Layer layer,
    required int blockStartIndex,
    required TimelineBlockEdge edge,
    required int delta,
  }) => _edge.shiftedLayerForEdge(
    layer: layer,
    blockStartIndex: blockStartIndex,
    edge: edge,
    delta: delta,
  );
  void shiftExposureEdge({
    required LayerId layerId,
    required int blockStartIndex,
    required TimelineBlockEdge edge,
    required int delta,
  }) => _edge.shiftExposureEdge(
    layerId: layerId,
    blockStartIndex: blockStartIndex,
    edge: edge,
    delta: delta,
  );
  int clampExposureEdgeDelta({
    required Layer layer,
    required int blockStartIndex,
    required TimelineBlockEdge edge,
    required int delta,
  }) => _edge.clampExposureEdgeDelta(
    layer: layer,
    blockStartIndex: blockStartIndex,
    edge: edge,
    delta: delta,
  );

  /// Commits an already-applied drag as one undoable step: the repository
  /// currently holds [after]; the command's execute is idempotent.
  void commitLayerTimelineDrag({required Layer before, required Layer after}) {
    if (before == after) {
      return;
    }
    _applyLayerEdit(before: before, after: after);
  }

  // --- Shift internals -----------------------------------------------------------

  // --- Shared internals -------------------------------------------------------

  /// The OTHER lanes [layerId]'s cel bank is exposed through — what every
  /// cel-lifetime decision here asks beside the edited lane, and what a drag
  /// that carries cels off the row asks too (F-136, see [CelBankLanes]).
  /// For a track-owned row the bank is nobody else's.
  ///
  /// The decision comment on what counts as exposing a cel (never a ghost)
  /// moved with the predicate to [laneExposesFrame].
  CelBankLanes bankLanesOf(LayerId layerId) {
    final project = _repository.currentProject;
    return project == null
        ? CelBankLanes.unshared
        : celBankLanesOfRow(project, layerId, standing: _cutId);
  }

  /// [edits], the rows one step lays, each less what the step orphaned
  /// ([leavingWhatTheyOrphaned]).
  List<({Layer before, Layer after})> leavingTogether(
    List<({Layer before, Layer after})> edits,
  ) => leavingWhatTheyOrphaned(
    _repository.requireProject(),
    edits,
    standing: _cutId,
  );

  Frame _requireFrameInLayer({required Layer layer, required FrameId frameId}) {
    return layer.frameById(frameId) ??
        (throw StateError('Frame not found in layer ${layer.id}: $frameId'));
  }

  /// THE run-behavior normalize choke point (UI-R8/R9): every timeline
  /// edit builds through here, so the derived ghost entries re-arrange
  /// with whatever the edit did to their source run (live sync). Layers
  /// without behaviors/ghosts pass through untouched (identity).
  UpdateLayerTimelineCommand _layerEditCommand({
    required Layer before,
    required Layer after,
  }) {
    return UpdateLayerTimelineCommand(
      repository: _repository,
      before: before,
      after: rederiveRunBehaviors(
        after,
        drawnFrameCount: _drawnFrameCountFor(after.id),
      ),
    );
  }

  /// [layer] with [timeline] laid back in and its ghosts derived again from
  /// it, or null when that changes nothing — the closing step of every
  /// planner that edits the GHOST-FREE row (F-137: a ghost is derived, so it
  /// neither moves nor obstructs a plan, and the rederive puts it back).
  ///
  /// 🚨ONE closing step for three planners — the comma edge drag, a
  /// selection's lead edge and the comma buttons — which each wrote it out;
  /// the clone scan named two of them the round the third joined.
  Layer? _withGhostsRederived(
    Layer layer,
    SplayTreeMap<int, TimelineExposure> timeline,
  ) {
    final next = rederiveRunBehaviors(
      layer.copyWith(timeline: timeline),
      drawnFrameCount: _drawnFrameCountFor(layer.id),
    );
    return next == layer ? null : next;
  }

  void _applyLayerEdit({required Layer before, required Layer after}) =>
      _runCommand(_layerEditCommand(before: before, after: after));

  /// THE covering-block edit at the playhead: [canEdit] gates on the layer
  /// and its edit frame (the playhead shifted for a track-owned row), then
  /// the block covering that frame has its HEAD entry replaced by
  /// [edit] (the entry, and the frame's offset inside the block) — one
  /// undo step. The X (cut exposure) is this with its own gate and entry
  /// edit. ↩️The mark toggle was too, until a head's mark (I-185) made it
  /// an edit of the drawing as well: it is the band's law over one cell
  /// now (`_TimelineMarks.toggleMarkForLayer`).
  void _editCoveringBlockAtEditFrame(
    LayerId layerId, {
    required bool Function(Layer layer, int frameIndex) canEdit,
    required TimelineExposure Function(TimelineExposure entry, int offset)
    edit,
  }) {
    final before = _requireLayer(layerId);
    final frameIndex = _editFrameIndexFor(layerId);
    if (!canEdit(before, frameIndex)) {
      return;
    }

    final block = coveringDrawingBlockAt(before.timeline, frameIndex)!;
    final nextTimeline = SplayTreeMap<int, TimelineExposure>.from(
      before.timeline,
    );
    nextTimeline[block.startIndex] = edit(
      block.entry,
      frameIndex - block.startIndex,
    );
    _applyLayerEdit(
      before: before,
      after: before.copyWith(timeline: nextTimeline),
    );
  }

  Layer _requireLayer(LayerId layerId) {
    final cut = _findCutOrNull();
    if (cut?.layers.byId(layerId) case final layer?) {
      return layer;
    }

    // 🚨A TRACK-OWNED ROW IS NOT A CUT'S TENANT (유저 H11, 2026-08-22).
    //
    // > 「다시말하지만 각 행들은 **독립적인 글로벌행**이라 뭐든 가능해야함」
    //
    // Track-owned SE rows: mutations edit the GLOBAL layer (never the
    // cut-local display clone) — indexes shift via _editFrameIndexFor.
    //
    // ⛔This lookup used to demand the cut FIRST and throw without one, so
    // the fallback below was unreachable in a gap parking. Three separate
    // gates then had to say "a parked playhead has no cut to lens through"
    // — the same sentence three times, guarding one lookup. The row lives
    // on the TRACK, so the gap has no bearing on finding it: the shift it
    // asks for is `activeCutMediaStartFrame`, which is 0 with no cut,
    // which is exactly the identity a global row wants.
    if (_trackSeLayers?.call().byId(layerId) case final layer?) {
      return layer;
    }

    // A row of ANOTHER cut is found where it is, as the write finds it
    // (`ProjectRepository.updateLayer` — every cut, every track): a band on
    // a track's conte row holds each cut's own layer of it
    // (I-73-cross-cut-sweep, 유저 2026-12-01: 「다른컷간 블록 선택범위
    // 작동하게」). ↩️The lens's cut alone was asked, so a verb over the
    // band's other cuts threw.
    final project = _repository.currentProject;
    if (project != null) {
      if (layerAnywhereOrNull(project, layerId) case final layer?) {
        return layer;
      }
    }

    if (cut == null) {
      throw StateError('Cut not found: $_cutId');
    }
    throw StateError('Layer not found: $layerId');
  }

  /// The run-behavior fill boundary of [layerId]'s row: hold/repeat edges
  /// fill ghosts to the cut's DRAWN end — the conte 尺 plus its のりしろ
  /// (F-227). Zero (no cut) renders no end-side ghosts.
  ///
  /// The cut is the one the ROW is in ([cutWritingRow]) — the write's own
  /// reading, which settles each cut's rows against that cut
  /// (`ProjectRepository._normalizedCut`). A track-owned row is in none,
  /// and is counted against the open cut.
  ///
  /// ↩️Read off the open cut for every row until I-73 (2026-10-08). The
  /// storyboard's strip hands this controller rows of cuts the session is
  /// not in — a conte's panel, a block of a row riding it — and their drag
  /// previewed a hold to the wrong cut's end (🧪a block holding to the end
  /// of its 20-frame cut, dragged while the session stood in a 12-frame
  /// one, showed its ghost stop at 12 and jump to 20 on release).
  int _drawnFrameCountFor(LayerId layerId) {
    final project = _repository.currentProject;
    if (project == null) {
      return 0;
    }
    final cutId = cutWritingRow(project, layerId, standing: _cutId);
    return cutId == null ? 0 : cutDrawnFrameCount(project, cutId) ?? 0;
  }

  Cut? _findCutOrNull() {
    final project = _repository.currentProject;
    final cutId = _cutId;
    if (project == null || cutId == null) {
      return null;
    }
    return cutPositionOnCurrentTimeline(project, cutId)?.cut;
  }

  Frame? _frameOrNull({required Layer layer, required FrameId frameId}) {
    return layer.frameById(frameId);
  }
}
