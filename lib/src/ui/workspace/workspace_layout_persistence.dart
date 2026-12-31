part of '../editor_workspace.dart';

/// The WORKSPACE LAYOUT PERSISTENCE — restoring the saved layout, saving
/// it after a mutation (debounced), and resetting it — as its own object.
///
/// 🚨A collaborator carved out of `_EditorWorkspaceState` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: two fields of its own and twelve
/// State members shared (the layout pieces it saves). It reaches the
/// State through `_state`.
class _WorkspaceLayoutPersistence {
  _WorkspaceLayoutPersistence(this._state);

  final _EditorWorkspaceState _state;

  /// ⚠️ONE group open per rail. The tool library and the tool settings are
  /// the pair a stroke alternates between and it is tempting to open both,
  /// but two saved heights plus their gap need 648px of rail and a 1000px
  /// window has 589 — so the default would arrive already scrolling, which
  /// is the one thing 「넘칠 때만 스크롤」 exists to avoid. The second button
  /// is one press away and opens at the height it was left at.
  static Set<String> defaultOpenRails() =>
      _EditorWorkspaceState.debugOpenEveryRail
      ? <String>{
          for (var slot = 1; slot <= EditorWorkspace.railSlots; slot += 1) ...[
            EditorWorkspace.railGroupId(right: false, slot: slot),
            EditorWorkspace.railGroupId(right: true, slot: slot),
          ],
          EditorWorkspace.leftGroupId,
          EditorWorkspace.rightGroupId,
          EditorWorkspace.toolLeftGroupId,
          EditorWorkspace.toolRightGroupId,
        }
      : {
          EditorWorkspace.leftGroupId,
          EditorWorkspace.railGroupId(right: true, slot: 2),
        };

  /// Layout persistence: null in tests (see [EditorWorkspace.layoutStore]).
  WorkspaceLayoutStore? _layoutStore;

  /// The layout file as the factory arrangement writes it — taken as the
  /// workspace stands up, before a saved arrangement is put in place: no
  /// arrangement saved IS the factory one (🗣️I-142-Q3).
  String? _factoryPayload;

  /// Takes [_factoryPayload], the first time it is called — as the
  /// workspace's dependencies first arrive, right after its `initState`:
  /// not in it, where the save's tabs cannot read the theme, and before
  /// [restoreLayout] puts a saved arrangement in place, which waits for
  /// its file first.
  void rememberFactoryLayout() =>
      _factoryPayload ??= jsonEncode(_layoutPayload());

  /// Whether [resetWorkspaceLayout] would change anything: the file this
  /// arrangement writes is not the one the factory arrangement writes. Its
  /// menu row is out where it would not (F-583) and lit where it would
  /// (I-176).
  ///
  /// ⚠️Asked of the SAVE rather than of a list of its own: a third list of
  /// the fields beside the save and the reset would fall behind them, and
  /// every field the reset puts back is one the save writes.
  bool layoutResetChanges() => jsonEncode(_layoutPayload()) != _factoryPayload;

  /// The layout saved once a burst of changes — a drag's, a splitter's — is
  /// over: persistence must never block or crash the editor.
  late final _layoutSave = SettingsSavedAtRest(
    const Duration(milliseconds: 800),
    () async => _layoutStore?.save(_layoutPayload()),
  );

  /// 워크스페이스 초기화: EVERYTHING the workspace remembers, back to the
  /// factory arrangement (the debounced save persists the reset like any
  /// other edit).
  ///
  /// It used to reset the docks, the extents and the locks — which is most
  /// of a layout but not a layout. Which rail groups were OPEN, which edge
  /// the strips were on, how far the floating region was inset, whether it
  /// was collapsed and which edge it sat on all survived the reset, so the
  /// button could not get someone out of an arrangement they disliked.
  /// Every field the save writes is reset here; that is the rule, and it is
  /// why the two lists are worth reading side by side.
  void resetWorkspaceLayout() {
    for (final extent in _state._railExtents.values) {
      extent.reset();
    }
    _state._storyboardTrackLaneHeight.value =
        StoryboardPanel.defaultTrackLaneHeight;
    _state._conteWordsHeight.value = StoryboardPanel.defaultConteWordsHeight;
    // Back to "nobody has said", which is the 2/3 default — not to 0,
    // which is now an arrangement rather than the absence of one.
    _state._bottomInsetOverride.value = null;
    _state._brushPresetView.value = const BrushPresetViewOptions();
    _state._brushDetailAt.value = null;
    // The open groups and the docks are ONE change to what the docks show.
    _state._mutatingLayout(() {
      _state._rebuild(() {
        _state._lockedTabIds = {EditorWorkspace.canvasTabId};
        _state._openRails = defaultOpenRails();
        _state._foldedDocks = {};
        _state._regionOnTop = false;
        _state._colorView.value = ColorPickerView.wheel;
        _state._stopwatchUnit.value = StopwatchUnit.secondsPlusFrames;
        _state._layersView.value = const LayersPanelView();
        _state._brushBar.stand(place: BrushBarPlace.home, shown: true);
        _state._sharedPillOpenOn.value = null;
        _state._railToolsOnly.value = false;
      });
      _state._layout.restore(docks: _EditorWorkspaceState._defaultDocks());
      _state._laidFloorTab.value = null;
    });
  }

  /// The arrangement the layout file holds, put in place — answering
  /// whether there was one: false where the file holds none, or none this
  /// build reads, and the workspace stands as it was. With no file to read
  /// (a test) there is nothing to stand by: true, and nothing changes.
  ///
  /// ⚠️No arrangement is the factory one, and at the start the workspace
  /// stands so already — so nothing is put back here: a first read that
  /// lands late would undo what the hand did meanwhile (the storyboard tab
  /// a test had opened, 2026-10-30). Read AGAIN, the workspace may stand
  /// elsewhere, and its reader puts it back ([resetWorkspaceLayout]).
  Future<bool> restoreLayout() async {
    final store = _layoutStore;
    if (store == null) {
      return true;
    }
    final payload = await store.load();
    if (payload == null || !_state.mounted) {
      return false;
    }
    final restored = restoreWorkspaceLayout(
      payload: payload,
      defaults: _EditorWorkspaceState._defaultDocks(),
      listedAlone: _EditorWorkspaceState._listedAlone().keys.toSet(),
      // The two rail WIDTHS are extents that are not docks — they belong to
      // the rail, which every group on it shares. Unnamed here they were
      // dropped on every restore, so a widened rail was narrow again at the
      // next launch.
      extraExtentKeys: {
        EditorWorkspace.railWidthKey(right: false),
        EditorWorkspace.railWidthKey(right: true),
      },
    );
    if (restored == null || !_state.mounted) {
      return false;
    }
    _state._rebuild(() {
      _state._lockedTabIds = restored.lockedTabIds;
      _restoreOpenAndFolded(payload);
      _state._regionOnTop = payload['regionOnTop'] == true;
      _restorePanelViews(payload);
      _restoreBrushBar(payload);
      _state._sharedPillOpenOn.value = switch (payload[_sharedPillOpenKey]) {
        // 1.0.1 kept that it was open, and not on which.
        true => WorkingPanel.timeline,
        final said => WorkingPanel.values.asNameMap()[said],
      };
      _state._railToolsOnly.value = payload['railToolsOnly'] == true;
      final savedInset = payload['bottomInset'];
      if (savedInset is num && savedInset.isFinite && savedInset >= 0) {
        _state._bottomInsetOverride.value = savedInset.toDouble();
      }
      _state._layout.restore(
        docks: restored.docks,
        dockExtents: restored.dockExtents,
      );
    });
    // What lay on the floor, as long as it still stands on the top strip
    // ([_EditorWorkspaceState._mutatingLayout] lets go of anything else).
    _state._mutatingLayout(() {
      final laid = payload[_laidFloorTabKey];
      _state._laidFloorTab.value = laid is String ? laid : null;
    });
    for (final entry in _state._railExtents.entries) {
      entry.value.value = restored.railExtents[entry.key];
    }
    _restoreTrackLaneHeight(payload[_storyboardTrackLaneHeightKey]);
    _restoreConteWordsHeight(payload[_conteWordsHeightKey]);
    _state._brushDetailAt.value = _restoredPoint(payload[_brushDetailAtKey]);
    return true;
  }

  /// The layout file's key for the panel whose shared pill stands open over
  /// the canvas
  /// ([SharedPillScope]).
  static const _sharedPillOpenKey = 'sharedPillOpen';

  /// What the panels' own ⋮ picked: the colour panel's view, the
  /// stopwatch's unit, how the layer panel lists, and the tool library's
  /// toggles.
  void _restorePanelViews(Map<String, Object?> payload) {
    // A name this build does not know, or none, is the wheel.
    _state._colorView.value =
        ColorPickerView.values.asNameMap()[payload['colorView']] ??
        ColorPickerView.wheel;
    _state._stopwatchUnit.value =
        StopwatchUnit.values.asNameMap()[payload['stopwatchUnit']] ??
        StopwatchUnit.secondsPlusFrames;
    _state._layersView.value = LayersPanelView.fromJson(
      payload['layersView'],
    );
    _restoreBrushPresetView(payload['brushPresetView']);
  }

  void _restoreBrushBar(Map<String, Object?> payload) =>
      _state._brushBar.stand(
        place:
            BrushBarPlace.fromJson(payload['brushBar']) ??
            // What 1.0.0 wrote, and what followed it until the bar moved
            // (2026-12-24): the strip's end, or the left edge.
            (payload['brushValuesOnStrip'] == true
                ? const BrushBarPlace.strip()
                : BrushBarPlace.home),
        shown: payload['brushBarHidden'] != true,
      );

  /// The layout file's key for the rails' folded groups — the region's fold
  /// has had its own since before a rail's group folded
  /// (`bottomCollapsed`), which a build from then reads still.
  static const _foldedRailsKey = 'foldedRails';

  /// Which rails stood open and which docks stood folded, as the file kept
  /// them: the open ones absent, they stay as they stand.
  void _restoreOpenAndFolded(Map<String, dynamic> payload) {
    _state._foldedDocks = {
      if (payload['bottomCollapsed'] == true) EditorWorkspace.bottomGroupId,
      ...?_savedRails(payload[_foldedRailsKey]),
    };
    if (_savedRails(payload['openRails']) case final open?) {
      _state._openRails = open;
    }
  }

  /// The rails' slots a list of the file names — its open ones, its folded
  /// ones —, or null where the file has none.
  Set<String>? _savedRails(Object? saved) {
    if (saved is! List) {
      return null;
    }
    // Filtered against the POOL, not taken on trust: a file written by a
    // build with a different pool size would otherwise leave open ids that
    // name nothing.
    final known = {
      ..._WorkspaceRail._railSlotIds(right: false),
      ..._WorkspaceRail._railSlotIds(right: true),
    };
    return {
      for (final id in saved)
        if (id is String && known.contains(id)) id,
    };
  }

  /// The layout file's key for where the brush detail window was left.
  static const _brushDetailAtKey = 'brushDetailAt';

  /// The layout file's key for the panel laid on the floor out of a top
  /// strip group ([_EditorWorkspaceState._laidFloorTab]) — absent while the
  /// floor holds its own.
  static const _laidFloorTabKey = 'laidFloorTab';

  /// A point as the file kept it — `[x, y]` — or null for anything else,
  /// which opens the window where a window that was never moved opens.
  static Offset? _restoredPoint(Object? saved) => switch (saved) {
    [final num x, final num y] when x.isFinite && y.isFinite => Offset(
      x.toDouble(),
      y.toDouble(),
    ),
    _ => null,
  };

  /// The layout file's key for the V rows' height.
  static const _storyboardTrackLaneHeightKey = 'storyboardTrackLaneHeight';

  /// The V rows' height as the file kept it — the splitter's: absent is the
  /// default, and a file's number is held to the floor like a drag's. The
  /// ceiling is the camera's and the screen's, so it is held there when the
  /// rows are drawn (`_storyboardLaneHeight`), not here.
  void _restoreTrackLaneHeight(Object? saved) {
    _state._storyboardTrackLaneHeight.value = saved is num && saved.isFinite
        ? math.max(StoryboardPanel.minTrackLaneHeight, saved.toDouble())
        : StoryboardPanel.defaultTrackLaneHeight;
  }

  /// The layout file's key for the words rows' height (I-219).
  static const _conteWordsHeightKey = 'conteWordsHeight';

  /// The words rows' height as the file kept it, by the V rows' rule
  /// ([_restoreTrackLaneHeight]) — held to their floor, and no ceiling.
  void _restoreConteWordsHeight(Object? saved) {
    _state._conteWordsHeight.value = saved is num && saved.isFinite
        ? math.max(StoryboardPanel.minConteWordsHeight, saved.toDouble())
        : StoryboardPanel.defaultConteWordsHeight;
  }

  /// The tool library's view toggles as the file kept them (F-73 ①). A file
  /// written before they were saved has no such key, and whatever the
  /// workspace holds stands.
  void _restoreBrushPresetView(Object? saved) {
    if (saved is Map) {
      _state._brushPresetView.value = BrushPresetViewOptions.fromJson(
        saved.cast<String, Object?>(),
      );
    }
  }

  /// A change of what the layout file keeps, where there is one.
  ///
  /// 🪦Chained its writes here once — two in flight interleaved into a file
  /// no restore could read (V rows' splitter test, 2026-09-26). Every
  /// settings file's writes keep their order now ([saveVersionedSettings]).
  void scheduleLayoutSave() {
    if (_layoutStore != null) {
      _layoutSave.changed();
    }
  }

  /// Everything the layout file keeps, as it stands now.
  Map<String, Object?> _layoutPayload() => {
    'layout': _state._layout.toJson(),
    // Sets, written sorted: the same arrangement writes the same file
    // whatever order its members came in ([layoutResetChanges]).
    'lockedTabs': _state._lockedTabIds.toList()..sort(),
    // Closed panels stay closed across restarts (restore only
    // returns tabs missing WITHOUT this marker to their docks —
    // i.e. panels added by an update).
    // ⛔By their ids alone: a tab made to be asked whether it shows looks
    // its measures up the tree, and the layout is saved as the workspace
    // goes, when there is no tree to look up.
    'hiddenTabs': [
      for (final tabId in _EditorWorkspaceState._knownTabIds())
        if (_state._layout.locateTab(tabId) == null) tabId,
    ],
    // A rail the user never dragged stays ABSENT rather than
    // saving its current natural size — otherwise a later
    // column change would be pinned to yesterday's geometry.
    'railExtents': {
      for (final entry in _state._railExtents.entries)
        if (entry.value.value != null) entry.key: entry.value.value,
    },
    // NEW keys rather than a new layout version: an older build
    // reading this file simply does not see them, whereas bumping
    // the version makes that build throw the whole arrangement
    // away (there is no migration code, only a version check).
    'bottomCollapsed': _state._bottomDockCollapsed,
    // ABSENT while the default is in force, the same rule the
    // rail extents follow: writing today's resolved pixels would
    // pin tomorrow's window to this one's width.
    if (_state._bottomInsetOverride.value != null)
      'bottomInset': _state._bottomInsetOverride.value,
    // The V rows' height (the splitter's), absent at the default
    // by the same rule.
    if (_state._storyboardTrackLaneHeight.value !=
        StoryboardPanel.defaultTrackLaneHeight)
      _storyboardTrackLaneHeightKey:
          _state._storyboardTrackLaneHeight.value,
    // The words rows' (I-219), by the same rule.
    if (_state._conteWordsHeight.value !=
        StoryboardPanel.defaultConteWordsHeight)
      _conteWordsHeightKey: _state._conteWordsHeight.value,
    'openRails': _state._openRails.toList()..sort(),
    _foldedRailsKey: [
      for (final id in _state._foldedDocks)
        if (_WorkspaceRail.isRailGroup(id)) id,
    ]..sort(),
    'regionOnTop': _state._regionOnTop,
    'colorView': _state._colorView.value.name,
    'stopwatchUnit': _state._stopwatchUnit.value.name,
    'layersView': _state._layersView.value.toJson(),
    'brushBar': _state._brushBar.place.toJson(),
    'brushBarHidden': !_state._brushBar.shown,
    _sharedPillOpenKey: _state._sharedPillOpenOn.value?.name,
    'railToolsOnly': _state._railToolsOnly.value,
    'brushPresetView': _state._brushPresetView.value.toJson(),
    // Absent until the window has been moved, by the rail extents' rule.
    if (_state._brushDetailAt.value case final at?)
      _brushDetailAtKey: [at.dx, at.dy],
    _laidFloorTabKey: ?_state._laidFloorTab.value,
  };
}
