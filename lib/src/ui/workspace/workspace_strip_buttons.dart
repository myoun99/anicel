part of '../editor_workspace.dart';

/// The STRIP BUTTONS — a strip's group buttons, a rail's down its edge and
/// the top strip's floor buttons along it: the same buttons, the same lift,
/// the same drops — as their own object.
///
/// 🚨Carved out of [_WorkspaceDocks] when the top strip took the rails'
/// buttons (I-147, 2026-10-30): 「이 버튼 자체 탭 띠는 공용으로 다른
/// 사이드띠에도 쓸수있게」 made them one thing on three strips, not a part
/// of the edge docks. It reaches the State through `_state`, and asks the
/// docks where a panel may go ([_WorkspaceDocks._canDockAccept]).
class _WorkspaceStripButtons {
  _WorkspaceStripButtons(this._state);

  final _EditorWorkspaceState _state;

  /// [groups]' buttons along [axis] in their pills ([_pillsOf]), and
  /// [emptySlot]'s, at the end of the last, while something it would take is
  /// in flight. [after] a pill of the strip's own, the first stands the
  /// pills' gap from it.
  ///
  /// 띠는 스크롤하지 않는다 (유저 확정): a strip that scrolls hands drags to
  /// its scroll arena before the buttons ever see them, and dragging a
  /// panel ONTO a button is how a group is made. So the column is plain —
  /// eight slots is the pool, and eight 42px buttons fit any window tall
  /// enough to draw in.
  Widget build({
    required List<String> groups,
    required String? emptySlot,
    required bool after,
    Axis axis = Axis.vertical,
  }) => ListenableBuilder(
    listenable: Listenable.merge([
      _state._draggingTab,
      _state._draggingGroup,
    ]),
    builder: (context, _) {
      final slot = emptySlot == null ? null : _emptySlot(emptySlot);
      final pills = _pillsOf(groups);
      if (slot != null &&
          (pills.isEmpty || _state._rail.wearsColours(pills.last.last))) {
        pills.add([]);
      }
      return Flex(
        direction: axis,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, ids) in pills.indexed) ...[
            if (after || i > 0) alongBox(axis, StripPill.gap),
            StripPill(
              debugLabel: 'strip:${ids.firstOrNull ?? emptySlot}',
              child: StripPillButtons(
                axis: axis,
                children: [
                  for (final railId in ids) _button(railId),
                  if (i == pills.length - 1) ?slot,
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  /// [groups] in the pills they stand in: together, in their order, and the
  /// one that shows the colours in one of its own (F-750's drawing).
  List<List<String>> _pillsOf(List<String> groups) {
    final pills = <List<String>>[];
    var alone = true;
    for (final id in groups) {
      final colours = _state._rail.wearsColours(id);
      if (colours || alone) {
        pills.add([]);
      }
      pills.last.add(id);
      alone = colours;
    }
    return pills;
  }

  Widget _button(String railId) {
    final dragging = _state._draggingTab.value;
    final carried = _state._draggingGroup.value;
    return _RailGroupButton(
      railId: railId,
      open: _state._rail.dockShows(railId),
      tabs: [
        for (final tabId in _state._layout.tabsIn(railId))
          _state._tabs.tabFor(tabId),
      ],
      // The COLOUR group's button is the swatch itself. The strip's swatch
      // was the one place the two colours you paint with were readable
      // without opening anything, and moving the picker to a rail would
      // have taken that with it — so the button that opens the picker shows
      // them, and tapping the back slot still swaps (⛔there is no swap
      // glyph: that would be the same verb twice).
      face: _state._rail._colorRailFace(railId),
      dragging:
          dragging != null && _state._docks._canDockAccept(railId, dragging)
          ? dragging
          : null,
      carried: carried != null && _canJoinGroup(railId, carried)
          ? carried
          : null,
      onPressed: () => _state._rail._pressStripGroup(railId),
      onTabDropped: (data) => _state._rail._dropIntoRailGroup(railId, data),
      onGroupDropped: (data) =>
          _state._rail.carryGroupTo(fromId: data.groupId, toId: railId),
      onLifted: (data) => _state._draggingGroup.value = data,
    );
  }

  /// The one empty slot on offer, and only while something it would take
  /// is in flight: a permanently visible "+" would be a button that does
  /// nothing until you happen to be dragging.
  Widget? _emptySlot(String slotId) {
    final dragging = _state._draggingTab.value;
    final carried = _state._draggingGroup.value;
    final takes =
        (dragging != null && _state._docks._canDockAccept(slotId, dragging)) ||
        (carried != null && _canTakeGroup(slotId, carried));
    if (!takes) {
      return null;
    }
    return _RailGroupButton(
      railId: slotId,
      open: false,
      tabs: const [],
      dragging: dragging,
      carried: carried,
      onPressed: null,
      onTabDropped: (data) => _state._rail._dropIntoRailGroup(slotId, data),
      onGroupDropped: (data) =>
          _state._rail.carryGroupTo(fromId: data.groupId, toId: slotId),
    );
  }

  /// Whether the button [carried] may stand in the empty [slotId]: what it
  /// holds may stand there ([_WorkspaceDocks._placeHolds]) — on the top
  /// strip a button per panel (I-147-Q2 a), so there must be a slot for
  /// each that goes, and what cannot lie on the floor stays behind
  /// ([_WorkspaceRail.floorPanelsOf]).
  bool _canTakeGroup(String slotId, _StripGroupDragData carried) {
    if (!_WorkspaceRail.isTopSlot(slotId)) {
      return _state._docks._placeHolds(
        slotId,
        _state._layout.tabsIn(carried.groupId),
      );
    }
    final going = _state._rail.floorPanelsOf(carried.groupId, slotId);
    final free = _WorkspaceRail._topSlotIds().where(
      (id) => _state._layout.tabsIn(id).isEmpty,
    );
    return going.isNotEmpty && free.length >= going.length;
  }

  /// Whether the button [carried] may JOIN the group of the rail button
  /// [groupId] — as a panel dropped on it does (I-147-Q2 a: 「사이드 띠 버튼
  /// 위에 놓으면 그 묶음에 들어간다 — 지금 탭을 버튼에 놓을 때와 같은 법」). A
  /// top strip button joins nothing: it is one panel.
  bool _canJoinGroup(String groupId, _StripGroupDragData carried) =>
      carried.groupId != groupId &&
      !_WorkspaceRail.isTopSlot(groupId) &&
      _state._docks._placeHolds(
        groupId,
        _state._layout.tabsIn(carried.groupId),
      );

  /// The top strip's floor buttons (I-147), handed to the strip through the
  /// panels bridge ([WorkspacePanelsMenuController.floorGroups]).
  Widget buildFloorGroupButtons() => build(
    groups: _state._rail._topGroups(),
    emptySlot: _state._docks._emptyTopSlot(),
    after: true,
    axis: Axis.horizontal,
  );
}
