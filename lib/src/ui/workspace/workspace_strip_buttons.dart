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

  /// [groups]' buttons down a side strip in one pill ([_buttons]). [after] a
  /// pill of the strip's own, it stands the pills' gap from it.
  ///
  /// 🗣️F-750 (유저 2026-12-26): 「컬러패널도 일반 패널이니까 독립되지
  /// 않도록」. ↩️The button that shows the colours stood in a pill of its own.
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
  }) => _whereAny(
    groups: groups,
    emptySlot: emptySlot,
    of: (buttons) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (after) SizedBox(height: StripPill.gap),
        StripPill(
          debugLabel: 'strip:${groups.firstOrNull ?? emptySlot}',
          child: StripPillButtons(axis: Axis.vertical, children: buttons),
        ),
      ],
    ),
  );

  /// [of] the buttons of [groups], in their order, and [emptySlot]'s at
  /// their end while something it would take is in flight — nothing where
  /// there is none.
  Widget _whereAny({
    required List<String> groups,
    required String? emptySlot,
    required Widget Function(List<Widget> buttons) of,
  }) => ValueListenableBuilder<PanelsInHand?>(
    valueListenable: _state._inHand,
    builder: (context, inHand, _) {
      final buttons = [
        for (final railId in groups) _button(railId, inHand),
        if (emptySlot != null && _taken(emptySlot, inHand) != null)
          _emptySlot(emptySlot, inHand),
      ];
      return buttons.isEmpty ? const SizedBox.shrink() : of(buttons);
    },
  );

  /// What of [inHand] [groupId] would take: it, or null.
  PanelsInHand? _taken(String groupId, PanelsInHand? inHand) =>
      inHand != null && _state._docks._canDockAccept(groupId, inHand)
      ? inHand
      : null;

  /// What is dropped on [groupId]'s button JOINS that group.
  void _drop(String groupId, PanelsInHand data) =>
      _state._place(data, groupId, _state._layout.tabsIn(groupId).length);

  Widget _button(String railId, PanelsInHand? inHand) {
    final layout = _state._layout;
    final tabIds = layout.tabsIn(railId);
    return _RailGroupButton(
      railId: railId,
      open: _state._rail.dockShows(railId),
      tabs: [for (final tabId in tabIds) _state._tabs.tabFor(tabId)],
      lifts: PanelsInHand(
        tabIds: tabIds,
        front: layout.activeTabIn(railId) ?? tabIds.first,
        fromGroupId: railId,
        wholeGroup: true,
      ),
      // The COLOUR group's button is the swatch itself. The strip's swatch
      // was the one place the two colours you paint with were readable
      // without opening anything, and moving the picker to a rail would
      // have taken that with it — so the button that opens the picker shows
      // them, and tapping the back slot still swaps (⛔there is no swap
      // glyph: that would be the same verb twice).
      face: _state._rail._colorRailFace(railId),
      takes: _taken(railId, inHand),
      onPressed: () => _state._rail._pressStripGroup(railId),
      onDropped: (data) => _drop(railId, data),
      onLifted: (data) => _state._inHand.value = data,
    );
  }

  /// The one empty slot on offer, and only while something it would take
  /// is in flight: a permanently visible "+" would be a button that does
  /// nothing until you happen to be dragging.
  Widget _emptySlot(String slotId, PanelsInHand? inHand) => _RailGroupButton(
    railId: slotId,
    open: false,
    tabs: const [],
    takes: inHand,
    onPressed: null,
    onDropped: (data) => _drop(slotId, data),
  );

  /// The top strip's floor buttons (I-147), handed to the strip through the
  /// panels bridge ([WorkspacePanelsMenuController.floorGroups]): past a rule
  /// in the pill of the floor's own two, and no rule where there is none.
  Widget buildFloorGroupButtons() => _whereAny(
    groups: _state._rail._topGroups(),
    emptySlot: _state._docks._emptyTopSlot(),
    of: (buttons) => StripPillRuled(buttons: buttons),
  );
}
