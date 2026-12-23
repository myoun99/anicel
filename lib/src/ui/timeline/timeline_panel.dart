import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../panels/panel_collapsed_scope.dart';
import '../playback/shown_pace_readout.dart' show PaceRun;
import '../shortcuts/editor_action_icons.dart' show editorActionGlyph;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../text/app_strings.dart';
import '../../models/camera_instruction.dart';
import '../../models/cut_edges.dart';
import '../../models/cut_id.dart';
import '../../models/fx_basis.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/timeline_row_address.dart';
import '../../models/attached_layer_resolve.dart'
    show attachArrowPlacement, attachGroupRowsBySide;
import '../../models/attached_placement.dart';
import '../../models/layer.dart';
import '../../services/import/import_layer_spot.dart' show DroppedFiles;
import '../../services/audio/audio_peaks_extractor.dart';
import '../audio/sound_cannot_play.dart';
import '../dialogs/link_window.dart' show LinkKind;
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart' show LayerFxState;
import 'lane_graph.dart' show LaneGraphVerbs, LaneGraphsView;
import 'lane_graph_seats.dart' show LaneGraphLine;
import 'layer_timeline_display_adapter.dart';
import 'layer_rail_window.dart'
    show
        LayerRailExtent,
        LayerRailSplitter,
        layerRailFrameReserveExtent,
        layerRailMinimumWindowExtent;
import 'layer_drop_policy.dart'
    show LayerAreaSilhouette, layerAreaSilhouetteOf, rowsWithSilhouette;
import 'layer_timeline_grid.dart';
import 'property_lane_model.dart';
import 'timeline_cel_content_source.dart';
import 'timeline_cell_exposure_state.dart';
import 'layer_row_drag.dart' show TimelineRowDragHooks;
import 'timeline_current_row.dart';
import 'ruler_marker_layer.dart' show RulerMarkerHooks;
import 'timeline_cut_end_handle.dart';
import 'timeline_drag_preview.dart';
import 'timeline_exposure_comma_drag_policy.dart';
import 'timeline_frame_range_gesture.dart';
import 'timeline_grid_metrics.dart';
import 'layer_label_controls.dart' show LayerMarkEdit;
import 'layer_matte_link.dart' show LayerMatteHands;
import 'layer_color_dots.dart' show LayerColorOpener;
import 'layer_rail_columns.dart' show LayerKindMenu;
import '../widgets/app_icon_button.dart';
import 'timeline_command_bar.dart';
import 'timeline_double_tap.dart' show TimelineLabelDoubleClick;
import 'timeline_run_end_handles.dart';
import '../canvas/view_hand.dart';
import '../session/rail_legends.dart';
import '../sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import 'timeline_legend_menus.dart'
    show LayerLegendCallbacks;
import 'timeline_row_filter.dart';
import 'memo_token.dart' show Kept, keptWhileSame;
import 'timeline_view_cluster.dart';
import 'timeline_zoom_limits.dart';
import 'timeline_orientation.dart';
import 'timeline_ruler_cursor_overlay.dart' show ReadyRunsIn;
import 'timeline_section_policy.dart';
import 'xsheet_timeline_grid.dart';

import '../../models/project.dart' show defaultProjectSeLinesRead;
import '../../models/project_frame_rate.dart';
import 'frame_ruler_view.dart';
import 'row_picture.dart' show RowPictures;
import 'timeline_grid_hooks.dart';
import 'timeline_grid_legend.dart';
import 'timeline_layer_controls_header.dart' show LegendHeadingButton;

class TimelinePanel extends StatefulWidget {
  const TimelinePanel({
    super.key,
    required this.layers,
    required this.activeLayer,
    required this.frameCursor,
    this.frameReadySignal,
    this.revealSelectionTick,
    this.playbackFrame,
    this.stepsUntilShown,
    required this.playbackFrameCount,
    this.noriShiro,
    required this.exposureStateForLayer,
    this.celForLayer,
    this.celContent,
    required this.onSelectLayer,
    this.labelDoubleClick,
    required this.onSelectFrame,
    this.onSettledPress,
    this.onScrubFrame,
    this.onScrubEnd,
    this.onScrubPress,
    this.onActivateCell,
    this.instructionDefById,
    this.instructionCrossingTooltip,
    this.audioPeaksFor,
    this.soundCannotPlay,
    this.seClipMarkerTooltip,
    this.onDropMediaAssetOnSeBlock,
    this.onDropMediaAssetOnLayer,
    this.acceptsMediaAssetOnLayer,
    this.onHoverMediaAssetOnLayer,
    this.onLeaveMediaAssetOnLayer,
    this.onDropMediaAssetBetweenLayers,
    this.onToggleLayerMute,
    this.onLayerTotalVolumeChangeEnd,
    this.onOpenLayerReference,
    this.onOpenLayerLinks,
    this.onOpenCameraPath,
    this.layerSourceIsShortOf,
    this.layerMovieIsPastAllowance,
    required this.onAddLayer,
    required this.onToggleLayerVisibility,
    required this.onLayerOpacityChanged,
    this.onLayerOpacityChangeEnd,
    required this.onToggleLayerTimesheet,
    this.onToggleLayerClip,
    this.layerMatte,
    required this.onLayerMarkSelected,
    this.layerKindMenu,
    this.onOpenLayerColor,
    this.onToggleAttachSynced,
    this.layerFxStateOf,
    this.layerLinkPartnersOf,
    this.layerSyncPartnersOf,
    this.onToggleGroupFold,
    this.layerOnionSkinEnabledOf,
    this.onToggleLayerOnionSkin,
    this.displayedOnionSkinOn = false,
    this.onToggleLayerFx,
    this.commaDrag,
    this.rangeHooks,
    this.laneRange,
    this.currentRowHooks,
    this.rowDragHooks,
    this.onRowSelectionSpan,
    this.rowSelection,
    this.runEdit,
    this.readyRunsIn,
    required this.orientation,
    required this.onOrientationChanged,
    this.transport,
    this.paceRun,
    this.legendHeading,
    this.timelineActionToolbar,
    this.pixelsPerFrame = TimelinePanel.defaultPixelsPerFrame,
    this.onPixelsPerFrameChanged,
    this.pixelsPerFrameListenable,
    this.onZoomFit,
    this.rulerView = FrameRulerView.frames,
    this.sheetPages,
    this.onRulerViewChanged,
    this.timelineRailExtent,
    this.xsheetRailExtent,
    this.timelineFrameAxisOffset,
    this.xsheetFrameAxisOffset,
    this.timelineLayerAxisOffset,
    this.xsheetLayerAxisOffset,
    this.projectFrameRate = ProjectFrameRate.fps24,
    this.seLinesRead = defaultProjectSeLinesRead,
    this.expandedLaneLayerIds = const {},
    this.laneGraphs = LaneGraphsView.none,
    this.laneGraphVerbs,
    this.laneGraphsNow,
    this.laneGraphLineOf,
    this.laneOpenOf,
    this.laneGroupOnOf,
    this.layerEyeOnOf,
    this.layerOnTimesheetOf,
    this.layerClipsOf,
    this.groupFoldOpenOf,
    this.laneGroupOpenOf,
    this.onToggleLayerLanes,
    this.bigRowIds = const {},
    this.onToggleBigRow,
    this.bigRowOf,
    this.rowPictures,
    this.lanesForLayer,
    this.unionLaneForLayer,
    this.laneEdit,
    this.onToggleLaneGroup,
    this.onToggleLaneGroupEnabled,
    this.onSetLaneGroupBasis,
    this.onRasterizeLaneGroup,
    this.onResetLaneGroup,
    this.hiddenSections = const {},
    this.onToggleSection,
    this.pinnedSections = const {},
    this.onTogglePin,
    this.legend,
    this.legendHand,
    this.rowFilter = TimelineRowFilter.none,
    this.onSetRowFilter,
    this.attachFoldedRowIds = const {},
    this.visibilitySoloEnabled = false,
    this.opacityDragPreview,
    this.masterOpacityValue = 1.0,
    this.dragPreview,
    this.spillInLeadFrames = const {},
    this.cutId,
    this.cutEdges = CutEdges.none,
    this.cutEndDrag,
    this.rulerMarkers,
    this.substrateGeneration = '',
    this.memoAux = const TimelineRowMemoAux(),
    this.onLayerBlendModeSelected,
  });

  final List<Layer> layers;
  final ValueListenable<LayerId?> activeLayer;

  /// R27 #6: the layer label's blend-mode column.
  final void Function(LayerId layerId, LayerBlendMode mode)?
  onLayerBlendModeSelected;

  /// The session's edit-drag preview channel (comma/trim drags), consumed
  /// by both grids' row gates and cursor overlays.
  final ValueListenable<TimelineDragPreview?>? dragPreview;

  /// End-line drag hooks (UI-R18 #14), threaded to both grids: the red
  /// cut-end boundary grows a grip that end-trims the ACTIVE cut and the
  /// line follows the live trim preview. Null = display-only.
  final TimelineCutEndDragCallbacks? cutEndDrag;

  /// The cut's ruler markers (I-169), threaded to both grids' rulers.
  final RulerMarkerHooks? rulerMarkers;

  /// Sparse-row memo identity tokens (UI-R20 #4).
  final TimelineRowMemoAux memoAux;

  /// #29: the (project, cut) world the rows' resolvers answer from — see
  /// [TimelineRowCellsPainter.substrateGeneration].
  final String substrateGeneration;

  /// Track-owned rows whose display clone starts with a block spilling in
  /// from an earlier cut, each with how far into it the cut starts — see
  /// [TimelineGridHooks.spillInLeadFrames].
  final Map<LayerId, int> spillInLeadFrames;

  /// The cut the rows are seen in — [TimelineGridHooks.cutId].
  final CutId? cutId;

  /// The track's cut edges — [TimelineGridHooks.cutEdges].
  final CutEdges cutEdges;

  /// The frame cursor (editing playhead / playback position). Only the
  /// cursor-driven widgets subscribe — a tick never rebuilds the panel or
  /// its grids (the playback-performance architecture, both orientations).
  final ValueListenable<int> frameCursor;

  /// Repaints the rulers' cached-range green strip as frames warm.
  final Listenable? frameReadySignal;

  /// R5: the session's "bring the selection back into view" tick, handed
  /// to whichever grid this panel is showing.
  final ValueListenable<int>? revealSelectionTick;

  /// F-110: the playback position, or null while nothing plays — handed
  /// straight to both grids, which turn their frame axis a page at a time
  /// while it is running. See [TimelineGridHooks.playbackFrame].
  final ValueListenable<int?>? playbackFrame;

  /// How many steps on the playing run shows a frame of the cut — handed
  /// to both grids. See [TimelineGridHooks.stepsUntilShown].
  final int? Function(int frame)? stepsUntilShown;

  final int playbackFrameCount;

  /// How many frames the cut is DRAWN for (尺 + のりしろ) and the word the
  /// ruler spells across the difference — see [TimelineGridHooks.noriShiro].
  /// Null keeps the handle off.
  final TimelineNoriShiro Function()? noriShiro;
  final TimelineCellExposureState Function(Layer layer, int frameIndex)
  exposureStateForLayer;
  final CelForLayer? celForLayer;

  /// R26 #44: the unworked-block tint's fact source + its row-memo token
  /// (see [TimelineFrameRowsScrollBody]); null = no tint.
  /// R26 #44: the unworked-block tint's fact and its event.
  final TimelineCelContentSource? celContent;
  final ValueChanged<LayerId> onSelectLayer;

  /// See [TimelineGridHooks.labelDoubleClick].
  final TimelineLabelDoubleClick? labelDoubleClick;
  final ValueChanged<int> onSelectFrame;

  /// 🚨T10's second half: a press that turned out to be a TAP clears
  /// whatever was selected (유저: 「클릭하고 떼면 뭐든 비우게」). Both
  /// orientations get it, because the law is 「행이든 셀이든 동일」 and an
  /// x-sheet column is the same surface stood up.
  final VoidCallback? onSettledPress;

  /// Ruler-scrub path (both orientations): per-move frames go to
  /// [onScrubFrame] (cursor-only, no commit) and the release fires
  /// [onScrubEnd] to commit once. Null falls back to [onSelectFrame] per
  /// move (immediate-commit behavior).
  final ValueChanged<int>? onScrubFrame;
  final VoidCallback? onScrubEnd;

  /// The press that starts a ruler scrub (`FrameScrubSinks.pressed`).
  final VoidCallback? onScrubPress;

  /// Double-tap cell editor hook (SE label dialog), shared by both
  /// orientations.
  final void Function(LayerId layerId, int frameIndex)? onActivateCell;

  /// Resolves instruction ids to defs for CAM row chips.
  final CameraInstructionDef? Function(String instructionId)?
  instructionDefById;

  /// D26: crossing-fade warning resolver, both orientations (projected
  /// keys — the cut-local display clone).
  final String? Function(int spanStartKey)? instructionCrossingTooltip;

  /// Waveform peaks for SE rows' audio clips + the removal hook (both
  /// orientations; frames↔seconds via [projectFrameRate]).
  final AudioPeaks? Function(String filePath)? audioPeaksFor;

  /// Why an SE row's sound cannot be played
  /// ([TimelineGridHooks.soundCannotPlay]).
  final SoundCannotPlay? Function(String filePath)? soundCannotPlay;

  /// Clipped-take marker tooltip (REC1-D); null = markers off. Horizontal
  /// rows only for now — the xsheet's marker joins with its page work.
  final String? seClipMarkerTooltip;

  /// A media-browser sound dropped on an SE block, both orientations
  /// ([TimelineGridHooks.onDropMediaAssetOnSeBlock]).
  final void Function(LayerId layerId, int blockStartFrame, String path)?
  onDropMediaAssetOnSeBlock;

  /// A media-browser row dropped on a drawing layer; null refuses the drag.
  final void Function(LayerId layerId, int frameIndex, DroppedFiles dropped)?
  onDropMediaAssetOnLayer;

  /// Whether a file at a frame of a row can land there; null is yes.
  final bool Function(LayerId layerId, int frameIndex, DroppedFiles dropped)?
  acceptsMediaAssetOnLayer;

  /// Where a file being dragged STANDS on a row, per pointer step — what
  /// the silhouette is drawn from. It travels beside the accepts answer
  /// because they are two halves of one hover: whether it may land, and
  /// where it would.
  final void Function(LayerId layerId, int frameIndex, DroppedFiles dropped)?
  onHoverMediaAssetOnLayer;

  /// The file left the rows without being let go.
  final void Function()? onLeaveMediaAssetOnLayer;

  /// A media-browser row let go on the layer area, at a gap between rows;
  /// null refuses the drag.
  final void Function(List<Layer> displayLayers, int slot, DroppedFiles dropped)?
  onDropMediaAssetBetweenLayers;

  /// The S row's speaker — a mute toggle — and its Total bar's release,
  /// both orientations (F-577). Null hides each.
  final ValueChanged<LayerId>? onToggleLayerMute;
  final void Function(LayerId layerId, double share)?
  onLayerTotalVolumeChangeEnd;

  /// A reference row's file button, both orientations (미디어 배치 라운드
  /// 3). Null hides the button.
  final Future<void> Function(BuildContext anchorContext, LayerId layerId)?
  onOpenLayerReference;

  /// A linked row's badge, both orientations: the link window (I-25) — and
  /// a 동기컷's row's sync badge, its [LinkKind] the sync (I-150).
  final Future<void> Function(
    BuildContext anchorContext,
    LayerId layerId,
    LinkKind kind,
  )?
  onOpenLayerLinks;

  /// The camera row's path button, both orientations (I-89 ④).
  final Future<void> Function(BuildContext anchorContext)? onOpenCameraPath;

  /// Whether that row asks its file for more than the file can show.
  final bool Function(LayerId layerId)? layerSourceIsShortOf;

  /// Whether that row's movie is past the memory allowance.
  final bool Function(LayerId layerId)? layerMovieIsPastAllowance;

  final VoidCallback onAddLayer;
  final ValueChanged<LayerId> onToggleLayerVisibility;
  final void Function(LayerId layerId, double opacity) onLayerOpacityChanged;

  /// Commit-on-release hook (R4 #4); null keeps per-move writes.
  final void Function(LayerId layerId, double opacity)? onLayerOpacityChangeEnd;
  final ValueChanged<LayerId> onToggleLayerTimesheet;

  /// The clip toggle (I-92) of every row that can clip; null hides it.
  final ValueChanged<LayerId>? onToggleLayerClip;

  /// The matte button's hands ([TimelineGridHooks.layerMatte]); null hides
  /// it.
  final LayerMatteHands? layerMatte;
  final void Function(LayerId layerId, LayerMarkEdit edit) onLayerMarkSelected;

  /// What a row's type button turns it with (F-613); null leaves every
  /// row's press a pick of the row.
  final LayerKindMenu? layerKindMenu;

  /// What a press on one of a row's two colours opens, both orientations
  /// (`LayerColorDots`); null leaves them pictures.
  final LayerColorOpener? onOpenLayerColor;

  /// [TimelineGridHooks.onToggleAttachSynced].
  final ValueChanged<LayerId>? onToggleAttachSynced;

  /// The AE-style layer fx MASTER (R8: persisted, tri-state), both
  /// orientations;
  /// null hides it.
  final LayerFxState Function(LayerId layerId)? layerFxStateOf;

  /// Link badge (L4): the rows a layer shares its pictures with; null shows
  /// no badges.
  final List<String> Function(LayerId layerId)? layerLinkPartnersOf;

  /// The badge's 동기 lines (I-150-Q3); null shows none.
  final List<String> Function(LayerId layerId)? layerSyncPartnersOf;

  /// A folder is a LAYER: its eye, opacity, blend, fx switch, FX lanes and
  /// selection all arrive through the layer hooks above. R10 R3 took its
  /// last two of its own — rename went to the Layer ▾ menu it always
  /// shared, dissolve is waiting on the layer-label drag system — so only
  /// the members' twirl is left: the group fold's, a folder's and a base's
  /// one verb ([TimelineGridHooks.onToggleGroupFold]).
  final void Function(LayerId layerId, AttachedPlacement? side)?
  onToggleGroupFold;

  /// Per-layer onion skin (UI-R17 #5) — threaded to the horizontal grid's
  /// rail rows + legend (the xsheet rail keeps its compact control set).
  final bool Function(LayerId layerId)? layerOnionSkinEnabledOf;
  final ValueChanged<LayerId>? onToggleLayerOnionSkin;
  final bool displayedOnionSkinOn;
  final ValueChanged<LayerId>? onToggleLayerFx;

  /// Comma-drag hooks for the block edge grips, shared by both
  /// orientations; null hides the grips.
  final TimelineCommaDragCallbacks? commaDrag;

  /// The frame-range select/move hooks (UI-R8), shared by both
  /// orientations; null keeps rows display-only.
  final TimelineFrameRangeHooks? rangeHooks;

  /// The LANE selection domain's HOST hooks (UI-R23 #3 part 2), shared by
  /// both orientations; null keeps lane bands display-only.
  final TimelineLaneRangeHooks? laneRange;

  /// Which row the frame-axis verbs act on, and the label press that moves
  /// it (R10 #19's rail half) — one bundle for both orientations, so the
  /// sheet cannot end up with a different answer than the rail.
  final TimelineCurrentRowHooks? currentRowHooks;

  /// The row-order drag (P2b). The horizontal rail takes it today; the
  /// sheet's stood-up headers are the same widget and follow.
  final TimelineRowDragHooks? rowDragHooks;

  /// ⑨: the row SELECT drag's span, in the rail's own display rows.
  final void Function(List<TimelineDisplayRow> rows, int rowDelta)?
  onRowSelectionSpan;

  /// ⑨: the rows currently selected, as ADDRESSES — heard by the bands
  /// that draw them ([TimelineGridHooks.rowSelection]).
  ///
  /// 🚨T1 — this used to be a `Set<LayerId>`, which cannot spell a lane row
  /// or an fx header. T5 made both selectable, so the loss ③ found inside the
  /// span would have reappeared here: selected, and not drawn.
  final ValueListenable<List<TimelineRowAddress>>? rowSelection;

  /// The run-edge [+]/[↻] handle hooks (UI-R8), both orientations; null
  /// hides the handles.
  final TimelineRunEditCallbacks? runEdit;

  /// Cached-range resolver for the green strip (horizontal ruler and the
  /// X-sheet frame rail).
  final ReadyRunsIn? readyRunsIn;

  final TimelineOrientation orientation;
  final ValueChanged<TimelineOrientation> onOrientationChanged;

  /// The panel's transport, at the start of its bar's left group
  /// ([TimelineCommandBar.transport]).
  final Widget? transport;

  /// The run whose pace its bar writes ([TimelineViewCluster.run]).
  final PaceRun? paceRun;

  /// The button the legend's heading is — the cut list, which names the
  /// cut the panel's playhead stands in (I-154: 「현재컷 이름을 여기로
  /// 옮겨서」); null keeps the rows' heading words.
  final LegendHeadingButton? legendHeading;

  final Widget? timelineActionToolbar;

  /// Frame-axis zoom, a continuous value in pixels per frame; the shared
  /// range ([TimelineZoomLimits]) covers the storyboard's overview zooms and
  /// the timeline's classic cell width alike. The X-sheet's frame row
  /// height scales proportionally so its classic geometry sits at the same
  /// default.
  // 48 → 24 (R-toolbar slim round): the zoom slider's 100% now reads the
  // CSP/TVPaint-density default. ↩️The 100% moved to 19.2 with F-403
  // ([TimelineZoomLimits.referencePixelsPerFrame]), which is where a cut
  // opens; this is the cell a panel is laid out at when its host names no
  // zoom.
  static const double defaultPixelsPerFrame =
      TimelineZoomLimits.defaultPixelsPerFrame;

  /// The shortest this panel is laid out at — the floor the dock splitter
  /// stops on and the tab shell's minimum content height.
  ///
  /// The user's rule (2026-08-02): shrinking the panel shrinks the BODY,
  /// and the body stops at TWO ROWS. Two is the same number the frame area
  /// reserves ([layerRailFrameReserveExtent]) and for the same reason — the
  /// vertical scrollbar's thumb has a 32px minimum, so a body shorter than
  /// that becomes one solid bar with nowhere to travel.
  ///
  /// Everything else in the column is chrome that does NOT shrink: the
  /// command bar, the grid's frame ruler, and the pinned bottom scrollbar
  /// row. That bottom row is what the user watched disappear.
  static const double minPanelHeight =
      TimelineCommandBar.height +
      timelineFrameRulerExtent +
      2 * timelineLayerRowHeight +
      timelineBottomScrollbarRailHeight;

  /// The x-sheet's floor, which is NOT the timeline's even though they
  /// share a tab.
  ///
  /// Stood on its side the sheet spends the panel's HEIGHT on what the
  /// timeline spends its width on: the rail. Its column-header block is the
  /// timeline's layer rail turned vertical, so the number that governs it
  /// is [layerRailMinimumWindowExtent] — the leading control cluster plus
  /// the first character of a name, the same floor the rail splitter obeys
  /// on both surfaces.
  ///
  /// Measured, not assumed: at the timeline's 154 the sheet does not
  /// overflow, but its header window lands at 31px. That is under the 32px
  /// thumb minimum, so the rail scrollbar fills its lane with nowhere to
  /// travel AND the splitter's ceiling collapses — 405px of header is
  /// hidden behind a control that says there is nothing to scroll. The
  /// panel fits and is useless, which is not what the floor is for.
  ///
  /// Below the header block sit the layer-axis scrollbar strip, the rail
  /// splitter, and the frame area's own two-cell reserve — two cells at the
  /// default zoom, which is how [layerRailFrameReserveExtent] states it.
  static const double minSheetPanelHeight =
      TimelineCommandBar.height +
      timelineBottomScrollbarRailHeight +
      layerRailMinimumWindowExtent +
      LayerRailSplitter.thickness +
      layerRailFrameReserveExtent;

  /// The two floors above where the panel is shown: the command bar grows
  /// with the OS text size ([TimelineCommandBar.heightIn]), and a floor
  /// that did not grow with it would let the dock cut the grid under it.
  ///
  /// …and the timeline's floor holds THREE rows of the grid — the ruler is
  /// one row thick and the body keeps two — which grow with their words too
  /// ([timelineLayerRowGrowthIn], text-scale-rail-rows).
  static double minPanelHeightIn(BuildContext context) =>
      minPanelHeight +
      TimelineCommandBar.growthIn(context) +
      3 * timelineLayerRowGrowthIn(context);

  static double minSheetPanelHeightIn(BuildContext context) =>
      minSheetPanelHeight + TimelineCommandBar.growthIn(context);

  /// The ACTIVE view's zoom (the host routes it to the timeline or the
  /// storyboard value depending on the shown mode).
  final double pixelsPerFrame;
  final ValueChanged<double>? onPixelsPerFrameChanged;

  /// The zoom as it stands, which [onPixelsPerFrameChanged] writes — what a
  /// notch and a pinch on the grid step from (`SheetZoom`); none, and they
  /// zoom nothing.
  ///
  /// 🚨A STEP BUILDS NO PANEL (F-658 ③, the conte's law): the grids hear it
  /// themselves and lay their frames again, and the bar's readout hears it
  /// ([atTheZoom]) — [pixelsPerFrame] is where a grid built stands until a
  /// step.
  final ValueListenable<double>? pixelsPerFrameListenable;

  /// The zoom fit beside the zoom (I-111) — the host's
  /// ([TimelineViewCluster.onZoomFit]).
  final VoidCallback? onZoomFit;

  /// How the frame rulers count (I-81), shared by the timeline's axes and
  /// the storyboard cut totals (conte-sheet `s+ff` notation).
  final FrameRulerView rulerView;
  final ValueChanged<FrameRulerView>? onRulerViewChanged;

  /// The pages of the open cut's X-sheet — where the page view's rulers
  /// start again; null with no cut open.
  final TimelineRulerPages? sheetPages;

  /// The two grids' rail windows. SEPARATE by the user's decision: the
  /// sheet's stood-up header block and the timeline's rail are sized
  /// independently, and R6's "the sheet derives its header from the
  /// timeline's rail width" is retired with them.
  final LayerRailExtent? timelineRailExtent;
  final LayerRailExtent? xsheetRailExtent;

  /// Where each grid's FRAME axis stands — kept by the host beside the rail
  /// windows so it outlives a fold (F-143). One per grid, like the rails:
  /// the two axes run in different directions at different zooms, and
  /// switching between them has never carried a position across.
  final ValueNotifier<double>? timelineFrameAxisOffset;
  final ValueNotifier<double>? xsheetFrameAxisOffset;

  /// Where each grid's LAYER axis stands — the project's (F-267), one per
  /// grid for the same reason the frame axes are.
  final ValueNotifier<double>? timelineLayerAxisOffset;
  final ValueNotifier<double>? xsheetLayerAxisOffset;

  final ProjectFrameRate projectFrameRate;

  /// Whether the SE blocks show their lines in kana — the project's
  /// (`Project.seLinesRead`, I-223).
  final bool seLinesRead;

  /// AE-style property lanes (twirl-down rows under a layer): expansion
  /// state, toggle and the generic lane provider.
  final Set<LayerId> expandedLaneLayerIds;

  /// Forwarded to the grids — see [TimelineGridHooks.laneGraphs] and its
  /// live read [TimelineGridHooks.laneGraphsNow],
  /// [TimelineGridHooks.laneGraphVerbs] and
  /// [TimelineGridHooks.laneGraphLineOf].
  final LaneGraphsView laneGraphs;
  final LaneGraphVerbs? laneGraphVerbs;
  final LaneGraphsView Function()? laneGraphsNow;
  final LaneGraphLine? Function(String key)? laneGraphLineOf;

  /// Forwarded to the grids — a LIVE read of the twirl state. See
  /// [LayerTimelineGrid.laneOpenOf].
  final bool Function(LayerId layerId)? laneOpenOf;

  /// Forwarded to the grids — see [LayerTimelineGrid.laneGroupOnOf].
  final bool? Function(LayerId layerId, String headerLaneId)? laneGroupOnOf;

  /// Forwarded to the grids — see [LayerTimelineGrid.layerEyeOnOf].
  final bool Function(LayerId layerId)? layerEyeOnOf;

  /// Forwarded to the grids — see [TimelineGridHooks.layerOnTimesheetOf].
  final bool Function(LayerId layerId)? layerOnTimesheetOf;

  /// Forwarded to the grids — see [TimelineGridHooks.layerClipsOf].
  final bool Function(LayerId layerId)? layerClipsOf;

  /// Forwarded to the grids — see [TimelineGridHooks.groupFoldOpenOf].
  final bool Function(LayerId layerId, AttachedPlacement? side)?
  groupFoldOpenOf;

  /// Forwarded to the grids — see [TimelineGridHooks.laneGroupOpenOf].
  final bool Function(LayerId layerId, String headerLaneId)? laneGroupOpenOf;
  final ValueChanged<LayerId>? onToggleLayerLanes;

  /// Forwarded to the grids — see [TimelineGridHooks.bigRowIds] (I-187).
  final Set<LayerId> bigRowIds;
  final ValueChanged<LayerId>? onToggleBigRow;
  final bool Function(LayerId layerId)? bigRowOf;

  /// Forwarded to the grids — see [TimelineGridHooks.rowPictures].
  final RowPictures? rowPictures;
  final List<PropertyLaneRow> Function(Layer layer)? lanesForLayer;

  /// The union-summary provider (the CAMERA row's key markers, B4) — see
  /// [TimelineFrameRowsScrollBody.unionLaneForLayer].
  final PropertyLaneRow? Function(Layer layer)? unionLaneForLayer;

  final PropertyLaneEditCallbacks? laneEdit;

  /// Group headers: tapping twirls the group's member lanes (AE collapse),
  /// both orientations.
  final void Function(Layer layer, PropertyLaneRow lane)? onToggleLaneGroup;

  /// The group header's own ON/OFF switch (R6), forwarded to the lane rows.
  final void Function(Layer layer, PropertyLaneRow lane)?
  onToggleLaneGroupEnabled;

  /// The group header's basis chip (I-120-Q10), forwarded to the lane rows.
  final void Function(Layer layer, PropertyLaneRow lane, FxBasis basis)?
  onSetLaneGroupBasis;

  /// The group header's RASTERIZE (I-120), forwarded to the lane rows.
  final LaneGroupPress? onRasterizeLaneGroup;

  /// The group header's RESET (R5), forwarded to the lane rows.
  final LaneGroupPress? onResetLaneGroup;

  /// SE/camera sections folded to stub rows (columns in the X-sheet), and
  /// the gutter/header toggle. Shared by both orientations.
  final Set<TimelineSection> hiddenSections;

  /// Folds/unfolds a hideable section (the legend corner's sections cell).
  final ValueChanged<TimelineSection>? onToggleSection;

  /// The sections pinned to the top of the rows (columns at the X-sheet's
  /// end), and the pin's press (F-689). Shared by both orientations.
  final Set<TimelineSection> pinnedSections;
  final ValueChanged<TimelineSection>? onTogglePin;

  /// The rail legend's bulk commands (horizontal timeline only).
  final LayerLegendCallbacks? legend;

  /// Where this panel holds up the menus its legend header opens, for a key
  /// (I-40) — the grid's, written as it builds them.
  final ViewHand<RailLegendHold>? legendHand;

  /// The rail's row filter and its editor (R2); shared by both orientations.
  final TimelineRowFilter rowFilter;
  final ValueChanged<TimelineRowFilter>? onSetRowFilter;

  /// The rows the attach folds take off the screen (UI-R20 #9), shared by
  /// both orientations ([TimelineGridHooks.attachFoldedRowIds]).
  final Set<LayerId> attachFoldedRowIds;

  /// Whether the visibility solo mode is engaged (legend eye state color).
  final bool visibilitySoloEnabled;

  /// The session's live opacity-drag preview + the master bar's resting
  /// value (UI-R6 #2).
  final ValueListenable<({Set<LayerId> layerIds, double opacity})?>?
  opacityDragPreview;
  final double masterOpacityValue;

  @override
  State<TimelinePanel> createState() => _TimelinePanelState();
}

class _TimelinePanelState extends State<TimelinePanel> {
  /// The pieces this panel keeps across its host's rebuilds (F-244 ⑧).
  final Map<Type, Kept<TimelineViewClusterFacts>> _kept = {};

  /// The legend's menus go with the panel, not with a grid: a turn to the
  /// other orientation builds the other grid's header, which tells its
  /// menus, before the grid it replaces goes — and a grid that took its
  /// menus with it took the new header's (F-408 ②). And a panel built anew
  /// comes up before this one goes, so this one puts down only its own
  /// ([ViewHand] — card `rail-legend-menus-lost-to-an-old-goodbye`).
  final RailLegendHold _legend = RailLegendHold();
  late final ViewHand<RailLegendHold>? _legendKeeper = widget.legendHand;

  @override
  void initState() {
    super.initState();
    _legendKeeper?.up(_legend);
  }

  @override
  void dispose() {
    _legendKeeper?.down(_legend);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final horizontalLayers = horizontalLayerDisplayOrder(widget.layers);
    // The attach arrow is resolved HERE and handed down as a resolver: an
    // organizer folder's direction is its stack position against its base,
    // and `widget.layers` is the only list in this subtree that is still
    // the MODEL order. Both grids below get a display order — the
    // horizontal one reversed — so computing it there points the arrow the
    // wrong way on that surface alone (R10 R3).
    final attachArrows = <LayerId, AttachedPlacement>{};
    for (final layer in widget.layers) {
      final placement = attachArrowPlacement(layer, widget.layers);
      if (placement != null) {
        attachArrows[layer.id] = placement;
      }
    }
    // The fold halves read the same order, here for the same reason (I-175).
    final attachGroups = attachGroupRowsBySide(widget.layers);
    final showToolbar = widget.timelineActionToolbar != null;

    // text-scale-rail-rows / -columns ([timelineRailMetricsIn]): a sheet
    // column is a row stood up, so it widens by the row's growth, as does
    // the sheet's frame-number rail (the ruler's thickness); stood up on
    // the sheet, the header block grows by the columns'.
    final rail = timelineRailMetricsIn(context);

    // The slider value is the frame-axis extent for BOTH orientations.
    //
    // R10 R6: this used to scale the sheet by 36/24, because the sheet's
    // frame row was its own hand-typed number. A frame row is a frame cell
    // turned on its side now, so the ratio is 1 and the zoom means the same
    // thing on both surfaces — one slider position, one frame extent.
    final horizontalMetrics = rail.copyWith(
      frameCellWidth: widget.pixelsPerFrame,
    );
    final xsheetMetrics = XSheetTimelineGrid.defaultMetrics.copyWith(
      frameCellWidth: widget.pixelsPerFrame,
      layerRowHeight: rail.layerRowHeight,
      layerControlsWidth: rail.layerRowHeight,
      railColumns: rail.railColumns,
    );
    final collapsed = PanelCollapsedScope.of(context);

    // ONE bundle for both grids — see [TimelineGridHooks].
    final hooks = TimelineGridHooks(
      activeLayer: widget.activeLayer,
      dragPreview: widget.dragPreview,
      frameCursor: widget.frameCursor,
      frameReadySignal: widget.frameReadySignal,
      revealSelectionTick: widget.revealSelectionTick,
      playbackFrame: widget.playbackFrame,
      stepsUntilShown: widget.stepsUntilShown,
      playbackFrameCount: widget.playbackFrameCount,
      noriShiro: widget.noriShiro,
      exposureStateForLayer: widget.exposureStateForLayer,
      celForLayer: widget.celForLayer,
      celContent: widget.celContent,
      onSelectLayer: widget.onSelectLayer,
      labelDoubleClick: widget.labelDoubleClick,
      onSelectFrame: widget.onSelectFrame,
      onSettledPress: widget.onSettledPress,
      onScrubFrame: widget.onScrubFrame,
      onScrubEnd: widget.onScrubEnd,
      onScrubPress: widget.onScrubPress,
      onActivateCell: widget.onActivateCell,
      instructionDefById: widget.instructionDefById,
      instructionCrossingTooltip: widget.instructionCrossingTooltip,
      audioPeaksFor: widget.audioPeaksFor,
      soundCannotPlay: widget.soundCannotPlay,
      seClipMarkerTooltip: widget.seClipMarkerTooltip,
      projectFrameRate: widget.projectFrameRate,
      seLinesRead: widget.seLinesRead,
      rulerView: widget.rulerView,
      sheetPages: widget.sheetPages,
      onRulerViewChanged: widget.onRulerViewChanged,
      onPixelsPerFrameChanged: widget.onPixelsPerFrameChanged,
      pixelsPerFrameListenable: widget.pixelsPerFrameListenable,
      onDropMediaAssetOnSeBlock: widget.onDropMediaAssetOnSeBlock,
      onDropMediaAssetOnLayer: widget.onDropMediaAssetOnLayer,
      acceptsMediaAssetOnLayer: widget.acceptsMediaAssetOnLayer,
      onHoverMediaAssetOnLayer: widget.onHoverMediaAssetOnLayer,
      onLeaveMediaAssetOnLayer: widget.onLeaveMediaAssetOnLayer,
      onDropMediaAssetBetweenLayers: widget.onDropMediaAssetBetweenLayers,
      onToggleLayerMute: widget.onToggleLayerMute,
      onLayerTotalVolumeChangeEnd: widget.onLayerTotalVolumeChangeEnd,
      onOpenLayerReference: widget.onOpenLayerReference,
      onOpenLayerLinks: widget.onOpenLayerLinks,
      onOpenCameraPath: widget.onOpenCameraPath,
      layerSourceIsShortOf: widget.layerSourceIsShortOf,
      layerMovieIsPastAllowance: widget.layerMovieIsPastAllowance,
      attachArrowPlacementOf: (layerId) => attachArrows[layerId],
      attachGroups: attachGroups,
      onToggleLayerClip: widget.onToggleLayerClip,
      layerMatte: widget.layerMatte,
      onToggleLayerVisibility: widget.onToggleLayerVisibility,
      onLayerOpacityChanged: widget.onLayerOpacityChanged,
      onLayerOpacityChangeEnd: widget.onLayerOpacityChangeEnd,
      onToggleLayerTimesheet: widget.onToggleLayerTimesheet,
      onLayerMarkSelected: widget.onLayerMarkSelected,
      layerKindMenu: widget.layerKindMenu,
      onOpenLayerColor: widget.onOpenLayerColor,
      onToggleAttachSynced: widget.onToggleAttachSynced,
      layerFxStateOf: widget.layerFxStateOf,
      layerLinkPartnersOf: widget.layerLinkPartnersOf,
      layerSyncPartnersOf: widget.layerSyncPartnersOf,
      onToggleGroupFold: widget.onToggleGroupFold,
      onToggleLayerFx: widget.onToggleLayerFx,
      layerOnionSkinEnabledOf: widget.layerOnionSkinEnabledOf,
      onToggleLayerOnionSkin: widget.onToggleLayerOnionSkin,
      commaDrag: widget.commaDrag,
      rangeHooks: widget.rangeHooks,
      laneRange: widget.laneRange,
      currentRowHooks: widget.currentRowHooks,
      rowDragHooks: widget.rowDragHooks,
      onRowSelectionSpan: widget.onRowSelectionSpan,
      rowSelection: widget.rowSelection,
      runEdit: widget.runEdit,
      readyRunsIn: widget.readyRunsIn,
      expandedLaneLayerIds: widget.expandedLaneLayerIds,
      laneGraphs: widget.laneGraphs,
      laneGraphVerbs: widget.laneGraphVerbs,
      laneGraphsNow: widget.laneGraphsNow,
      laneGraphLineOf: widget.laneGraphLineOf,
      laneOpenOf: widget.laneOpenOf,
      laneGroupOnOf: widget.laneGroupOnOf,
      onToggleLayerLanes: widget.onToggleLayerLanes,
      bigRowIds: widget.bigRowIds,
      onToggleBigRow: widget.onToggleBigRow,
      bigRowOf: widget.bigRowOf,
      rowPictures: widget.rowPictures,
      lanesForLayer: widget.lanesForLayer,
      unionLaneForLayer: widget.unionLaneForLayer,
      laneEdit: widget.laneEdit,
      onToggleLaneGroup: widget.onToggleLaneGroup,
      onToggleLaneGroupEnabled: widget.onToggleLaneGroupEnabled,
      onSetLaneGroupBasis: widget.onSetLaneGroupBasis,
      onRasterizeLaneGroup: widget.onRasterizeLaneGroup,
      onResetLaneGroup: widget.onResetLaneGroup,
      hiddenSections: widget.hiddenSections,
      pinnedSections: widget.pinnedSections,
      rowFilter: widget.rowFilter,
      // The legend over either grid's rail (F-408 ②).
      legend: TimelineGridLegend(
        verbs: widget.legend,
        heading: widget.legendHeading,
        onMenus: (menus) => _legend.menus = menus,
        onToggleSection: widget.onToggleSection,
        onTogglePin: widget.onTogglePin,
        visibilitySoloEnabled: widget.visibilitySoloEnabled,
        displayedOpacity: widget.masterOpacityValue,
        displayedOnionSkinOn: widget.displayedOnionSkinOn,
      ),
      attachFoldedRowIds: widget.attachFoldedRowIds,
      opacityDragPreview: widget.opacityDragPreview,
      spillInLeadFrames: widget.spillInLeadFrames,
      cutId: widget.cutId,
      cutEdges: widget.cutEdges,
      cutEndDrag: widget.cutEndDrag,
      rulerMarkers: widget.rulerMarkers,
      substrateGeneration: widget.substrateGeneration,
      memoAux: widget.memoAux,
      onLayerBlendModeSelected: widget.onLayerBlendModeSelected,
      layerEyeOnOf: widget.layerEyeOnOf,
      layerOnTimesheetOf: widget.layerOnTimesheetOf,
      layerClipsOf: widget.layerClipsOf,
      groupFoldOpenOf: widget.groupFoldOpenOf,
      laneGroupOpenOf: widget.laneGroupOpenOf,
    );
    return Material(
      color: colorScheme.surfaceContainerHighest,
      // Height comes from the hosting panel region (the tab group).
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ONE command-bar row (R-toolbar round), and now literally the
          // same widget the storyboard mounts: the host's transport and its
          // action toolbar from its start (F-491), and the shared view
          // cluster at its end (F-463).
          TimelineCommandBar(
            transport: widget.transport,
            leading: showToolbar ? widget.timelineActionToolbar : null,
            // The facts typed at the call: inferred, a field missing from
            // them compiles and throws at the first build instead.
            cluster: atTheZoom(
              widget.pixelsPerFrameListenable,
              fallback: widget.pixelsPerFrame,
              build: (pixelsPerFrame) =>
                  keptWhileSame<Type, TimelineViewClusterFacts>(
                    _kept,
                    TimelineViewCluster,
                    (
                      projectFrameRate: widget.projectFrameRate,
                      pixelsPerFrame: pixelsPerFrame,
                      onPixelsPerFrameChanged: widget.onPixelsPerFrameChanged,
                      onZoomFit: widget.onZoomFit,
                      // Its cut's name is the legend's heading (I-154).
                      cutName: null,
                      run: widget.paceRun,
                      // The orientation toggle below: what it shows, and
                      // where its press goes.
                      trailing: widget.orientation,
                    ),
                    () => TimelineViewCluster(
                      projectFrameRate: widget.projectFrameRate,
                      pixelsPerFrame: pixelsPerFrame,
                      onPixelsPerFrameChanged: widget.onPixelsPerFrameChanged,
                      onZoomFit: widget.onZoomFit,
                      run: widget.paceRun,
                      trailing: [
                        TimelineOrientationToggle(
                          orientation: widget.orientation,
                          onChanged: widget.onOrientationChanged,
                        ),
                      ],
                    ),
                  ),
            ),
          ),
          // ★COLLAPSED = the command bar and nothing else (유저 확정,
          // 2026-08-10: 「접으면 버튼행만 남는다」) — and the grid is not
          // built while it is folded (유저 2026-10-14: 「열려있을때만
          // 지어지는게 맞는구조」 · 「이건 모든 패널 공통적인 사항이야」). Its
          // scroll positions are the workspace's ([timelineFrameAxisOffset]
          // and the rest), which the folded row turns, so the grid
          // opens where the axis stands on its first frame. ↩️It went
          // OFFSTAGE to keep its positions, caches and subtree through a
          // fold — laid out, never painted, and following the axis while
          // hidden.
          //
          // The `Expanded` stays, and it is what makes the arithmetic work
          // out: at the collapsed height the bar takes the whole column and
          // this gets zero.
          Expanded(
            child: collapsed
                ? const SizedBox.shrink()
                : _whereTheSilhouetteStands(
                    () => widget.orientation == TimelineOrientation.horizontal
                        ? LayerTimelineGrid(
                            hooks: hooks,
                            layers: horizontalLayers,
                            railExtent: widget.timelineRailExtent,
                            frameAxisOffset: widget.timelineFrameAxisOffset,
                            layerAxisOffset: widget.timelineLayerAxisOffset,
                            metrics: horizontalMetrics,
                          )
                        : XSheetTimelineGrid(
                            hooks: hooks,
                            layers: xsheetLayerDisplayOrder(widget.layers),
                            railExtent: widget.xsheetRailExtent,
                            frameAxisOffset: widget.xsheetFrameAxisOffset,
                            layerAxisOffset: widget.xsheetLayerAxisOffset,
                            metrics: xsheetMetrics,
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  /// [grid], built again when the silhouette a file over the layer area
  /// stands as moves — and only then: the preview channel steps per pointer
  /// move, and keeping the grids off it is what the scoped channel is for
  /// ([TimelinePanel.dragPreview]). ONE gate for both grids, so the rail
  /// and the sheet cannot stand it at different gaps.
  ///
  /// ⚠️The grids read the silhouette off the channel themselves
  /// ([rowsWithSilhouette]) rather than being handed this slice: a value
  /// both grids take rides their one bundle (`one_grid_hooks_test`), and
  /// the channel is already in it. What they read there IS this slice —
  /// the one function answers both ([layerAreaSilhouetteOf]).
  Widget _whereTheSilhouetteStands(Widget Function() grid) {
    final preview = widget.dragPreview;
    if (preview == null) {
      return grid();
    }
    return SlicedListenableBuilder<LayerAreaSilhouette?>(
      listenable: preview,
      slice: () => layerAreaSilhouetteOf(preview.value),
      builder: (context, _) => grid(),
    );
  }
}

/// The timeline's ⇄ X-sheet: the view cluster's last button, on the
/// panel's bar and on the bar a gap shows with no panel (`TimelineTabHost`).
///
/// R26 #42's standard button, like every other control on this bar. It was
/// the last plain Material `IconButton` here — a 24px glyph in 8px of
/// padding, which made the timeline's bar 18px taller than the storyboard's
/// and then got written down as the bar's measured height.
class TimelineOrientationToggle extends StatelessWidget {
  const TimelineOrientationToggle({
    super.key,
    required this.orientation,
    required this.onChanged,
  });

  final TimelineOrientation orientation;
  final ValueChanged<TimelineOrientation> onChanged;

  @override
  Widget build(BuildContext context) => AppIconButton(
    keyValue: 'timeline-orientation-toggle-button',
    // ↩️「Show X-sheet」 and 「Show timeline」 stood here in English in every
    // language until I-40 (10-09).
    tooltip: orientation == TimelineOrientation.horizontal
        ? AppText.strings.tlShowXSheet
        : AppText.strings.tlShowTimeline,
    shortcuts: const [EditorActionIds.timelineOrientationToggle],
    onPressed: () => onChanged(orientation.toggled),
    icon: editorActionGlyph(EditorActionIds.timelineOrientationToggle)!,
  );
}
