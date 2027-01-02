part of '../editor_workspace.dart';

/// The WORKSPACE DOCKS — where a panel tab may dock, the edge, bottom and
/// centre docks the workspace builds, the bottom dock's height and its
/// collapse — as their own object. The buttons down the edge docks are the
/// strips' ([_WorkspaceStripButtons]).
///
/// 🚨A collaborator carved out of `_EditorWorkspaceState` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: nine State members shared,
/// the layout model above all. It reaches the State through `_state` and
/// rebuilds through `_rebuild`.
class _WorkspaceDocks {
  _WorkspaceDocks(this._state);

  final _EditorWorkspaceState _state;

  /// The first EMPTY slot of a rail, or null when the pool is full. This is
  /// where a panel dropped on the rail's "new group" target lands.
  String? _emptyRailSlot({required bool right}) =>
      _emptySlotOf(_WorkspaceRail._railSlotIds(right: right));

  /// The top strip's, as a rail's ([_emptyRailSlot]).
  String? _emptyTopSlot() => _emptySlotOf(_WorkspaceRail._topSlotIds());

  String? _emptySlotOf(List<String> slots) =>
      slots.where((id) => _state._layout.tabsIn(id).isEmpty).firstOrNull;

  bool _canDockAccept(String dockId, PanelsInHand data) {
    // A group's button brought back over its own group moves nothing.
    if (data.wholeGroup && data.fromGroupId == dockId) {
      return false;
    }
    // The slim edge docks only host narrow-fit panels (the tool bar);
    // everything else docks anywhere.
    if ((dockId == EditorWorkspace.toolLeftGroupId ||
            dockId == EditorWorkspace.toolRightGroupId) &&
        !data.tabIds.every(_EditorWorkspaceState._edgeDockTabIds.contains)) {
      return false;
    }
    // 🗣️I-147-Q2 a (유저 2026-10-30): 「상단 띠에서는 패널마다 버튼 하나 —
    // 버튼이 곧 바닥의 탭」 — a top strip button holds one panel, so it takes
    // none on top of it; a panel comes to the strip by its empty slot.
    if (_WorkspaceRail.isTopSlot(dockId) &&
        _state._layout.tabsIn(dockId).isNotEmpty) {
      return false;
    }
    final going = _goingTo(dockId, data.tabIds);
    return going.isNotEmpty &&
        going.every(
          (tabId) => _state._layout.canMoveTab(tabId: tabId, toDockId: dockId),
        );
  }

  /// What of [tabIds] goes to [dockId] when they are carried there: those
  /// that may stand in it ([_placeHolds]). The rest stay where they are.
  ///
  /// 🗣️the-onion-group-holds-five-panels-Q3 (유저 2026-12-15): 「시트 버튼에
  /// 넣고, 상단 띠로 옮길 땐 깔 수 있는 패널만 간다」 — the stopwatch shares
  /// the sheets' button, and stays there when the sheets go up.
  List<String> _goingTo(String dockId, List<String> tabIds) => [
    for (final tabId in tabIds)
      if (_placeHolds(dockId, tabId)) tabId,
  ];

  /// Whether [tabId] may stand in [dockId] by what the place is for:
  ///
  /// 🗣️I-147 (유저 2026-10-30): 「캔버스패널이랑 메인뷰어패널은 지금처럼
  /// 배경고정. 못움직임」 — the floor's own two stand in its dock and nowhere
  /// else, and nothing else stands there; and 「캔버스베이스 패널들 … 상단띠
  /// 통해 배경에 깔수있게」 — a top strip group holds canvas-base panels
  /// alone ([EditorPanelTab.canvasBase]), since what it holds lies on the
  /// floor.
  bool _placeHolds(String dockId, String tabId) =>
      _EditorWorkspaceState._floorHomeTabIds.contains(tabId) ==
          (dockId == EditorWorkspace.centerGroupId) &&
      (!_WorkspaceRail.isTopSlot(dockId) ||
          _state._tabs.tabFor(tabId).canvasBase);

  /// A dock's stacked sections with the PS/AE-style drop feedback.
  Widget buildDockHost(
    String dockId, {
    bool compact = false,
    bool chromeless = false,
    bool stripAtBottom = false,
    List<Widget>? trailing,
    bool collapsed = false,
  }) {
    return EditorDockHost(
      chromeless: chromeless,
      stripAtBottom: stripAtBottom,
      trailing: trailing,
      collapsed: collapsed,
      layout: _state._layout,
      dockId: dockId,
      tabResolver: _state._tabs.tabFor,
      inHand: _state._inHand,
      compact: compact,
      canAccept: (data) => _canDockAccept(dockId, data),
      onTabSelected: (tabId) {
        _state._claimPanelOf(tabId);
        _state._mutatingLayout(() {
          _state._layout.selectTab(dockId, tabId);
        });
        _state._unfoldFor(tabId);
      },
      onPanelsDropped: (data, insertIndex) =>
          _state._place(data, dockId, insertIndex),
      onLifted: (data) => _state._inHand.value = data,
      flash: _state._panelFlash,
    );
  }

  EditorDockDropZone _emptyDockZone(
    String dockId,
    Axis axis, {
    bool expandToFill = false,
  }) {
    return EditorDockDropZone(
      dockId: dockId,
      axis: axis,
      inHand: _state._inHand,
      canAccept: (data) => _canDockAccept(dockId, data),
      expandToFill: expandToFill,
      onDropped: (data) => _state._place(data, dockId, 0),
    );
  }

  /// A workspace STRIP: a column of buttons down one edge, in pills
  /// ([StripPill]).
  ///
  /// One of the two also holds the tool column (whichever [dockId] the
  /// `tools` tab currently lives in — the left-handed switch moves it); the
  /// other is the SUB-STRIP, which used to be an empty 0px dock. Both carry
  /// the same thing underneath: one button per rail GROUP, which opens and
  /// closes that group's column beside the strip.
  ///
  /// Where the strip with the tools is too short for the panels' buttons,
  /// they stand on the other after its own ([arrangeStrips]) — their panels
  /// open where they did. A new group is made on neither then: no strip has
  /// a place left for its button.
  Widget buildEdgeDock(EditorPanelDockSide side, Size room) {
    final right = side == EditorPanelDockSide.right;
    final dockId = _WorkspaceRail.toolDockOf(right: right);
    final (tools: hasTools, :groups) = _state._rail.stripHolds(
      right: right,
      room: room,
    );
    final emptySlot = _state._rail.arrangementIn(room).panelsAcross
        ? null
        : _emptyRailSlot(right: right);
    final ground = StripGround.worn;
    final strip = Padding(
      padding: EdgeInsets.fromLTRB(
        right ? ground.inner : ground.margin,
        ground.start,
        right ? ground.margin : ground.inner,
        ground.margin,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The tool column is rendered as CONTENT, not through a dock host.
          // A host fills whatever it is handed — that is right for a panel
          // and wrong for a strip, and it is why the group buttons under the
          // tools sat at the far end of the tool strip while the sub-strip's
          // sat at the top. Both strips read from the top down now, which is
          // the only way they read as one family.
          if (hasTools)
            Flexible(child: _toolColumn(_state._layout.tabsIn(dockId).first)),
          _state._strips.build(
            groups: groups,
            emptySlot: emptySlot,
            after: hasTools,
          ),
        ],
      ),
    );
    return EditorPanelDock.filled(
      side: side,
      // The THIRD link in the window-origin chain: this strip decides the
      // x the canvas starts at, so its width is landed on the grid.
      width: DeviceGrid.of(_state.context).position(ToolsPanel.dockWidth),
      dockId: dockId,
      // 고정 도킹 (유저 확정): the strip renders with NO panel frame — no tab
      // name, no lock, no X, no grip. It holds what it holds, and a header
      // over a column of buttons is a title for something that needs no
      // title. Every other dock keeps its strip.
      //
      // Each of its pills is drawn from one image while it stays the same
      // ([StripPill]), and this one is in the FLOOR: the two strips are the
      // only chrome that survives every rung of the ladder, including "every
      // panel closed" — which measured 2.5–3.6 ms/frame with nothing on
      // screen but them, the top strip and an empty canvas. Dozens of icon
      // buttons and swatches, re-executed on the GPU for a pointer that moved
      // over the canvas. 🔬F-533, 2026-11-01; [StillRaster]'s class doc has
      // the run.
      child: strip,
    );
  }

  /// The tool column: [tabId]'s content, held open as a dock's is
  /// ([OpenTabContent]) — the strip is rebuilt by every layout notify.
  Widget _toolColumn(String tabId) {
    final tab = _state._tabs.tabFor(tabId);
    return OpenTabContent(
      tabId: tab.id,
      identity: tab.contentIdentity,
      build: () => Builder(builder: tab.builder),
    );
  }

  /// The canvas keeps at least this much of the workspace's height, the
  /// way [minCenterWidth] keeps it width against the side docks. The bottom
  /// dock had no such guard, and the floor this round added is a force that
  /// GROWS it — without a ceiling a few stacked sections would push the
  /// canvas to zero and then refuse to shrink back.
  static const double _minCenterHeight = 120;

  /// What the window can spare for the bottom dock: everything but the
  /// canvas's own minimum and the splitter between them.
  ///
  /// ONE helper, read by BOTH the render clamp and the splitter's stop. The
  /// first round of this change wrote those two from different premises —
  /// one capped at the model's maximum, the other capped at nothing — and
  /// they agreed only in the default configuration.
  double bottomDockCeiling(double availableExtent) {
    if (!availableExtent.isFinite) {
      return double.infinity;
    }
    return math.max(
      0.0,
      availableExtent - _minCenterHeight - DockEdgeSplitter.thickness,
    );
  }

  /// How tall the dock opens in a window that spares it [availableExtent]
  /// while no hand has sized it — what the drawing, the hand's first pull
  /// and its ceiling all read.
  double bottomDockOpening(double availableExtent) =>
      EditorWorkspace.bottomDockHeightFallbackFor(
        availableExtent,
        DeviceGrid.of(_state.context),
      );

  /// 🚨결정 8: 「하단 = **화면 절반**까지」 — how far the dock may be DRAGGED.
  /// The number the user gave was never in the code as a limit; it lived
  /// only in the opening fallback.
  ///
  /// ⚠️And never less than it opens at ([bottomDockOpening]): where half a
  /// short window is under the least it opens at, a hand that could not
  /// hold what is on the screen brought it down under its first pixel
  /// (the-bottom-panel-jumps-on-its-first-pull, 2026-12-20).
  ///
  /// ⚠️Deliberately NOT [bottomDockCeiling]. That one answers a different
  /// question — what the WINDOW can physically spare — and the dock's own
  /// minimum (the height its panels need to render at all) is measured
  /// against it. Folding half the window into that answer squeezed panels
  /// below their floor on any window taller than twice the timeline's
  /// minimum, which is most of them; measured, it took a row of lanes off
  /// two test surfaces that had nothing to do with dock size.
  ///
  /// ★A ceiling on the HAND is not a licence to under-draw. Half the window
  /// is where a drag stops; a panel that needs more than that to exist at
  /// all still gets what the window can spare.
  double bottomDockDragCeiling(double availableExtent) {
    if (!availableExtent.isFinite) {
      return double.infinity;
    }
    return math.max(
      0.0,
      math.min(
        math.max(
          availableExtent * EditorWorkspace.bottomDockCeilingFraction,
          bottomDockOpening(availableExtent),
        ),
        bottomDockCeiling(availableExtent),
      ),
    );
  }

  /// [dockId] folded — the floating region, or a rail's group: its 문턱
  /// plus whatever the ACTIVE tab says it needs at that size
  /// ([EditorPanelTab.collapsedExtent]).
  ///
  /// Collapsed is not CLOSED — 유저 확정. The region stays on screen, keeps
  /// its threshold, and keeps taking drops; it just stops asking for a
  /// third of the drawing.
  ///
  /// ⛔It used to be a flat 70. That number was a guess at "the sill plus a
  /// brief line of whatever is open", and the panel was never told about it:
  /// the dock simply handed it 40px over a 136px floor, the shell's overflow
  /// branch put it in a scroller at its natural height, and what showed was
  /// the top of it — the command bar and four pixels of grid. Asking the tab
  /// is what turns that crop into a representation, and it is also what lets
  /// a tab with nothing to say at that size collapse to its sill alone
  /// (유저 확정 for 콘티·뷰어).
  double foldedHeight(String dockId) {
    final tabId = _state._layout.activeTabIn(dockId);
    final extent = tabId == null
        ? 0.0
        : _state._tabs.tabFor(tabId).collapsedExtent;
    return EditorPanelTabs.stripHeight + math.max(0.0, extent);
  }

  /// How tall the bottom panel is drawn — read by the layout that positions
  /// it AND by the cover the floor is told about, so the panel and the hole
  /// it makes in the artwork can never disagree.
  ///
  /// 🚨ON WHOLE DEVICE PIXELS, AS THE WIDTHS BESIDE IT ARE (card every-
  /// control-lights-without-its-regions-image, 검증/서피스 2027-01-02).
  /// ↩️It was the height a hand left, or half the window's, as it came: on
  /// the Surface (1.5 × 0.8) a stored 712.92 stood the whole region at device
  /// 958.5. Everything in it lay across two pixels, and a name whose baseline
  /// came to exactly half a pixel was rounded by the last bit of its sum — up
  /// where its row was drawn live, down where it was drawn from an image.
  double bottomDockHeight(double availableExtent) {
    final grid = DeviceGrid.of(_state.context);
    return grid.position(_bottomDockHeight(availableExtent, grid));
  }

  double _bottomDockHeight(double availableExtent, DeviceGrid grid) {
    if (_state._bottomDockCollapsed) {
      // Through the same ceiling as the open height: collapsed is smaller,
      // but in a window short enough for even that to crowd the drawing out
      // it is still the window that decides.
      //
      // ⚠️A clearance, as the floor below is: its row is laid at the height
      // it asks for. ↩️On the nearest pixel (0673579cea, 2027-01-02) the row
      // ran over the dock by up to one.
      return math.min(
        grid.clearance(foldedHeight(EditorWorkspace.bottomGroupId)),
        math.max(0.0, bottomDockCeiling(availableExtent)),
      );
    }
    // Clamped on the way OUT as well as on the drag: a workspace saved
    // before this floor existed, or one whose bottom dock gained a taller
    // tab since, must still open at a height its panels fit in.
    // D37: a share of the window when nothing has been dragged
    // ([EditorWorkspace.bottomDockHeightFraction]). A dock the user HAS
    // sized keeps its pixels — see [sideDockWidthFraction] for why a
    // fraction is the opening and not a binding.
    // ⛔결정 8 did NOT clamp HERE, and the attempt is left recorded because
    // it looked obviously right and was not: 「하단 = 화면 절반까지」 limits
    // the HAND, and capping this expression at a bare half changed a dock
    // whose panels need more than half to render at all — that dock then
    // drew under its own floor. Measured: it took a row of lanes off two
    // test surfaces that never touch dock size.
    //
    // 🆕H22 (유저 2026-08-23): 「타임라인패널 크기 키워둔채로 창 크기
    // 축소하면 **그 크기 그대로 유지**되어있음. 창 크기 바꾸면 사이드띠의
    // 패널이랑 통일해서 비율대로 작아져야하는데」 — so the half DOES bind on
    // the way out. It is what the side rails have always done (their 37.5%
    // ceiling is applied where they are drawn, not only where they are
    // dragged), and this dock being the one exception is the report.
    //
    // ★Both readings hold at once because the floor is folded into the
    // ceiling rather than left underneath it: the half stops a DRAGGED
    // height from surviving a window that shrank, and a dock that needs
    // more than half to exist at all is still never squeezed below what it
    // needs. 결정 8's failure mode was a ceiling that could win against the
    // floor; this one cannot.
    // ⚠️A floor is a clearance: put on the grid short of itself it would be
    // a dock its panels do not fit in.
    final floor = grid.clearance(
      _state._verticalDockMinimumExtent(EditorWorkspace.bottomGroupId),
    );
    final opening = bottomDockOpening(availableExtent);
    // ★The half binds a DRAGGED height and nothing else, and that is the
    // whole difference between this and the attempt 결정 8 rejected. An
    // opening is already computed from the window in front of us; clamping
    // it again is what squeezed a dock under its own floor. A dragged
    // height was chosen in a window that may be gone, so it is the one that
    // has to answer to the window that is here.
    final wanted = math.max(
      _state._layout.hasDockExtent(EditorWorkspace.bottomGroupId)
          ? math.min(
              _state._layout.dockExtent(
                EditorWorkspace.bottomGroupId,
                fallback: opening,
              ),
              bottomDockDragCeiling(availableExtent),
            )
          : opening,
      floor,
    );
    // …but never past what the window has. A floor is a promise about how
    // the dock divides its own height, not a claim on someone else's: when
    // the window cannot pay it, the dock yields and the sections share the
    // shortfall ([dockSectionExtents]) with the shell's scroller behind
    // them. The user can always drag their way back out.
    return math.min(wanted, bottomDockCeiling(availableExtent));
  }

  /// The floating region over the canvas: the timeline and the paper panels
  /// it switches between.
  ///
  /// It is a Stack child of this route and NOT an OverlayPortal — an
  /// OverlayPortal's child draws under the next OverlayEntry, so one dialog
  /// would bury the timeline and swallow its clicks. Being a plain child
  /// means it takes pointers over its whole rectangle, which is why the
  /// clip is not decoration: without it the four corners the silhouette cut
  /// away would still eat strokes aimed at the canvas behind them.
  /// The floating region's PANELS — the heavy part, and the part that does
  /// not depend on a single extent.
  ///
  /// Built above the extent builder and handed in, so pulling the region's
  /// edge re-lays the timeline out without rebuilding it (see the note where
  /// it is built).
  Widget buildBottomDockContent({required bool onTop}) => buildDockHost(
    EditorWorkspace.bottomGroupId,
    // 이름 없이 아이콘만 (유저 확정) — the 문턱 says WHICH panel with a
    // glyph and a tooltip. The tab's label is still its only accessibility
    // name, so the names move into the tooltip rather than out of
    // existence.
    compact: true,
    // 정체성은 창틀 향한 변에: the 문턱 rides the edge against the window
    // frame, which is the far side from the artwork — so it flips with the
    // region out of the same law that moved the resize handle.
    stripAtBottom: !onTop,
    trailing: [foldButton(EditorWorkspace.bottomGroupId, onTop: onTop)],
    collapsed: _state._bottomDockCollapsed,
  );

  Widget buildBottomDock({
    required double availableExtent,
    required Widget? content,
    EdgeInsets from = EdgeInsets.zero,
    bool onTop = false,
    List<Widget> grips = const [],
  }) {
    if (content == null ||
        _state._layout.tabsIn(EditorWorkspace.bottomGroupId).isEmpty) {
      return _emptyDockZone(EditorWorkspace.bottomGroupId, Axis.horizontal);
    }
    return SuperellipseClip(
      key: const ValueKey<String>('floating-bottom-region'),
      shape: _floatingBottomShape(from, onTop: onTop),
      // The height is the layout's to hand out now (see
      // [bottomDockHeight]); the region just fills what it is given.
      //
      // ★The grips are INSIDE this clip (R2 #11). They used to sit
      // outside it, beside the region, which is why hovering one lit a
      // straight bar against a rounded panel: the clip is what makes a
      // grip read as the panel's own edge.
      child: Stack(
        children: [
          Positioned.fill(child: content),
          ...grips,
        ],
      ),
    );
  }

  /// The silhouette of the floating region.
  ///
  /// A corner that lies ON the window's own edge is square: a rounded one
  /// there would show the scaffold through the notch rather than the
  /// artwork, which reads as a rendering fault rather than as a shape. So
  /// the rule is about where the edges ARE, and it keeps holding when the
  /// region gains its symmetric side inset — asked of each of its corners by
  /// how far in from the window it stands ([from]), for one side may stand
  /// past a strip's pills and the other not.
  RoundedSuperellipseBorder _floatingBottomShape(
    EdgeInsets from, {
    required bool onTop,
  }) {
    const radius = Radius.circular(AppShapes.floatingPanelRadius);
    // The corner that lies ON the window's own edge is square; the one
    // facing the artwork is round. Which is which flips with the region's
    // edge, and pulling the sides in rounds the flush pair too, because
    // then they are not touching the frame either.
    Radius flush(double side) =>
        side > 0 || from.top > 0 ? radius : Radius.zero;
    final (left, right) = (flush(from.left), flush(from.right));
    return AppShapes.containerRadius(
      onTop
          ? BorderRadius.only(
              topLeft: left,
              topRight: right,
              bottomLeft: radius,
              bottomRight: radius,
            )
          : BorderRadius.only(
              topLeft: radius,
              topRight: radius,
              bottomLeft: left,
              bottomRight: right,
            ),
    );
  }

  /// What folds [dockId] to its strip and opens it again: the floating
  /// region and a rail's group alike. [onTop] says which edge the strip
  /// stands on.
  Widget foldButton(String dockId, {required bool onTop}) {
    final region = dockId == EditorWorkspace.bottomGroupId;
    final folded = _state._isFolded(dockId);
    return AppIconButton(
      keyValue: region ? 'floating-bottom-collapse' : '$dockId-collapse',
      tooltip: folded
          ? AppText.strings.panelExpandRegion
          : AppText.strings.panelCollapseRegion,
      size: AppIconButtonSize.dense,
      shortcuts: [if (region) EditorActionIds.regionFold],
      onPressed: () => _state._toggleFolded(dockId),
      // The chevron points where the region would GO — toward the artwork
      // to open, toward the frame to collapse — so it flips with the edge
      // rather than always meaning "down".
      icon: Icon(
        folded == onTop
            ? Icons.keyboard_arrow_down
            : Icons.keyboard_arrow_up,
      ),
    );
  }

  /// The FLOOR: the center dock — the canvas by default — or the top strip
  /// group laid there ([_EditorWorkspaceState._laidFloorDockId]). Unlike
  /// the edge docks it always occupies its region — the center emptied
  /// stays a full-size surface.
  Widget buildFloorDock() {
    final laid = _state._laidFloorDockId();
    if (laid != EditorWorkspace.centerGroupId) {
      return buildDockHost(laid, chromeless: true);
    }
    if (_state._layout.tabsIn(EditorWorkspace.centerGroupId).isEmpty) {
      return _emptyDockZone(
        EditorWorkspace.centerGroupId,
        Axis.vertical,
        expandToFill: true,
      );
    }
    // The floor has NO tab strip. Two reasons, and either alone would be
    // enough: the strip would be under the panels floating on it (the left
    // column starts at the floor's own top-left corner, so its first 30
    // pixels are exactly where the tabs used to be), and the switch between
    // the floor's panels has moved to the top strip, where it is reachable
    // whatever is open.
    //
    // Losing the strip also takes the canvas's lock glyph and its X, and
    // that is the protection rather than a hole in it: a surface with no
    // grip cannot be dragged off the floor by a slip of the hand, which is
    // what the default lock was there to prevent.
    return buildDockHost(EditorWorkspace.centerGroupId, chromeless: true);
  }
}
