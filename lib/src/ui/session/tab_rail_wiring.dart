import 'package:flutter/foundation.dart' show immutable;

import '../../core/set_toggle.dart';
import '../../models/attached_placement.dart';
import '../../models/layer_id.dart';
import '../editor_session_manager.dart';
import '../timeline/lane_graph.dart' show LaneGraphVerbs, LaneGraphsView;
import '../timeline/row_picture.dart' show RowPictures;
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
