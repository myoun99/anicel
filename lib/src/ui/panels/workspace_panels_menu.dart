import 'dart:async';

import 'package:flutter/widgets.dart';

import '../brush/brush_bar.dart';

/// One entry of the AppBar's Panels menu — its icon its tab's, as the floor
/// switch's is ([WorkspaceFloorTab]).
typedef WorkspacePanelEntry = ({
  String tabId,
  String label,
  IconData icon,
  bool visible,
});

/// One choice of the top strip's FLOOR switch. Label and icon come from the
/// panel's own tab definition rather than from a second set of strings, so
/// the switch and the panel can never disagree about what a thing is called.
typedef WorkspaceFloorTab = ({String tabId, String label, IconData icon});

/// Bridges the AppBar's Panels menu and the workspace: the workspace
/// attaches its live panel catalog + a visibility toggler; the menu widget
/// listens and calls [toggle]. Closed (X-ed) panels reopen from here.
class WorkspacePanelsMenuController extends ChangeNotifier {
  List<WorkspacePanelEntry> Function()? _entriesProvider;
  void Function(String tabId)? _toggler;
  void Function()? _layoutReset;
  bool Function()? _canResetLayout;
  Listenable? _relay;

  List<WorkspacePanelEntry> get entries => _entriesProvider?.call() ?? const [];

  bool get isAttached => _entriesProvider != null;

  void toggle(String tabId) => _toggler?.call(tabId);

  /// Whether [resetLayout] — the factory arrangement back (Window > Reset
  /// Workspace Layout) — would change anything: its row is out where it
  /// would not (F-583) and lit where it would (I-176). ↩️It said only that
  /// a workspace was attached.
  bool get canResetLayout => _canResetLayout?.call() ?? false;

  void resetLayout() => _layoutReset?.call();

  /// Which edge the tool strip lives on.
  ///
  /// It used to be answered by dragging the tab across the workspace. With
  /// 고정 도킹 nothing drags any more, so the left-handed choice the strip
  /// was always meant to offer needs a switch of its own — and it rides
  /// the layout, which is already persisted, rather than a new setting.
  bool get toolRailOnRight => _toolRailOnRight?.call() ?? false;

  bool get canMoveToolRail => _toolRailMover != null;

  void setToolRailOnRight(bool onRight) => _toolRailMover?.call(onRight);

  bool Function()? _toolRailOnRight;
  void Function(bool onRight)? _toolRailMover;

  /// Which panel is lying on the FLOOR — the bottom layer the artwork or a
  /// media page is drawn on, under everything else the shell floats.
  ///
  /// The top strip's canvas/viewer pair is a switch for exactly this, and it
  /// lives above the workspace in the tree, so it asks through the same
  /// bridge the Panels menu already uses rather than growing a second one.
  String? get floorTabId => _floorTabId?.call();

  /// The panels that may lie on the floor, in strip order.
  List<WorkspaceFloorTab> get floorTabs => _floorTabs?.call() ?? const [];

  void selectFloorTab(String tabId) => _floorTabSelector?.call(tabId);

  String? Function()? _floorTabId;
  List<WorkspaceFloorTab> Function()? _floorTabs;
  void Function(String tabId)? _floorTabSelector;

  /// The top strip's floor BUTTONS past the rule in the floor's pill — the
  /// groups whose panels lie on the floor one at a time (I-147). Built by the workspace:
  /// they are its strip buttons, with its bands and its drops.
  Widget floorGroups(BuildContext context) =>
      _floorGroups?.call(context) ?? const SizedBox.shrink();

  WidgetBuilder? _floorGroups;

  /// Undo's cluster, where the tools' strip is too short to keep it
  /// (`arrangeStrips`) — nothing where it stands beside the tools.
  Widget historyPill(BuildContext context) =>
      _historyPill?.call(context) ?? const SizedBox.shrink();

  WidgetBuilder? _historyPill;

  /// How much of the top strip's end the right strip's pills stand in, in a
  /// window that gives the strips [room], with the brush's bar [barAlong]
  /// the top one — null off it. None where they start under the top strip.
  double cornerKept(Size room, double? barAlong) =>
      _cornerKept?.call(room, barAlong) ?? 0;

  double Function(Size room, double? barAlong)? _cornerKept;

  /// Which edge the FLOATING REGION is docked to — the timeline and the
  /// paper panels it switches between.
  ///
  /// 아래 도킹 영역은 위/아래 설정 가능 (유저 확정). No new rule was needed
  /// for what flips: 「기하는 캔버스 향한 변에, 정체성은 창틀 향한 변에」
  /// already decides it, so docking at the top puts the resize handle below
  /// and the 문턱 above out of the same one law.
  bool get regionOnTop => _regionOnTop?.call() ?? false;

  bool get canMoveRegion => _regionMover != null;

  void setRegionOnTop(bool onTop) => _regionMover?.call(onTop);

  bool Function()? _regionOnTop;
  void Function(bool onTop)? _regionMover;

  /// The brush's bar — where it stands, whether it stands at all, and where
  /// it would land in a hand: the one the strip and the canvas's floor both
  /// read ([BrushBar]). The workspace keeps it with the layout.
  final BrushBar brushBar = BrushBar();

  /// Whether the tool strip holds its tools alone — without the shortcut
  /// buttons (undo, redo, onion, solo …) and the rule under them.
  ///
  /// 🗣️I-128 (유저 2026-10-25): 「이 숏컷 버튼 안쓰는 사람 위해서 설정의 패널에
  /// 해당 영역 끌수있게 옵션 제공. 조작단축버튼이랑 도구 버튼 사이의 가로
  /// 구분선도 그 경우 없어도되니 사라지도록」. It rides the layout, as the
  /// brush's bar does.
  bool get railToolsOnly => _railToolsOnly?.call() ?? false;

  bool get canSetRailToolsOnly => _railToolsOnlySetter != null;

  void setRailToolsOnly(bool toolsOnly) =>
      _railToolsOnlySetter?.call(toolsOnly);

  bool Function()? _railToolsOnly;
  void Function(bool toolsOnly)? _railToolsOnlySetter;

  /// The floating region's fold — its chevron's press, and its key's (I-40).
  void toggleRegionFolded() => _regionFolder?.call();

  VoidCallback? _regionFolder;

  /// Called by the workspace; [relay] (the layout model) drives menu
  /// refreshes.
  void attach({
    required List<WorkspacePanelEntry> Function() entriesProvider,
    required void Function(String tabId) toggler,
    required Listenable relay,
    void Function()? layoutReset,
    bool Function()? canResetLayout,
    bool Function()? toolRailOnRight,
    void Function(bool onRight)? toolRailMover,
    String? Function()? floorTabId,
    List<WorkspaceFloorTab> Function()? floorTabs,
    void Function(String tabId)? floorTabSelector,
    WidgetBuilder? floorGroups,
    WidgetBuilder? historyPill,
    double Function(Size room, double? barAlong)? cornerKept,
    bool Function()? regionOnTop,
    void Function(bool onTop)? regionMover,
    bool Function()? railToolsOnly,
    void Function(bool toolsOnly)? railToolsOnlySetter,
    VoidCallback? regionFolder,
  }) {
    _relay?.removeListener(notifyListeners);
    _entriesProvider = entriesProvider;
    _toggler = toggler;
    _layoutReset = layoutReset;
    _canResetLayout = canResetLayout;
    _toolRailOnRight = toolRailOnRight;
    _toolRailMover = toolRailMover;
    _floorTabId = floorTabId;
    _floorTabs = floorTabs;
    _floorTabSelector = floorTabSelector;
    _floorGroups = floorGroups;
    _historyPill = historyPill;
    _cornerKept = cornerKept;
    _regionOnTop = regionOnTop;
    _regionMover = regionMover;
    _railToolsOnly = railToolsOnly;
    _railToolsOnlySetter = railToolsOnlySetter;
    _regionFolder = regionFolder;
    _relay = relay..addListener(notifyListeners);
    // Attach runs inside the workspace's initState — mid-build. The menu
    // strip sits ABOVE the workspace in the tree and is already built, so
    // a synchronous notify would mark it dirty during this same build;
    // defer the initial refresh past the frame.
    scheduleMicrotask(() {
      if (_entriesProvider != null) {
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    brushBar.dispose();
    super.dispose();
  }

  void detach() {
    _relay?.removeListener(notifyListeners);
    _relay = null;
    _entriesProvider = null;
    _toggler = null;
    _layoutReset = null;
    _canResetLayout = null;
    _toolRailOnRight = null;
    _toolRailMover = null;
    _floorTabId = null;
    _floorTabs = null;
    _floorTabSelector = null;
    _floorGroups = null;
    _historyPill = null;
    _cornerKept = null;
    _regionOnTop = null;
    _regionMover = null;
    _railToolsOnly = null;
    _railToolsOnlySetter = null;
    _regionFolder = null;
  }
}
