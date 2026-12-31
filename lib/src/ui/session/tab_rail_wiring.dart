import 'package:flutter/foundation.dart' show ValueChanged, immutable;
import 'package:flutter/widgets.dart' show BuildContext, ValueNotifier;

import '../../core/set_toggle.dart';
import '../../models/attached_layer_resolve.dart' show AttachStands;
import '../../models/attached_placement.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/movie_cel.dart' show isMovieReference;
import '../../models/timeline_row_address.dart'
    show LaneRowAddress, LayerRowAddress;
import '../../models/working_panel.dart';
import '../brush/transform_tool_options.dart';
import '../camera/camera_path_settings_rows.dart' show showCameraPathSettings;
import '../editor_session_manager.dart';
import '../media/media_pool_chooser.dart' show MediaFileChooser;
import '../storyboard_playhead_mapping.dart' show seekStoryboardGlobalFrame;
import '../timeline/lane_graph.dart' show LaneGraphVerbs, LaneGraphsView;
import '../timeline/layer_color_window.dart';
import '../timeline/layer_link_window.dart';
import '../timeline/layer_name_commands.dart' show renameOnLabelDoubleClick;
import '../timeline/layer_reference_popover.dart';
import '../timeline/layer_row_drag.dart' show TimelineRowDragHooks;
import '../timeline/movie_source_shortfall.dart';
import '../timeline/property_lane_model.dart'
    show PropertyLaneRow, laneGroupKey;
import '../timeline/row_picture.dart' show RowPictures;
import '../timeline/session_lane_callbacks.dart';
import '../timeline/timeline_current_row.dart';
import '../timeline/timeline_grid_hooks.dart';
import '../timeline/timeline_lane_label.dart';
import '../timeline/timeline_row_filter.dart';
import '../timeline/timeline_section_policy.dart';
import 'session_row_button_presses.dart';

/// What a row's twirl opens in a place whose rows hold something other than
/// their lanes under them — the layer panel's cels: which rows [has] any,
/// which stand [open] as the place was built and as they stand now
/// ([isOpen]), and the press.
typedef RowsUnder = ({
  bool Function(Layer layer) has,
  Set<LayerId> open,
  bool Function(LayerId layer) isOpen,
  ValueChanged<LayerId> toggle,
});

/// The place [TabRailWiring.rows] stand in, said by its host: [lanesOf] the
/// lanes a layer opens, [rowDragHooks] its host's one
/// (`sessionRowDragHooks`), [attach] what its attach rows are to their
/// bases — none from a host whose panel reads it off its layers itself.
///
/// [under] is what a row's twirl opens where it is not its lanes. A place
/// that shows every row's picture on its line has no [bigRows].
typedef RailRowsPlace = ({
  List<PropertyLaneRow> Function(Layer layer) lanesOf,
  TimelineRowDragHooks rowDragHooks,
  MediaFileChooser? chooseReferenceFile,
  ValueNotifier<TransformToolOptions>? transformOptions,
  AttachStands attach,
  RowsUnder? under,
  bool bigRows,
});

/// THE RAIL AS A TAB TAKES IT: [EditorSessionManager.railView] as it stands
/// when this is made — the twirls, the header graphs, the hidden sections,
/// the row filter, the folded attach groups — and the verbs that turn it.
/// The timeline's tab and the conte's take the same: they show one rail's
/// view (R5 #9 the filter, F-199 the sections, I-73 the folds and twirls,
/// I-89 ① the graphs).
///
/// 🗣️tests-hand-roll-the-tab-hosts-Q1 b (유저 2026-10-25: 「배선을 lib 한
/// 곳으로」). The workspace wrote this wiring once per tab; the two test
/// harnesses wrote it again, the conte's without the filter or the
/// sections; seventy test files wrote a part of it, most of them none —
/// a tab nobody shows. A host takes this or is not built.
///
/// Read when made: a tab is built again when the view moves
/// ([RailView.drawn]), and takes the view of that build.
@immutable
class TabRailWiring {
  TabRailWiring.of(this._session, {this.pictures})
    : expandedLaneLayerIds = _session.railView.expandedLaneLayerIds.value,
      expandedLaneGroupKeys = _session.railView.expandedLaneGroupKeys.value,
      laneGraphs = _session.railView.laneGraphs.value,
      bigRowIds = _session.railView.bigRowIds.value,
      hiddenSections = _session.railView.hiddenSections.value,
      pinnedSections = _session.railView.pinnedSections.value,
      conteWordsShown = _session.railView.conteWordsShown.value,
      rowFilter = _session.railView.rowFilter.value,
      attachFoldedRowIds =
          _session.railView.attachFoldedRowIds.value;

  final EditorSessionManager _session;

  /// The rows' buttons as a press asks them — across the row selection when
  /// the pressed row is in it (I-32).
  SessionRowButtonPresses get _presses => SessionRowButtonPresses(_session);

  /// The rows whose property lanes are twirled down.
  final Set<LayerId> expandedLaneLayerIds;
  void toggleLayerLanes(LayerId pressed) => _presses.toggleLanes(pressed);

  /// The lane GROUPS twirled open in them, by `laneGroupKey`.
  final Set<String> expandedLaneGroupKeys;
  void toggleLaneGroup(String groupKey) => _presses.toggleLaneGroup(groupKey);

  /// What lane labels hear ([timelineLaneLabel]) — the timeline's rail and
  /// sheet, and the effects panel's (I-199), which shows the same rows:
  /// [lanesOf] the lanes a layer opens, [transformOptions] the transform
  /// tool's (a Scale lane's link, [sessionLaneEditCallbacks]).
  ///
  /// Two questions, two answers: [frameIsGlobal] is the axis the labels'
  /// frames are on — a cut's own, or the track's (a V row's chain, whose
  /// keys are global, R4b) — and [standIn] the panel a lane pressed is
  /// stood on in.
  TimelineLaneLabelHooks laneLabels(
    BuildContext context, {
    required bool frameIsGlobal,
    required WorkingPanel standIn,
    required List<PropertyLaneRow> Function(Layer layer) lanesOf,
    required ValueNotifier<TransformToolOptions>? transformOptions,
  }) {
    final session = _session;
    final groups = sessionLaneGroupVerbs(context, session);
    return (
      lanesOf: lanesOf,
      dragPreview: session.dragPreview,
      frameCursor: frameIsGlobal
          ? session.playheadCursors.trackFrame
          : session.playheadCursors.cutFrame,
      onSelectFrame: frameIsGlobal
          ? (frame) => seekStoryboardGlobalFrame(session, frame)
          : sessionCutFramePress(session),
      laneEdit: sessionLaneEditCallbacks(
        session,
        frameIsGlobal: frameIsGlobal,
        transformOptions: transformOptions,
      ),
      // A group header's twirl (AE collapse) — Transform or one of the
      // row's effects, told apart by the lane the tap carries.
      onToggleLaneGroup: (layer, lane) =>
          toggleLaneGroup(laneGroupKey(layer.id, lane.laneId)),
      onToggleLaneGroupEnabled: groups.toggleEnabled,
      onSetLaneGroupBasis: groups.setBasis,
      onRasterizeLaneGroup: groups.rasterize,
      onResetLaneGroup: groups.reset,
      // A CUT's window shows the part of a span that falls inside it, on
      // the window's own numbers; the track's axis, the span unshifted.
      laneSpan: frameIsGlobal
          ? session.laneRangeSelection
          : session.cutLocalLaneRangeSelection,
      // R10 #19's rail half: the row you are standing on is DRAWN, and a
      // lane's label is a place you can stand.
      // Pressing a lane's name stands on it, exactly as the layer row's
      // name selects its layer. No seek — a label names a ROW, and the
      // frame stays where it was.
      currentRowHooks: TimelineCurrentRowHooks(
        currentRow: session.standing.currentRowListenable,
        onStandOnLane: (layerId, laneId) => session.standOnRow(
          LaneRowAddress(layerId, laneId),
          panel: standIn,
        ),
        onSettledPress: session.clearTimelineSelections,
      ),
      laneGraphs: laneGraphs,
      laneGraphVerbs: laneGraphVerbs,
    );
  }

  /// The rows of the cut stood in and what their buttons do — the
  /// timeline's rail and sheet, and the layer panel's (「패널은 「다른
  /// 자리」일 뿐」, I-199-Q1): the bundle a grid takes, as far as its ROWS
  /// read it. What its frames read is the timeline's own to say.
  TimelineGridHooks rows(BuildContext context, RailRowsPlace place) {
    final (
      :lanesOf,
      :rowDragHooks,
      :chooseReferenceFile,
      :transformOptions,
      :attach,
      :under,
      :bigRows,
    ) = place;
    final session = _session;
    final presses = _presses;
    final switches = session.layerSwitches;
    final labels = laneLabels(
      context,
      frameIsGlobal: false,
      standIn: WorkingPanel.timeline,
      lanesOf: lanesOf,
      transformOptions: transformOptions,
    );
    return TimelineGridHooks(
      activeLayer: session.standing.activeLayerListenable,
      dragPreview: labels.dragPreview,
      frameCursor: session.playheadCursors.cutFrame,
      playbackFrameCount: session.activeCutSpan.activeCutPlaybackFrameCount,
      exposureStateForLayer: session.exposureStateForLayer,
      onSelectLayer: (layerId) => session.standOnRow(LayerRowAddress(layerId)),
      // I-48: a double click on a row's label renames the rows its first
      // press acted on.
      labelDoubleClick: (pressed) =>
          renameOnLabelDoubleClick(context, session, pressed),
      onSelectFrame: sessionCutFramePress(session),
      onSelectFrameOfCell: sessionCellFramePress(session),
      onSettledPress: session.clearTimelineSelections,
      attachArrowPlacementOf: attach.arrowOf,
      attachGroups: attach.groups,
      onToggleLayerMute: presses.toggleMute,
      onLayerTotalVolumeChangeEnd: presses.setTotalVolume,
      onOpenLayerReference: (anchorContext, layerId) =>
          showLayerReferencePopover(
            anchorContext,
            session: session,
            layerId: layerId,
            chooseFile: chooseReferenceFile,
          ),
      onOpenLayerLinks: (anchorContext, layerId, kind) =>
          showLayerLinkWindow(
            anchorContext,
            session: session,
            layerId: layerId,
            kind: kind,
          ),
      onOpenCameraPath: (anchorContext) => showCameraPathSettings(
        anchorContext,
        session.appSettings.setCameraPathSettings,
        rulerView: session.panelViews.rulerView,
        countingBase:
            session.projectSettings.projectFrameRate.countingBase,
      ),
      // ONE law, two readers: the rail asks whether to go red, the
      // popover asks by how much, and both get the answer from
      // [movieSourceShortfall].
      layerSourceIsShortOf: (layerId) {
        final layer = session.layerById(layerId);
        return layer != null && movieSourceShortfall(session, layer) > 0;
      },
      layerMovieIsPastAllowance: (layerId) {
        final layer = session.layerById(layerId);
        return layer != null &&
            isMovieReference(layer) &&
            session.movieCels.isPastAllowance(
              layer.mediaReference!.assetPath,
            );
      },
      onToggleLayerVisibility: presses.toggleVisibility,
      onLayerOpacityChanged: presses.previewOpacity,
      onLayerOpacityChangeEnd: presses.commitOpacity,
      onToggleLayerTimesheet: presses.toggleTimesheet,
      onToggleLayerClip: presses.toggleClip,
      layerMatte: presses.matteHands,
      onLayerMarkSelected: presses.pickMark,
      layerKindMenu: presses.kindMenu,
      onToggleAttachSynced: presses.toggleAttachSynced,
      onOpenLayerColor: (anchorContext, layerId, ofThePair) =>
          openLayerColorWindow(
            anchorContext,
            layerColorHandOnRow(presses, layerId),
            ofThePair,
          ),
      // The AE-style fx MASTER over the row's per-group switches (R8:
      // model state, read straight off the layer).
      layerFxStateOf: session.effectsAndFx.layerFxState,
      layerLinkPartnersOf: session.layerVerbs.linkPartnersOf,
      layerSyncPartnersOf: session.layerVerbs.syncPartnersOf,
      // Folder rows are layer rows: their eye, opacity, blend, fx
      // switch, FX lanes and selection all ride the layer hooks
      // already threaded above. Only the members' twirl lands here —
      // the group fold's one verb, a base's halves told their side.
      onToggleGroupFold: presses.toggleGroupFold,
      onToggleLayerFx: presses.toggleFx,
      // Per-layer onion skin (UI-R17 #5, TVPaint style).
      layerOnionSkinEnabledOf: session.onionSkin.isLayerOnionSkinEnabled,
      onToggleLayerOnionSkin: presses.toggleOnionSkin,
      layerEyeOnOf: switches.isLayerEyeOn,
      layerOnTimesheetOf: switches.isLayerOnTimesheet,
      layerClipsOf: switches.isLayerClipping,
      onLayerBlendModeSelected: presses.pickBlendMode,
      opacityDragPreview: session.opacityVerbs.dragPreview,
      currentRowHooks: labels.currentRowHooks,
      rowDragHooks: rowDragHooks,
      onRowSelectionSpan: session.rowSelectionVerbs.updateRowSelection,
      rowSelection: session.rowSelection,
      rowsUnder: under?.has,
      expandedLaneLayerIds: under?.open ?? expandedLaneLayerIds,
      onToggleLayerLanes: under?.toggle ?? toggleLayerLanes,
      // LIVE, as the hook asks: [expandedLaneLayerIds] is the set this
      // build was handed.
      laneOpenOf: under?.isOpen ?? switches.isLayerLanesOpen,
      laneGroupOnOf: session.laneVerbs.isLaneGroupOn,
      groupFoldOpenOf: switches.isGroupFoldOpen,
      laneGroupOpenOf: switches.isLaneGroupOpen,
      laneGraphs: laneGraphs,
      laneGraphVerbs: laneGraphVerbs,
      laneGraphsNow: () => session.railView.laneGraphs.value,
      bigRowIds: bigRows ? bigRowIds : const {},
      onToggleBigRow: bigRows ? toggleBigRow : null,
      bigRowOf: bigRows ? bigRowNow : null,
      rowPictures: pictures,
      lanesForLayer: lanesOf,
      laneEdit: labels.laneEdit,
      onToggleLaneGroup: labels.onToggleLaneGroup,
      onToggleLaneGroupEnabled: labels.onToggleLaneGroupEnabled,
      onSetLaneGroupBasis: labels.onSetLaneGroupBasis,
      onRasterizeLaneGroup: labels.onRasterizeLaneGroup,
      onResetLaneGroup: labels.onResetLaneGroup,
      hiddenSections: hiddenSections,
      pinnedSections: pinnedSections,
      rowFilter: rowFilter,
      attachFoldedRowIds: attachFoldedRowIds,
    );
  }

  /// The header graphs standing in a group's lanes' place, and their
  /// buttons.
  final LaneGraphsView laneGraphs;
  LaneGraphVerbs get laneGraphVerbs => _presses.laneGraphVerbs;

  /// The rows standing big (I-187), their button, and the live read a sweep
  /// begun on it spreads by.
  final Set<LayerId> bigRowIds;
  void toggleBigRow(LayerId pressed) => _presses.toggleBigRow(pressed);
  bool bigRowNow(LayerId layerId) =>
      _session.railView.bigRowIds.value.contains(layerId);

  /// The pictures a big row shows under its first line
  /// (`sessionRowPictures`) — held where the workspace holds the panels'
  /// pictures, which the session does not own; none where no one handed
  /// them, and the room stays empty.
  final RowPictures? pictures;

  /// The SE / camera sections the toolbar's toggles hide.
  final Set<TimelineSection> hiddenSections;
  void toggleSection(TimelineSection section) {
    final hidden = _session.railView.hiddenSections;
    hidden.value = toggledSet(hidden.value, section);
    // F-169: hiding the section you stand in hands the standing on.
    _session.standing.keepStandingShown();
  }

  /// The SE / camera sections pinned to the top of the rows (F-689).
  final Set<TimelineSection> pinnedSections;

  /// The pin's press: a shown section pinned lets go, and any other is
  /// pinned AND shown — 🗣️F-689 (유저 2026-12-10): 「그냥 표시off일때도
  /// 고정누르면 표시on되면서 고정도 on되는식」. Hiding a section leaves its
  /// pin as it was ([toggleSection], F-689-Q1 「고정은 기억된다」).
  void togglePin(TimelineSection section) {
    final hidden = _session.railView.hiddenSections;
    final pinned = _session.railView.pinnedSections;
    if (hidden.value.contains(section)) {
      hidden.value = {...hidden.value}..remove(section);
      pinned.value = {...pinned.value, section};
      return;
    }
    pinned.value = toggledSet(pinned.value, section);
  }

  /// Whether the conte panel shows its words row (I-219).
  final bool conteWordsShown;

  /// The sections flyout's words row switch: hiding the row you stand on
  /// hands the standing on, as a section's hiding does (F-169).
  void toggleConteWords() {
    final shown = _session.railView.conteWordsShown;
    shown.value = !shown.value;
    _session.standing.keepStandingShown();
  }

  /// The legend's row filter.
  final TimelineRowFilter rowFilter;
  void setRowFilter(TimelineRowFilter filter) {
    _session.railView.rowFilter.value = filter;
    // UI-R6 #3: a non-passing active layer moves to the nearest passing
    // layer above it (instead of lingering through the exemption).
    _session.standing.keepStandingShown(filterSparesStanding: false);
  }

  /// The rows the attach folds take off the screen; the group fold's press
  /// — one chevron, a folder's fold or a half of a base's (I-32, I-175).
  final Set<LayerId> attachFoldedRowIds;
  void toggleGroupFold(LayerId pressed, AttachedPlacement? side) =>
      _presses.toggleGroupFold(pressed, side);
}
