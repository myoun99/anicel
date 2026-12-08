import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/timeline_empty_gaps.dart' show emptyGapsBetween;
import '../../models/attached_layer_resolve.dart';
import '../../models/camera_instruction.dart';
import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../services/audio/audio_peaks_extractor.dart';
import '../audio/sound_cannot_play.dart';
import '../panel_picture_paint.dart' show panelBandHeight;
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/project_frame_rate.dart';
import '../../models/timeline_row_address.dart';
import '../../models/transition_geometry.dart'
    show transitionEditableInCut, transitionMarkOf;
import '../effective_device_pixel_ratio.dart';
import '../input/shift_press.dart' show standDownForTheRange;
import '../media/media_asset_drop_target.dart';
import '../widgets/named.dart';
import 'axis_turn.dart' show partAlong;
import 'berth_row.dart';
import 'layer_label_controls.dart' show layerMarkColor;
import 'memo_token.dart';
import 'rail_eyes.dart';
import 'still_row.dart';
import 'timeline_cel_content_source.dart';
import 'timeline_cell_editor_policy.dart';
import 'timeline_cell_exposure_state.dart';
import 'timeline_exposure_comma_drag_policy.dart';
import 'timeline_frame_geometry.dart';
import 'timeline_frame_window.dart' show TimelineNextPage;
import 'timeline_frame_range_gesture.dart';
import 'timeline_beat_lines.dart' show TimelineGridLaw, timelineRowPaperExtent;
import 'timeline_frame_span_layout.dart';
import 'property_lane_model.dart' show PropertyLaneRow;
import 'row_picture.dart' show RowPictures;
import 'timeline_block_markers.dart';
import 'block_hover_region.dart';
import 'timeline_cell_style.dart' show timelineBlockNameFontSize;
import 'timeline_row_block_pictures.dart';
import 'timeline_lane_rows.dart' show timelineUnionKeyMarkerSpans;
import 'timeline_row_cells_painter.dart';
import 'timeline_row_edit_chrome.dart';
import 'timeline_block_look.dart' show TimelineBlockRow;
import 'timeline_row_run_labels_painter.dart';
import 'timeline_run_end_handles.dart';
import 'timeline_instruction_row_visual.dart';
import 'timeline_se_row_visual.dart';
import 'timeline_silhouette_painter.dart';

/// One layer's row of frame cells. CURSOR-INDEPENDENT by design: nothing
/// here reads the playhead — the standing cell and the playhead live on the
/// grid's TimelineCursorLayer, so a frame tick never rebuilds this row
/// (playback-performance architecture).
class TimelineFrameCellsRow extends StatelessWidget {
  const TimelineFrameCellsRow({
    super.key,
    this.axis = Axis.horizontal,
    this.keyPrefix = 'timeline',
    required this.layer,
    required this.drawnFrameCount,
    required this.geometry,
    this.windowIsStill = false,
    required this.crossAxisExtent,
    required this.exposureStateForLayer,
    this.celForLayer,
    this.celContent,
    this.coverageIdentity,
    required this.onSelectLayer,
    required this.onSelectFrame,
    this.onSettledPress,
    this.onActivateCell,
    this.instructionDefById,
    this.instructionCrossingTooltip,
    this.audioPeaksFor,
    this.soundCannotPlay,
    this.projectFrameRate = ProjectFrameRate.fps24,
    this.onDropMediaAssetOnLayer,
    this.acceptsMediaAssetOnLayer,
    this.onHoverMediaAssetOnLayer,
    this.onLeaveMediaAssetOnLayer,
    this.seClipMarkerTooltip,
    this.showSeconds = false,
    this.onDropMediaAssetOnSeBlock,
    this.commaDrag,
    this.rangeGesture,
    this.runEdit,
    this.spillInLeadFrames,
    this.cutId,
    this.windowBucket,
    this.nextPage,
    this.stepsUntilShown,
    this.substrateGeneration = '',
    this.unionLaneFor,
    this.pictures,
  });

  /// The pictures a BIG row's frame blocks show
  /// ([TimelineRowBlockPicturesPainter], I-187 걸음 3) — null on a row
  /// that stands at its own height, whose blocks show none.
  final RowPictures? pictures;

  /// The row's UNION key summary (the CAMERA row, B4 2026-08-17): a
  /// [transformUnionHeader] lane whose keys this row draws with the SHARED
  /// lane key markers — the same drawing, metric law and union data as the
  /// fx transform header's band. It answers null on every row whose union
  /// lives on a real lane row (or that has none).
  ///
  /// Asked of the layer the row SHOWS, each time that changes — a drag step
  /// re-derives the union like the lanes re-derive (B4).
  final PropertyLaneRow? Function(Layer layer)? unionLaneFor;

  /// #29: the (project, cut) world this row's resolvers answer from —
  /// see [TimelineRowCellsPainter.substrateGeneration]. Rides the same
  /// rebuild that carries the new cut's rows, so the tile store's live
  /// generation can never skew from the rows on screen.
  final String substrateGeneration;

  /// The layer the row was BUILT for. 🚨I-57 (10-13): a kept row is kept
  /// by its SHAPE — what [layer]'s kind mounts — and stands for whichever
  /// layer its berth does ([BerthRow]): its verbs read that one at the
  /// event and its pictures draw what it shows ([BerthRow.shows]). This
  /// one answers both where no berth stands above (a row mounted alone).
  final Layer layer;
  final int drawnFrameCount;

  /// The LIVE frame-axis geometry — the part a ZOOM STEP moves (R28 #4).
  ///
  /// It arrives as a listenable, not as scalars, so the row's memo can key
  /// on its IDENTITY and a zoom step reaches the painted rows as a repaint
  /// plus one box relayout instead of rebuilding every visible row's whole
  /// subtree. The SPARSE kinds (SE / instruction / camera, whose cells and
  /// overlays are still a widget apiece) read `geometry.value` at build time
  /// and stay in the memo key by value — they rebuild on zoom exactly as
  /// before.
  final TimelineFrameGeometryHandle geometry;

  /// Whether the row's WINDOW is a still region of its own ([stillRow]) —
  /// every row of the dock's grids; not the collapsed overlay's.
  ///
  /// 🗣️a-live-dock-frame-costs-a-whole-draw-Q8 (유저 2026-11-07, 「한다 —
  /// 행 그림 영역을 창 상자로」): the window, not the row's box. The box
  /// reaches the axis' end, so the runway a drag past the end grows widened
  /// the region and threw away every row's image it showed; the window is
  /// the same pixels wide wherever the axis ends. Its price: where the axis
  /// is shorter than the window, a row's image is the window's width.
  final bool windowIsStill;

  /// Row height (horizontal) / column width (X-sheet). NOT a zoom field.
  final double crossAxisExtent;

  /// The frame axis this row lays its cells along: horizontal in the layer
  /// timeline, vertical in the X-sheet. Every axis-aware child overlay and
  /// the cell strip dispatch on it, so both orientations share this widget.
  final Axis axis;

  /// The semantic-key namespace ('timeline' | 'xsheet'): the widget's keys
  /// read `<keyPrefix>-frame-<row|column>-...` so each surface keeps the
  /// keys its widget tests pin.
  final String keyPrefix;

  /// PRO-TIMELINE scrolling (UI-R15→R16): with this set and the geometry's
  /// view measured ([TimelineFrameGeometry.viewExtentPx]), the row builds
  /// ONCE for the FULL frame bounds — the painter windows itself off the
  /// quantized [windowBucket] (repaint once per span crossing, pure
  /// translation between), the sparse widget-cell kinds re-window their
  /// cells under the same bucket, and the overlays (grips, handles, SE
  /// writing) position content-absolutely. Null keeps the classic
  /// pre-windowed contract.
  final ValueListenable<int>? windowBucket;

  /// Where a playing run's next turn stands the frame axis
  /// ([TimelineCellsRowGrid.nextPage]) — the page the painter bakes ahead.
  final TimelineNextPage? Function()? nextPage;

  /// How many steps on the playing run shows a frame of this row
  /// ([TimelineGridHooks.stepsUntilShown]) — the order its tiles go by.
  final int? Function(int frame)? stepsUntilShown;

  final TimelineCellExposureState Function(Layer layer, int frameIndex)
  exposureStateForLayer;
  final CelForLayer? celForLayer;

  /// R26 #44: the unworked-block tint's fact source (see
  /// [TimelineCelContentSource]); null = no tint.
  final TimelineCelContentSource? celContent;

  /// ㉘: what this row's coverage follows when it is not the layer — see
  /// [TimelineRowCellsPainter.coverageIdentity].
  final Object? coverageIdentity;
  final ValueChanged<LayerId> onSelectLayer;
  final ValueChanged<int> onSelectFrame;

  /// 🚨T10's second half: the press turned out to be a TAP, so whatever was
  /// selected goes (유저: 「클릭하고 떼면 뭐든 비우게」). Null on surfaces
  /// that own no selection.
  final VoidCallback? onSettledPress;

  /// Double-tap cell editor hook; only kinds that open an editor get it
  /// (policy: [layerKindOpensCellEditorOnDoubleTap]).
  final void Function(LayerId layerId, int frameIndex)? onActivateCell;

  /// Resolves instruction ids to their vocabulary defs for CAM row chips;
  /// null hides instruction overlays.
  final CameraInstructionDef? Function(String instructionId)?
  instructionDefById;

  /// D26: the crossing-fade warning resolver, by span start key — null (or
  /// a null answer) mounts nothing, a string mounts the shared red corner
  /// marker with that hover text. The seClipMarkerTooltip threading
  /// convention, per span instead of per row.
  final String? Function(int spanStartKey)? instructionCrossingTooltip;

  /// Waveform peaks resolver for SE rows' audio clips; null hides them.
  final AudioPeaks? Function(String filePath)? audioPeaksFor;

  /// Why an SE row's sound cannot be played — a red warning line on its
  /// block saying why ([TimelineGridHooks.soundCannotPlay]); null warns of
  /// none.
  final SoundCannotPlay? Function(String filePath)? soundCannotPlay;
  final ProjectFrameRate projectFrameRate;

  /// A media-browser row dropped on THIS drawing layer. Null on the rows
  /// that cannot take one (sound has its own block-level target).
  final void Function(LayerId layerId, int frameIndex, String path)?
  onDropMediaAssetOnLayer;

  /// Whether the file at a frame of THIS row can land there — the
  /// session's answer, which the drag's chip wears (「불가능 = 칩의 금지
  /// 표시」). Null is yes.
  final bool Function(LayerId layerId, int frameIndex, String path)?
  acceptsMediaAssetOnLayer;

  /// Where a file being dragged STANDS on this row, while it hovers — the
  /// same coordinate the drop would get, from the same conversion.
  ///
  /// ⚠️Separate from [acceptsMediaAssetOnLayer] because they answer two
  /// questions: that one says whether a landing is possible (the chip wears
  /// it), this one says where it would be. One callback doing both would be
  /// a flag answering two questions.
  final void Function(LayerId layerId, int frameIndex, String path)?
  onHoverMediaAssetOnLayer;

  /// The file is off this row: it left, or it was let go.
  final VoidCallback? onLeaveMediaAssetOnLayer;

  /// Clipped-take marker tooltip (REC1-D); null = markers off (the
  /// clipping-notice toggle, threaded as the string itself).
  final String? seClipMarkerTooltip;

  /// The shared frames/seconds display toggle — the block duration labels
  /// (R26 #7) follow it.
  final bool showSeconds;

  /// A media-browser sound dropped on one of this row's SE blocks
  /// ([TimelineGridHooks.onDropMediaAssetOnSeBlock]).
  final void Function(LayerId layerId, int blockStartFrame, String path)?
  onDropMediaAssetOnSeBlock;

  /// Comma-drag hooks; null hides the block edge grips.
  final TimelineCommaDragCallbacks? commaDrag;

  /// The range select/move gesture bundle (UI-R8 — the block-body move
  /// handle's successor); null keeps the row display-only.
  final TimelineRangeGestureCallbacks? rangeGesture;

  /// The run-edge [+]/[↻] handle hooks (UI-R8); null hides the handles.
  final TimelineRunEditCallbacks? runEdit;

  /// How far into its block the cut's frame 0 already is, when this
  /// track-owned row's display clone starts with a block spilling in from an
  /// earlier cut — null when nothing spills in. UI-R7 #6: the block's start
  /// grip stands down (its real start lives in that earlier cut), and an SE
  /// row draws the `~` continuation at the cut start. F-113: an SE block's
  /// waveform is drawn from this far into the file.
  ///
  /// The transition row answers too (유저 2026-09-26: 「애초에 넘어온쪽
  /// 표시엔 머리그립이 없을텐데. se행이 그럴텐데」) — a fade that began in
  /// the cut before is drawn from this cut's frame 0.
  final int? spillInLeadFrames;

  /// The cut the row is seen in ([BerthWorld.cutId]): an SE block writes
  /// its delivery there (F-496).
  final CutId? cutId;

  /// What the row draws now ([BerthRow.shows]) — the row as it was built,
  /// where no berth stands above it.
  _Shows _showsAt(BuildContext context) {
    final berth = BerthRow.shows(context);
    return (
      shown: berth?.shown ?? layer,
      base: berth?.layer ?? layer,
      silhouette: berth?.silhouette,
      world:
          berth?.world ??
          (
            substrateGeneration: substrateGeneration,
            drawnFrameCount: drawnFrameCount,
            spillInLeadFrames: spillInLeadFrames,
            cutId: cutId,
            coverageIdentity: ByIdentity(coverageIdentity),
            seAudioPeaks: const ByList([]),
            seSoundsCannotPlay: const ByList([]),
          ),
    );
  }

  /// 🚨I-57 (10-13, profile, the user's project): THE ROW IS BUILT FROM ITS
  /// SHAPE. Every piece below is mounted by what [layer]'s kind mounts, and
  /// a piece that draws the layer reads what the row shows where it draws
  /// it ([_Shown]) — so a cut switch hands every row of the same shape
  /// back whole, rebuilds only those pieces and repaints. The row was built
  /// again at every crossing a scrub or a play made, ~25 widgets apiece, and
  /// its gesture layers described themselves to the semantics tree again —
  /// the largest share of a crossing frame once the waveform stopped
  /// drawing what nobody sees.
  @override
  Widget build(BuildContext context) => TimelineRowPointerStateHolder(
    builder: (grips, hoveredBlock) => _row(context, grips, hoveredBlock),
  );

  /// The row, its [grips]' state held for its chrome to tell and its cells
  /// to draw by (F-604, [TimelineRowPaperGrips]), and the block it hovers
  /// held for its block pictures' plates ([hoveredBlock], F-667).
  Widget _row(
    BuildContext context,
    ValueNotifier<TimelineRowGripState> grips,
    ValueNotifier<int?> hoveredBlock,
  ) {
    // A block in thumbnail mode follows the pointer as a cut block does,
    // over the whole row (F-667) — hit where the row's strata are hit, as
    // the row was before it ([BlockHoverRegion] says why not
    // `opaque: false`).
    final hovers = BlockHoverRegion<int>(
      hovered: hoveredBlock,
      blockAt: pictures == null ? null : _blockAt,
      hitTestBehavior: HitTestBehavior.deferToChild,
      child: _strata(context, grips, hoveredBlock),
    );
    // THE row's box (zoom round): it reports the row's content extent, as it
    // always did, but lays its child out at the geometry's window — a
    // constant pixel extent when the owner supplies one — and paints and
    // hit-tests that child at the window's origin. A zoom step then moves
    // this one box per row instead of the ~25 render objects inside it.
    // Without a window (X-sheet, tests, short content) it is exactly the box
    // it replaced.
    final body = TimelineFrameAxisBox(
      geometry: geometry,
      crossAxisExtent: crossAxisExtent,
      axis: axis,
      // Named, not keyed, as every handle in a row is (I-57, 10-13): the
      // row shows one layer and then another in the same elements.
      child: Named(
        '$keyPrefix-frame-$_axisWord-area-${layer.id}',
        child: windowIsStill ? stillRow(hovers) : hovers,
      ),
    );
    // The X-sheet column is cross-axis sized to the layer's row height (its
    // width); the horizontal row takes its height from the parent list.
    return axis == Axis.vertical
        ? SizedBox(width: crossAxisExtent, child: body)
        : body;
  }

  /// What the row stacks, bottom to top: its cells, its blocks' pictures,
  /// its spans, and the layers that take its presses.
  Stack _strata(
    BuildContext context,
    ValueNotifier<TimelineRowGripState> grips,
    ValueNotifier<int?> hoveredBlock,
  ) => Stack(
    // The frame-axis box sizes this row, so the cell strip (the one
    // non-positioned child) takes the box outright instead of sizing it.
    fit: StackFit.expand,
    children: [
      _cellsPaintArea(context, grips),
      ?_blockPictures(hoveredBlock),
      _shownSpans(_silhouetteSpans),
      // NO extra section-divider overlay (R3 feedback #6): section
      // boundaries share the same single hairline as every row boundary;
      // the rail's gutter bracket carries the section identity.
      // NO empty-stretch furniture here (R5-②): uncovered timeline cells
      // are already dark — the gray wash is print-sheet-only.
      if (_mountsOverlays) _shownSpans(_spanOverlays),
      ?_rangeGestureLayer(),
      // Over the range layer, as the edge grips are, so a press on a
      // marker reaches it; under the chrome, whose grips keep the edges.
      if (layer.kind.hasBlocks) _shownSpans(_blockMarkers),
      ?_editChromeLayer(grips),
      // Grips ride ABOVE the chrome so the edges keep comma-drag priority.
      if (_mountsSpanGrips) _shownSpans(_spanGrips),
      ?_assetDropTarget(),
      // The block warnings over all of it: a hover anywhere on a block
      // reaches them, a press goes through (F-495).
      if (_mountsWarnings) _shownSpans(_blockWarnings),
    ],
  );

  String get _axisWord => axis == Axis.vertical ? 'column' : 'row';

  /// Grips ride every drawing-holding kind; the run clusters skip the SE
  /// sheet rows (their spans are sound clips, not glued cel runs). SYNCED
  /// attach rows show NEITHER (the synced-block UI): their blocks are
  /// borrowed exposures — timing belongs to the owner, so the row renders
  /// block-shaped but edge-less. The IMAGE row joins that standdown (D22,
  /// 유저 08-17: 엣지 자체 부재): its one picture exists throughout — 1 cell +
  /// a fixed hold — and the cut's length is authored where it lives, on the
  /// storyboard.
  bool get _wantsGrips =>
      commaDrag != null &&
      layer.kind.holdsDrawings &&
      !layer.kind.holdsSingleCel &&
      !isSyncedAttachedLayer(layer);

  /// The run clusters carry the N/H/R property tag, so the rows that refuse
  /// repeat regions (the storyboard's, design E) show no cluster rather than
  /// one whose menu is dead.
  bool get _wantsRunEdges =>
      runEdit != null &&
      layer.kind.acceptsRepeatRegions &&
      !layerKindUsesSeSheetCells(layer.kind) &&
      !isSyncedAttachedLayer(layer);

  /// The chrome's targets on what the row shows: they position on the
  /// DISPLAY layer — they ride previews — and call back with the run's
  /// identity on the row's COMMITTED layer, [_Shows.base] (R12-③).
  TimelineRowChromeResolver _chromeResolver(_Shows shows) {
    final wantsGrips = _wantsGrips;
    final layer = shows.shown;
    return TimelineRowChromeResolver(
      gripBlocks: wantsGrips
          ? _gripBlocks(layer, shows.world.spillInLeadFrames)
          : const [],
      gripIdScope: layer.id.value,
      layer: layer,
      baseLayer: shows.base,
      // I-44: the chrome stands on the block's PAPER — the row short of its
      // seam — so the edge triangles sit in the paper's own corners.
      crossAxisExtent: timelineRowPaperExtent(crossAxisExtent),
      axis: axis,
      includeRunEdges: _wantsRunEdges,
      // F-667: in thumbnail mode the triangles keep to the bands, as a cut
      // block's do (I-52: 「썸네일이 존재하는 블록은 엣지를 썸네일
      // 안가리도록 … 띠에만」).
      gripBand: pictures == null ? null : panelBandHeight,
    );
  }

  /// The block whose frames hold [local], by its start — on the row's
  /// committed layer, as its press reads a frame ([BlockHoverRegion]).
  ///
  /// ⛔SECOND — the conte row's `_StoryboardConteRow._blockAt` asks the
  /// same of its shown row (F-667). Two, so not merged (3의 규칙); a third
  /// asker of a row's block at a frame merges the three beside
  /// [timelineRowBlocks].
  int? _blockAt(Offset local) {
    final frame = geometry.value.cellAt(partAlong(axis, local));
    for (final (start, length) in timelineRowBlocks(layer)) {
      if (frame >= start && frame < start + length) {
        return start;
      }
    }
    return null;
  }

  List<TimelineChromeGripBlock> _gripBlocks(
    Layer layer,
    int? spillInLeadFrames,
  ) => timelineLayerGripBlocks(
    layer,
    // The spill-in block's `~` replaces its start grip (UI-R7 #6) — and
    // the conte row's first block answers the same way, for its own
    // reason (below).
    // ↩️I-21 (유저 2026-09-12) GAVE THE CONTE ROW ITS FRONT EDGES BACK:
    // 「이제 이렇게하면 타임라인 내 콘티블록의 앞엣지를 살려도 된다고
    // 생각하니 살리도록. 왜냐면 앞엣지가 더이상 컷길이를 바꾸지 않으니까」.
    // A lead edge trades frames with the block in front of it now, so a
    // gapless row's front edge re-times two blocks inside the cut and
    // leaves the cut's own length alone.
    //
    // ⛔EXCEPT THE FIRST BLOCK'S, which is the cut's own start: 「다만
    // 그렇다고 해도 타임라인 내 콘티블록의 첫번째 블록의 앞엣지는 진짜
    // 컷길이 바꾸니까 그거만 없도록」 — that edge lives on the storyboard's
    // cut row, where it re-times the film rather than the row.
    suppressFirstStartGrip:
        (spillInLeadFrames != null &&
            layerKindUsesSeSheetCells(layer.kind)) ||
        layerCoversWithoutGaps(layer),
  );

  /// A positioned overlay layer placed by [TimelineFrameSpanLayout] at
  /// LAYOUT time, which is what lets these rows keep their memo through a
  /// zoom step — position used to be a build-time scalar, so a zoom
  /// reconstructed every one of them.
  /// 「아직 없는 것」 drawn over the cells it would fill.
  ///
  /// Through the SAME span layout the drop targets and the SE writing ride,
  /// so the outline lands on the cells' own pixels and no second frame→pixel
  /// arithmetic exists to drift from them. ABOVE the cells and BELOW the
  /// gestures: a silhouette is something to look at, not something to press
  /// (a painter-only `CustomPaint` answers no hit test, so the range pan and
  /// the drop target underneath keep every pointer).
  List<Widget> _silhouetteSpans(BuildContext context, _Shows shows) {
    final span = shows.silhouette;
    if (span == null) {
      return const [];
    }
    return [
      TimelineFrameSpan(
        placement: TimelineFrameSpanPlacement(
          startIndex: span.startIndex,
          endIndexExclusive: span.endIndexExclusive,
        ),
        child: CustomPaint(
          painter: TimelineSilhouettePainter(
            frames: span.endIndexExclusive - span.startIndex,
            axis: axis,
          ),
        ),
      ),
    ];
  }

  /// A big row's frame blocks in thumbnail mode
  /// ([TimelineRowBlockPicturesPainter]), of the layer the row SHOWS
  /// ([_Shown]) — over its cells, under the selection, the chrome and every
  /// gesture. Down an X-sheet's column as across a timeline's row
  /// (I-187-Q14 X1). ⚖️Spelled beside the conte row's
  /// (`_StoryboardConteRow._blockPictures`, which says why it stays two).
  Widget? _blockPictures(ValueListenable<int?> hovered) {
    final pictures = this.pictures;
    if (pictures == null) {
      return null;
    }
    return Positioned.fill(
      child: _Shown(
        row: this,
        builder: (context, shows) => CustomPaint(
          painter: TimelineRowBlockPicturesPainter(
            layer: shows.shown,
            geometry: geometry,
            crossAxisExtent: crossAxisExtent,
            axis: axis,
            pictures: pictures,
            colorScheme: Theme.of(context).colorScheme,
            hovered: hovered,
            devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
            windowBucket: windowBucket,
          ),
        ),
      ),
    );
  }

  /// A span layer of what the row SHOWS ([_Shown]): its spans are built
  /// again whenever that changes, and nothing else of the row is.
  Widget _shownSpans(
    List<Widget> Function(BuildContext context, _Shows shows) spans,
  ) => Positioned.fill(
    child: _Shown(
      row: this,
      builder: (context, shows) => TimelineFrameSpanLayout(
        geometry: geometry,
        crossAxisExtent: crossAxisExtent,
        axis: axis,
        children: spans(context, shows),
      ),
    ),
  );

  // ── the sparse kinds' span overlays ───────────────────────────────────

  /// Whether [layer]'s kind writes over its cells — the rows whose span
  /// overlays [_spanOverlays] builds. The union is asked of the layer the
  /// row is built for: [unionLaneFor] answers by its kind (a camera row's),
  /// so what it answers is the row's shape.
  bool get _mountsOverlays =>
      layerKindUsesSeSheetCells(layer.kind) ||
      (layer.kind.carriesInstructions && instructionDefById != null) ||
      unionLaneFor?.call(layer) != null;

  List<Widget> _spanOverlays(BuildContext context, _Shows shows) {
    // The SPARSE kinds' build-time snapshot. The painted paths never read
    // this — they take the listenable and follow it live.
    final frames = geometry.value;
    return [
      ..._seOverlays(context, shows, frames),
      ..._instructionOverlays(context, shows.shown, frames),
      ..._unionMarkers(shows.shown),
    ];
  }

  /// SE rows: the sheet's writing on the blocks (name box at the block start
  /// plus the dialogue fitted across the span), the cut-boundary `~` marks
  /// (UI-R7 #6: a sound running past the cut end / spilling in from the
  /// previous cut announces its other half), and the media-browser drop
  /// targets (sound → block frame). ↩️And the audio clips' strips over the
  /// paper cells, which the cells bake into their own tiles now
  /// ([_soundsOf], the-waveform-is-drawn-on-the-cpu-beside-its-kernel-Q2).
  List<Widget> _seOverlays(
    BuildContext context,
    _Shows shows,
    TimelineFrameGeometry frames,
  ) {
    final layer = shows.shown;
    if (!layerKindUsesSeSheetCells(layer.kind)) return const [];
    final onDropAsset = onDropMediaAssetOnSeBlock;
    final spillInLeadFrames = shows.world.spillInLeadFrames;
    return [
      ...timelineRowSeLabelOverlays(
        layer: layer,
        frameStartIndex: frames.frameStartIndex,
        frameEndIndexExclusive: frames.frameEndIndexExclusive,
        axis: axis,
        spillInLeadFrames: spillInLeadFrames,
        cutId: shows.world.cutId,
        keyPrefix: keyPrefix,
      ),
      ...timelineRowSeContinuationMarks(
        layer: layer,
        drawnFrameCount: shows.world.drawnFrameCount,
        spillsInAtStart: spillInLeadFrames != null,
        frameStartIndex: frames.frameStartIndex,
        frameEndIndexExclusive: frames.frameEndIndexExclusive,
        axis: axis,
        keyPrefix: keyPrefix,
      ),
      if (onDropAsset != null)
        ...timelineRowSeAssetDropTargets(
          layer: layer,
          frameStartIndex: frames.frameStartIndex,
          frameEndIndexExclusive: frames.frameEndIndexExclusive,
          onAssetDropped: (blockStartFrame, path) =>
              onDropAsset(layer.id, blockStartFrame, path),
          keyPrefix: keyPrefix,
        ),
    ];
  }

  /// Instruction-carrying rows: the sheet's CAM column — bar arrows or the
  /// O.L bowtie on the paper block, A → B endpoint values and the name
  /// snapped to the anchor cell. The TRANSITION row draws here too — its
  /// marks are a projection of the global row, read-only but visible.
  List<Widget> _instructionOverlays(
    BuildContext context,
    Layer layer,
    TimelineFrameGeometry frames,
  ) {
    final defById = instructionDefById;
    if (!layer.kind.carriesInstructions || defById == null) {
      return const [];
    }
    return timelineRowInstructionOverlays(
      layer: layer,
      frameStartIndex: frames.frameStartIndex,
      frameEndIndexExclusive: frames.frameEndIndexExclusive,
      axis: axis,
      defById: defById,
      keyPrefix: keyPrefix,
    );
  }

  /// Whether [layer]'s kind warns on its blocks — the rows whose warnings
  /// [_blockWarnings] builds.
  bool get _mountsWarnings =>
      layerKindUsesSeSheetCells(layer.kind) ||
      (layer.kind.carriesInstructions && instructionCrossingTooltip != null);

  /// The block warnings: on SE rows a take that clipped (REC1-D — the
  /// tooltip string doubles as the switch) and a sound that cannot be
  /// played ([soundCannotPlay]); on instruction rows the D26 crossing-fade
  /// refusal, always-on (a refusal warning takes no settings gate — style
  /// reuse is not switch reuse). Over everything else the row stacks
  /// ([timelineBlockWarningBar]).
  List<Widget> _blockWarnings(BuildContext context, _Shows shows) {
    final layer = shows.shown;
    final frames = geometry.value;
    return timelineRowBlockWarnings(
      layer: layer,
      frameStartIndex: frames.frameStartIndex,
      frameEndIndexExclusive: frames.frameEndIndexExclusive,
      crossAxisExtent: crossAxisExtent,
      axis: axis,
      color: Theme.of(context).colorScheme.error,
      sounds: layerKindUsesSeSheetCells(layer.kind)
          ? (clipped: seClipMarkerTooltip, cannotPlay: soundCannotPlay)
          : null,
      crossing: layer.kind.carriesInstructions
          ? instructionCrossingTooltip
          : null,
      keyPrefix: keyPrefix,
    );
  }

  /// The markers the blocks of what the row shows hold (I-186) — on every
  /// row with blocks (I-186-Q2: 「블록이 있는 모든 행」), hung over the words
  /// its cells write ([timelineBlockMarkerAcross]); a double tap on one
  /// opens its cell as a double tap on the cell does.
  List<Widget> _blockMarkers(BuildContext context, _Shows shows) =>
      timelineRowBlockMarkers(
        layer: shows.shown,
        geometry: geometry,
        crossAxisExtent: crossAxisExtent,
        across: timelineBlockMarkerAcross(
          timelineRowWritingAcross(
            timelineBlockMarkerRowExtent(
              crossAxisExtent,
              big: pictures != null,
            ),
            blockPictures: false,
            devicePixelRatio: EffectiveDevicePixelRatio.of(context),
          ),
          wordExtent: timelineBlockNameFontSize(
            DefaultTextStyle.of(context).style,
          ),
        ),
        axis: axis,
        onOpen: _opensCells ? (frame) => _openCell(context, frame) : null,
        keyPrefix: keyPrefix,
      );

  bool get _opensCells =>
      onActivateCell != null && layerKindOpensCellEditorOnDoubleTap(layer.kind);

  /// The double tap's activation of the cells' paint area, on [frame]: the
  /// frame moves first and then the row (T10), and the cell opens.
  void _openCell(BuildContext context, int frame) {
    final layerId = layerIdNow(context, layer.id);
    onSelectFrame(frame);
    onSelectLayer(layerId);
    onActivateCell?.call(layerId, frame);
  }

  /// The CAMERA row's union key markers (B4): THE shared lane key marker
  /// drawing at THE union size, placed by the span layout so the row's memo
  /// survives zoom steps. Display-only — the range gesture layer above owns
  /// every pointer, exactly like the lane bands'.
  List<Widget> _unionMarkers(Layer layer) {
    final lane = unionLaneFor?.call(layer);
    if (lane == null) return const [];
    return timelineUnionKeyMarkerSpans(
      keyPrefix: keyPrefix,
      layer: layer,
      lane: lane,
      crossExtent: crossAxisExtent,
      axis: axis,
    );
  }

  /// The span grips — the transition row's too since 2026-09-25 (유저,
  /// transition-row-open-in-the-cut: 「편집은 동일하게 타임라인에서 다
  /// 할수있고 … 일방적인 투영만 하되 편집은 가능하게」). Its marks are a
  /// projection, so a grip there drags the GLOBAL span the mark shows
  /// (`EdgeDrag.beginCutRowEdgeDrag`); ↩️it had none, 「dragging an edge
  /// here would be editing a lie」, by the 08-09 read-only law.
  ///
  /// Two of the SE rows' answers hold for its marks as for their blocks: a
  /// mark that began in the cut before keeps its head there (UI-R7 #6), and
  /// an O.L's mark takes no grip at all — it is drawn whole in both cuts it
  /// joins and edited on the storyboard ([transitionEditableInCut], 유저
  /// 2026-09-26).
  bool get _mountsSpanGrips =>
      commaDrag != null && layer.kind.carriesInstructions;

  List<Widget> _spanGrips(BuildContext context, _Shows shows) {
    final drag = commaDrag!;
    final layer = shows.shown;
    // The sparse kinds' build-time snapshot ([_spanOverlays]).
    final frames = geometry.value;
    final defById = instructionDefById;
    return timelineRowInstructionEdgeGrips(
      layer: layer,
      frameStartIndex: frames.frameStartIndex,
      frameEndIndexExclusive: frames.frameEndIndexExclusive,
      geometry: geometry,
      commaDrag: drag,
      axis: axis,
      crossAxisExtent: crossAxisExtent,
      suppressStartGripAtZero: shows.world.spillInLeadFrames != null,
      spanTakesGrips: layer.kind == LayerKind.transition
          ? (event) => transitionEditableInCut(
              transitionMarkOf(event.defIn(defById)),
            )
          : null,
    );
  }

  // ── the cells, the gestures, the chrome, the drop ─────────────────────

  /// EVERY row paints its cells as ONE CustomPaint (UI-R9 #12b, and R28 #4
  /// for the sparse kinds): the SE / instruction / camera rows used to
  /// render a widget per cell, which is what made a zoom step rebuild
  /// 140-180 widgets on four rows alone. The span overlays still position
  /// themselves as widgets — the cells beneath them are canvas work now.
  Widget _cellsPaintArea(
    BuildContext context,
    ValueListenable<TimelineRowGripState> grips,
  ) => timelineRowCellsPaintArea(
    context: context,
    keyPrefix: keyPrefix,
    layer: layer,
    // The grips are the paper's corners, inked: drawn with it (F-604).
    paperGripsFor: _wantsGrips
        ? (context) => _paperGrips(context, grips)
        : null,
    geometry: geometry,
    crossAxisExtent: crossAxisExtent,
    axis: axis,
    windowBucket: windowBucket,
    nextPage: nextPage,
    stepsUntilShown: stepsUntilShown,
    substrateGeneration: substrateGeneration,
    foregroundPainterFor: layer.kind.hasBlocks ? _runLabelsPainter : null,
    soundsFor: layerKindUsesSeSheetCells(layer.kind) && audioPeaksFor != null
        ? _soundsOf
        : null,
    // Instruction-carrying rows have no timeline entries — their events
    // adapt onto the shared exposure states so the cells paint the same
    // paper blocks. A TOP-LEVEL tear-off, not a closure: the painter
    // value-compares this field, and a fresh closure per build would
    // re-record the row on every pass.
    exposureStateForLayer: layer.kind.bandIsInstructionsOnly
        ? instructionCellExposureState
        : exposureStateForLayer,
    celForLayer: celForLayer,
    celContent: celContent,
    // I-187-Q13: where the blocks show their pictures, the words leave the
    // strip for the band above it.
    blockPictures: pictures != null,
    // ㉘: what this row's coverage follows when it is not the layer.
    coverageIdentity: coverageIdentity,
    onSelectLayer: onSelectLayer,
    onSelectFrame: onSelectFrame,
    onSettledPress: onSettledPress,
    onShiftPress: rangeGesture?.shiftFrom == null ? null : standDownForTheRange,
    onActivateCell: _opensCells ? onActivateCell : null,
  );

  /// The sounds an SE row draws on its paper, for the layer it shows: those
  /// over the frames it builds, from where the cut's frame 0 is into the
  /// block spilling in ([timelineRowSoundsOf]).
  TimelineRowSounds _soundsOf(BuildContext context, Layer shown) {
    final frames = geometry.value;
    return timelineRowSoundsOf(
      context,
      shown,
      (
        frameRate: projectFrameRate,
        audioPeaksFor: audioPeaksFor!,
        leadInAtStart: _showsAt(context).world.spillInLeadFrames ?? 0,
      ),
      window: (
        startIndex: frames.frameStartIndex,
        endIndexExclusive: frames.frameEndIndexExclusive,
      ),
    );
  }

  /// R26 #7 / R27 #3: each block prints ITS OWN length at its end cell. It
  /// rides the cells painter as a FOREGROUND pass — above the tiles, so the
  /// frames/seconds toggle stays a plain repaint and never joins a tile bake
  /// key (the reason it is not inside the cells painter itself).
  ///
  /// 🚨F-40 (유저 2026-08-28): 「se블록에 코마표시가 없음. **블록이면 뭐든
  /// 반드시 코마블록이 있어야함**」. 여기 `&& !layerKindUsesSeSheetCells` 가
  /// 붙어 있었다 — 그 술어는 **셀 글리프와 X 마크**를 억제하는 것이고 (SE 의
  /// 글자는 행 단위 오버레이가 그린다), **블록 길이와는 상관이 없다.** 한 술어가
  /// 두 질문에 답하고 있었다. ⇒ 이제 조건은 「블록을 가졌나」 하나다.
  /// ↩️그걸 `LayerKind.holdsDrawings` 로 물었더니 디렉션 · 트랜지션 행이
  /// 빠졌다(F-228) — 그 술어는 그림 행의 다른 가구에도 답한다. 이제
  /// `LayerKind.hasBlocks` 가 그 한 질문이다.
  CustomPainter _runLabelsPainter(BuildContext context, Layer layer) {
    return TimelineRowRunLabelsPainter(
      layer: layer,
      geometry: geometry,
      crossAxisExtent: crossAxisExtent,
      showSeconds: showSeconds,
      countingBase: projectFrameRate.countingBase,
      // The block's own print, face and all: a painter that set its type
      // from scratch drew the koma in the OS's font beside a name in the
      // app's (「앱은 한 글꼴」, 08-28).
      baseTextStyle: DefaultTextStyle.of(context).style,
      axis: axis,
      // The cells' window: the labels print the blocks it reaches (I-22).
      windowBucket: windowBucket,
      // Each number on its block as the cells draw the block (I-129): the
      // row's eye, its cels and the host's ground, as they take them.
      shown: RailEyes.of(context, layer).shown,
      celContent: celContent,
      paperGround: TimelineGridLaw.maybeOf(context)?.ground,
    );
  }

  /// The range gesture layer replaces the block-body move handle (UI-R8,
  /// TVP style): a pan on the cells SELECTS a frame range — a pan starting
  /// inside the current selection MOVES it. Mounted UNDER the grips so the
  /// edges keep comma-drag priority. EVERY layer row mounts it (UI-R20 #2:
  /// cells are cells — SE, camera and instruction rows select too; what a
  /// selection can DO stays kind-gated at the session seams).
  Widget? _rangeGestureLayer() {
    final gesture = rangeGesture;
    if (gesture == null) return null;
    // The SLOT key (R12-③ rule, UI-R22 #1): mid-drag previews add/remove
    // sibling overlays in this Stack — without a key the positional rematch
    // REMOUNTS this layer and its dispose commits the move under the
    // pointer. It says WHICH SLOT among its siblings, so it carries no
    // layer (I-57, 10-13): the layer is the name's to say.
    return Named(
      '$keyPrefix-range-gesture-slot-${layer.id}',
      key: ValueKey<String>('$keyPrefix-range-gesture-slot'),
      child: TimelineFrameRangeGestureLayer(
        row: LayerRowAddress(layer.id),
        geometry: geometry,
        crossAxisExtent: crossAxisExtent,
        callbacks: gesture,
        axis: axis,
      ),
    );
  }

  /// The block edit chrome — comma grips plus the TVP run-edge clusters
  /// ([+] add-frames over the N/H/R property tag, hugging each glued run's
  /// edges). ONE painter and ONE gesture layer for the whole row (R28 #4
  /// tier 2): these were a Positioned box per grip and a two-Text Column per
  /// run edge, so a zoom step re-laid out rows x (blocks + runs) of them.
  ///
  /// Identity vs display (R12-③, UI-R11 #1/#2): the run clusters position
  /// on the DISPLAY layer (they ride previews) but call back with the
  /// COMMITTED run's identity, and the layer itself no longer remounts
  /// mid-gesture at all — its state lives at row level.
  ///
  /// It draws what the row shows, so it is one of the pieces built again
  /// when that changes ([_Shown]) — in its slot, keeping its State.
  Widget? _editChromeLayer(ValueNotifier<TimelineRowGripState> grips) {
    if (!_wantsGrips && !_wantsRunEdges) return null;
    final drag = commaDrag;
    return Positioned.fill(
      // The SLOT key (R12-③ rule, UI-R22 #1): mid-drag previews add/remove
      // sibling overlays in this Stack. Which slot, not which layer (I-57).
      key: ValueKey<String>('$keyPrefix-edit-chrome-slot'),
      child: _Shown(
        row: this,
        builder: (context, shows) {
          final layer = shows.shown;
          final (:ground, :row) = _gripsStandOn(context, layer);
          return TimelineRowEditChromeLayer(
            paintName: '$keyPrefix-edit-chrome-${layer.id}',
            layerId: layer.id,
            resolver: _chromeResolver(shows),
            geometry: geometry,
            axis: axis,
            gripGround: ground,
            gripRow: row,
            // The cells draw the grips with their paper; this layer takes
            // their pointer and tells the cells what it rests on (F-604).
            paperGrips: _wantsGrips ? grips : null,
            // The cells' window: what the chrome draws, as the cells under
            // it.
            windowBucket: windowBucket,
            // The row closes its LayerId into the identity-free grip hooks —
            // the chrome layer serves cut rows too now, and a grip drag is
            // the same gesture on both.
            grips: drag == null
                ? null
                : TimelineRowGripCallbacks(
                    onBegin: (blockStartIndex, _, edge) =>
                        drag.onBegin(layer.id, blockStartIndex, edge),
                    onUpdate: drag.onUpdate,
                    onEnd: drag.onEnd,
                    onCancel: drag.onCancel,
                  ),
            runEdit: runEdit,
          );
        },
      ),
    );
  }

  /// What a row's grips stand on: the ground its blocks' colour label is
  /// (⑲ — a purple row's grips go black by the same ground law its numbers
  /// follow), and each block as the cells draw it (I-129): the row's eye,
  /// its cels and the host's ground, as the 코마 numbers take them.
  ({Color ground, TimelineBlockRow row}) _gripsStandOn(
    BuildContext context,
    Layer layer,
  ) => (
    ground: layerMarkColor(layer.mark),
    row: (
      layer: layer,
      shown: RailEyes.of(context, layer).shown,
      content: celContent,
      ground: TimelineGridLaw.maybeOf(context)?.ground,
    ),
  );

  /// The row's grips as its cells draw them with their paper: where its
  /// chrome stands them, on what it shows, in the inks [state] says.
  TimelineRowPaperGrips _paperGrips(
    BuildContext context,
    ValueListenable<TimelineRowGripState> state,
  ) {
    final shows = _showsAt(context);
    final (:ground, :row) = _gripsStandOn(context, shows.shown);
    return TimelineRowPaperGrips(
      resolver: _chromeResolver(shows),
      state: state,
      gripGround: ground,
      gripRow: row,
    );
  }

  /// A media-browser row dropped on a DRAWING layer opens the place window
  /// with this cut and this layer already answered — the drop FILLS the
  /// answers, and the window still asks them.
  ///
  /// TOP OF THE STACK, and that is the whole of it: mounted with the span
  /// overlays it sat UNDER the range-gesture layer and the edit chrome, both
  /// of which cover the row, and a drop landed on them instead. A DragTarget
  /// is translucent to hit testing and carries no recognizer of its own, so
  /// being on top costs the layers below nothing — the pan that selects a
  /// range still reaches them.
  ///
  /// Whole-row rather than per-cell: what a drop names here is the LAYER,
  /// and a target that only lit over exposed cels would refuse the empty
  /// stretch of a row nobody has drawn on yet. Through the SPAN layout, not
  /// `Positioned.fill`: this row's box reports the whole content extent
  /// while it lays out and hit-tests only the geometry's WINDOW, so a filled
  /// child is mostly rectangle nobody can touch — its centre lands outside
  /// the window on any row long enough to scroll.
  ///
  /// The span is the CUT's frames and the drop names the row's layer, so it
  /// is built from what the row shows ([_Shown]): a kept row takes the next
  /// cut's span with its layer.
  Widget? _assetDropTarget() {
    final onDrop = onDropMediaAssetOnLayer;
    if (onDrop == null || !layer.kind.holdsDrawings) {
      return null;
    }
    if (layerKindUsesSeSheetCells(layer.kind)) {
      return _shownSpans(
        (context, shows) => _seCellDropTargets(shows.shown, onDrop),
      );
    }
    return _shownSpans(
      (context, shows) => _layerDropTargets(shows.shown, onDrop),
    );
  }

  List<Widget> _layerDropTargets(
    Layer layer,
    void Function(LayerId layerId, int frameIndex, String path) onDrop,
  ) {
    final frames = geometry.value;
    return [
      TimelineFrameSpan(
        placement: TimelineFrameSpanPlacement(
          startIndex: frames.frameStartIndex,
          endIndexExclusive: frames.frameEndIndexExclusive,
        ),
        child: _LayerAssetDropTarget(
          dropName: '$keyPrefix-layer-asset-drop-${layer.id}',
          layerId: layer.id,
          geometry: geometry,
          axis: axis,
          onDrop: onDrop,
          acceptsDrop: acceptsMediaAssetOnLayer,
          onHoverAt: onHoverMediaAssetOnLayer,
          onLeave: onLeaveMediaAssetOnLayer,
        ),
      ),
    ];
  }

  /// An SE row's EMPTY stretches, each a place entrance for a new sound
  /// (유저 2026-09-11: 「SE 행의 빈 칸 → 새 블록」). On top, like every drop
  /// target on a row — under the range layer and the chrome, an empty
  /// cell's drop lands on THEM — but only over the gaps: a block keeps its
  /// own target in [_seOverlays], and a sound let go on it joins it, as
  /// before. The gaps are [emptyGapsBetween]'s, the one free-span answer.
  List<Widget> _seCellDropTargets(
    Layer layer,
    void Function(LayerId layerId, int frameIndex, String path) onDrop,
  ) {
    final frames = geometry.value;
    final gaps = emptyGapsBetween(
      layer,
      frames.frameStartIndex,
      frames.frameEndIndexExclusive,
    );
    return [
      for (final gap in gaps)
        TimelineFrameSpan(
          placement: TimelineFrameSpanPlacement(
            startIndex: gap.startIndex,
            endIndexExclusive: gap.startIndex + gap.length,
          ),
          child: _LayerAssetDropTarget(
            dropName:
                '$keyPrefix-se-cell-drop-${layer.id}-${gap.startIndex}',
            layerId: layer.id,
            geometry: geometry,
            axis: axis,
            spanStartIndex: gap.startIndex,
            onDrop: onDrop,
            acceptsDrop: acceptsMediaAssetOnLayer,
            onHoverAt: onHoverMediaAssetOnLayer,
            onLeave: onLeaveMediaAssetOnLayer,
          ),
        ),
    ];
  }
}

/// What a row draws now: the layer it shows (a drag's preview while one
/// stands on it), the layer it stands for, the cells a held file would
/// add, and the world it stands in ([BerthRow.shows]).
typedef _Shows = ({
  Layer shown,
  Layer base,
  ({int startIndex, int endIndexExclusive})? silhouette,
  BerthWorld world,
});

/// A piece of a row that draws what the row SHOWS: built again, alone,
/// whenever that changes ([BerthRow.shows]). Everything else in the row is
/// built from its shape and kept through a cut switch.
class _Shown extends StatelessWidget {
  const _Shown({required this.row, required this.builder});

  final TimelineFrameCellsRow row;
  final Widget Function(BuildContext context, _Shows shows) builder;

  @override
  Widget build(BuildContext context) =>
      builder(context, row._showsAt(context));
}

/// The row's share of a place entrance ([MediaAssetDropTarget] is the
/// entrance itself): the one thing a drop on a LAYER row has to work out is
/// WHICH FRAME it landed on.
///
/// The coordinate it reads comes with the anchor caveat the shared target
/// documents — this is the host that depends on it.
class _LayerAssetDropTarget extends StatelessWidget {
  const _LayerAssetDropTarget({
    required this.dropName,
    required this.layerId,
    required this.geometry,
    required this.axis,
    required this.onDrop,
    this.spanStartIndex,
    this.acceptsDrop,
    this.onHoverAt,
    this.onLeave,
  });

  /// What a finder calls the target ([Named]).
  final String dropName;
  final LayerId layerId;
  final TimelineFrameGeometryHandle geometry;
  final Axis axis;
  final void Function(LayerId layerId, int frameIndex, String path) onDrop;

  /// Whether the file at a frame can land there; null is yes.
  final bool Function(LayerId layerId, int frameIndex, String path)?
  acceptsDrop;

  /// Where the hovering file stands, per pointer step — the coordinate the
  /// drop would land on, so what is drawn while it hovers cannot disagree
  /// with what a release does.
  final void Function(LayerId layerId, int frameIndex, String path)? onHoverAt;

  /// It left, or it was let go.
  final VoidCallback? onLeave;

  /// The frame this target's span starts at — the row's first visible frame
  /// when null (a drawing row's whole-row target), a gap's first frame for an
  /// SE row's empty stretch.
  final int? spanStartIndex;

  /// This widget's box IS the span that starts at [spanStartIndex], so a
  /// local offset plus that frame's edge is a ROW-local one — which is the
  /// coordinate space the geometry answers in, window and all.
  int _frameIndexAt(BuildContext context, Offset globalPosition) {
    final frames = geometry.value;
    final start = spanStartIndex ?? frames.frameStartIndex;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) {
      return start;
    }
    final local = box.globalToLocal(globalPosition);
    return frames.frameIndexAt(frames.edgeAt(start) + partAlong(axis, local));
  }

  @override
  Widget build(BuildContext context) {
    final accepts = acceptsDrop;
    final hover = onHoverAt;
    return Named(
      dropName,
      child: MediaAssetDropTarget(
        accepts: accepts == null
            ? null
            : (data, globalPosition) => accepts(
                layerId,
                _frameIndexAt(context, globalPosition),
                data.path,
              ),
        onHover: hover == null
            ? null
            : (data, globalPosition) => hover(
                layerId,
                _frameIndexAt(context, globalPosition),
                data.path,
              ),
        onLeave: onLeave,
        onDrop: (data, globalPosition) =>
            onDrop(layerId, _frameIndexAt(context, globalPosition), data.path),
      ),
    );
  }
}
