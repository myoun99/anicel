part of '../editor_workspace.dart';

/// The RAIL — the column of panel groups beside the canvas: its slots,
/// groups and hosts, opening and toggling a group, dropping a tab into
/// one, the history controls and the colour face it carries, and the band
/// it paints — as its own object.
///
/// 🚨A collaborator carved out of `_EditorWorkspaceState` (the audit's SRP cut,
/// 2026-09-02). It reaches the State through `_state` and rebuilds
/// through `_rebuild`.
/// What one rail column build settled before laying out its groups: the
/// side, the open groups on it, the width it was given, the hosts the groups
/// mount, and the grip's ceiling. The column reads it instead of six
/// captured locals.
typedef _RailRoom = ({
  EditorPanelDockSide side,
  bool right,
  List<String> open,
  double width,
  Map<String, Widget> hosts,
  double dragCeiling,
});

/// Everything the head of the tool rail shows: whether each door is lit,
/// whether the active row wears its onion, and whether the active layer is
/// soloed.
typedef _RailAnswers = ({
  bool showsUndo,
  bool showsRedo,
  bool onionOn,
  bool canToggleOnion,
  bool hasMarquee,
  bool canConfirm,
  bool soloOn,
});

class _WorkspaceRail {
  _WorkspaceRail(this._state);

  final _EditorWorkspaceState _state;

  /// The slots of one rail, in order, whatever is in them.
  static List<String> _railSlotIds({required bool right}) => [
    for (var slot = 1; slot <= EditorWorkspace.railSlots; slot += 1)
      EditorWorkspace.railGroupId(right: right, slot: slot),
  ];

  /// The slots of one rail that HOLD something — the buttons that exist.
  List<String> _railGroups({required bool right}) =>
      _filled(_railSlotIds(right: right));

  /// The top strip's slots, in order, whatever is in them
  /// ([EditorWorkspace.topGroupId]).
  static List<String> _topSlotIds() => [
    for (var slot = 1; slot <= EditorWorkspace.railSlots; slot += 1)
      EditorWorkspace.topGroupId(slot: slot),
  ];

  /// Whether [dockId] is one of the top strip's slots.
  static bool isTopSlot(String dockId) => dockId.startsWith('top-');

  /// Whether [dockId] is a group of a rail — panels beside the drawing.
  static bool isRailGroup(String dockId) => dockId.startsWith('rail-');

  /// The top strip's slots that HOLD something — its floor buttons.
  List<String> _topGroups() => _filled(_topSlotIds());

  List<String> _filled(List<String> slots) => [
    for (final id in slots)
      if (_state._layout.tabsIn(id).isNotEmpty) id,
  ];

  /// The open groups of one rail, in rail order — the column, top to
  /// bottom.
  List<String> openRailGroups({required bool right}) => [
    for (final id in _railGroups(right: right))
      if (_state._openRails.contains(id)) id,
  ];

  /// Whether [dockId] is on screen: every dock but a rail group the user
  /// closed, and of the floor's — its own and the top strip's groups — the
  /// one lying there.
  bool dockShows(String dockId) {
    if (isRailGroup(dockId)) {
      return _state._openRails.contains(dockId);
    }
    if (isTopSlot(dockId) || dockId == EditorWorkspace.centerGroupId) {
      return _state._laidFloorDockId() == dockId;
    }
    return true;
  }

  /// Lays [tabId] — a panel of a top strip group — on the floor, in front
  /// of its group; null gives the floor back to its own two.
  void layOnTheFloor(String? tabId) {
    _state._mutatingLayout(() {
      if (tabId != null) {
        final at = _state._layout.locateTab(tabId);
        if (at == null || !isTopSlot(at.dockId)) {
          return;
        }
        _state._layout.selectTab(at.dockId, tabId);
      }
      _state._laidFloorTab.value = tabId;
    });
    _state._claimPanelOf(tabId);
  }

  /// A strip button pressed: a rail's opens or closes its group beside the
  /// drawing; the top strip's lays its group on the floor — 「깔 때는
  /// 하나씩만 여는거니까」 (I-147), so pressed again it stays.
  void _pressStripGroup(String groupId) {
    if (isTopSlot(groupId)) {
      layOnTheFloor(_state._layout.activeTabIn(groupId));
    } else {
      _toggleRailGroup(groupId);
    }
  }

  /// A strip button carried to [toId] — an empty slot of any
  /// strip, or a rail's button — with every panel it holds (🗣️I-147:
  /// 「해당 버튼들 패널들 통째로 옮길수있도록」), as a panel dropped there
  /// goes ([_dropIntoRailGroup]: one verb for the slot and the button).
  ///
  /// It lands showing, as a placed panel does ([ensureRailOpen]): open
  /// beside the drawing, or on the top strip its front panel laid.
  void carryGroupTo({required String fromId, required String toId}) {
    final going = isTopSlot(toId)
        ? floorPanelsOf(fromId, toId)
        : _state._layout.tabsIn(fromId);
    final front = _state._layout.activeTabIn(fromId);
    if (front == null || going.isEmpty) {
      return;
    }
    // The front, if it goes; a panel that stays behind does not land.
    final landing = going.contains(front) ? front : going.first;
    _state._mutatingLayout(() {
      _placeCarried(fromId: fromId, toId: toId, front: landing);
      _state._rebuild(() => _state._openRails.remove(fromId));
    });
    _landShowing(landing);
  }

  /// 🗣️I-147-Q2 a (유저 2026-10-30): onto a rail's button what it holds
  /// JOINS that group, its front panel in front; 「상단 띠에서는 패널마다
  /// 버튼 하나」 — into the top strip a group of several stands as a button
  /// per panel, in the strip's empty slots; anywhere else it moves whole,
  /// its size with it ([EditorPanelLayoutModel.moveGroup]).
  void _placeCarried({
    required String fromId,
    required String toId,
    required String front,
  }) {
    final layout = _state._layout;
    final tabs = layout.tabsIn(fromId);
    if (layout.tabsIn(toId).isNotEmpty) {
      // ⚠️[setToolRailOnRight] appends a group the same way — two, so not
      // one body yet (CLAUDE.md, the rule of three): the third merges them.
      for (final tabId in tabs) {
        layout.moveTab(
          tabId: tabId,
          toDockId: toId,
          insertIndex: layout.tabsIn(toId).length,
        );
      }
      layout.selectTab(toId, front);
    } else if (isTopSlot(toId) && tabs.length > 1) {
      for (final tabId in floorPanelsOf(fromId, toId)) {
        if (_state._docks._emptyTopSlot() case final slot?) {
          layout.moveTab(tabId: tabId, toDockId: slot, insertIndex: 0);
        }
      }
    } else {
      layout.moveGroup(fromDockId: fromId, toDockId: toId);
    }
  }

  /// What of [groupId]'s panels goes up when it is carried to the top
  /// strip's [slotId]: those that may lie on the floor
  /// ([_WorkspaceDocks._placeHolds]); the rest stay on its side button.
  ///
  /// 🗣️the-onion-group-holds-five-panels-Q3 (유저 2026-12-15): 「시트 버튼에
  /// 넣고, 상단 띠로 옮길 땐 깔 수 있는 패널만 간다」 — the stopwatch shares
  /// the sheets' button, and stays there when the sheets go up.
  List<String> floorPanelsOf(String groupId, String slotId) => [
    for (final tabId in _state._layout.tabsIn(groupId))
      if (_state._docks._placeHolds(slotId, [tabId])) tabId,
  ];

  /// [tabId], carried with its button, showing where it landed.
  void _landShowing(String tabId) {
    final at = _state._layout.locateTab(tabId);
    if (at != null) {
      ensureRailOpen(at.dockId);
      _state._landed(tabId, at.dockId);
    }
    _state._layoutPersistence.scheduleLayoutSave();
  }

  void _toggleRailGroup(String railId) {
    final opening = !_state._openRails.contains(railId);
    _state._mutatingLayout(
      () => _state._rebuild(() {
        if (!_state._openRails.remove(railId)) {
          _state._openRails.add(railId);
        }
      }),
    );
    if (opening) {
      _state._claimPanelOf(_state._layout.activeTabIn(railId));
      _bringIntoWindow(railId);
    }
    _state._layoutPersistence.scheduleLayoutSave();
  }

  /// The head of the tool rail: undo, redo, the onion toggle, 선택 해제, 확정
  /// and the solo — what a hand reaches for BETWEEN strokes, which is the
  /// rail's whole job.
  ///
  /// Undo and redo keep the keys they wore in the top strip
  /// (`undo-button` / `redo-button`); they are old keys and a good number
  /// of tests hold them, so the move costs those tests nothing.
  ///
  /// Wording is borrowed from the action registry by id rather than tabled
  /// again — every one of them is a registry action, and their names are
  /// already translated for the shortcut dialog.
  Widget _railHistoryControls({Axis axis = Axis.vertical}) {
    final session = _state.widget.session;
    final hand = _state.widget.selectionInHand;
    final canvas = _state.widget.canvasSelectionCommands;
    // What Ctrl+D lets go of: the canvas's, or a sheet's.
    CanvasSelectionCommands? selection() => hand?.selected ?? canvas;
    final confirm = _state.widget.confirm;
    final history = _state.widget.history;
    return SlicedListenableBuilder<_RailAnswers>(
      listenable: Listenable.merge([
        session,
        session.historyManager,
        session.onionSkin.layerIds,
        // 확정 answers from the tool, the selection, the transform mode and
        // the held stroke ([ConfirmVerb.changes]) — and, through 적용, from
        // the cel under the playhead, which the session and the history
        // below already bring.
        ?confirm?.changes,
        ?history?.changes,
        // ㉜: the deselect button's enablement is the SELECTION's news, and
        // it arrives on that object's own channel — the selection layer
        // mutates inside builds and gesture handlers, so its notify is
        // microtask-deferred rather than riding a session notify.
        ?(hand ?? canvas),
      ]),
      // 🚨The buttons rebuild when an ANSWER moves, not when news arrives
      // (2026-09-26). The session notifies constantly and every stroke's
      // commit announces itself on three of the channels above, while the
      // doors almost never change — each pen-up rebuilt all five of them.
      slice: () {
        final layer = session.activeLayer;
        return (
          showsUndo: history?.showsUndo ?? false,
          showsRedo: history?.showsRedo ?? false,
          // Onion is PER LAYER (the per-layer model retired the master
          // switch), so this button is the active row's onion — the same
          // thing the `O` action toggles, not the legend's bulk sweep.
          onionOn:
              layer != null &&
              session.onionSkin.isLayerOnionSkinEnabled(layer.id),
          canToggleOnion: session.onionSkin.canToggleOnionSkin,
          hasMarquee: selection()?.hasRegion ?? false,
          canConfirm: confirm?.canConfirm ?? false,
          soloOn: session.visibilitySolo.layerVisibilitySoloEnabled,
        );
      },
      builder: (context, answers) {
        final buttons = <Widget>[
          // 🚨THE KEYS' OWN VERBS — [HistoryVerbs]. These two called the
          // document's undo straight past the polygon, the transform box
          // and F-173 until H42's survey (유저 2026-09-24).
          //
          // ⚠️After the lift: a rail button opens on its press's release,
          // and the contact census hears that release last — pressed
          // inside the release, the verb counted the button's own contact
          // as a tool in flight and refused. The finger taps wait for the
          // same reason (`TouchShortcutLayer._handleUp`).
          //
          // 🚨A PRESS ASKS THE VERB, AS THE KEYS DO, AND THE BUTTON ONLY
          // LOOKS BY WHAT IT WAS LAST BUILT ON ([HistoryVerbs.showsUndo]).
          // ↩️The look answered the press too: a file's first stroke, undone
          // before the GPU had told what it changed, stayed — the press
          // unsaid. ↩️And what could be undone, as the last frame had it:
          // pressed after the stroke landed and before the frame that shows
          // it, the button was dead yet (🔬5 of 20 at once, 3 of 20 at 5 ms —
          // card an-undo-pressed-between-two-quick-strokes-is-lost-while-a-
          // frame-comes, 2026-12-27).
          RailButton(
            keyValue: 'undo-button',
            tooltip: editorActionLabel(EditorActionIds.undo),
            shortcuts: const [EditorActionIds.undo],
            icon: editorActionGlyph(EditorActionIds.undo)!,
            selected: false,
            onPressed: history == null
                ? null
                : () => scheduleMicrotask(history.undo),
            looksOff: !answers.showsUndo,
          ),
          RailButton(
            keyValue: 'redo-button',
            tooltip: editorActionLabel(EditorActionIds.redo),
            shortcuts: const [EditorActionIds.redo],
            icon: editorActionGlyph(EditorActionIds.redo)!,
            selected: false,
            onPressed: history == null
                ? null
                : () => scheduleMicrotask(history.redo),
            looksOff: !answers.showsRedo,
          ),
          RailButton(
            keyValue: 'rail-onion-skin-button',
            tooltip: editorActionLabel(EditorActionIds.onionSkinToggle),
            shortcuts: const [EditorActionIds.onionSkinToggle],
            icon: editorActionGlyph(EditorActionIds.onionSkinToggle)!,
            selected: answers.onionOn,
            onPressed: answers.canToggleOnion
                ? session.onionSkin.toggleOnionSkin
                : null,
          ),
          // ㉜ (user, 2026-08-12): 「선택 해제 버튼이 없다」. The VERB was
          // already here — `Ctrl+D` runs it — so this is the entrance and
          // nothing else. It sits with undo/redo/onion because it is the
          // same kind of thing: what a hand reaches for BETWEEN strokes.
          //
          // Its wording comes from the action registry by id, like its
          // three neighbours, so the button and the shortcut dialog cannot
          // end up calling it two different names.
          if (canvas != null)
            RailButton(
              keyValue: 'rail-deselect-button',
              tooltip: editorActionLabel(EditorActionIds.selectionDeselect),
              shortcuts: const [EditorActionIds.selectionDeselect],
              icon: editorActionGlyph(EditorActionIds.selectionDeselect)!,
              selected: false,
              // Dimmed with nothing selected rather than hidden: a button
              // that comes and goes is one you have to look for.
              //
              // 🚨`hasRegion`, NOT `hasSelection`. The region is a
              // DOCUMENT-level fact and survives tool switches (R28-S);
              // `hasSelection` asks the MOUNTED selection layer, which
              // exists only while a selection tool is active, and answers
              // `false` the moment that layer unbinds. So the button went
              // dead the instant you picked the brush, with the selection
              // still on screen and Ctrl+D still working — 유저: 「다른툴
              // 이동하면 선택중인상태인데도 비활성화되있어」.
              //
              // `hasSelection` keeps its own job: arrow keys nudge instead
              // of flipping frames, and that one really does need a live
              // layer to nudge.
              //
              // 🗣️THE MARQUEE AND NOTHING ELSE (유저 2026-10-14, I-40):
              // 「선택해제 버튼/기능은 대상은 오직 선택도구의 선택한것만이야.
              // 프레임이나 레이어 선택범위 작동한건 대상이아니야」 — and the
              // button was asked for because 「선택해제 버튼 — 태블릿엔
              // 키보드가 없다」 (deselect-button). ↩️From 08-26 it let go of
              // the timeline's four kinds too, a session's own reading of
              // 유저 2026-08-27 「선택해제 타임라인에 중복으로 존재하는거」:
              // the timeline's copy of this button went, and its half was
              // poured in here, which nobody asked for.
              onPressed: answers.hasMarquee
                  ? () => selection()?.deselect()
                  : null,
            ),
          // 🗣️확정 (유저 2026-09-24, confirm-button-Q1): 「버튼 하나 · 아이콘
          // 고정 · 할 게 없으면 회색」, and the glyph is Enter's ↵ — ⛔NOT a
          // check mark. It is Enter's door, so it wears Enter's name and
          // Enter's keys from the registry like its neighbours.
          if (confirm != null)
            RailButton(
              keyValue: 'rail-confirm-button',
              tooltip: editorActionLabel(EditorActionIds.confirm),
              shortcuts: const [EditorActionIds.confirm],
              icon: editorActionGlyph(EditorActionIds.confirm)!,
              selected: false,
              onPressed: answers.canConfirm ? confirm.confirm : null,
            ),
          // 🗣️I-51 (유저 2026-09-26): 「비지블 솔로 버튼, 자주쓰니까 왼쪽띠의
          // 확정버튼 밑에 두번째 입구 두기. 로직은 정확히 똑같으니
          // 재사용/통일」 — the legend eye's 활성 레이어 솔로, a second door:
          // its verb, its registry name and keys, its glyph, and its state
          // in colour.
          RailButton(
            keyValue: 'rail-visibility-solo-button',
            tooltip: editorActionLabel(EditorActionIds.layerVisibilitySolo),
            shortcuts: const [EditorActionIds.layerVisibilitySolo],
            icon: editorActionGlyph(EditorActionIds.layerVisibilitySolo)!,
            selected: answers.soloOn,
            onPressed: session.visibilitySolo.toggleLayerVisibilitySolo,
          ),
        ];
        assert(buttons.length == _historyButtons);
        return StripPillButtons(axis: axis, children: buttons);
      },
    );
  }

  /// Putting a panel somewhere OPENS that somewhere.
  ///
  /// A rail group can be closed, and a panel placed into a closed one is a
  /// panel that has silently disappeared — the same failure whether it was
  /// dropped there, reopened from the Panels menu, or revealed by a browser
  /// "open". So every path that places a panel comes through here rather
  /// than each remembering on its own.
  ///
  /// An OPEN group can be out of sight as well — scrolled out of its rail's
  /// window — and that is the same failure, so a rail group none of which
  /// shows is brought into the window whether or not it had to be opened
  /// ([_bringIntoWindow]).
  ///
  /// On the floor, somewhere is what lies there: a top strip group is laid,
  /// and the floor's own dock takes the floor back.
  void ensureRailOpen(String dockId) {
    if (isRailGroup(dockId)) {
      if (!dockShows(dockId)) {
        _openRailGroup(dockId);
      }
      _bringIntoWindow(dockId);
      return;
    }
    if (dockShows(dockId)) {
      return;
    }
    if (dockId == EditorWorkspace.centerGroupId) {
      layOnTheFloor(null);
    } else if (isTopSlot(dockId)) {
      layOnTheFloor(_state._layout.activeTabIn(dockId));
    }
  }

  /// Opens the rail group [railId] — a change to what the docks show
  /// ([_EditorWorkspaceState._mutatingLayout]).
  void _openRailGroup(String railId) {
    _state._mutatingLayout(
      () => _state._rebuild(() => _state._openRails.add(railId)),
    );
    _state._layoutPersistence.scheduleLayoutSave();
  }

  /// The rail group asked to be brought into its rail's window, and which
  /// asking it is — until the build that lays the group out takes it
  /// ([_takeStandShowing]): its column says where that stands the rail
  /// ([_railColumn]).
  ({String railId, int asking})? _brought;

  /// How many times a group was asked for ([_brought]).
  int _askings = 0;

  /// Brings the rail group [railId] into its rail's window when the window
  /// shows none of it, by the least scroll that shows all of it
  /// ([_takeStandShowing]). All of it fits: a group is never taller than its
  /// rail ([_railGroupHeight]).
  ///
  /// 🚨A GROUP OPENED IS A GROUP ON SCREEN (card
  /// the-media-button-lights-but-no-media-panel-shows, 2026-11-15: 「버튼만
  /// 켜진 색이 되고 소재 목록 패널은 어디에도 안 뜬다」). A group keeps the
  /// height it was left at and a rail that cannot fit its groups scrolls
  /// ([_railGroupHeight]) — so one opened under two others stood below the
  /// window. Measured in a 1920×1209 window as the workspace ships: the
  /// window ends at 623.7 and the media pool opened at 712, under the
  /// colours and the sheets, its button lit and nothing else on screen
  /// changed.
  ///
  /// ⛔IN THE FRAME IT OPENS IN, not the one after: the column that lays the
  /// group out says where it stands, and the rail is stood there in that
  /// layout ([ScrollStoodInLayout]). A rail still moving stops first — what
  /// carried it would carry it on past the group.
  void _bringIntoWindow(String railId) {
    final asking = _askings += 1;
    final controller = _state._railScrollControllers[_railSlotIds(
      right: true,
    ).contains(railId)]!;
    if (singleScrollPixelsOf(controller) case final pixels?) {
      controller.jumpTo(pixels);
    }
    _state._rebuild(() => _brought = (railId: railId, asking: asking));
  }

  /// The asking for [railId], if it is the group asked for ([_brought]),
  /// TAKEN: where its rail stands to show the group at [top], [height] tall
  /// — or null, when [window] shows some of it already.
  ///
  /// ⛔TAKEN BY THE BUILD THAT LAYS THE GROUP OUT, whichever way that build
  /// answers it. An asking left standing would be answered by whichever
  /// later build found the group out of the window — the rail scrolled away
  /// from it by hand, the app's window drawn shorter — and the rail would
  /// jump to it then.
  ///
  /// ⛔ONLY A GROUP THE WINDOW SHOWS NONE OF — 🗣️유저 2026-11-15
  /// (the-media-button-lights-but-no-media-panel-shows-Q1: 「a 하나도 안
  /// 보일 때만 데려온다(지금 넣은 것)」). One it shows a part of opens where
  /// the hand left the rail, over heights the hand set, as it opened before
  /// 2026-11-15 — ⛔not brought in whole.
  ///
  /// It comes in whole, by the law a walk keeps its step in view by
  /// ([revealScrollOffset]), measured where its column lays it.
  ScrollStand? _takeStandShowing(
    String railId,
    ScrollWindow window, {
    required double top,
    required double height,
  }) {
    final brought = _brought;
    if (brought == null || brought.railId != railId) {
      return null;
    }
    _brought = null;
    if (top < window.offset + window.viewport &&
        top + height > window.offset) {
      return null;
    }
    final group = (start: top, extent: height, margin: 0.0);
    return (asking: brought.asking, pixels: revealScrollOffset(window, group));
  }

  /// Moves the tool strip to the requested edge (the left-handed choice).
  ///
  /// This used to be a tab drag across the workspace. With 고정 도킹 the
  /// tab has no grip, so the choice needed a switch — and it lands in the
  /// LAYOUT, which is already persisted, rather than a new setting file.
  void setToolRailOnRight(bool onRight) {
    final from = onRight
        ? EditorWorkspace.toolLeftGroupId
        : EditorWorkspace.toolRightGroupId;
    final to = onRight
        ? EditorWorkspace.toolRightGroupId
        : EditorWorkspace.toolLeftGroupId;
    final tabs = _state._layout.tabsIn(from);
    if (tabs.isEmpty) {
      return; // Already on the requested edge.
    }
    _state._mutatingLayout(() {
      for (final tabId in tabs) {
        _state._layout.moveTab(
          tabId: tabId,
          toDockId: to,
          insertIndex: _state._layout.tabsIn(to).length,
        );
      }
    });
  }

  /// How many buttons [_railHistoryControls] holds.
  int get _historyButtons =>
      4 +
      (_state.widget.canvasSelectionCommands == null ? 0 : 1) +
      (_state.widget.confirm == null ? 0 : 1);

  /// Where the strips' pills stand in a window that gives them [room]
  /// ([arrangeStrips]).
  StripArrangement arrangementIn(Size room) {
    final layout = _state._layout;
    final onRight = layout.tabsIn(EditorWorkspace.toolRightGroupId).isNotEmpty;
    final beside = _railGroups(right: onRight).length;
    final barAlong = _state._barAlongStrip.value;
    return arrangeStrips(
      room: (
        down: room.height - StripGround.worn.start - StripPill.margin,
        top:
            _topRoomIn(room, barAlong) -
            (_cornerIsFree(room, barAlong) ? _cornerWidth : 0),
      ),
      history: _state._railToolsOnly.value ? 0 : _historyButtons,
      tools: ToolsPanel.toolCount,
      panels: (
        beside: beside,
        across: _railGroups(right: !onRight).length + beside,
      ),
    );
  }

  /// The dock the tools stand in when their strip is the one on that side.
  static String toolDockOf({required bool right}) => right
      ? EditorWorkspace.toolRightGroupId
      : EditorWorkspace.toolLeftGroupId;

  /// What the strip down one side holds in a window that gives the strips
  /// [room], from the top: the tools' column, and the panels' buttons.
  ({bool tools, List<String> groups}) stripHolds({
    required bool right,
    required Size room,
  }) {
    final tools = _state._layout.tabsIn(toolDockOf(right: right)).isNotEmpty;
    final across = arrangementIn(room).panelsAcross;
    return (
      tools: tools,
      groups: [
        if (!across || !tools) ..._railGroups(right: right),
        if (across && !tools) ..._railGroups(right: !right),
      ],
    );
  }

  /// How far the pills down one side run, end to end — null where the strip
  /// holds none.
  double? _pillsRun({required bool right, required Size room}) {
    final (:tools, :groups) = stripHolds(right: right, room: room);
    if (!tools && groups.isEmpty) {
      return null;
    }
    final besideTools =
        !_state._railToolsOnly.value && !arrangementIn(room).historyOnTop;
    // Past the strip's own length the tools scroll.
    return math.min(
      StripPill.runOf([
        if (tools && besideTools) _historyButtons,
        if (tools) ToolsPanel.toolCount,
        groups.length,
      ]),
      room.height - StripGround.worn.start - StripPill.margin,
    );
  }

  /// What the top strip has over, in a window that gives the strips [room],
  /// past what stands there whatever else does — with the brush's bar
  /// [barAlong] it, null off it.
  double _topRoomIn(Size room, double? barAlong) =>
      room.width -
      StripPill.margin * 2 -
      StripPill.runOf([
        // The app's own two, the floor's, and what is laid on it.
        2,
        _state._tabs.floorTabIds().length,
        _topGroups().length,
      ]) -
      (StripPill.gap + projectTabMinWidth + StripPill.pad * 2) -
      // The brush's bars stand whole where they were put.
      (barAlong == null ? 0 : StripBrushGroup.fullWidth);

  /// Whether the right strip's pills may have the top one's end, where that
  /// strip lies on the canvas and the brush's bar is [barAlong] it: neither
  /// the bar nor the battery stands there, and the top strip's own have the
  /// room without it.
  bool _cornerIsFree(Size room, double? barAlong) =>
      _state._stripsOnCanvas.top > 0 &&
      barAlong != BrushBarPlace.stripEnd &&
      !_state.widget.topStripBattery &&
      _topRoomIn(room, barAlong) >= _cornerWidth;

  /// What the right strip's pills take of the top one's end.
  static double get _cornerWidth => StripPill.gap + StripPill.thickness;

  /// How far up past the other strip's the right one's pills start: from the
  /// window's own corner, where the top strip leaves it free.
  ///
  /// 🗣️F-750 (유저 2026-12-26): 「오른쪽 띠는 오른쪽위에 브러시바가 없다거나
  /// 해서 공간이 비면 오른쪽 위 끝까지 붙어있다던가.」
  ///
  /// ⛔Whether the projects' tabs reach that far is not asked: they come and
  /// go as projects are opened, and the pills would move with them. They
  /// have the row up to the corner ([cornerKept]).
  double riseIn(Size room) =>
      cornerKept(room, _state._barAlongStrip.value) > 0
      ? _state._stripsOnCanvas.top
      : 0;

  /// The end the top strip leaves to the right one's pills, where they stand
  /// in the corner ([riseIn]) — with the brush's bar [barAlong] it, where it
  /// stands or where a hand is about to put it.
  double cornerKept(Size room, double? barAlong) =>
      _cornerIsFree(room, barAlong) && _pillsRun(right: true, room: room) != null
      ? _cornerWidth
      : 0;

  /// How far in from each end of the top strip its pills stand: to the last
  /// of the projects' tabs — and the brush's bar where it was put past them —
  /// and to what is at the strip's very end, the bar or the battery.
  ///
  /// ⛔Each tab counted as wide as one may be: what stands clear of them
  /// steps aside as projects are opened, and not as one is named.
  ({double start, double end}) _topPillsIn(Size room) {
    final battery = _state.widget.topStripBattery
        ? EditorTopStrip.batteryWidthIn(_state.context)
        : 0.0;
    final end = battery > 0 ? StripPill.gap + battery : 0.0;
    final head =
        StripPill.runOf([
          2,
          _state._tabs.floorTabIds().length,
          _topGroups().length,
          if (arrangementIn(room).historyOnTop) _historyButtons,
        ]) +
        StripPill.gap;
    final shared =
        room.width -
        StripPill.margin * 2 -
        head -
        cornerKept(room, _state._barAlongStrip.value) -
        end;
    final projects = _state.widget.projects?.sessions.length ?? 1;
    final tabs = math.min(
      shared,
      projects * projectTabMaxWidth + StripPill.pad * 2,
    );
    const bar = StripBrushGroup.fullWidth;
    final from = StripPill.margin + head;
    return switch (_state._barAlongStrip.value) {
      null => (start: from + tabs, end: _inFromTheEnd(battery)),
      BrushBarPlace.stripEnd => (
        start: from + tabs,
        end: _inFromTheEnd(bar + end),
      ),
      final along => (
        start: from + tabs + math.max(0, shared - bar - tabs) * along + bar,
        end: _inFromTheEnd(battery),
      ),
    };
  }

  static double _inFromTheEnd(double pills) =>
      pills > 0 ? StripPill.margin + pills : 0;

  /// The strips' pills where they lie on a canvas of [box] size — those of
  /// one side as one, for nothing stands between them. None beside a ground
  /// of the strips' own.
  CanvasEdgePills pillsOnCanvas(Size box, Size room) {
    final lies = _state._stripsOnCanvas;
    if (lies.top == 0) {
      return CanvasEdgePills.none;
    }
    var pills = CanvasEdgePills.none;
    void stand(String name, CanvasEdge edge, Rect rect) => pills = pills.and(
      CanvasEdgePill(
        name: 'strip-$name',
        edge: edge,
        rect: rect,
        floor: box,
        child: null,
      ),
    );
    for (final right in const [false, true]) {
      if (_pillsRun(right: right, room: room) case final run?) {
        stand(
          right ? 'right' : 'left',
          right ? CanvasEdge.right : CanvasEdge.left,
          Rect.fromLTWH(
            right
                ? box.width - StripPill.margin - StripPill.thickness
                : StripPill.margin,
            lies.top + StripGround.worn.start - (right ? riseIn(room) : 0),
            StripPill.thickness,
            run,
          ),
        );
      }
    }
    final (:start, :end) = _topPillsIn(room);
    final row = Rect.fromLTRB(
      StripPill.margin,
      StripPill.margin,
      box.width - StripPill.margin,
      StripPill.margin + StripPill.thickness,
    );
    stand(
      'top',
      CanvasEdge.top,
      Rect.fromLTRB(row.left, row.top, start, row.bottom),
    );
    if (end > 0) {
      stand(
        'top-end',
        CanvasEdge.top,
        Rect.fromLTRB(box.width - end, row.top, row.right, row.bottom),
      );
    }
    return pills;
  }

  /// Where one rail's column of panels [width] wide starts: how far in from
  /// its side of the floor, and how far down it — [room] is what the region
  /// leaves of the floor, over it or under it, and the column steps in past
  /// the strips' [pills] where it would lie on them.
  static ({double from, double top}) seatOf({
    required bool right,
    required double width,
    required Rect room,
    required CanvasEdgePills pills,
  }) {
    const gap = _EditorWorkspaceState._railGroupGap;
    Rect at(EdgeInsets clear) {
      final from = math.max(gap, right ? clear.right : clear.left);
      final top = math.max(room.top + gap, clear.top);
      final left = right ? room.right - from - width : from;
      return Rect.fromLTRB(
        left,
        top,
        left + width,
        math.max(top, room.bottom),
      );
    }

    final stands = at(pills.clearOf(at, apart: gap));
    return (
      from: (right ? room.right - stands.right : stands.left) - gap,
      top: stands.top,
    );
  }

  /// Undo's cluster beside the tools: null where the strip is held to its
  /// tools alone (I-128), and where it stands on the top strip.
  Widget? historyBesideTools(Size room) =>
      _state._railToolsOnly.value || arrangementIn(room).historyOnTop
      ? null
      : _railHistoryControls();

  /// Undo's cluster on the top strip, where it stands there.
  Widget historyPillOnTop(BuildContext context) =>
      !arrangementIn(StripRoom.of(context)).historyOnTop
      ? const SizedBox.shrink()
      : Padding(
          padding: EdgeInsets.only(left: StripPill.gap),
          child: StripPill(
            debugLabel: 'strip:history',
            child: _railHistoryControls(axis: Axis.horizontal),
          ),
        );

  /// The dual swatch, when [railId] is the group holding the colour picker.
  ///
  /// Null everywhere else: a rail button says what it holds with the glyph
  /// of its first panel, and this is the one panel whose STATE is the thing
  /// worth saying.
  Widget? _colorRailFace(String railId) {
    final background = _state.widget.colorBackground;
    if (background == null ||
        !_state._layout.tabsIn(railId).contains(EditorWorkspace.colorTabId)) {
      return null;
    }
    return SlicedValueListenableBuilder<BrushToolState, int>(
      valueListenable: _state._brushTool,
      slice: (state) => state.color,
      builder: (context, toolState) => ValueListenableBuilder<int>(
        valueListenable: background,
        // Keeps the swatch's long-standing name: it changed address, not
        // identity, and every finder that means "the colour control" says
        // this.
        builder: (context, backgroundColor, _) => ColorSlotPair(
          key: const ValueKey<String>('tool-color-button'),
          keyPrefix: 'tool-color',
          foreground: Color(toolState.color),
          background: Color(backgroundColor),
          // The Photoshop gesture, carried by the BACK SLOT itself.
          onBackgroundTap: () {
            final foreground = _state._brushTool.value.color;
            _state._brushTool.value = _state._brushTool.value.copyWith(
              color: backgroundColor,
            );
            background.value = foreground;
          },
        ),
      ),
    );
  }

  /// A panel dropped on a strip button JOINS that group and shows it —
  /// dropping something out of sight would be a silent move. A top strip
  /// button's group shows by lying on the floor ([ensureRailOpen]).
  void _dropIntoRailGroup(String railId, EditorPanelTabDragData data) {
    _state._placeTab(data, railId, _state._layout.tabsIn(railId).length);
    ensureRailOpen(railId);
  }

  /// One rail group's height: what it was left at, floored by what its
  /// panels need and capped by the rail.
  ///
  /// ⚠️Not a share of the rail. The rail used to divide its height between
  /// whatever was open, so opening a second group resized the first —
  /// which is a column's behaviour, not a floating panel's. 유저 확정: the
  /// saved height is FIXED, and a rail that cannot fit them all scrolls.
  double _railGroupHeight(String railId, double railExtent) {
    if (_state._isFolded(railId)) {
      return _state._docks.foldedHeight(railId);
    }
    final floor = _state._verticalDockMinimumExtent(railId);
    final wanted = math.max(
      floor,
      _state._layout.dockExtent(
        railId,
        fallback: EditorWorkspace.railGroupHeight,
      ),
    );
    return railExtent.isFinite ? math.min(wanted, railExtent) : wanted;
  }

  /// The panel HOSTS of one rail, built once per workspace build and handed
  /// to [buildRailColumn] rather than built inside it.
  ///
  /// ★A host does not depend on any extent — only on WHAT is docked — so
  /// building it inside the extent builder made every splitter frame
  /// rebuild every open panel on both rails. Hoisting it means the element
  /// tree sees the identical widget instance and skips the subtree
  /// wholesale, exactly the way the floor rides through as a `child:`.
  Map<String, Widget> railHosts({required bool right}) => {
    for (final id in openRailGroups(right: right))
      id: _state._docks.buildDockHost(
        id,
        trailing: [_state._docks.foldButton(id, onTop: true)],
        collapsed: _state._isFolded(id),
      ),
  };

  /// The VERTICAL band one rail's column actually occupies, in the floor's
  /// own coordinates — or null when that rail has nothing open.
  ///
  /// A rail panel keeps the height it was left at, so an open rail covers a
  /// band and not a whole edge. Anything deciding whether it is IN THE WAY
  /// has to compare against this rather than against the width alone.
  ({double top, double bottom})? railBand({
    required bool right,
    required double top,
    required double foot,
    required double height,
    required DeviceGrid grid,
  }) {
    final open = openRailGroups(right: right);
    if (open.isEmpty) {
      return null;
    }
    // The band's own [top] is a link in the chain to a rail-docked canvas:
    // the panel, and anything docked in it, begins there — the column's own
    // top, on the grid already ([seatOf]).
    final available = math.max(0.0, height - top - foot);
    // 🚨★★The band has to be laid out by the SAME arithmetic as the
    // column, in the same order, or it describes a rail that is not
    // drawn. The column runs `take(height)` then `take(gap)` per group, so
    // this runs the identical sequence and reads the position after the
    // last HEIGHT — the trailing gap is taken and never counted, exactly
    // as there.
    //
    // ⛔A raw sum here became measurably wrong the moment the column
    // became a run: driven on a height grip, 40 of 40 steps disagreed at
    // 1.125, 1.25 and 1.35, worst 0.98 device px. It reproduced at 1.25,
    // where every other quantization in this round is inert — which is
    // what identified the run conversion as the cause rather than the
    // ratio.
    //
    // ⚠️The two loops are still hand-duplicated: this one measures against
    // `available`, the column against its own `railExtent`. They agree by
    // care rather than by construction, and the honest fix is for the
    // column to publish its geometry — a larger change than this round.
    final run = grid.run(from: top);
    var contentEnd = top;
    for (final id in open) {
      run.take(_railGroupHeight(id, available));
      contentEnd = run.position;
      run.take(_EditorWorkspaceState._railGroupGap);
    }
    final content = contentEnd - top;
    return (top: top, bottom: top + math.min(content, available));
  }

  /// The rail's column for the height it was given: the open groups
  /// stacked on the device grid, the gaps between them, the grip that
  /// resizes the rail, and a scrollbar when the groups overflow.
  Widget _railColumn(
    BuildContext context,
    BoxConstraints constraints,
    _RailRoom room,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final railExtent = constraints.hasBoundedHeight
        ? constraints.maxHeight
        : double.infinity;
    final heights = [
      for (final id in room.open) _railGroupHeight(id, railExtent),
    ];
    var content = 0.0;
    for (final height in heights) {
      content += height + _EditorWorkspaceState._railGroupGap;
    }
    content -= _EditorWorkspaceState._railGroupGap;
    final controller = _state._railScrollControllers[room.right]!;
    final strip = DeviceGrid.of(
      context,
    ).position(EditorPanelTabs.stripHeight);

    // Each room.open group is its OWN floating object: the app's corner,
    // clipped so the corner is real rather than painted, and a gap of
    // pasteboard between it and its neighbour.
    //
    // ★Its grips live INSIDE that clip, laid along the two edges they
    // resize. The clip is what makes them read as the panel's own edge
    // lighting up rather than as a bar parked beside it — a 5px band
    // cannot carry a 14px corner by itself (유저, R2 #11).
    Widget group(int i, double top) {
      final railId = room.open[i];
      return SuperellipseClip(
        shape: AppShapes.container(AppShapes.floatingPanelRadius),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: colorScheme.surface,
                  shape: AppShapes.container(AppShapes.floatingPanelRadius),
                ),
                // The edges the two grips below lie on (F-452).
                child: DockSplitterEdges(
                  left: room.right,
                  right: !room.right,
                  bottom: true,
                  child: ScrollWindowPart(
                    controller: controller,
                    top: top,
                    head: strip,
                    floor: _state._isFolded(railId)
                        ? _state._docks.foldedHeight(railId)
                        : _state._verticalDockMinimumExtent(railId),
                    child: room.hosts[railId] ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            _widthGrip(railId, room),
            // As the region has none while folded: its height is the strip's.
            if (!_state._isFolded(railId)) ...[
              _heightGrip(railId, railExtent),
              _cornerGrip(railId, room, railExtent),
            ],
          ],
        ),
      );
    }

    // The rail's own cumulative chain, and the textbook case for a
    // run: floor each cumulative POSITION and take each extent as
    // the difference of neighbours. ⛔Snapping `heights[i]` and
    // `_railGroupGap` on their own instead would drift — n groups
    // would carry n roundings, all in the same direction, and the
    // last panel would walk off the rail's bottom.
    //
    // ⚠️A gap of 8 is 9 device px at 1.125 and 10.8 at 1.35, so the
    // run legitimately hands back slightly different gaps; that is
    // the residue landing where it must rather than accumulating.
    final children = <Widget>[];
    final run = DeviceGrid.of(context).run();
    final window = (
      offset: singleScrollPixelsOf(controller) ?? 0,
      viewport: railExtent,
    );
    ScrollStand? stand;
    for (var i = 0; i < room.open.length; i += 1) {
      final top = run.position;
      final height = run.take(heights[i]);
      stand ??= _takeStandShowing(
        room.open[i],
        window,
        top: top,
        height: height,
      );
      children.add(
        Positioned(
          // 🚨★★★A GROUP IS WHICH GROUP IT IS, NOT WHERE IT SITS (F-103,
          // 유저 2026-09-16: 「같은띠에서 뷰어패널이랑 컬러패널 연 상태에서,
          // 컬러패널을 닫으면 … 파일 열렸습니다라는 반짝반짝 ui와 함께
          // 내용물이 흰색됬다가 돌아옴」).
          //
          // Closing a group takes its entry out of [room.open], so every
          // group below it moves up one slot. Unkeyed, these children match
          // by POSITION: the panel below was handed the closed group's
          // element — same widget types all the way down — and rebuilt as a
          // different dock, which is a new State for the panel inside. The
          // viewer read its file again, and that is the silhouette and the
          // white. Keying by the rail id says the true thing (this child IS
          // that group), so the ones that did not close are untouched.
          //
          // ★The companion of R6-⑤ below: that one keeps the column's SHAPE
          // from changing under a live gesture, this one keeps each group's
          // IDENTITY from moving when a neighbour leaves.
          key: ValueKey<String>('rail-group-body-${room.open[i]}'),
          left: 0,
          right: 0,
          top: top,
          height: height,
          child: group(i, top),
        ),
      );
      run.take(_EditorWorkspaceState._railGroupGap);
    }

    final column = SizedBox(
      height: content,
      child: Stack(clipBehavior: Clip.none, children: children),
    );
    // The panels themselves keep their own width; the gap beside them
    // is the rail's, and belongs to the strip room.side.
    // The gap beside the strip. It is a link in the chain to the
    // RAIL-DOCKED canvas — everything inside the rail panel starts
    // after it — and 8 × 1.35 is 10.8, so it is off the grid at
    // exactly the product ratios a UI scale produces.
    final gap = DeviceGrid.of(
      context,
    ).position(_EditorWorkspaceState._railGroupGap);
    Widget inGap(Widget child) => Padding(
      // Keyed so the quantization can be PINNED. It is otherwise
      // unobservable from the canvas: 8 is already integral at
      // 1.125, 1.25 and 1.75, and at 1.35 — the one ratio where it
      // matters — a larger fraction upstream still dominates the
      // rail-docked boundary. Unpinned quantization is quantization
      // that a later edit undoes in silence.
      key: const ValueKey<String>('rail-group-gap'),
      padding: EdgeInsets.only(
        left: room.right ? 0 : gap,
        right: room.right ? gap : 0,
      ),
      child: child,
    );
    // 🚨★★★ ONE TREE SHAPE, ALWAYS (R6-⑤, 유저: 「아래스플리터가
    // 조작중에 멋대로 그립이 풀려버림. 클릭중인데도.」)
    //
    // This used to return two DIFFERENT trees — `Padding > Align >
    // column` under the rail's height, `Stack > … > SingleChildScrollView
    // > column` over it. Dragging the bottom height grip changes
    // `content`, so crossing that boundary swapped the trees, element
    // matching failed, and the whole column was rebuilt from scratch —
    // taking with it the State of the very `DockEdgeSplitter` the hand
    // was holding. The grip released itself mid-drag, while the button
    // was still down. The colour wheel and the timesheet hit it because
    // they are tall enough to sit near the boundary.
    //
    // ★The user's rule (넘칠 때만 스크롤) survives for free: a
    // `SingleChildScrollView` whose content fits has min == max extent,
    // and Flutter drops its drag recognizer at that point
    // (`shouldAcceptUserOffset`). So the scroller is always MOUNTED and
    // only sometimes LIVE, which is exactly what was wanted — and the
    // tree stops changing shape under a live gesture.
    final overflowing = railExtent.isFinite && content > railExtent;
    return Stack(
      children: [
        Positioned.fill(
          // ⛔NOT the Material scrollbar. The framework's desktop
          // behaviour puts one on every vertical scrollable, and that
          // one fades out and FATTENS under the pointer — both of
          // which the app's own bar was written not to do (유저: 어떤
          // 레일이든 눌렀다고 크기가 바뀌지 않는다).
          child: inGap(
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                key: ValueKey<String>(
                  'rail-scroll-${room.right ? 'right' : 'left'}',
                ),
                controller: controller,
                physics: const ShortRoomScrollPhysics(),
                // 🚨★★ THE RAIL OWNS ITS PANELS, NOT ITS COLUMN
                // (유저 2026-08-15 #1: 「작은거 열면 밑에 공간 남는데
                // 그 공간에서 터치가 안먹힘」 — 그리기도 안 됐다).
                //
                // The column is laid out full height whatever is room.open
                // on it, and it has to be: R6-⑤ pinned ONE tree shape
                // so a live splitter drag cannot rebuild itself away.
                // But a scroller's default `hitTestBehavior` is
                // `opaque`, so that full-height rectangle took every
                // pointer that entered it — and the floor is
                // full-bleed underneath, so the pasteboard below a
                // short panel was a pane of glass over live canvas.
                // One hit test stopping stops every verb at once:
                // the tap, the stroke, the hover, the wheel.
                //
                // Deferring to the child says the true thing instead
                // — the rail owns exactly the rectangles its panels
                // occupy — and it says it without changing the tree.
                // ⚠️Nothing is lost when the rail DOES scroll: then
                // the content fills the viewport and there is no
                // empty space to have dragged in.
                hitTestBehavior: HitTestBehavior.deferToChild,
                // Top-aligned when it does not fill, which is what the
                // `Align` used to do on the non-scrolling branch.
                //
                // ⚠️OUTERMOST FIRST: this rail is the outer scroller
                // of the app's deepest chain, and a leaf corrected
                // under an uncorrected ancestor buys nothing —
                // measured 4.985e-1 inner-only against 1.4e-14 with
                // both.
                child: DeviceGridScrollBody(
                  controller: controller,
                  axisDirection: AxisDirection.down,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ScrollWindowSettle(
                      controller: controller,
                      viewport: railExtent,
                      child: ScrollStoodInLayout(
                        controller: controller,
                        stand: stand,
                        child: column,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // 띠랑 패널 사이공간에 (유저, R3 #12). The bar rides the gap
        // between the strip and the panels rather than the panels'
        // far edge, where it lay on whatever the panel had there and
        // pointed away from the strip it belongs to. The lane IS the
        // gap — narrower than the app's other lanes, and it can be,
        // because nothing else is within reach of it to mis-hit.
        // The BAR stays conditional — it is the one thing here that
        // should appear only while there is something to scroll, and
        // adding or removing it cannot disturb the column: it is a
        // SIBLING in the stack, not an ancestor.
        if (overflowing)
          Positioned(
            left: room.right ? null : 0,
            right: room.right ? 0 : null,
            top: 0,
            bottom: 0,
            width: _EditorWorkspaceState._railGroupGap,
            child: AppControllerScrollbar(
              controller: controller,
              axis: Axis.vertical,
              thumbKey: ValueKey<String>(
                'rail-scroll-thumb-${room.right ? 'right' : 'left'}',
              ),
            ),
          ),
      ],
    );
  }

  /// The WIDTH grip, on this panel's inner edge — the edge facing the
  /// artwork. Every group has one and they all write the rail's single
  /// width, so the rail stays one column wide however many panels are on
  /// it. The room is handed in: a grip fires after other rails have built,
  /// so it must hold its own rail's answers, never a shared field's.
  Widget _widthGrip(String railId, _RailRoom room) => Positioned(
    top: DockEdgeSplitter.endInset,
    bottom: DockEdgeSplitter.endInset,
    left: room.right ? 0 : null,
    right: room.right ? null : 0,
    width: DockEdgeSplitter.thickness,
    child: DockEdgeSplitter(
      key: ValueKey<String>('dock-resize-$railId'),
      axis: Axis.vertical,
      onDragDelta: (delta) => _resizeWidth(room, delta),
    ),
  );

  /// One frame of the width edge's travel — its grip's and its corner's.
  double _resizeWidth(_RailRoom room, double delta) {
    // ⚠️The sign flip has to be UNDONE on the way back.
    // A right rail grows as the pointer moves LEFT, so
    // reporting the width's own delta would hand the
    // splitter a debt pointing the wrong way — and a
    // debt with the wrong sign is worse than none: it
    // would make the edge run ahead instead of behind.
    final used = _state._layout.resizeDock(
      EditorWorkspace.railWidthKey(right: room.right),
      room.right ? -delta : delta,
      fallback: room.width,
      least: EditorWorkspace.sideDockLeastWidth,
      maxExtent: room.dragCeiling,
    );
    return room.right ? -used : used;
  }

  /// The HEIGHT grip, on this panel's bottom edge. It costs no layout,
  /// so the gap below stays a gap. The rail extent is handed in for the
  /// same reason the width grip's room is.
  Widget _heightGrip(String railId, double railExtent) => Positioned(
    left: DockEdgeSplitter.endInset,
    right: DockEdgeSplitter.endInset,
    bottom: 0,
    height: DockEdgeSplitter.thickness,
    child: DockEdgeSplitter(
      key: ValueKey<String>('dock-resize-$railId-height'),
      axis: Axis.horizontal,
      onDragDelta: (delta) => _resizeHeight(railId, railExtent, delta),
    ),
  );

  /// One frame of the height edge's travel — its grip's and its corner's.
  double _resizeHeight(String railId, double railExtent, double delta) =>
      _state._layout.resizeDock(
        railId,
        delta,
        fallback: EditorWorkspace.railGroupHeight,
        minExtent: _state._verticalDockMinimumExtent(railId),
        // The RAIL is the ceiling, not the model's default
        // 640: that number guards a width, and a panel's
        // height here can legitimately be more than it on a
        // tall window and must be less than it on a short
        // one. Without this the grip banked height the rail
        // could never show and then dragged dead on the way
        // back — measured: 60px of return travel moved the
        // edge 9px. It is the same defect this round already
        // fixed for the floating region.
        maxExtent: railExtent.isFinite ? railExtent : null,
      );

  /// The CORNER where those two edges meet — the inner one at the bottom
  /// (I-60): one drag, both edges, each through its own travel above.
  Widget _cornerGrip(String railId, _RailRoom room, double railExtent) =>
      Positioned(
        left: room.right ? 0 : null,
        right: room.right ? null : 0,
        bottom: 0,
        child: DockCornerGrip(
          key: ValueKey<String>('dock-resize-$railId-corner'),
          corner: room.right ? Alignment.bottomLeft : Alignment.bottomRight,
          onDragX: (delta) => _resizeWidth(room, delta),
          onDragY: (delta) => _resizeHeight(railId, railExtent, delta),
        ),
      );

  Widget buildRailColumn(
    EditorPanelDockSide side, {
    required double width,
    required Map<String, Widget> hosts,

    /// D37's "up to ¾ of the centre", resolved against what the OTHER dock
    /// is taking — so the grip stops where the drawn width stops.
    ///
    /// ⚠️Passed in rather than computed here: only the caller knows the
    /// window, and a grip whose ceiling disagreed with the layout's would
    /// spend the drag moving a number nobody draws.
    required double dragCeiling,
  }) {
    final right = side == EditorPanelDockSide.right;
    final open = openRailGroups(right: right);
    if (open.isEmpty) {
      // ⛔NO drop zone beside a closed rail (유저, R4 #7: 사이드에는 어차피
      // 띠에 버튼으로 추가하는거랑 똑같은 기능이니까 필요없다).
      //
      // A tall band appeared here whenever a tab lifted, and it offered
      // nothing the strip did not: `_buildRailButtons` already puts a drop
      // target on every group button AND raises one for the rail's first
      // empty slot for exactly as long as something is in flight. So the
      // band was a second door onto the same room, drawn across a third of
      // the window.
      //
      // The BOTTOM dock keeps its zone (`_buildBottomDock`) and so does an
      // emptied floor (`buildFloorDock`) — those two have no strip button
      // standing in for them, so removing their band would leave a panel
      // dropped there with no way back.
      return const SizedBox.shrink();
    }
    final room = (
      side: side,
      right: right,
      open: open,
      width: width,
      hosts: hosts,
      dragCeiling: dragCeiling,
    );
    // NO fill and NO border. A rail is not a container of panels, it is a
    // place panels float beside; anything painted here puts them back in a
    // box and undoes every rounded corner inside it.
    //
    // The box spans the GAP as well as the panels: that strip of pasteboard
    // between the strip and the panels is where the rail's own scrollbar
    // rides (유저, R3 #12), so it has to be inside something that knows
    // whether the rail is scrolling.
    return SizedBox(
      key: ValueKey<String>('editor-panel-dock-${right ? 'right' : 'left'}'),
      width: width + _EditorWorkspaceState._railGroupGap,
      child: LayoutBuilder(
        builder: (context, constraints) =>
            _railColumn(context, constraints, room),
      ),
    );
  }

  /// ★ Whether a rail's column runs PAST the floating region to the window's
  /// bottom edge, or stops at its top edge.
  ///
  /// One comparison, and deliberately not a setting: the column can go down
  /// there exactly when the region has pulled far enough in to leave room,
  /// which is something the user can see. [railWidth] is that rail's shared
  /// width plus its splitter — the space the column actually occupies.
  static bool railPassesBottom({
    required double bottomInset,
    required double railWidth,
  }) => bottomInset >= railWidth;
}
