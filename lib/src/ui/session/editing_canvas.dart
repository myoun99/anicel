import 'package:flutter/foundation.dart' show ValueNotifier;
import '../../models/bitmap_surface.dart';
import '../../models/bitmap_tile.dart';
import '../../models/brush_frame_key.dart';
import '../../models/frame_id.dart';
import '../../models/composite_tree.dart';
import '../../models/cut.dart';

import '../../models/fx_binding.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_folder.dart';
import '../../models/layer_id.dart';
import '../../models/transform_pose.dart';
import '../../services/cut_frame_composite_plan.dart';

import '../../services/se_name_tag_plan.dart' show ResolvedSeNameTag;
import '../brush/brush_editor_selection.dart';
import '../canvas/canvas_layer_stack_view.dart';
import '../timeline/timeline_drag_preview.dart'
    show TimelineDragPreview, cutShowingDragPreview, layersShowingDragPreview;
import '../track_effect_paint_policy.dart' show underTheCutsFx;
import 'active_cut_controllers.dart';
import 'editing_stack_map.dart';
import 'opacity_verbs.dart';
import 'session_roles.dart';
import 'track_fx_over_cuts.dart';
import 'track_se_display.dart';

/// THE EDITING CANVAS AT THE PLAYHEAD: what it draws, and which cel the
/// brush is allowed to touch inside it.
///
/// One subject, because one law answers both. [layerAcceptsBrushInput]
/// decides whether the active row stands in the tree as a live surface or
/// composites read-only as a cached image ([EditingStackMap]) — and the
/// SAME predicate decides whether [activeBrushEditorSelection] hands the
/// brush a target at all. Asking it in two objects is how the canvas would
/// come to draw a live row nothing could draw on.
///
/// [rasterizeLayerReferences] is the verb that CHANGES that answer: a media
/// reference has no editable cel until its derived content is baked into
/// ordinary ones.
///
/// A collaborator (round 8, G4-2): it takes the roles it needs plus its
/// siblings, and the session names it — a forwarder on the host would be a
/// second name for the same verb.
class EditingCanvas {
  EditingCanvas({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required TimelineAccess timeline,
    required ValueNotifier<TimelineDragPreview?> dragPreview,
    required ActiveCutControllers controllers,
    required OpacityVerbs opacityVerbs,
    required TrackSeDisplay trackSe,
    required TrackFxOverCuts trackFx,
    required TransformPose? Function(BrushFrameKey key) movieLaidAt,
    required Map<LayerId, List<CutFrameCompositeGhost>> Function(
      Cut cut,
      int frameIndex,
      TimelineDragPreview? dragPreview,
    )
    ghostsAt,
    required Iterable<BrushFrameKey> Function(Cut cut, int frameIndex)
    celsStackedAt,
    required FxBinding Function(Cut cut) bindingIn,
    required List<ResolvedSeNameTag> Function(
      Cut cut,
      int frameIndex,
      TimelineDragPreview? dragPreview,
      ({Set<LayerId> layerIds, double opacity})? opacityPreview,
    )
    nameTagsAt,
  }) : _ghostsAt = ghostsAt,
       _celsStackedAt = celsStackedAt,
       _bindingIn = bindingIn,
       _nameTagsAt = nameTagsAt,
       _trackFx = trackFx,
       _project = project,
       _selection = selection,
       _changes = changes,
       _timeline = timeline,
       _dragPreview = dragPreview,
       _controllers = controllers,
       _opacityVerbs = opacityVerbs,
       _trackSe = trackSe,
       _movieLaidAt = movieLaidAt;

  /// Where a movie cel's installed picture was laid
  /// (`MovieCelHydrator.laidAt`) — the stack moves it to where its row's
  /// reference fx stands now ([EditingStackMap]).
  final TransformPose? Function(BrushFrameKey key) _movieLaidAt;

  /// What runs the plugins a cut's chains run on this canvas
  /// (`EditorSessionManager.fxBindingIn`).
  final FxBinding Function(Cut cut) _bindingIn;

  /// The SE rows' name tags at a cut's frame, a drag in flight showing, and
  /// an opacity drag ([layersShowingOpacityPreview], F-605) —
  /// `SeEntries.seNameTagsForCutFrame`.
  final List<ResolvedSeNameTag> Function(
    Cut cut,
    int frameIndex,
    TimelineDragPreview? dragPreview,
    ({Set<LayerId> layerIds, double opacity})? opacityPreview,
  )
  _nameTagsAt;

  /// Each onion row's ghosts at a cut's frame (`OnionSkin.ghostsAt`).
  final Map<LayerId, List<CutFrameCompositeGhost>> Function(
    Cut cut,
    int frameIndex,
    TimelineDragPreview? dragPreview,
  )
  _ghostsAt;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final TimelineAccess _timeline;
  final ValueNotifier<TimelineDragPreview?> _dragPreview;
  final ActiveCutControllers _controllers;
  final OpacityVerbs _opacityVerbs;
  final TrackSeDisplay _trackSe;

  final TrackFxOverCuts _trackFx;

  /// The V row's fx over the open cut at the playhead, as this canvas lays
  /// them ([_stackAtThePlayhead]) — what a pick reads its picture through.
  List<ResolvedLayerEffect> get cutEffectsAtThePlayhead =>
      _trackFx.shownOverTheOpenCut(
        _controllers.timelineController.currentFrameIndex,
      );

  /// The cels the picture of a cut's frame is stacked of where a canvas
  /// stands on it, as its key read them (`FramePictures.celsStackedIn`).
  final Iterable<BrushFrameKey> Function(Cut cut, int frameIndex)
  _celsStackedAt;

  /// The tiles of the hot cels this canvas stands on ([celsAtThePlayhead]),
  /// where [hotOf] answers one (`BrushFrameStore.hotBakedSurfaceOrNull`):
  /// for a full pool to leave their slots (`TilesStoodOn`, which has why).
  Iterable<BitmapTile> hotTilesAtThePlayhead(
    BitmapSurface? Function(BrushFrameKey key) hotOf,
  ) sync* {
    for (final cel in celsAtThePlayhead()) {
      final hot = hotOf(cel);
      if (hot != null) {
        yield* hot.tiles.values;
      }
    }
  }

  /// The cels this canvas stands on: every one the picture it shows is
  /// stacked of, its onion's ghosts among them where they lie in place —
  /// what a stroke's next step, patched into that picture, is made of. They
  /// stay hot past the store's budget and through the parking behind
  /// (`BrushFrameStore.setCelsStoodOn`), and a full pool leaves them their
  /// slots ([hotTilesAtThePlayhead]).
  ///
  /// ↩️Till 2026-12-20 this walked the cut's rows for itself, each row's cel
  /// as the cut exposes it at the playhead, and named no ghost: a full pool
  /// took a ghost's slots under the pen, and the next step read its cel
  /// again (card
  /// a-stroke-stalls-a-tenth-of-a-second-at-the-lowest-allowance). And it
  /// named a hidden row's cel, which no step is made of and no pen comes
  /// down on ([activeRowStrokeRefusal]).
  Iterable<BrushFrameKey> celsAtThePlayhead() {
    final cut = _project.activeCutOrNull;
    return cut == null
        ? const []
        : _celsStackedAt(
            cut,
            _controllers.timelineController.currentFrameIndex,
          );
  }

  /// The editing canvas's composite TREE at the playhead — the same tree
  /// playback and export composite, with the ACTIVE layer standing in it
  /// as a [CanvasActiveLayerRow] instead of a cached image.
  ///
  /// That node is the whole point: the stack used to be two flat lists
  /// painted around the interactive view, so a folder's group buffer —
  /// one `saveLayer` — could never span the layer you were drawing on.
  /// Now one painter opens the buffer, draws the live surface inside it,
  /// and closes it.
  ///
  /// [activeLayerOpacity] is the active row's display opacity (0 while
  /// hidden; includes its animated Opacity); its pose rides separately
  /// through `layerCanvasPoseSample` into the interactive draw-through
  /// wrap, so it is repeated on the node for the merged painter.
  ({
    List<CompositeNode<CanvasStackRow>> nodes,
    double activeLayerOpacity,
    List<ResolvedLayerEffect> activeSourceEffects,
  })
  get stack => _stackAtThePlayhead(_selection.activeLayerId);

  /// [stack] with each onion row's ghosts directly under its drawing
  /// (`OnionSkinPlacement.inPlace`) — the one picture a canvas standing in
  /// place shows, and the one its pen's steps are patched into.
  ({
    List<CompositeNode<CanvasStackRow>> nodes,
    double activeLayerOpacity,
    List<ResolvedLayerEffect> activeSourceEffects,
  })
  get stackWithItsGhosts =>
      _stackAtThePlayhead(_selection.activeLayerId, ghostsInPlace: true);

  /// The onion ghosts a canvas standing on [cut]'s frame [frameIndex] lays
  /// over its picture (`OnionSkinPlacement.onTop`), each onion row's in
  /// stack order — drawn as the same ghosts are in place.
  List<CompositeNode<CanvasStackRow>> ghostsOverAt(Cut cut, int frameIndex) {
    final dragPreview = _dragPreview.value;
    return _mapOf(
      cut,
      stackCut: cut,
      frameIndex: frameIndex,
      dragPreview: dragPreview,
    ).mapTree(
      ghostsAlone(
        cut: cut,
        frameIndex: frameIndex,
        ghosts: _ghostsAt(cut, frameIndex, dragPreview).values.expand(
          (ghosts) => ghosts,
        ),
      ),
    );
  }

  /// [rows] — a tree of [stackCut]'s frame [frameIndex], [cut] as stored —
  /// as the stack draws them, no row live and no drag in flight: a frame a
  /// file lays its own way (`ExportFrameRenderer`: a layered file's row by
  /// itself, the onion's ghosts by themselves, the rows a cel's chain reads).
  List<CompositeNode<CanvasStackRow>> stackOfRows(
    Cut cut,
    int frameIndex,
    List<CompositeNode<CutFrameCompositeRow>> rows, {
    Cut? stackCut,
  }) => _mapOf(
    cut,
    stackCut: stackCut ?? cut,
    frameIndex: frameIndex,
  ).mapTree(rows);

  /// The one map of a tree of [cut]'s rows onto the stack ([EditingStackMap])
  /// — [stackCut] as it composites, [activeLayerId]'s row live, [dragPreview]
  /// the drag it shows.
  EditingStackMap _mapOf(
    Cut cut, {
    required Cut stackCut,
    required int frameIndex,
    LayerId? activeLayerId,
    TimelineDragPreview? dragPreview,
  }) => EditingStackMap(
    opacityVerbs: _opacityVerbs,
    project: _project,
    cut: cut,
    stackCut: stackCut,
    dragPreview: dragPreview,
    frameIndex: frameIndex,
    activeLayerId: activeLayerId,
    movieLaidAt: _movieLaidAt,
    binding: _bindingIn(cut),
  );

  /// [stack] as a RUN shows it: the same tree with no row standing live. A
  /// run draws on nothing, so the frame is the picture the warmer made of
  /// it ahead of the playhead (`FramePictures`), keyed by this tree — the
  /// picture the canvas shows of the frame standing still
  /// (one-picture-per-frame).
  ({
    List<CompositeNode<CanvasStackRow>> nodes,
    double activeLayerOpacity,
    List<ResolvedLayerEffect> activeSourceEffects,
  })
  get playingStack => _stackAtThePlayhead(null);

  /// [cut]'s frame [frameIndex] as a RUN shows it, wherever it is shown: the
  /// composite tree under the V row's fx with no row standing live — what
  /// the track stack draws for a cut it shows (the whole film, a gap's
  /// parking, an O.L's partner), and the tree the warmer makes a frame's
  /// picture of ahead of the playhead (`FramePictures.stackOf`); the
  /// canvas's own at the playhead is [playingStack], which also follows a
  /// drag in flight.
  ///
  /// ⚠️The track's SE rows join the open cut's frames only: their clones are
  /// the open cut's window ([TrackSeDisplay.trackSeWindow]), and another
  /// cut's would stand where they do not.
  ///
  /// [ghostsInPlace] asks it as a canvas standing in place shows it
  /// ([stackWithItsGhosts]) — what the warmer lays ahead of a scrub.
  List<CompositeNode<CanvasStackRow>> playedStackAt(
    Cut cut,
    int frameIndex, {
    bool ghostsInPlace = false,
  }) => [
        ..._underTheCutsFx(
          cut,
          frameIndex,
          stackAt(
            cut: cut,
            frameIndex: frameIndex,
            drawingLayerId: null,
            ghosts: ghostsInPlace ? _ghostsAt(cut, frameIndex, null) : null,
          ).nodes,
          _trackFx.writtenOver(cut.id, frameIndex),
        ),
        if (cut.id == _project.activeCutOrNull?.id)
          ..._trackSeDisplayNodes(
            cut,
            frameIndex: frameIndex,
            dragPreview: null,
            preview: null,
          ),
      ];


  /// [cut]'s SE rows' name tags at its frame [frameIndex] as its SHOT's own
  /// picture lays them (`FrameGhosts.nameTags`): each standing in the shot
  /// ([ResolvedSeNameTag.inItsShot]), outside the V row's fx as a film
  /// burns them in — following a drag in flight (F-195: a lane edit, its
  /// lines moved or stretched) and the opacity's where [cut] is the one
  /// open, as the stack at the playhead does.
  ///
  /// ⛔No row of the frame's own picture: what stands in the shot is laid
  /// over it where the shot is shown (🗣️F-651).
  List<CompositeNode<CanvasStackRow>> nameTagsInTheShotAt(
    Cut cut,
    int frameIndex,
  ) {
    final open = cut.id == _project.activeCutOrNull?.id;
    return nameTagRows([
      for (final tag in _nameTagsAt(
        cut,
        frameIndex,
        open ? _dragPreview.value : null,
        open ? _opacityVerbs.dragPreview.value : null,
      ))
        tag.inItsShot,
    ]);
  }

  ({
    List<CompositeNode<CanvasStackRow>> nodes,
    double activeLayerOpacity,
    List<ResolvedLayerEffect> activeSourceEffects,
  })
  _stackAtThePlayhead(LayerId? drawingLayerId, {bool ghostsInPlace = false}) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return (
        nodes: const <CompositeNode<CanvasStackRow>>[],
        activeLayerOpacity: 1.0,
        activeSourceEffects: const <ResolvedLayerEffect>[],
      );
    }

    final frameIndex = _controllers.timelineController.currentFrameIndex;
    final dragPreview = _dragPreview.value;
    final preview = _opacityVerbs.dragPreview.value;
    final stackCut = _asDragged(cut, dragPreview, preview);

    final drawn = stackAt(
      cut: cut,
      stackCut: stackCut,
      dragPreview: dragPreview,
      frameIndex: frameIndex,
      drawingLayerId: drawingLayerId,
      ghosts: ghostsInPlace ? _ghostsAt(cut, frameIndex, dragPreview) : null,
    );
    final nodes = <CompositeNode<CanvasStackRow>>[
      ..._underTheCutsFx(
        stackCut,
        frameIndex,
        drawn.nodes,
        cutEffectsAtThePlayhead,
      ),
      // Track-owned SE rows join as their cut-local display clones — they
      // composite read-only like before the ownership move (their
      // transform tracks are stripped, so the plain resolve path
      // suffices). They live outside the cut's stack, so they land at the
      // top level.
      ..._trackSeDisplayNodes(
        cut,
        frameIndex: frameIndex,
        dragPreview: dragPreview,
        preview: preview,
      ),
    ];
    return (
      nodes: List.unmodifiable(nodes),
      activeLayerOpacity: drawn.activeLayerOpacity,
      activeSourceEffects: drawn.activeSourceEffects,
    );
  }

  /// [cut] as the drags in flight show it, for the shared visit to walk: the
  /// picture follows the hand with no repo write per move.
  ///
  /// [dragPreview] — a block, a comma, several rows, a file pushing its
  /// neighbours, a lane value (F-195) — substitutes its rows in
  /// (canvas-follows-block-moves, 유저 2026-09-28 「따라가게」), and [opacity]
  /// the dragged rows' static opacity (R4 #4/#6, DISPLAY only).
  static Cut _asDragged(
    Cut cut,
    TimelineDragPreview? dragPreview,
    ({Set<LayerId> layerIds, double opacity})? opacity,
  ) {
    final shown = cutShowingDragPreview(cut, dragPreview);
    return opacity == null
        ? shown
        : shown.copyWith(
            layers: layersShowingOpacityPreview(shown.layers, opacity),
          );
  }

  /// [cut]'s composite tree at [frameIndex] with [drawingLayerId] standing
  /// in it as the live row — the editing canvas's at the playhead ([stack])
  /// and a conte picture's while its brush is on, one walk for both: the
  /// row a pen draws on is drawn where the composite puts it.
  ///
  /// [stackCut] is [cut] as it composites right now (the drag in flight, the
  /// canvas's opacity drag preview); [cut] is what the brush holds. The live
  /// row stands in the tree only when it takes brush input and shows the cel
  /// the brush holds; otherwise it composites like any other. [dragPreview]
  /// is the drag [stackCut] shows, if any ([EditingStackMap.dragPreview]);
  /// [ghosts], each onion row's where they lie in place.
  ({
    List<CompositeNode<CanvasStackRow>> nodes,
    double activeLayerOpacity,
    List<ResolvedLayerEffect> activeSourceEffects,
  })
  stackAt({
    required Cut cut,
    Cut? stackCut,
    TimelineDragPreview? dragPreview,
    required int frameIndex,
    required LayerId? drawingLayerId,
    Map<LayerId, List<CutFrameCompositeGhost>>? ghosts,
  }) {
    final shown = stackCut ?? cut;
    final walk = _mapOf(
      cut,
      stackCut: shown,
      frameIndex: frameIndex,
      activeLayerId: drawingLayerId,
      dragPreview: dragPreview,
    );
    final drawing = drawingLayerId == null
        ? null
        : shown.layers.byId(drawingLayerId);
    final live = drawing != null && layerAcceptsBrushInput(drawing)
        ? drawingLayerId
        : null;
    final nodes = walk.mapTree(
      ghosts == null
          ? treeDrawnOn(shown, frameIndex, liveLayerId: live)
          : resolveCutFrameCompositeTree(
              cut: shown,
              frameIndex: frameIndex,
              liveLayerId: live,
              ghostsOf: (row) => ghosts[row.id] ?? const [],
            ),
    );
    return (
      nodes: nodes,
      activeLayerOpacity: walk.activeLayerOpacity,
      activeSourceEffects: walk.activeSourceEffects,
    );
  }

  /// [cutNodes] under the V row's fx [chain], as every route that draws the
  /// cut lays it ([underTheCutsFx]).
  ///
  /// 🚨THE CANVAS WAS THE ONE ROUTE WITHOUT IT (playback-plays-the-screen-
  /// material, 10-09): playback, the parked track stack and both exports
  /// filtered the cut through the V row's chain, and the canvas you stand on
  /// showed it bare — so the same frame read two ways the moment a run
  /// began (유저 절대규칙 「보이는 중이랑 결과랑 절대로 다르면 안 되」).
  ///
  /// ⛔Here and not in [stackAt]: a conte picture's live stack walks that
  /// too, and its printed picture is the cut's composite, which carries no
  /// V row.
  ///
  /// Its plugins run as the cut's rows' do (🗣️I-132-Q34 a), reading [cut]'s
  /// rows at [frameIndex].
  List<CompositeNode<CanvasStackRow>> _underTheCutsFx(
    Cut cut,
    int frameIndex,
    List<CompositeNode<CanvasStackRow>> cutNodes,
    List<ResolvedLayerEffect> chain,
  ) => underTheCutsFx(
    cutNodes,
    _bindingIn(cut)(
      chain,
      cut: cut,
      frameIndex: frameIndex,
    ),
  );

  /// The track's SE rows as cut-local display clones, read-only — a dragged
  /// one as the drag in flight shows it.
  Iterable<CompositeNode<CanvasStackRow>> _trackSeDisplayNodes(
    Cut cut, {
    required int frameIndex,
    required TimelineDragPreview? dragPreview,
    required ({Set<LayerId> layerIds, double opacity})? preview,
  }) sync* {
    final shown = layersShowingDragPreview(
      _trackSe.trackSeDisplayLayers,
      dragPreview,
    );
    final rows = layersShowingOpacityPreview(shown, preview);
    for (final layer in rows) {
      if (!layer.isVisible || layer.opacity <= 0) {
        continue;
      }
      final opacity = resolveLayerEffectiveOpacityAt(
        layer: layer,
        frameIndex: frameIndex,
      );
      // The ANIMATED opacity reaching zero, which the flag above cannot
      // see (that one reads the row's static value). ⚠️Untested: it needs
      // a transform track whose opacity curve hits 0 while the row's own
      // stays above it (2026-09-05).
      if (opacity <= 0) {
        continue;
      }
      final frame = resolveExposedFrameAt(layer, frameIndex);
      if (frame == null) {
        continue;
      }
      yield* celAsItself(
        _project.brushFrameKeyForCut(cut, layer.id, PictureId.first(frame.id)),
        layers: frame.layers,
        opacity: opacity,
      );
    }
  }

  BrushEditorSelection? get activeBrushEditorSelection {
    // Ghost repeat instances resolve to their ANCHOR cel deliberately
    // (UI-R19b, user decision): drawing with the playhead on a ghost
    // edits the source cel — the light-table workflow. Delete alone
    // stays refused on ghosts.
    final selectedFrame = _selection.selectedFrame;
    final activeLayer = _selection.activeLayer;
    if (selectedFrame == null ||
        activeLayer == null ||
        activeRowStrokeRefusal != null) {
      return null;
    }
    final cutId = _timeline.editingSession.activeCutId;
    if (cutId == null) {
      return null; // Gap state: no cut, no brush target.
    }
    return BrushEditorSelection(
      projectId: _project.repository.requireProject().id,
      trackId: _selection.selectedTrackId,
      cutId: cutId,
      layerId: activeLayer.id,
      pictureId: _project.standingCelLayers.pictureIn(
        activeLayer.id,
        selectedFrame,
      ),
    );
  }

  /// WHY the active row takes no stroke — null when it takes one.
  ///
  /// 🗣️F-242 (유저 2026-09-29): 「그림 못그리는 이유 명확화. 지금 비지블off인
  /// 프레임에서 그리려해도 프레임이 존재안한다고 뜨는데 그런부분 원인 제대로
  /// 메시지 띄워주기」. The cursor notice chose its words from a second copy
  /// of these gates that knew two answers — 「not drawable」 and 「no
  /// frame」 — so a cel on a hidden row was reported MISSING. The gates are
  /// asked here once: [activeBrushEditorSelection] refuses on any answer, and
  /// the notice names the answer it got.
  StrokeRefusal? get activeRowStrokeRefusal {
    final activeLayer = _selection.activeLayer;
    // R6-④: SE/instruction cels are data rows — no editable brush target,
    // so the canvas never accepts strokes on them (the drawn stack still
    // composites them read-only).
    if (activeLayer == null || !activeLayer.kind.acceptsBrushInput) {
      return StrokeRefusal.notDrawable;
    }
    // R4 #1: a hidden layer takes no strokes either — you would be drawing
    // into something the canvas doesn't show. Flip the eye back on (or use
    // the solo mode) to draw.
    //
    // 🚨AND THE FOLDER'S EYE COUNTS (유저 2026-08-13: 「숨긴 폴더는 안에
    // 있는 레이어들도 숨김상태인거일거잖아. 그러면 브러시 막는거지」). The
    // reason R4 #1 gives — you would be drawing into something the canvas
    // doesn't show — is the SAME reason one folder up, and asking only the
    // row's own eye is how a stroke went on landing in a folder the user had
    // switched off. And the eyes inside the cel.
    if (!_project.layers.rowVisible(activeLayer) ||
        !_project.standingCelLayers.showsIn(
          activeLayer.id,
          _selection.selectedFrame,
        )) {
      return StrokeRefusal.hidden;
    }
    // A media-REFERENCE layer (§6-z23) shows a library asset: a stroke
    // rasterizes it first ([StrokeRefusal.rasterizesFirst]).
    if (!layerAcceptsBrushInput(activeLayer)) {
      return StrokeRefusal.rasterizesFirst;
    }
    return null;
  }

  /// Rasterizes every REFERENCE row among [layerIds] as ONE undo step —
  /// each whose move its own transform carries (`rasterizeReferenceRows`
  /// hands the rest to the bakes). Reference layers null
  /// [Layer.mediaReference] (the pixels are already the cels) and their
  /// asset stays in the pool (유저 2026-09-11: 「구워도 풀에 남음」).
  ///
  /// The reference header's RASTERIZE hands over the rows its press acts on
  /// (`RowSelection.rowsActedOnBy`: 「선택 안에서 누르면 선택 전체, 밖에서
  /// 누르면 그것만」), and one gesture undoes as one — through the history's
  /// `runAsOneStep`, as the row verbs do. A row that points at no file lands
  /// nothing, and the active row stays where it is.
  void rasterizeLayerReferences(Iterable<LayerId> layerIds) {
    final cutId = _timeline.editingSession.activeCutId;
    if (cutId == null) {
      return;
    }
    _project.historyManager.runAsOneStep('Rasterize layers', () {
      for (final layerId in layerIds) {
        _project.cutCommandCoordinator.rasterizeLayerReference(
          cutId: cutId,
          layerId: layerId,
        );
      }
    });
    _changes.refreshAfterCutCommand(
      preferredActiveLayerId: _selection.activeLayer?.id,
    );
    _changes.notifyChanged();
  }
}

/// Why a row takes no stroke ([EditingCanvas.activeRowStrokeRefusal]).
enum StrokeRefusal {
  /// The row cannot hold a drawing at all — its kind takes no brush input.
  notDrawable,

  /// The row can hold one, but its eye (or a folder's above it) is off — or
  /// the eye of the layer stood on in its cel, or the cel's.
  hidden,

  /// The row shows a library asset ([Layer.mediaReference]): a stroke on it
  /// rasterizes it — behind the wait window, as the reference header's
  /// press does — and draws nothing; the next one draws.
  ///
  /// 🗣️I-205 ④ (유저 2026-12-09 「참조레이어도 브러시같은거 사용시 자동
  /// 래스터라이즈? 클튜처럼」) and its Q2 (「애초에 펜 댈때 바로
  /// 안그려져도됨. 애초에 그런거 아니어도 전부 펜 대면 한번 대기창뜨도록」):
  /// every reference row the one way, a still that lands at once too.
  /// ↩️It was [notDrawable]'s: the press said the layer cannot be drawn on,
  /// and a rasterize waited for the header's button.
  rasterizesFirst,
}
