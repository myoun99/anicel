import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/widgets.dart' show BuildContext, ValueNotifier;

import '../../core/set_toggle.dart';
import '../../models/attached_placement.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart' show LaneRowAddress;
import '../../models/working_panel.dart';
import '../brush/transform_tool_options.dart';
import '../editor_session_manager.dart';
import '../storyboard_playhead_mapping.dart' show seekStoryboardGlobalFrame;
import '../timeline/lane_graph.dart' show LaneGraphVerbs, LaneGraphsView;
import '../timeline/property_lane_model.dart'
    show PropertyLaneRow, laneGroupKey;
import '../timeline/row_picture.dart' show RowPictures;
import '../timeline/session_lane_callbacks.dart';
import '../timeline/timeline_current_row.dart';
import '../timeline/timeline_lane_label.dart';
import '../timeline/timeline_row_filter.dart';
import '../timeline/timeline_section_policy.dart';
import 'session_row_button_presses.dart';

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
