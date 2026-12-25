import '../shortcuts/brush_actions.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/brush_group.dart';
import '../../models/brush_group_icon.dart';
import '../../models/brush_group_id.dart';
import '../../models/brush_preset.dart';
import '../../models/brush_preset_id.dart';
import '../../models/brush_library_tabs.dart';
import '../../models/reorder_target.dart';
import '../dialogs/app_confirm_dialog.dart';
import '../dialogs/app_prompt_dialog.dart';
import '../dialogs/dialog_verb.dart';
import '../layout/device_grid.dart';
import '../panels/editor_panel_frame.dart';
import '../panels/panel_sill.dart' show PanelSettingsMenu;
import '../theme/app_theme.dart' show AppShapes, SuperellipseFace;
import '../widgets/app_scrollbar_lane.dart';
import '../widgets/app_window.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/dock_edge_splitter.dart' show DockSplitterEdges;
import '../widgets/group_tab.dart';
import '../widgets/face_ink_well.dart';
import '../widgets/instant_tap_region.dart';
import '../widgets/name_line.dart';
import '../widgets/overflow_scrollers.dart';
import '../widgets/rail_glyph_button.dart' show RailPlateButton;
import '../widgets/panel_flyout.dart';
import '../widgets/press_menu_region.dart';
import '../widgets/stand_on_reorder_list.dart';
import 'brush_group_icon_glyph.dart';
import 'brush_library_columns.dart';
import 'brush_library_look.dart';
import 'brush_preset_reorder.dart';
import 'brush_preset_reorder_grid.dart';
import 'brush_preset_view_options.dart';
import 'brush_name_label.dart';
import 'brush_stroke_preview.dart';
import 'brush_tip_preview.dart';
import 'brush_tool_state.dart';
import 'tool_glyph.dart' show HeldToolGlyph;
import '../text/app_strings.dart';
import '../input/control_press_claim.dart';
import '../input/heard_hand.dart';
import '../input/held_press.dart';
import '../sliced_value_listenable_builder.dart';
import '../timeline/memo_token.dart' show Kept, keptWhileSame;

/// Which row elements the brush list shows (every combination except
/// all-hidden is allowed — the options menu disables the last visible one),
/// plus the library-wide actions.
///
/// ↩️Each named the shortcut list's action that pressed it (I-40), until
/// F-580 (유저 2026-11-10: 「브러시 가져오기 버튼등이 있는 브러시 라이브러리,
/// 단축키로 있을 필요없어보이니 해당 항목 깔끔하게 삭제」).
enum _BrushPresetMenuAction {
  toggleIcon,
  toggleStroke,
  toggleName,
  toggleRailIcon,
  toggleRailName,
  reset,
}

/// A brush's or a group's three verbs — rename, delete, export — each its
/// row, or null where the host gave the library no such verb.
typedef _Verbs = ({
  PanelFlyoutItem? rename,
  PanelFlyoutItem? delete,
  PanelFlyoutItem? export,
});

// ⛔The per-tab ⋯ menu is gone (유저, R4 #10: 그 시스템 삭제. 그냥 심플하게
// 그룹 버튼 하나만. 대신 그 패널의 ⋯쪽 설정에 기존 기능인 현재 브러시그룹
// 삭제/리네임 추가). Its verbs live in the panel's own options menu now and
// act on the OPEN group — see `_menuItems`.
//
// ⚠️It was NOT the cause of R4 #11. Dropping it was tried as a fix first and
// measured: the rail still went red. The crash is a live tooltip being
// re-parented, and it is fixed separately in `dismissTooltipsOnPress`.

/// The brush library panel: a rail of group TABS down the left, and the open
/// group's brushes beside it — one row per preset with a tip icon, a stroke
/// preview and the name, each hideable from the options menu.
///
/// Groups used to be headers inside the list, which meant every group cost
/// the brushes a row. A rail costs them no height at all, and it is what
/// scales here: a 260px panel fits about three tabs across the top but a
/// dozen down the side.
///
/// Rail and list are SIBLINGS, each scrolling itself. Neither is nested in
/// the other and the panel opts out of the frame's own scrolling, so with
/// scrollbars always visible there is never a question of which one the
/// wheel is driving — and the tabs stay put however far the list is
/// scrolled.
///
/// Tapping a row applies its preset; dragging one reorders it within the
/// open group. Dragging one ONTO a tab and holding opens that tab, so it can
/// be dropped anywhere inside — a tab that only accepted a drop would lose
/// the ordering.
class BrushPresetPanel extends StatefulWidget {
  const BrushPresetPanel({
    super.key,
    required this.presets,
    this.groups = const <BrushGroup>[],
    this.selectedPresetId,
    this.onPresetApplied,
    this.onPresetSaveRequested,
    this.onPresetDeleted,
    this.onPresetImportRequested,
    this.settings,
    this.onPresetRenamed,
    this.onPresetsReordered,
    this.onGroupCreated,
    this.onGroupEdited,
    this.onGroupDeleted,
    this.onGroupOpened,
    this.tool = CanvasTool.brush,
    this.look,
    this.onGroupsReordered,
    this.onLibraryReset,
    this.canResetLibrary,
    this.onPresetExported,
    this.onGroupExported,
    this.viewOptions = const BrushPresetViewOptions(),
    this.onViewOptionsChanged,
  });

  final List<BrushPreset> presets;

  /// Library groups in display order. The root section (presets with no
  /// group) always sorts last, and when there are no groups at all the list
  /// renders headerless.
  final List<BrushGroup> groups;

  /// The last-applied preset; its row is highlighted and the options menu
  /// targets it. Tweaking settings afterwards keeps the highlight (the row
  /// is a starting point, not a live equality check).
  final BrushPresetId? selectedPresetId;

  final ValueChanged<BrushPreset>? onPresetApplied;
  final VoidCallback? onPresetSaveRequested;
  final ValueChanged<BrushPresetId>? onPresetDeleted;
  final VoidCallback? onPresetImportRequested;

  /// Where this library hands its ⋮ list to its sill ([PanelSettingsMenu],
  /// I-212) — this tool's, while the panel stands.
  final PanelSettingsMenu? settings;

  /// Called with the selected preset's id and its new (trimmed) name.
  final void Function(BrushPresetId id, String name)? onPresetRenamed;

  /// Called with the full reordered preset list after a row drag (the moved
  /// preset may carry a new group when dropped under another group's header).
  final ValueChanged<List<BrushPreset>>? onPresetsReordered;

  /// Called with the new group's name.
  final ValueChanged<String>? onGroupCreated;

  /// Saves a group's name AND face together — the rail's double tap and
  /// the tab menu both land here.
  final void Function(BrushGroupId id, String name, BrushGroupIcon? icon)?
  onGroupEdited;

  /// Deletes the group AND every preset inside it (the panel confirms first,
  /// naming the count).
  final ValueChanged<BrushGroupId>? onGroupDeleted;

  /// A tab PRESSED — the root section's is null: the host has [tool] take up
  /// the brush it last held there (F-250), and settles the tab shown
  /// ([look]). The one press a group's key makes too (F-319).
  final ValueChanged<BrushGroupId?>? onGroupOpened;

  /// The paint tool whose library this is: its tabs and its brushes are the
  /// buttons of THAT tool's rows of the shortcut list (F-319: 「브러시도구의
  /// 브러시그룹/브러시 … 지우개도구의 브러시그룹/브러시」), and wear their keys.
  final CanvasTool tool;

  /// The tab looked into while the hand cannot say it — the host's, which
  /// then keeps it: settles it in [onGroupOpened] and ends it when the hand
  /// changes. Null, a panel on its own: it keeps one itself, by the brush it
  /// is built holding ([selectedPresetId]).
  ///
  /// ⚠️Why the host's: the tool library keeps a panel alive for each paint
  /// tool, and one kept off stage is not built again when another tool comes
  /// to hand ([BrushLibraryLook]).
  final BrushLibraryLook? look;

  /// Called with the full reordered group list after a tab drag.
  final ValueChanged<List<BrushGroup>>? onGroupsReordered;

  /// Throws the library away and re-seeds the built-ins (confirmed first).
  final VoidCallback? onLibraryReset;

  /// Whether [onLibraryReset] would change anything, asked as the menu
  /// opens: its row is out where it would not (F-583) and lit where it
  /// would (I-176).
  final bool Function()? canResetLibrary;

  /// 🚨유저 (`H25-Q1`, 답 both-by-selection): 「점선 버튼통해 브러시
  /// 내보내기, 브러시 그룹 내보내기」 — one brush, or the group it sits in.
  /// Both write one `.anibrush` (`brush-export-format-Q1`, 답 1).
  final ValueChanged<BrushPresetId>? onPresetExported;
  final ValueChanged<BrushGroupId?>? onGroupExported;

  /// How the rows and the rail show — the options menu's five toggles, as
  /// the host keeps them (F-73 ①: in the workspace file, so a panel closed
  /// and opened again shows what it showed).
  final BrushPresetViewOptions viewOptions;

  /// Called with the new options whenever a toggle flips one.
  final ValueChanged<BrushPresetViewOptions>? onViewOptionsChanged;

  /// List height when the panel is laid out somewhere with no height of its
  /// own — a widget test pumping it inside a scroll view. Docked, the
  /// section's height wins and the list takes all of it.
  static const double _fallbackListHeight = 312;

  /// The least width the panel is laid whole at: its margins, the rail at
  /// the width of a tab's picture and one cell of a tip, a lane after each.
  /// Narrower than that it scrolls sideways.
  static const double leastWidth =
      _libraryMargin * 2 +
      GroupTab.extent +
      _BrushPresetRow.leastWidth +
      AppScrollbarLane.thin * 2;

  @override
  State<BrushPresetPanel> createState() => _BrushPresetPanelState();
}

class _BrushPresetPanelState extends State<BrushPresetPanel> {
  final ScrollController _scrollController = ScrollController();

  /// The rail's own scroller. Rail and list are SIBLINGS, each scrolling
  /// itself: neither is nested in the other, so there is never a question of
  /// which one the wheel is driving, and the tabs stay put however far the
  /// brush list is scrolled.
  final ScrollController _railController = ScrollController();

  /// Locates the rail for the pointer arithmetic that springs tabs open.
  /// Per-STATE, not a library global: two panels can be on screen at once,
  /// and a shared GlobalKey would have them fighting over one element.
  final GlobalKey _railKey = GlobalKey();

  /// 🔬H40 (유저 2026-09-11): 「고르는 프레임에서 끝나더라도 지금 안그래도
  /// 고를때 렉있어서 그부분도 효율적으로 가볍게 하고싶어」. A pick rebuilt
  /// every tab and every row — measured, the bulk of the pick's own frame —
  /// when all a pick changes is which row wears the highlight.
  ///
  /// ⇒ The selection reaches the rows through this notifier, each row
  /// redrawing only when ITS answer flips, and the list and the rail are
  /// kept as built until something they are built FROM changes
  /// ([_buildList], [_buildRail]).
  late final ValueNotifier<BrushPresetId?> _selection =
      ValueNotifier<BrushPresetId?>(widget.selectedPresetId);

  List<BrushPreset>? _visibleKept;
  Object? _visibleKeptFor;
  /// The list and the rail as built, and what from ([keptWhileSame]).
  final Map<Symbol, Kept<Object?>> _kept = {};

  // View options are UI state, never project data. They were also kept out
  // of every file — "local to the panel" — and that half F-73 ① reversed
  // (유저 2026-09-11: 「…해제하고 패널닫고 다시열면 리셋되있음」): the Tool
  // Library tab keeps no State once it closes, so every close forgot them.
  // The host keeps them in the workspace file now ([widget.viewOptions]) and
  // this is its answer, flipped here the moment a toggle is picked. The open
  // TAB is kept nowhere: it is the held brush's ([_openGroupId]), which is
  // a better answer than whatever was open last time.
  late BrushPresetViewOptions _viewOptions = widget.viewOptions;
  bool get _showTipIcon => _viewOptions.showTipIcon;
  bool get _showStrokePreview => _viewOptions.showStrokePreview;
  bool get _showName => _viewOptions.showName;

  /// THE TAB SHOWN IS THE HELD BRUSH'S ([_openGroupId]) — and the tab looked
  /// into while the hand cannot say it is [BrushLibraryLook]'s, which says
  /// who decided and what it replaced. The host's when it hands one in;
  /// this panel's own otherwise, and then this panel keeps it ([_keepsLook]).
  BrushLibraryLook? _ownLook;

  BrushLibraryLook get _look =>
      widget.look ?? (_ownLook ??= BrushLibraryLook());

  /// Whether the look is this panel's to keep — to settle on a tab's press
  /// and to end when the hand changes. A host that hands one in keeps it.
  bool get _keepsLook => widget.look == null;

  void _onLookChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// A preset is mid-drag: the rail watches the pointer so hovering a tab
  /// opens it, the way a spring-loaded folder does.
  bool _dragging = false;

  /// The brush being carried — what a drop moves, whichever group is open
  /// by then (I-49).
  BrushPresetId? _carriedPreset;

  BrushGroupId? _springTarget;
  bool _springTargetIsRoot = false;
  Timer? _springTimer;

  int get _visibleElementCount =>
      (_showTipIcon ? 1 : 0) +
      (_showStrokePreview ? 1 : 0) +
      (_showName ? 1 : 0);

  /// A checked view toggle can be unchecked only while another element
  /// stays visible; rows must never go completely blank.
  bool _canToggleOff(bool currentlyVisible) {
    return !currentlyVisible || _visibleElementCount > 1;
  }

  /// The rail's own two, on the same rule: a tab must show something.
  ///
  /// These are view preferences, not library data — a brush library handed
  /// to someone else must not carry how you like your rail. They belong
  /// with panel layout and shortcuts in the workspace file, and since F-73 ①
  /// they are there, beside the three row toggles above.
  bool get _railShowIcon => _viewOptions.railShowIcon;

  /// On by default — [BrushPresetViewOptions.railShowName] says who decided.
  bool get _railShowName => _viewOptions.railShowName;

  bool _canToggleOffRail(bool currentlyVisible) {
    return !currentlyVisible ||
        (_railShowIcon ? 1 : 0) + (_railShowName ? 1 : 0) > 1;
  }

  BrushGroupId? _ownerGroupId(BrushPreset preset) =>
      preset.groupShownAmong(widget.groups);

  /// The group the rail is standing in, or null for the ROOT section.
  ///
  /// The panel's group verbs act on this — the tab you are looking at is the
  /// group you mean (유저, R4 #10). Root is not a group, so they stand down
  /// there rather than pretending.
  BrushGroup? get _openGroup {
    final id = _openGroupId;
    return id == null
        ? null
        : widget.groups.where((group) => group.id == id).firstOrNull;
  }

  /// The rail's tabs ([brushLibraryTabs]) — none, and so no rail, for a
  /// library with no groups.
  List<BrushGroup?> get _tabs =>
      brushLibraryTabs(widget.presets, widget.groups);

  /// The tab the held brush shows in — a record, since the root section's
  /// is a null group — or null while the hand holds no brush the library
  /// can name.
  ({BrushGroupId? group})? get _heldTab {
    final selectedId = widget.selectedPresetId;
    final selected = selectedId == null
        ? null
        : widget.presets.where((preset) => preset.id == selectedId).firstOrNull;
    return selected == null ? null : (group: _ownerGroupId(selected));
  }

  /// The open tab: the one the held brush shows in — or the one being
  /// looked into ([_look]) until the hand next changes.
  BrushGroupId? get _openGroupId {
    if (_look.value case (:final group)) {
      return group;
    }
    if (_heldTab case (:final group)) {
      return group;
    }
    return widget.groups.isEmpty ? null : widget.groups.first.id;
  }

  /// [_visiblePresetsFresh], as the same LIST until what it is made from
  /// changes — which is what lets [_buildList] tell a rebuild with nothing
  /// new from one with new presets.
  List<BrushPreset> get _visiblePresets {
    final key = (widget.presets, widget.groups, _openGroupId);
    final kept = _visibleKept;
    if (kept != null && _visibleKeptFor == key) {
      return kept;
    }
    _visibleKeptFor = key;
    return _visibleKept = _visiblePresetsFresh;
  }

  /// The presets on screen: one tab's worth.
  List<BrushPreset> get _visiblePresetsFresh {
    final open = _openGroupId;
    return [
      for (final preset in widget.presets)
        if (_ownerGroupId(preset) == open) preset,
    ];
  }

  /// A toggle flipped: shown at once, and handed to the host to keep.
  void _setViewOptions(BrushPresetViewOptions options) {
    setState(() => _viewOptions = options);
    widget.onViewOptionsChanged?.call(options);
  }

  void _onMenuSelected(_BrushPresetMenuAction action) {
    final view = _viewOptions;
    switch (action) {
      case _BrushPresetMenuAction.toggleIcon:
        _setViewOptions(view.copyWith(showTipIcon: !view.showTipIcon));
      case _BrushPresetMenuAction.toggleStroke:
        _setViewOptions(
          view.copyWith(showStrokePreview: !view.showStrokePreview),
        );
      case _BrushPresetMenuAction.toggleName:
        _setViewOptions(view.copyWith(showName: !view.showName));
      case _BrushPresetMenuAction.toggleRailIcon:
        _setViewOptions(view.copyWith(railShowIcon: !view.railShowIcon));
      case _BrushPresetMenuAction.toggleRailName:
        _setViewOptions(view.copyWith(railShowName: !view.railShowName));
      case _BrushPresetMenuAction.reset:
        unawaited(_resetLibrary());
    }
  }

  Future<void> _createGroup() {
    final onCreated = widget.onGroupCreated;
    if (onCreated == null) {
      return Future<void>.value();
    }
    return askThenCommit<String>(
      context,
      dialog: (_) => AppPromptDialog.keyed(
        keyPrefix: 'brush-preset-group-new',
        title: AppText.strings.brNewGroup,
        titleIcon: Icons.create_new_folder_outlined,
        fieldLabel: AppText.strings.brGroupNameField,
        initialValue: AppText.strings.brNewGroupName,
        confirmLabel: AppText.strings.commonCreate,
        emptyError: AppText.strings.brGroupNameEmpty,
      ),
      commit: onCreated,
    );
  }

  Future<void> _renamePreset(BrushPresetId id) {
    final onRenamed = widget.onPresetRenamed;
    final selected = widget.presets
        .where((preset) => preset.id == id)
        .firstOrNull;
    if (selected == null || onRenamed == null) {
      return Future<void>.value();
    }
    return askThenCommit<String>(
      context,
      dialog: (_) => AppPromptDialog.keyed(
        keyPrefix: 'brush-preset-rename',
        title: AppText.strings.brRenameBrush,
        titleIcon: Icons.drive_file_rename_outline,
        fieldLabel: AppText.strings.brBrushNameField,
        initialValue: selected.name,
        confirmLabel: AppText.strings.commonRename,
        emptyError: AppText.strings.brBrushNameEmpty,
      ),
      commit: (nextName) => onRenamed(selected.id, nextName),
    );
  }

  /// The group's name and face, edited together.
  ///
  /// One editor with two ways in — a double tap on the tab, and the tab's
  /// own menu — rather than a rename dialog and an icon dialog in a row.
  Future<void> _editGroup(BrushGroup group) {
    final onEdited = widget.onGroupEdited;
    if (onEdited == null) {
      return Future<void>.value();
    }
    var icon = group.icon;
    return askThenCommit<String>(
      context,
      dialog: (_) => StatefulBuilder(
        builder: (context, setLocal) => AppPromptDialog.keyed(
          keyPrefix: 'brush-preset-group-rename',
          title: AppText.strings.brEditGroup,
          titleIcon: Icons.drive_file_rename_outline,
          fieldLabel: AppText.strings.brGroupNameField,
          initialValue: group.name,
          confirmLabel: AppText.strings.commonSave,
          emptyError: AppText.strings.brGroupNameEmpty,
          // Content confirmed alongside the name — the group's face, so
          // the two are one edit rather than two dialogs in a row.
          extra: _GroupIconPicker(
            selected: icon,
            onPicked: (picked) => setLocal(() => icon = picked),
          ),
        ),
      ),
      commit: (nextName) => onEdited(group.id, nextName, icon),
    );
  }

  Future<void> _deleteGroup(BrushGroup group) {
    final onDeleted = widget.onGroupDeleted;
    if (onDeleted == null) {
      return Future<void>.value();
    }
    final keys = confirmDialogKeys('brush-preset-group-delete');
    final memberCount = widget.presets
        .where((preset) => _ownerGroupId(preset) == group.id)
        .length;
    return confirmThenCommit(
      context,
      dialog: (context) => confirmWindow(
        context,
        ConfirmQuestion(
          keys: keys,
          title: AppText.strings.brDeleteGroup,
          titleIcon: Icons.delete_outline,
          message: AppText.strings.brDeleteGroupBody(group.name, memberCount),
        ),
        accept: ConfirmChoice(AppText.strings.commonDelete),
      ),
      commit: () => onDeleted(group.id),
    );
  }

  Future<void> _resetLibrary() {
    final onReset = widget.onLibraryReset;
    if (onReset == null) {
      return Future<void>.value();
    }
    return confirmThenCommit(
      context,
      dialog: (context) => confirmWindow(
        context,
        ConfirmQuestion(
          keys: confirmDialogKeys('brush-preset-reset'),
          title: AppText.strings.brResetLibrary,
          titleIcon: Icons.restart_alt,
          message: AppText.strings.brResetLibraryBody,
        ),
        accept: ConfirmChoice(AppText.strings.commonReset),
      ),
      commit: onReset,
    );
  }

  /// A tab TAPPED: the host has the tool take up its brush there (F-250)
  /// and settles the tab shown — the press its key makes too. Told every
  /// time, the open tab's own included: whether the hand already holds a
  /// brush of this tab is the host's question. A tab with a brush to take
  /// up changes the hand, and the library follows it; one with none is
  /// looked into ([BrushLibraryLook]). ⛔Not a drag's spring-loaded opening
  /// ([_openTab]), which only shows where a dragged brush can land.
  ///
  /// A panel keeping its own look settles it here, by the brush it is built
  /// holding — it has no host that knows the hand any better.
  void _enterTab(BrushGroupId? groupId) {
    if (_keepsLook) {
      _look.settle(groupId, held: _heldTab);
    }
    widget.onGroupOpened?.call(groupId);
  }

  void _openTab(BrushGroupId? groupId) {
    if (_openGroupId == groupId) {
      return;
    }
    _look.value = (group: groupId);
  }

  /// Moves a group in the rail. The rail is a plain list of tabs, so a tab
  /// drag is an ordinary reorder — no headers, no members riding along.
  void _handleTabReorder(int oldIndex, int newIndex) {
    final onReordered = widget.onGroupsReordered;
    final tabs = _tabs;
    if (onReordered == null || oldIndex >= tabs.length) {
      return;
    }
    final moved = tabs[oldIndex];
    if (moved == null) {
      // The root section is not a group and always sorts last.
      return;
    }
    // ⚠️`onReorderItem` (not the obsolete `onReorder`) already lifted the
    // dragged tab out of the count, so this is a TARGET — see
    // [reorderAnchorAt], which is the one place that arithmetic lives.
    //
    // The root tab rides along at the end of `tabs` and is not in `groups`,
    // and it needs no translation: groups come first, so a group's index is
    // the same in both. A target past the last group is the append, which is
    // the very move 유저 could not make.
    final anchor = reorderAnchorAt(
      widget.groups,
      movedIndex: oldIndex,
      target: newIndex,
    );
    onReordered(movedBefore(widget.groups, moved: moved, anchor: anchor));
  }

  /// Puts the carried brush where it was dropped in the OPEN tab — a move
  /// within its group, or into this one when a spring-loaded tab opened
  /// under the drag ([oldIndex] null: it is not in [visible]).
  ///
  /// 🗣️I-49 (유저 2026-09-26): 「브러시를 다른 그룹으로 옮길수있게. 그룹에
  /// 하나밖에 없는 브러시일때든 뭐든 옮기기 허용. 그룹안에 브러시 없으면
  /// 없는대로 두도록」 — the brush is named by what was CARRIED
  /// ([_carriedPreset]), never by an index into the list it was dropped in,
  /// and a group it leaves empty stays.
  void _handleReorder(List<BrushPreset> visible, int? oldIndex, int newIndex) {
    final onReordered = widget.onPresetsReordered;
    final carried = _carriedPreset;
    if (onReordered == null || carried == null) {
      return;
    }
    // The grid reports a TARGET too — the same law, from the same file, as
    // the rail above. It used to be spelled out here and only here, which is
    // how the rail came to have a different one.
    final anchor = reorderAnchorAt(
      visible,
      movedIndex: oldIndex,
      target: newIndex,
    );
    onReordered(
      moveBrushPresetInLibrary(
        presets: widget.presets,
        movedId: carried,
        targetGroupId: _openGroupId,
        insertBeforeId: anchor?.id,
      ),
    );
  }

  /// Opens whichever tab the dragged brush is hovering, after a beat.
  ///
  /// A reorder drag is not a [Draggable], so the tabs cannot be drop targets
  /// — the pointer keeps reporting to the row that was picked up. The rail
  /// therefore reads the pointer itself: tabs are a fixed height, so the
  /// offset alone says which one is under it.
  void _updateSpringTarget(Offset globalPosition) {
    if (!_dragging) {
      return;
    }
    final box = _railKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) {
      return;
    }
    final local = box.globalToLocal(globalPosition);
    final tabs = _tabs;
    if (!box.size.contains(local)) {
      _cancelSpring();
      return;
    }
    final offset =
        local.dy + (_railController.hasClients ? _railController.offset : 0.0);
    final index = offset ~/ GroupTab.extent;
    if (index < 0 || index >= tabs.length) {
      _cancelSpring();
      return;
    }
    final target = tabs[index];
    final isRoot = target == null;
    if (_springTimer != null &&
        _springTarget == target?.id &&
        _springTargetIsRoot == isRoot) {
      return;
    }
    _springTimer?.cancel();
    _springTarget = target?.id;
    _springTargetIsRoot = isRoot;
    // Long enough that dragging ACROSS the rail does not flip through every
    // tab on the way, short enough to feel like an invitation.
    late final Timer spring;
    spring = _springTimer = Timer(const Duration(milliseconds: 350), () {
      onceTheHandIsHeard(() {
        if (mounted && _dragging && identical(_springTimer, spring)) {
          _openTab(_springTarget);
        }
      });
    });
  }

  void _cancelSpring() {
    _springTimer?.cancel();
    _springTimer = null;
    _springTarget = null;
    _springTargetIsRoot = false;
  }

  @override
  void initState() {
    super.initState();
    _look.addListener(_onLookChanged);
    widget.settings?.attach(this, _settingsEntries);
  }

  @override
  void didUpdateWidget(BrushPresetPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settings != oldWidget.settings) {
      oldWidget.settings?.detach(this);
      widget.settings?.attach(this, _settingsEntries);
    }
    _selection.value = widget.selectedPresetId;
    if (widget.look != oldWidget.look) {
      (oldWidget.look ?? _ownLook)?.removeListener(_onLookChanged);
      _look.addListener(_onLookChanged);
    }
    // The hand changed: the library shows what it holds now, whatever tab
    // was being looked into (F-319). ⚠️Only a look this panel keeps — a
    // host's has been ended by the host, which heard the hand itself, and
    // may have looked into a tab since (a group's key on an empty group).
    if (_keepsLook && widget.selectedPresetId != oldWidget.selectedPresetId) {
      _look.end();
    }
    // A restored or reset layout reaches an open panel through here; the
    // panel's own flips come back equal and change nothing.
    if (widget.viewOptions != oldWidget.viewOptions) {
      _viewOptions = widget.viewOptions;
    }
  }

  @override
  void dispose() {
    widget.settings?.detach(this);
    (widget.look ?? _ownLook)?.removeListener(_onLookChanged);
    _ownLook?.dispose();
    _springTimer?.cancel();
    _railController.dispose();
    _scrollController.dispose();
    _selection.dispose();
    super.dispose();
  }

  /// The library's ⋮ on its sill: the import, the save as a preset, then
  /// the options ([_menuItems]).
  ///
  /// 🗣️I-212 (유저 2026-12-10): 「브러시 라이브러리패널상태에선 브러시
  /// 가져오기, 현재 설정을 프리셋으로 저장이나 설정버튼. 일단 이런거
  /// 설정버튼 안에 넣고」. ↩️The three stood on a header row over the list —
  /// the import, the ＋ and a ⋮ of the options alone.
  List<PanelFlyoutEntry> _settingsEntries() {
    final brought = [
      if (widget.onPresetImportRequested case final import?)
        _row(
          'brush-preset-import-button',
          AppText.strings.brImportBrushes,
          import,
          // The open door, the media pool's import's too (I-212-Q3: 「둘 다
          // 파일 열기」).
          icon: Icons.file_open_outlined,
        ),
      ?_saveRow,
    ];
    return [
      ...brought,
      if (brought.isNotEmpty) const PanelFlyoutDivider(),
      ..._menuItems(),
    ];
  }

  /// The options menu, in the app's shared flyout vocabulary (R6 #4).
  ///
  /// It used to build `PopupMenuItem`s by hand at `height: 34`, which is
  /// nobody's number: [showPanelFlyout] lays its rows out at 32 and every
  /// other menu in the app came from there. The toggles were
  /// `CheckedPopupMenuItem`s besides, so their check sat on the LEFT and
  /// indented five rows away from the six beside them, while the flyout's
  /// own toggle mark (a check then, the app's ring now) sits on the right.
  List<PanelFlyoutEntry> _menuItems() {
    PanelFlyoutItem item(
      String keyValue,
      String label,
      _BrushPresetMenuAction action, {
      bool enabled = true,
      bool? checked,
      bool resets = false,
    }) => _row(
      keyValue,
      label,
      () => _onMenuSelected(action),
      enabled: enabled,
      checked: checked,
      resets: resets,
    );

    // The OPEN group's verbs and the held brush's (유저, R4 #10).
    final group = _groupVerbs(_openGroup);
    final preset = _presetVerbs(widget.selectedPresetId);
    final actions = <PanelFlyoutEntry>[
      ?_newGroupRow,
      ?group.rename,
      ?group.delete,
      ?preset.rename,
      ?preset.delete,
      // 🚨유저 (`H25-Q1`): 「점선 버튼통해 브러시 내보내기, 브러시 그룹
      // 내보내기」 — the selection decides which, so both sit here rather than
      // one of them becoming a mode.
      ?preset.export,
      ?group.export,
      if (widget.onLibraryReset != null) ...[
        const PanelFlyoutDivider(),
        item(
          'brush-preset-menu-reset',
          AppText.strings.brResetLibrary,
          _BrushPresetMenuAction.reset,
          enabled: widget.canResetLibrary?.call() ?? true,
          resets: true,
        ),
      ],
    ];
    return [
      item(
        'brush-preset-view-icon-toggle',
        AppText.strings.brTipIcon,
        _BrushPresetMenuAction.toggleIcon,
        checked: _showTipIcon,
        enabled: _canToggleOff(_showTipIcon),
      ),
      item(
        'brush-preset-view-stroke-toggle',
        AppText.strings.brStrokePreview,
        _BrushPresetMenuAction.toggleStroke,
        checked: _showStrokePreview,
        enabled: _canToggleOff(_showStrokePreview),
      ),
      item(
        'brush-preset-view-name-toggle',
        // ↩️It wrote 'Name' itself — English in every language, the word
        // beside its two neighbours' in the table unread by it.
        AppText.strings.brName,
        _BrushPresetMenuAction.toggleName,
        checked: _showName,
        enabled: _canToggleOff(_showName),
      ),
      const PanelFlyoutDivider(),
      item(
        'brush-preset-rail-icon-toggle',
        AppText.strings.brFolderIcon,
        _BrushPresetMenuAction.toggleRailIcon,
        checked: _railShowIcon,
        enabled: _canToggleOffRail(_railShowIcon),
      ),
      item(
        'brush-preset-rail-name-toggle',
        AppText.strings.brFolderName,
        _BrushPresetMenuAction.toggleRailName,
        checked: _railShowName,
        enabled: _canToggleOffRail(_railShowName),
      ),
      if (actions.isNotEmpty) const PanelFlyoutDivider(),
      ...actions,
    ];
  }

  /// One of the library's rows, by this one call — the ⋯'s, the press
  /// menus' and the ＋'s. A row with nothing to act on is dim.
  PanelFlyoutItem _row(
    String keyValue,
    String label,
    VoidCallback? onSelected, {
    IconData? icon,
    bool? enabled,
    bool? checked,
    bool resets = false,
  }) => PanelFlyoutItem(
    keyValue: keyValue,
    label: label,
    icon: icon,
    enabled: enabled ?? onSelected != null,
    checked: checked,
    resets: resets,
    onSelected: onSelected,
  );

  /// [group]'s verbs — built for the OPEN group in the ⋯, and for the tab
  /// pressed in its press menu ([_openGroupMenu]). They used to live on a ⋯
  /// in the corner of every 26px tab, which meant every tab carried a
  /// second, smaller button whose whole job was to be missed (유저, R4 #10).
  ///
  /// Rename and delete are dim on the root section, which is not a group
  /// and has no name to change and nothing to delete. ⚠️Its export is not:
  /// null is the ROOT section, a real answer there — every brush that
  /// belongs to no group is still a selection worth exporting.
  _Verbs _groupVerbs(BrushGroup? group) => (
    rename: widget.onGroupEdited == null
        ? null
        : _row(
            'brush-preset-menu-rename-group',
            AppText.strings.brRenameGroup,
            group == null ? null : () => unawaited(_editGroup(group)),
          ),
    delete: widget.onGroupDeleted == null
        ? null
        : _row(
            'brush-preset-menu-delete-group',
            AppText.strings.brDeleteGroup,
            group == null ? null : () => unawaited(_deleteGroup(group)),
          ),
    export: switch (widget.onGroupExported) {
      null => null,
      final export => _row(
        'brush-preset-menu-export-group',
        AppText.strings.brExportGroup,
        () => export(group?.id),
      ),
    },
  );

  /// [preset]'s verbs — built for the brush in the hand in the ⋯, and for
  /// the brush pressed in its press menu ([_openPresetMenu]).
  _Verbs _presetVerbs(BrushPresetId? preset) => (
    rename: widget.onPresetRenamed == null
        ? null
        : _row(
            'brush-preset-menu-rename',
            AppText.strings.brRenameSelected,
            preset == null ? null : () => unawaited(_renamePreset(preset)),
          ),
    delete: switch (widget.onPresetDeleted) {
      null => null,
      final delete => _row(
        'brush-preset-menu-delete',
        AppText.strings.brDeleteSelected,
        preset == null ? null : () => delete(preset),
      ),
    },
    export: switch (widget.onPresetExported) {
      null => null,
      final export => _row(
        'brush-preset-menu-export',
        AppText.strings.brExportSelected,
        preset == null ? null : () => export(preset),
      ),
    },
  );

  /// 「새 그룹」 — the ⋯'s, and the 「하나 더하기 줄」 of a group tab's press
  /// menu (Q2).
  PanelFlyoutItem? get _newGroupRow => widget.onGroupCreated == null
      ? null
      : _row(
          'brush-preset-menu-new-group',
          AppText.strings.brNewGroup,
          () => unawaited(_createGroup()),
        );

  /// 「현재 설정을 프리셋으로 저장」 as a row: the ⋮ lists it
  /// ([_settingsEntries]) and it is the 「하나 더하기 줄」 of a brush's press
  /// menu (Q2).
  PanelFlyoutItem? get _saveRow => switch (widget.onPresetSaveRequested) {
    null => null,
    final save => _row(
      'brush-preset-save-button',
      AppText.strings.brSaveAsPreset,
      save,
      icon: Icons.add,
    ),
  };

  /// A brush's PRESS MENU (🗣️the-shared-context-menu-spreads-to-more-
  /// panels, 유저 2026-12-03: 「이 공용 우클릭시스템은 점진적으로
  /// 확대하고싶어. 일단 브러시나 지우개나 그런 브러시 프리셋 패널에
  /// 도입한다던가」): a cell right-clicked or held takes its brush up, as a
  /// tap on it does — I-188-Q1's 「거기에 서고 … 그것의 메뉴」 — then opens
  /// I-188's press menu on it.
  bool _openPresetMenu(
    BuildContext region,
    HeldPress held,
    BrushPreset preset,
  ) {
    widget.onPresetApplied?.call(preset);
    return _openPressMenu(
      region,
      held,
      _presetVerbs(preset.id),
      add: _saveRow,
    );
  }

  /// A group tab's press menu: the press opens the group as a tap on its
  /// tab does — the brush last held there taken up (F-250) — then the menu.
  bool _openGroupMenu(BuildContext region, HeldPress held, BrushGroup? group) {
    _enterTab(group?.id);
    return _openPressMenu(
      region,
      held,
      _groupVerbs(group),
      add: _newGroupRow,
    );
  }

  /// 🗣️Q2 (유저 2026-12-03): 「누른 것의 줄 + 하나 더하기 줄」 — what was
  /// pressed's own verbs, a rule, then the row that makes one more; the
  /// library's whole-library rows stay on the ⋯. Q3: 「메뉴가 열린 패널의
  /// 선택범위만 푼다」 — the library has no selection to let go (the brush
  /// in the hand is the tool's, never none), so the menu lets nothing go
  /// when it closes.
  bool _openPressMenu(
    BuildContext region,
    HeldPress held,
    _Verbs own, {
    required PanelFlyoutItem? add,
  }) {
    final verbs = [?own.rename, ?own.delete, ?own.export];
    final entries = <PanelFlyoutEntry>[
      ...verbs,
      if (add != null) ...[
        if (verbs.isNotEmpty) const PanelFlyoutDivider(),
        add,
      ],
    ];
    if (entries.isEmpty) {
      return false;
    }
    unawaited(showPressMenu(region, entries: entries, held: held));
    return true;
  }

  /// The tab rail: a list of groups down the left edge.
  ///
  /// It costs the brush list no HEIGHT at all, which is the point — adding
  /// a group used to take a row away from the brushes. A 260px panel fits
  /// about three tabs across the top but a dozen down the side, so in this
  /// panel's proportions the rail is also what scales.
  /// The rail, kept as built while nothing it is built from changes — a
  /// pick inside the open group changes none of it (see [_selection]).
  Widget _buildRail() => keptWhileSame(
    _kept,
    #rail,
    (
      widget.groups,
      widget.presets,
      _openGroupId,
      widget.onGroupsReordered != null,
      widget.onGroupEdited != null,
      _railShowIcon,
      _railShowName,
      widget.tool,
    ),
    _buildRailFresh,
  );

  Widget _buildRailFresh() {
    final tabs = _tabs;
    final open = _openGroupId;
    final reorderable = widget.onGroupsReordered != null;
    return ContentScrollbar(
      controller: _railController,
      builder: (context, controller) => StandOnReorderList(
        listKey: const ValueKey<String>('brush-preset-tab-rail'),
        scrollController: controller,
        itemCount: tabs.length,
        entryKeyOf: (index) => ValueKey<String>(
          'brush-preset-tab-entry-${tabs[index]?.id.value ?? 'root'}',
        ),
        // The root section is not a group and always sorts last, so only
        // real tabs drag.
        canMove: (index) => reorderable && tabs[index] != null,
        onReorderItem: _handleTabReorder,
        itemBuilder: (context, index, row) {
          final group = tabs[index];
          return row.grip(
            _BrushGroupTab(
              keyValue: 'brush-preset-tab-${group?.id.value ?? 'root'}',
              label: group?.name ?? brushRootSectionLabel,
              shortcuts: [
                if (group != null) brushGroupActionId(widget.tool, group.id),
              ],
              icon: group?.icon,
              showIcon: _railShowIcon,
              showName: _railShowName,
              showTooltip: !row.reordering,
              onEdit: group == null || widget.onGroupEdited == null
                  ? null
                  : () => _editGroup(group),
              // The tab wears its group's first brush, so a chalk group
              // looks chalky and no one has to pick an icon.
              preview: _firstPresetIn(group?.id),
              selected: group?.id == open,
              onTap: () => _enterTab(group?.id),
              onMenu: (region, held) => _openGroupMenu(region, held, group),
            ),
          );
        },
      ),
    );
  }

  /// The open tab's brushes.
  /// 🚨유저 확정 (`brush-grid-reorder-Q1`, 답 1): the list is a GRID whose
  /// cells still drag into a new order. One column is the same grid with one
  /// column, so nothing here branches on the width and there is no view
  /// where reordering quietly stops working.
  /// The brush grid, kept as built while nothing it is built from changes.
  /// A pick changes none of it: the rows read the selection for themselves
  /// ([_selection]).
  ///
  /// [tipsSayNames]: the cells are too narrow to show a letter of the name
  /// they are to show, so each says it as its tooltip.
  Widget _buildList(
    List<BrushPreset> visible,
    bool reorderable, {
    required bool tipsSayNames,
  }) =>
      keptWhileSame(
        _kept,
        #list,
        (
          visible,
          reorderable,
          tipsSayNames,
          _showTipIcon,
          _showStrokePreview,
          _showName,
          widget.onPresetApplied,
          widget.tool,
        ),
        () =>
            _buildListFresh(visible, reorderable, tipsSayNames: tipsSayNames),
      );

  /// 🚨H37 (유저 2026-09-11): 「이름이나 스트로크 프리뷰 없애고 팁 이미지?
  /// 아이콘만 남게하면 그에 맞춰서 공간 줄이도록」 — a cell is as wide as what
  /// it draws, the way the rail's tabs already are. The four-column ceiling
  /// is about reading STROKES side by side, so a list of bare tips has none.
  bool get _tipsOnly => !_showName && !_showStrokePreview;

  /// How wide a cell wants to be, in the view as it stands.
  double get _cellWants => _tipsOnly
      ? _BrushPresetRow.leastWidth
      : brushPresetCellTargetWidth;

  /// The rail across: its tabs and a LANE (H35, 유저 2026-09-11: 「그룹쪽이랑
  /// 브러시리스트쪽 … 내용물에 공통적으로 스크롤바 넣자. 항상 보이도록」) —
  /// nothing where no group is filed and the list has no rail beside it.
  /// ↩️The bar was laid over the tabs, and only while they overflowed, until
  /// then — on a tablet there was none at all.
  LibraryColumn _railColumn(double lane) => _tabs.isEmpty
      ? (wants: 0, least: 0)
      : (
          wants:
              (_railShowName ? GroupTab.namedWidth : GroupTab.extent) + lane,
          least: GroupTab.extent + lane,
        );

  /// The list across: one cell and a lane.
  LibraryColumn _listColumn(double lane) =>
      (wants: _cellWants + lane, least: _BrushPresetRow.leastWidth + lane);

  Widget _buildListFresh(
    List<BrushPreset> visible,
    bool reorderable, {
    required bool tipsSayNames,
  }) {
    return BrushPresetReorderGrid(
      key: const ValueKey<String>('brush-preset-list'),
      scrollController: _scrollController,
      itemCount: visible.length,
      cellHeight: brushPresetRowHeightFor(
        showName: _showName,
        showStrokePreview: _showStrokePreview,
      ),
      cellTargetWidth: _cellWants,
      maxColumns: _tipsOnly ? null : brushPresetMaxColumns,
      cellsFillTheRow: !_tipsOnly,
      itemKey: (index) =>
          ValueKey<String>('brush-preset-entry-${visible[index].id.value}'),
      onDragStart: (index) {
        _dragging = true;
        _carriedPreset = visible[index].id;
      },
      onDragEnd: () {
        _dragging = false;
        _carriedPreset = null;
        _cancelSpring();
      },
      onReorder: reorderable
          ? (oldIndex, newIndex) => _handleReorder(visible, oldIndex, newIndex)
          : null,
      itemBuilder: (context, index, carry) {
        final preset = visible[index];
        final row = _BrushPresetRow(
          preset: preset,
          shortcuts: [brushPresetActionId(widget.tool, preset.id)],
          selection: _selection,
          onApplied: widget.onPresetApplied,
          onMenu: (region, held) => _openPresetMenu(region, held, preset),
          showTipIcon: _showTipIcon,
          showStrokePreview: _showStrokePreview,
          showName: _showName,
          tooltip: tipsSayNames ? preset.name : '',
          carry: carry,
        );
        // Every cell its own repaint boundary (H40, 2026-09-24). The cells
        // shared the grid viewport's boundary, so a hover highlight, each
        // frame of a tap's ink splash and a pick's selection moving between
        // two cells painted EVERY cell again — every tip preview and stroke
        // sample in the group, off-screen ones included. The dirt of one
        // cell now stops at its own boundary: the list default Flutter's
        // own lists keep (`addRepaintBoundaries`).
        //
        // ⚠️A boundary, not a [StaticRaster] bake: measured the same day, a
        // cell baked under Impeller came out 264 pixels (≤9/255) different
        // from the cell painted — see [StaticRaster.capturePays].
        final zone = RepaintBoundary(child: row);
        // The rows carry tooltips too, and a row drag re-parents them
        // exactly the same way (유저, R4 #11 — same defect, other list).
        return reorderable ? dismissTooltipsOnPress(zone) : zone;
      },
    );
  }

  BrushPreset? _firstPresetIn(BrushGroupId? groupId) {
    for (final preset in widget.presets) {
      if (_ownerGroupId(preset) == groupId) {
        return preset;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final visible = _visiblePresets;
    final reorderable = widget.onPresetsReordered != null;
    // ↩️A key pressed this library's ⋯ and the two buttons beside it (I-40)
    // until F-580 took them off the shortcut list.
    return Listener(
      // Watches the pointer only to spring the tabs open: a reorder drag
      // reports to the row it picked up, never to what is under it now.
      behavior: HitTestBehavior.translucent,
      onPointerMove: (event) => _updateSpringTarget(event.position),
      onPointerUp: (_) => _cancelSpring(),
      child: _buildFrame(context, colorScheme, visible, reorderable),
    );
  }

  Widget _buildFrame(
    BuildContext context,
    ColorScheme colorScheme,
    List<BrushPreset> visible,
    bool reorderable,
  ) {
    return EditorPanelFrame(
      title: AppText.strings.brBrushesTitle,
      // 5 off each edge of the panel — and where a splitter lies along one,
      // the room the tab group already leaves it is that 5 (F-452: this
      // library was the one whose bar already cleared the band, so it
      // looks as it did).
      bodyPadding: _offTheEdges(DockSplitterEdges.of(context)),
      // The panel owns its scrolling — two of them, side by side — so the
      // frame must not wrap it in a third.
      bodyScrolls: false,
      child: widget.presets.isEmpty && widget.groups.isEmpty
          ? SizedBox(
              height: 56,
              child: Center(
                child: HeldToolGlyph(
                  Icon(
                    Icons.brush_outlined,
                    size: 18,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                // Docked, the section hands down a real height and the list
                // takes all of it. Somewhere unbounded — a panel pumped
                // inside a scroll view — it falls back to a fixed extent
                // rather than trying to be infinitely tall.
                final height = constraints.hasBoundedHeight
                    ? constraints.maxHeight
                    : BrushPresetPanel._fallbackListHeight;
                return SizedBox(
                  height: height,
                  child: _columns(
                    context,
                    constraints.maxWidth,
                    visible,
                    reorderable,
                  ),
                );
              },
            ),
    );
  }

  /// The rail and the list beside it in a body [width] wide, as
  /// [brushRailWidthIn] shares it out — and in one narrower than the least
  /// of the two, at that least, scrolled sideways ([OverflowScrollers], the
  /// media pool's way, R10-①).
  ///
  /// 🔬Board the-brush-preset-row-runs-over-on-a-portrait-phone (12-03, found
  /// by the store's portrait phone shots): the library stood 154 wide there,
  /// the named rail took 128 of it and the list's lane 8, and a cell got the
  /// other 8 of the 37 its bar, tip and gap take — the row ran over by 29.
  /// ↩️A floor of 221 had that phone scroll sideways until F-723 had the
  /// rail and the names give way instead.
  Widget _columns(
    BuildContext context,
    double width,
    List<BrushPreset> visible,
    bool reorderable,
  ) {
    final lane = ContentScrollbar.laneIn(context);
    final rail = _railColumn(lane);
    final list = _listColumn(lane);
    final least = rail.least + list.least;
    final body = math.max(width, least);
    // On a device pixel, as a panel's own edges are: the tabs' edges and
    // the list's whole picture stand on it.
    final railWidth = DeviceGrid.of(
      context,
    ).position(brushRailWidthIn(body, rail: rail, list: list));
    final cell = body - railWidth - lane;
    return OverflowScrollers(
      minWidth: least,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_tabs.isNotEmpty)
            SizedBox(key: _railKey, width: railWidth, child: _buildRail()),
          Expanded(
            child: ContentScrollbar(
              controller: _scrollController,
              builder: (context, _) => _buildList(
                visible,
                reorderable,
                tipsSayNames:
                    _showName &&
                    cell < _BrushPresetRow.namedFrom(showTipIcon: _showTipIcon),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One tab in the rail: the group's first brush as its face, its name as the
/// tooltip, and its own rename/delete menu behind a long press — a
/// [GroupTab], the rail's one tab, wearing what only the library's has.
///
/// A rotated label was the obvious alternative and a bad one — Korean and
/// Japanese group names do not read sideways. The brush the group starts
/// with says more anyway.
class _BrushGroupTab extends StatelessWidget {
  const _BrushGroupTab({
    required this.keyValue,
    required this.label,
    required this.preview,
    required this.selected,
    required this.onTap,
    required this.onMenu,
    this.icon,
    this.showIcon = true,
    this.showName = false,
    this.showTooltip = true,
    this.onEdit,
    this.shortcuts = const [],
  });

  /// Opens the tab's press menu ([PressMenuRegion]).
  final bool Function(BuildContext context, HeldPress held) onMenu;

  /// The actions this tab is the button of (I-56) — a group's tab is its
  /// group's shortcut row, and its tooltip wears that row's key as every
  /// button's does. The root section's tab has none: it is not a group.
  final List<String> shortcuts;

  /// The tab's picture: the group's chosen icon, else its first brush, else
  /// a plain folder. Choosing is for when that guess reads wrong.
  Widget _face(ColorScheme colorScheme) {
    if (icon != null) {
      return Icon(
        brushGroupIconGlyph(icon!),
        size: 13,
        color: colorScheme.onSurfaceVariant,
      );
    }
    if (preview != null) {
      return BrushTipPreview(settings: preview!.settings);
    }
    return Icon(
      Icons.folder_outlined,
      size: 13,
      color: colorScheme.onSurfaceVariant,
    );
  }

  final String keyValue;
  final String label;

  /// The group's first brush, or null for an empty group.
  final BrushPreset? preview;
  final bool selected;
  final VoidCallback onTap;

  /// The group's chosen face, or null to fall back to its first brush.
  final BrushGroupIcon? icon;

  /// The rail's view toggles; at least one is always on.
  final bool showIcon;
  final bool showName;

  /// False while the rail is being reordered — see `StandOnReorderList`.
  final bool showTooltip;

  /// Opens the group's name/icon editor — a double tap, which cannot
  /// collide with the single tap that switches group.
  ///
  /// R10: and no longer DELAYS it either. Registering it used to put the
  /// group switch behind the double-tap window, so picking a group took
  /// ~300ms to show — see [InstantTapRegion].
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final tab = GroupTab(
      keyValue: keyValue,
      label: label,
      selected: selected,
      onTap: onTap,
      face: showIcon ? _face(Theme.of(context).colorScheme) : null,
      showName: showName,
      // 🗣️F-319: 「이름이 있는곳은 흐린글자로 표시임」 — the group's key
      // after its name, as a menu row wears one. Nothing where no name
      // shows; the tooltip says it there, as on any button.
      trailing: _BrushKeyText(shortcuts, fontSize: GroupTab.nameFontSize),
      onDoubleTap: onEdit,
    );
    final pressed = PressMenuRegion(onMenu: onMenu, child: tab);
    if (!showTooltip) {
      return pressed;
    }
    // 🗣️the-shared-context-menu-spreads-to-more-panels-Q2's cost (유저
    // 2026-12-03, 「누른 것의 줄 + 하나 더하기 줄」): a tab held by a finger or
    // a pen opened its name's tooltip, and that press is the menu's now —
    // the tooltip is the hover's alone. As the panel tabs' (manual: no
    // long-press recognizer beside the one the menu holds).
    return TooltipTheme(
      data: TooltipTheme.of(
        context,
      ).copyWith(triggerMode: TooltipTriggerMode.manual),
      child: ShortcutTooltip(
        label: label,
        shortcuts: shortcuts,
        child: pressed,
      ),
    );
  }
}

/// Picks a group's face from the fixed catalogue.
///
/// "None" is first and is the default: a tab with no icon wears its first
/// brush, which usually reads better than any icon would. Choosing is for
/// when that guess is wrong.
class _GroupIconPicker extends StatelessWidget {
  const _GroupIconPicker({required this.selected, required this.onPicked});

  final BrushGroupIcon? selected;
  final ValueChanged<BrushGroupIcon?> onPicked;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget cell({
      required String keyValue,
      required Widget child,
      required bool isSelected,
      required VoidCallback onTap,
    }) {
      // Selection reads as colour only, never a checkmark.
      final (:edge, :fill) = chosenCellFace(colorScheme, selected: isSelected);
      return ControlPressClaim(
        onPressed: onTap,
        child: FaceInkWell(
          key: ValueKey<String>(keyValue),
          edge: edge,
          fill: fill,
          onTap: silentPress(onTap),
          child: Container(
            width: 26,
            height: 26,
            padding: edge.dimensions,
            child: child,
          ),
        ),
      );
    }

    return AppWindowField(
      label: AppText.strings.brFolderIcon,
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          cell(
            keyValue: 'brush-preset-group-icon-none',
            isSelected: selected == null,
            onTap: () => onPicked(null),
            child: Icon(
              Icons.block,
              size: 13,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          for (final icon in BrushGroupIcon.values)
            cell(
              keyValue: 'brush-preset-group-icon-${icon.name}',
              isSelected: selected == icon,
              onTap: () => onPicked(icon),
              child: Icon(
                brushGroupIconGlyph(icon),
                size: 13,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// The KEY of a brush library name: its action's live key after the name,
/// dim — the one look a key beside a name has ([ShortcutKeysText]) — at the
/// size of that name, and in no more than [_room] of the row, so a long
/// chord gives its own tail and not the whole name.
class _BrushKeyText extends StatelessWidget {
  const _BrushKeyText(this.actionIds, {required this.fontSize});

  final List<String> actionIds;
  final double fontSize;

  static const double _room = 48;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: _room),
    child: ShortcutKeysText(
      actionIds: actionIds,
      fontSize: fontSize,
      padding: const EdgeInsets.only(left: 2, right: 4),
    ),
  );
}

class _BrushPresetRow extends StatelessWidget {
  const _BrushPresetRow({
    required this.preset,
    required this.shortcuts,
    required this.selection,
    required this.onApplied,
    required this.onMenu,
    required this.showTipIcon,
    required this.showStrokePreview,
    required this.showName,
    required this.tooltip,
    required this.carry,
  });

  final BrushPreset preset;

  /// What a hover on the cell says — the name, where the cell is too narrow
  /// to show a letter of it; a name that ends in its `…` says itself
  /// (F-530).
  final String tooltip;

  /// Opens the cell's press menu ([PressMenuRegion]) — inside the plate,
  /// whose claim would otherwise own the press (`controlOwnsTap`).
  final bool Function(BuildContext context, HeldPress held) onMenu;

  /// What lays a drag around the cell's face ([BrushPresetReorderGrid]).
  final Widget Function(Widget face) carry;

  /// The actions this row is the button of (I-56) — the brush's row of the
  /// shortcut list, in the library of the tool this panel is.
  final List<String> shortcuts;

  /// Which preset is held — read here, so a pick redraws the two rows whose
  /// answer flips and nothing else (H40, see the panel's `_selection`).
  final ValueListenable<BrushPresetId?> selection;
  final ValueChanged<BrushPreset>? onApplied;
  final bool showTipIcon;
  final bool showStrokePreview;
  final bool showName;

  static const double _barWidth = 5;
  static const double _tipSide = 24;
  static const double _tipGap = 6;
  static const double _trailing = 2;

  /// The least a cell is laid at, whatever its view shows: the bar, the tip
  /// and the trailing edge — the list's counterpart of the rail's `extent`,
  /// and exactly the width of a cell showing the tip and nothing else (H37).
  /// The stroke, the name and its key give way down to nothing (F-723); in
  /// a view with no tip they keep the tip's room.
  static const double leastWidth = _barWidth + _tipSide + _trailing;

  /// The narrowest cell a letter of its name shows in.
  static double namedFrom({required bool showTipIcon}) =>
      _barWidth +
      (showTipIcon ? _tipSide + _tipGap : 0) +
      BrushNameLabel.leastWidth +
      _trailing;

  @override
  Widget build(BuildContext context) =>
      SlicedValueListenableBuilder<BrushPresetId?, bool>(
        valueListenable: selection,
        slice: (id) => id == preset.id,
        builder: (context, id) => _build(context, selected: id == preset.id),
      );

  Widget _build(BuildContext context, {required bool selected}) {
    final applied = onApplied;
    final pick = applied == null ? null : () => applied(preset);
    final face = carry(_face(context, selected: selected));
    // 🗣️F-198 (유저 2026-09-27): 「그냥 브라시 그룹 동작하듯이 하라고.
    // **펜다운하면 선택되고** 그런거 싹 다 통일하면 해결이잖아」 — the pick
    // rides the raw pointer the way a group tab's does ([_BrushGroupTab]):
    // a pen or a mouse picks on the DOWN, a finger on a release that did not
    // travel. It fired on the InkWell's tap before, and a tap is the
    // arena's: whoever wins a press that moves — the list's scroller then,
    // the drag's first-move claim now — kills it.
    //
    // 🚨A CLEAR PLATE, as every dock button is: its hover fills its shape
    // under the face, on the sheet the panel stands on, and the dock keeps
    // its image — under a held brush's fill, wholly hidden (🗣️유저
    // 2026-11-25, card a-hover-in-a-capsule-or-a-dock-takes-the-regions-
    // image-again-Q2: 「투명 판으로 — 선택된 칸만 호버가 숨는다」). The carry
    // and the pick sit INSIDE it ([BrushPresetReorderGrid.itemBuilder]).
    // ↩️An [InkWell], whose highlight had the dock's [Material] paint again:
    // a pointer over each brush took the dock's image again.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: brushPresetCellGap),
      child: RailPlateButton(
        tooltip: tooltip,
        // A key's and a screen reader's press: the pointer's pick is
        // [InstantTapRegion]'s, whose lift hushes this one.
        onPressed: silentPress(pick),
        shape: AppShapes.container(AppShapes.windowRadius),
        child: PressMenuRegion(
          onMenu: onMenu,
          child: pick == null
              ? face
              : InstantTapRegion(onTap: (_) => pick(), child: face),
        ),
      ),
    );
  }

  /// What the cell shows — a held brush's fill under it —, which a drag
  /// carries.
  Widget _face(BuildContext context, {required bool selected}) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      // Key kept from the former chip UI so existing flows/tests hold — on
      // what a drag carries, so the brush in the hand is the one it names.
      key: ValueKey<String>('brush-preset-chip-${preset.id.value}'),
      decoration: selected
          ? ShapeDecoration(
              color: colorScheme.surfaceContainerHigh,
              shape: AppShapes.container(AppShapes.windowRadius),
            )
          : const BoxDecoration(),
      child: SizedBox(
        // The ALLOTMENT less the gap this cell insets itself by — the
        // height actually drawn in. ⛔Written out rather than left to
        // the constraint to clamp: a silent clamp is what hid the two
        // pixels the name band overflowed by when F-82 was wired up.
        height:
            brushPresetRowHeightFor(
              showName: showName,
              showStrokePreview: showStrokePreview,
            ) -
            brushPresetCellGap * 2,
        child: Row(
          children: [
            // The bar is the same box whether the row is held or not;
            // only its paint changes. A bar that came and went was a
            // child added and dropped on every pick, laid out again up
            // the row, each object a semantics update (2026-09-26).
            SizedBox(
              width: _barWidth,
              child: Center(
                child: SizedBox(
                  width: 2,
                  height: 22,
                  child: DecoratedBox(
                    key: ValueKey<String>(
                      'brush-preset-bar-${preset.id.value}',
                    ),
                    decoration: selected
                        ? ShapeDecoration(
                            color: colorScheme.primary,
                            shape: AppShapes.container(1),
                          )
                        : const BoxDecoration(),
                  ),
                ),
              ),
            ),
            if (showTipIcon) ...[
              Container(
                width: _tipSide,
                height: _tipSide,
                decoration: SuperellipseFace(
                  color: colorScheme.surfaceContainerHighest,
                  edge: AppShapes.container(
                    AppShapes.wellRadius,
                    side: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                child: BrushTipPreview(
                  settings: preset.settings,
                  well: AppShapes.container(AppShapes.wellRadius),
                ),
              ),
            ],
            Expanded(
              child: Padding(
                // Part of what gives way: in a cell at its least the tip
                // stands alone.
                padding: EdgeInsets.only(left: showTipIcon ? _tipGap : 0),
                child: _rowBody(colorScheme, selected: selected),
              ),
            ),
            const SizedBox(width: _trailing),
          ],
        ),
      ),
    );
  }

  /// The RIGHT AREA: a column of what the view has turned on.
  ///
  /// 🚨★★★F-82 (유저 2026-09-16): 「팁 프리뷰는 왼쪽영역의 중앙정렬로 지금처럼
  /// 두는데, **오른쪽영역을 위에 스트로크 프리뷰**(크기는 지금과같음), **아래를
  /// 브러시 이름**으로 위아래 영역 나눠서 두도록」.
  ///
  /// ↩️The name used to be laid OVER the stroke — `BrushStrokePreview` had an
  /// `overlay` slot for exactly this and nothing else, so the slot went with
  /// it. Every shape the name went through while it rode the stroke is in
  /// [BrushNameLabel]'s own note; none of them made it readable, which is
  /// why it has a band now instead of a treatment.
  ///
  /// ⛔The stroke's height is [brushPresetStrokeBandHeight], not what is left
  /// after the name: 「크기는 지금과같음」. The ROW grows by the band instead
  /// ([brushPresetRowHeightFor]), which is the same one answer the drop slot
  /// is computed from.
  ///
  /// ⚠️CENTRED, not top-aligned, so the two views agree: with both bands on
  /// the column exactly fills the cell and centring changes nothing, and with
  /// the name alone it sits where the old row wrote it rather than clinging
  /// to the top of a cell sized for a tip.
  Widget _rowBody(ColorScheme colorScheme, {required bool selected}) {
    if (!showName && !showStrokePreview) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: brushPresetRowPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (showStrokePreview)
            SizedBox(
              height: brushPresetStrokeBandHeight,
              child: BrushStrokePreview(settings: preset.settings),
            ),
          if (showName)
            SizedBox(
              height: brushPresetNameBandHeight,
              // 🗣️F-319: 「이름이 있는곳은 흐린글자로 표시임」 — the brush's
              // key after its name, as its group's tab wears one.
              child: NameLine(
                inset: BrushNameLabel.inset,
                name: BrushNameLabel(name: preset.name, selected: selected),
                tail: _BrushKeyText(
                  shortcuts,
                  fontSize: BrushNameLabel.fontSize,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// How far the library's body stands off the panel's edges.
const double _libraryMargin = 5;

/// The body's padding: [_libraryMargin] from the panel's sides and bottom,
/// less what [spared] already keeps clear there.
EdgeInsets _offTheEdges(EdgeInsets spared) => EdgeInsets.fromLTRB(
  (_libraryMargin - spared.left).clamp(0, _libraryMargin),
  _libraryMargin,
  (_libraryMargin - spared.right).clamp(0, _libraryMargin),
  (_libraryMargin - spared.bottom).clamp(0, _libraryMargin),
);
