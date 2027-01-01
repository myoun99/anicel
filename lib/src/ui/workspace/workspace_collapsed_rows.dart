part of '../editor_workspace.dart';

/// The COLLAPSED ROWS — the one-row timeline the workspace shows while the
/// timeline panel is collapsed: its height, its rail and track and frame
/// rows, its overlay and the flip HUD row — as their own object.
///
/// 🚨A collaborator carved out of `_EditorWorkspaceState` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: two fields of its own and eleven
/// State members shared. It reaches the State through `_state`.
class _WorkspaceCollapsedRows {
  _WorkspaceCollapsedRows(this._state);

  final _EditorWorkspaceState _state;

  /// The panel whose row [dockId] lays over the artwork: the one in front of
  /// it, while the dock is folded and that panel HAS a row — the timeline,
  /// the conte and the layer panel. A folded viewer says nothing here.
  ///
  /// 🗣️F-771 (유저 2027-01-01): 「타임라인패널 지금 아래있을때만 접었을때
  /// 오버레이 보이는데, 법 통일해서 다른곳에 있어도 접히면 오버레이 보이도록」
  /// — asked of a dock, whichever it is. ↩️It was asked of the region alone.
  String? _rowPanelOf(String dockId) {
    if (!_state._isFolded(dockId)) {
      return null;
    }
    final tabId = _state._layout.activeTabIn(dockId);
    return tabId == EditorWorkspace.timelineTabId ||
            tabId == EditorWorkspace.storyboardTabId ||
            tabId == EditorWorkspace.layersTabId
        ? tabId
        : null;
  }

  /// Whether [tabId]'s row is on screen, wherever its panel is folded.
  bool showsRowOf(String tabId) {
    final at = _state._layout.locateTab(tabId)?.dockId;
    return at != null &&
        _rowPanelOf(at) == tabId &&
        _state._rail.dockShows(at);
  }

  /// How much [dockId]'s row takes beside it — 0 where it lays none.
  ///
  /// ⚠️Every consumer of the fold's height reads THIS — the row itself, the
  /// space the region reserves above the canvas, what stands under a rail's
  /// group, and the floor inset. That was already the intent (「그래야
  /// 수정했을때 아무것도 안고치고 반영되니까」); it just had a constant to read
  /// instead of a row.
  double rowExtentOf(String dockId) => switch (_rowPanelOf(dockId)) {
    EditorWorkspace.timelineTabId => _layerRowHeight(),
    EditorWorkspace.storyboardTabId => _trackRowHeight(),
    EditorWorkspace.layersTabId => LayersFoldedLines.heightIn(
      _state.context,
      _state._layersView.value,
    ),
    _ => 0,
  };

  /// [dockId]'s row over the artwork, nothing where it lays none.
  ///
  /// It reads the FLIP HUD's snapshot on purpose (see [CollapsedRowOverlay]):
  /// one description of "where am I", built from the rows the timeline is
  /// displaying, so the thing that moves the cursor and the thing that draws
  /// it cannot disagree.
  ///
  /// D15 (유저 2026-08-21: 「트랙이 보여야 하는데 프레임이 보임 … 심지어
  /// 수정 전 구버전 간편오버레이가 보임」). Both symptoms were one cause and
  /// it was not a copy: this let either tab through and then built the
  /// timeline's row unconditionally, so a folded storyboard showed the
  /// timeline's — unfamiliar, and rightly reported as "an old version".
  /// There was no storyboard branch at all.
  Widget rowOf(String dockId) {
    final tabId = _rowPanelOf(dockId);
    if (tabId == null) {
      return const SizedBox.shrink();
    }
    // Keyed by the project, like every panel ([_WorkspaceTabs.tabFor]): the
    // row mounts the timeline's own row widgets, whose State is the
    // project's.
    return KeyedSubtree(
      key: ObjectKey(_state.widget.session),
      child: ListenableBuilder(
        listenable: _collapsedRowStructure,
        builder: (context, _) => switch (tabId) {
          EditorWorkspace.storyboardTabId => _collapsedTrackRow(),
          EditorWorkspace.layersTabId => _foldedLayerPanel(context),
          _ => _collapsedLayerRow(),
        },
      ),
    );
  }

  /// As far off its dock's splitters as the open panel stands.
  Widget _foldedLayerPanel(BuildContext context) {
    final session = _state.widget.session;
    final edges = DockSplitterEdges.of(context);
    return Padding(
      padding: EdgeInsets.only(left: edges.left, right: edges.right),
      child: LayersFoldedLines(
        session: session,
        rail: TabRailWiring.of(session, pictures: _state._rowPictures),
        view: _state._layersView.value,
        innerPictures: _state._innerPicturesOf,
      ),
    );
  }

  /// The folded storyboard's height — the height of the row it is showing,
  /// as the folded timeline's is ([_layerRowHeight]).
  ///
  /// 유저 확정 (2026-08-21): 「간편오버레이 높이도 해당 행 높이에따라서 맞춤.
  /// 이 높이 맞추는건 타임라인의 간편오버레이든 동일하게」 — one law, both
  /// panels. The storyboard's V row is as tall as its own splitter left it
  /// ([StoryboardPanel.trackLaneHeight], D15 ④); a timeline row asks the
  /// timeline's own per-row rule, which answers one number today and stays
  /// the place to change if it ever answers two.
  double _trackRowHeight() =>
      _state._foldedStoryboard.row()?.height ??
      _state._storyboardLaneHeight(_state.context);

  /// ⚠️The timeline half is the row height the panel builds its metrics
  /// from ([timelineLayerRowHeightIn] — a row grows with its words under the
  /// OS text size), because that is what [timelineDisplayRowExtent] answers
  /// for EVERY timeline row. It grew its second answer with the big rows
  /// (I-187: [timelineBigRowRows] of it while the row stands big —
  /// [TimelineGridMetrics.layerRowExtent]), and this line follows it there;
  /// the storyboard's half reads its rail's table, which follows its rows.
  double _layerRowHeight() => TimelineGridMetrics(
    layerRowHeight: timelineLayerRowHeightIn(_state.context),
  ).layerRowExtent(big: _foldedTimelineRowIsBig());

  /// Whether the timeline row the fold shows stands BIG (I-187) — a layer
  /// row, as the panel reads it (`RailView.bigRowIds`); a lane never does.
  bool _foldedTimelineRowIsBig() {
    final session = _state.widget.session;
    return switch (session.currentRow) {
      LayerRowAddress(:final layerId) =>
        session.railView.bigRowIds.value.contains(layerId),
      _ => false,
    };
  }

  Widget _collapsedLayerRow() {
    final rail = _state._railExtents[LayerRailId.timeline];
    final snapshot = _state._flipHud.flipHudSnapshot(FlipHudAxis.frame);
    final rowBuilder = _collapsedFrameRowBuilder();
    final cursors = _state.widget.session.playheadCursors;
    final overlay = CollapsedRowOverlay(
      height: _layerRowHeight(),
      snapshot: snapshot,
      // 유저 확정: 레일 폭은 가로 스플리터를 그대로 따라간다 — the same
      // stored window the panel's own rail lays out against, so narrowing
      // one narrows the other by construction rather than by agreement.
      //
      // 🚨⛔It used to hand over `rail?.value ?? layerRailMinimumWindowExtent`,
      // and a null `value` does NOT mean the minimum — it means 「자연폭」.
      // Reading it as the minimum sized the overlay's rail at
      // `layerRailLeadingWidth + 14`: the leading cluster plus one letter of
      // the name, which is the `▸ ▦ ● 🎞 A` in the user's photo. That one
      // line made three complaints out of one bug — 「버튼이 없다」,
      // 「길이가 다르다」, 「열이 안 맞는다」 — and the buttons were never
      // removed, only cut off outside the window.
      //
      // Handing the OBJECT over lets `LayerRailWindow` answer it, the same
      // way the panel's own rail does.
      rail: rail,
      naturalRailWidth: _collapsedMetrics().layerControlsWidth,
      // 🚨F-143: and the frame axis where the open grid left it — the same
      // kept value that grid is handed, so the folded row shows the frames
      // the open one was showing instead of frame 0.
      frameAxisOffset: _state._frameAxisOffsets[LayerRailId.timeline],
      // Where the open grid starts its wash — the drawn end, のりしろ
      // included — so the folded row's starts at the same frame.
      drawnFrameCount: _state.widget.session.activeCutSpan
          .activeCutDrawnFrameCount,
      pixelsPerFrame: _state._timelinePixelsPerFrame.value,
      framesPerSecond: _state.widget.session.projectSettings.projectFrameRate.countingBase,
      seLinesRead: _state.widget.session.projectSettings.seLinesRead,
      railChild: _collapsedRailRow(),
      frameRowBuilder: rowBuilder,
      // The playhead in the frames the row DRAWS: the real row counts the
      // cut's; the strip it falls back to counts its snapshot's, which is
      // the track's in a gap (or where the storyboard is being worked).
      follows: _follows(
        rowBuilder == null && snapshot.countsTrackFrames
            ? cursors.trackFrame
            : cursors.cutFrame,
      ),
    );
    // Its eye is the rail's, a folder above that hides the row included
    // (F-185) — on both halves of it: its blocks wear it too (I-129).
    final layers = _state.widget.session.layers;
    return RailEyes.forLayers(
      layers,
      stack: layers,
      groups: attachGroupRowsBySide(layers),
      child: overlay,
    );
  }

  /// What a folded row turns its axis by — the playhead the open panel
  /// follows, playback's gate on the page, and the walk's reveal tick —
  /// handed over as ONE set, so the two folded rows cannot wire it two
  /// ways (유저 2026-09-27, folded-row-playhead-during-playback-Q1:
  /// 「재생헤드나 인덱스나 스크롤이동이나 다 구조적으로 동기화」).
  CollapsedRowFollows _follows(ValueListenable<int?> playhead) {
    final session = _state.widget.session;
    return (
      playhead: playhead,
      playing: session.playbackRig.playback.globalFrameIndexListenable,
      revealSelectionTick: session.rangeSelections.revealSelectionTick,
    );
  }

  /// The folded STORYBOARD's row — the track, with its cuts as blocks.
  ///
  /// Same shell, same law, different row: the rail half mounts the panel's
  /// own [StoryboardTrackLabelRow] chromeless (the timeline half mounts its
  /// real controls row for exactly this reason) and the frame half asks
  /// [storyboardCutBlocksPainterFor], the call the panel's track row makes.
  /// 「썸네일 띄움 · 텍스트같은것도 같은 규칙따라서 위치 맞춤」 (D15 ③) is
  /// therefore not implemented here at all — it arrives with the painter.
  ///
  /// ⚠️Its rail is the STORYBOARD's window, not the timeline's: they are
  /// two splitters over two different rails, and reading the timeline's
  /// here is what would put the folded row's columns out of step with the
  /// panel it folded.
  Widget _collapsedTrackRow() {
    final session = _state.widget.session;
    // Standing on another row than the V row, the folded row is that one
    // (F-322, [_WorkspaceFoldedStoryboard]).
    if (_state._foldedStoryboard.row() case final folded?) {
      return _state._foldedStoryboard.overlay(
        folded,
        _follows(session.playheadCursors.trackFrame),
      );
    }
    // ⛔The session's track axis, not a walk of its own: this narrowed the
    // layout to the selected track by hand, the same walk
    // [EditorSessionManager.trackFrameAxis] makes (one track a film, 전제 8,
    // so its whole-layout fallback answers the same).
    final entries = session.trackFrameAxis().entries;
    final track = entries.isEmpty
        ? null
        : session.trackOwningCut(entries.first.cutId);
    final pixelsPerFrame = _state._storyboardPixelsPerFrame.value;
    final height = _trackRowHeight();
    return CollapsedRowOverlay(
      height: height,
      // The TRACK snapshot — the same one the flip window shows on this
      // axis, so the two summaries of "where am I" cannot disagree.
      snapshot: _state._flipHud._flipHudTrackSnapshot(session),
      rail: _state._railExtents[LayerRailId.storyboard],
      // F-143: the storyboard's own axis, beside its own rail window.
      frameAxisOffset: _state._frameAxisOffsets[LayerRailId.storyboard],
      naturalRailWidth: StoryboardTrackLabelRow.railWidthIn(_state.context),
      pixelsPerFrame: pixelsPerFrame,
      framesPerSecond: session.projectSettings.projectFrameRate.countingBase,
      seLinesRead: session.projectSettings.seLinesRead,
      // No track (an empty film) falls back to the overlay's own strip,
      // which draws the snapshot — the same fallback the timeline's lane
      // rows take.
      railChild: track == null
          ? null
          : StoryboardTrackLabelRow(
              trackId: track.id,
              // The panel names its V rows by POSITION, and this is the
              // selected one; a film has one track (전제 8), so the index
              // is 0.
              trackLabel: storyboardVideoRowName(0),
              laneHeight: height,
              chromeless: true,
            ),
      frameRowBuilder: track == null
          ? null
          : (context, geometry) {
              final blocks = storyboardCutBlocksPainterFor(
                entries: entries,
                geometry: geometry,
                crossAxisExtent: height,
                minBlockWidth: StoryboardPanel.cutBlockMinWidth,
                // D15: the folded row shows the link icons too (I-25) — a
                // 동기컷's its sync glyph (I-150-Q3).
                linkedCutIds: session.cutVerbs.linkedCutIds,
                syncedCutIds: session.cutVerbs.syncedCutIds,
                transitionSpans: trackTransitionSpans(
                  track,
                  session.repository.requireProject().cameraInstructions,
                ),
                drawnLengthWord: conteWordsIn(
                  session.languageSettings.value.notationLanguage,
                ).olLength,
                rowAddress: TrackRowAddress(track.id),
                colorScheme: Theme.of(context).colorScheme,
                baseTextStyle: DefaultTextStyle.of(context).style,
                showSeconds: _state._rulerView.value.seconds,
                countingBase:
                    session.projectSettings.projectFrameRate.countingBase,
                // D15 ③: the thumbnails come from the store the panel draws
                // from, so a picture rendered for one is already rendered
                // for the other.
                thumbnails: _state._storyboardThumbnails.thumbnails,
                devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    key: const ValueKey<String>(
                      'collapsed-storyboard-cut-blocks',
                    ),
                    painter: blocks,
                  ),
                  // F-248: the cut you stand on wears the standing wash on
                  // its band ground, as on the open row — while the conte's
                  // row you stand on is this one — over the row (F-657-Q2).
                  StoryboardCutWash(
                    key: const ValueKey<String>(
                      'collapsed-storyboard-cut-wash',
                    ),
                    blocks: blocks,
                    cut: StandingCut(
                      changes: Listenable.merge([
                        session.cutUnderPlayhead.listenable,
                        session.standing.currentRowListenable,
                      ]),
                      standsOnRow: () =>
                          session.standing.storyboardStandingRow ==
                          TrackRowAddress(track.id),
                      cut: session.cutUnderPlayhead.listenable,
                    ),
                  ),
                  // 🚨WHERE YOU ARE, the panel's own tint on its own tick
                  // layer (유저 2026-09-27,
                  // folded-row-playhead-during-playback-Q1: 「접힌 오버레이도
                  // 재생헤드나 인덱스나 … 다 구조적으로 동기화」): the folded
                  // track row drew no playhead at all.
                  StoryboardPlayheadTint(
                    playhead: session.playheadCursors.trackFrame,
                    pixelsPerFrame: pixelsPerFrame,
                    firstFrame: geometry.value.frameStartIndex,
                  ),
                ],
              );
            },
      follows: _follows(session.playheadCursors.trackFrame),
    );
  }

  /// The rail half of the collapsed row: the REAL rail row, chromeless.
  ///
  /// 유저 확정: 「기존에 있는 fx접기버튼·타임시트on·레이어아이콘·레이어이름
  /// 이런 거 싹 그대로」. Mounting the row is the only way to mean *그대로* —
  /// a second widget listing the same slots would be right on the day it was
  /// written and wrong on the day the rail grows a column.
  ///
  /// The callbacks are all no-ops: the overlay is inside an `IgnorePointer`,
  /// so nothing here can be pressed and the row never asks who would answer.
  /// Null for a property lane — the rail shows a name and a value there, not
  /// a control cluster, and the overlay draws that itself.
  Widget? _collapsedRailRow() {
    final session = _state.widget.session;
    // A LAYER row only. The sealed address is what decides — a lane is a
    // different shape of rail and the overlay draws that half itself.
    final row = session.currentRow;
    if (row is! LayerRowAddress) {
      return null;
    }
    final layer = session.layers
        .where((candidate) => candidate.id == row.layerId)
        .firstOrNull;
    if (layer == null) {
      return null;
    }
    return TimelineLayerControlsRow(
      chromeless: true,
      layer: layer,
      active: true,
      // 🚨THE TIMELINE'S OWN NUMBERS (유저 2026-08-13: 「레이어영역의
      // 가로길이같은거 타임라인 그대로 가져와. 그래야 열의 규격이 맞을거니까」).
      // This used to be `TimelineGridMetrics.defaults` while the panel drew
      // with `defaults.copyWith(frameCellWidth: …)` — two metrics for one row,
      // which is exactly the kind of second opinion mounting the real row was
      // supposed to end.
      metrics: _collapsedMetrics(),
      big: _foldedTimelineRowIsBig(),
      pictures: _state._rowPictures,
      // The view state the rail reads, from the same places the timeline tab
      // reads it — not a second opinion, the same getters.
      fxState: session.effectsAndFx.layerFxState(layer.id),
      onionSkinEnabled: session.onionSkin.isLayerOnionSkinEnabled(layer.id),
      linkPartners: session.layerVerbs.linkPartnersOf(layer.id),
      syncPartners: session.layerVerbs.syncPartnersOf(layer.id),
      // A row HAS lanes when it has any to twirl down ([rowTwirlsLanes]),
      // among the rows its lanes are read among. Hardcoding `true` gave a
      // twirl to rows that have nothing to twirl.
      hasLanes: rowTwirlsLanes(layer, session.layers),
      lanesExpanded: session.railView.expandedLaneLayerIds.value.contains(
        layer.id,
      ),
      // 🚨A NULL CALLBACK IS NOT "no handler", IT IS "NO COLUMN": this row
      // reads `onToggleLayerOnionSkin != null` and friends as whether the
      // slot exists at all. Leaving them out to mean "nothing can be pressed
      // here" is what deleted the buttons the user came back about — 「없는
      // 버튼이 많고 폭 규격이 안 맞는다」 — and it also shifted every column
      // after them, which is the other half of the same report.
      //
      // Handing over live no-ops is safe rather than sloppy: the whole
      // overlay sits inside an `IgnorePointer`, so nothing here can be
      // pressed and no callback can ever run.
      onSelectLayer: (_) {},
      onToggleLayerVisibility: (_) {},
      onLayerOpacityChanged: (_, _) {},
      onToggleLayerTimesheet: (_) {},
      onLayerMarkSelected: (_, _) {},
      onToggleLayerFx: (_) {},
      onToggleLayerOnionSkin: (_) {},
      onToggleLanes: (_) {},
      onToggleLayerClip: (_) {},
      matteFace: layerMatteFaceOf(session.layers, layer),
      matte: idleLayerMatteHands,
      onToggleLayerMute: (_) {},
      onLayerTotalVolumeChangeEnd: (_, _) {},
      onOpenLayerColor: (_, _, _) {},
      onToggleAttachSynced: (_) {},
      onOpenLayerReference: (_, _) async {},
      onOpenLayerLinks: (_, _, _) async {},
      onOpenCameraPath: (_) async {},
      onLayerBlendModeSelected: (_, _) {},
    );
  }

  /// The metrics BOTH halves of the collapsed row are built from.
  ///
  /// One object, because the two halves are one row: the rail's columns and
  /// the frame cells beside them have to agree about how tall the row is and
  /// how wide a frame is, and the only way to guarantee that is to ask once.
  /// ⚠️The ROW HEIGHT is the overlay's, and it is the one number that may
  /// differ: the strip is its own height by design, while every horizontal
  /// measurement — rail width, section gutter, frame cell — comes from the
  /// panel so the columns line up under it.
  ///
  /// The rail's columns with them, grown with their words as the panel's
  /// are ([layerRailColumnWidthsIn], text-scale-rail-columns): ↩️this read
  /// the 1× rail, so under a larger OS text the folded row's columns and
  /// its frames stood apart from the open panel's (the storyboard's
  /// folded row already took its rail as its panel does).
  TimelineGridMetrics _collapsedMetrics() {
    final railColumns = layerRailColumnWidthsIn(_state.context);
    return TimelineGridMetrics(
      minimumVisibleFrameCells:
          TimelineGridMetrics.defaults.minimumVisibleFrameCells,
      layerControlsWidth: timelineLayerControlsWidthFor(railColumns),
      railColumns: railColumns,
      frameCellWidth: _state._timelinePixelsPerFrame.value,
      // The ONE row's height; a big row stands [timelineBigRowRows] of it
      // ([_layerRowHeight]), as in the panel.
      layerRowHeight: timelineLayerRowHeightIn(_state.context),
      verticalScrollbarWidth:
          TimelineGridMetrics.defaults.verticalScrollbarWidth,
      sectionLabelGutterWidth:
          TimelineGridMetrics.defaults.sectionLabelGutterWidth,
    );
  }

  /// ⑩ 구조 = 리빌드: everything that changes the collapsed row's SHAPE.
  ///
  /// The root of ⑩ was not a stale snapshot — `_flipHudSnapshot` rebuilds
  /// correctly every pass. It was that nothing asked for a pass, so the
  /// overlay went on showing the build it was born with.
  ///
  /// 🚨The session is in here ON PURPOSE and it is not the rejected shape:
  /// a frame seek is NOT a session notify (see [selectFrameIndex]), so this
  /// fires when the row LIST changes and stays quiet while the playhead
  /// runs. 유저가 기각한 안은 「인덱스 옮길 때마다 위젯 싹 다시 만들기」이고
  /// the index never comes through here — it is the cursor layer's value
  /// channel, one layer down.
  ///
  /// Bound ONCE per project on screen ([bindSession]): a merge rebuilt per
  /// pass re-subscribes on every build.
  ///
  /// ⚠️BOTH panels' channels are in here, because either can be the folded
  /// row (D15). A storyboard-only zoom or a V-splitter drag changes this
  /// row's shape exactly as the timeline's own do, and a merge that knew
  /// only the timeline's would leave the folded track row showing the
  /// build it was born with — the very symptom ⑩ was.
  late Listenable _collapsedRowStructure;

  /// R26 #44's fact bundle for the collapsed row — bound ONCE per project,
  /// exactly like the timeline tab's own: a fresh bundle per build
  /// re-subscribes the row painters every pass and defeats the repaint
  /// gating it exists for.
  late TimelineCelContentSource _collapsedCelContent;

  /// Binds both to [session] — the workspace's door for the project coming
  /// on screen (I-7). They read the project's own notifiers, so a pair
  /// made once for the window would go on hearing the first project.
  void bindSession(EditorSessionManager session) {
    // The folded storyboard is the row it stands on (F-322).
    _state._foldedStoryboard.bindSession(session);
    _collapsedRowStructure = Listenable.merge([
      session,
      session.railView.drawn,
      // Any cut's timeline zoom, as each keeps its own (H78), for the
      // conte's reason below.
      session.timelineZoom.changes,
      _state._railExtents[LayerRailId.timeline],
      // Any timeline's conte zoom, as each keeps its own (H78): the one
      // open when the pair was made is not the one open later.
      session.panelViews.storyboardZoomChanges,
      _state._storyboardTrackLaneHeight,
      _state._conteWordsHeight,
      _state._rulerView,
      _state._railExtents[LayerRailId.storyboard],
    ]);
    _collapsedCelContent = TimelineCelContentSource(
      hasContent: session.layerStack.celHasContentForLayer,
      cannotRead: session.layerStack.celCannotBeReadForLayer,
      revision: session.layerStack.celTintRevision,
    );
  }

  /// The FRAME half of the collapsed row: the REAL row the timeline draws.
  ///
  /// ⑩ 뿌리 C — the overlay used to draw this half itself, and every symptom
  /// reported against it was that copy falling behind the original: blocks
  /// that did not move, names that never appeared, SE rows shaped
  /// differently, an index that did not update. Mounting the row is the only
  /// version of *그대로* that stays true when the row grows a column.
  ///
  /// ★It costs nothing per frame tick, which is what makes it allowed here:
  /// `TimelineFrameCellsRow` is CURSOR-INDEPENDENT by design, so 구조는
  /// 리빌드 · 인덱스는 리페인트 is what mounting it already does — no
  /// overlay-wide `ListenableBuilder`, which is the shape the user rejected.
  ///
  /// Null for a row the timeline has no widget for — the gap's TRACK row,
  /// whose blocks are cuts rather than exposures. That one still falls back
  /// to the painter, and this is why it survives.
  Widget Function(BuildContext, TimelineFrameGeometryHandle)?
  _collapsedFrameRowBuilder() {
    final session = _state.widget.session;
    final row = session.currentRow;
    final layerId = switch (row) {
      LayerRowAddress(:final layerId) => layerId,
      LaneRowAddress(:final layerId) => layerId,
      _ => null,
    };
    if (layerId == null) {
      return null;
    }
    final layer = session.layers
        .where((candidate) => candidate.id == layerId)
        .firstOrNull;
    if (layer == null) {
      return null;
    }
    final metrics = _collapsedMetrics();
    final lane = row is LaneRowAddress
        ? timelineLanesForLayer(
            layer: layer,
            session: session,
            expandedGroupKeys: session.railView.expandedLaneGroupKeys.value,
          ).where((candidate) => candidate.laneId == row.laneId).firstOrNull
        : null;
    if (row is LaneRowAddress && lane == null) {
      return null;
    }
    final displayRow = lane == null
        ? TimelineDisplayRow.layer(
            layer,
            layerIndex: 0,
            big: _foldedTimelineRowIsBig(),
          )
        : TimelineDisplayRow.lane(layer, lane, layerIndex: 0);
    return (context, geometry) => Stack(
      fit: StackFit.expand,
      children: [
        if (lane != null)
          TimelineLaneFrameRow(
            layer: layer,
            lane: lane,
            geometry: geometry,
            metrics: metrics,
            // Display-only: the overlay is inside an `IgnorePointer`, so
            // the band has nobody to answer.
          )
        else
          TimelineFrameCellsRow(
            layer: layer,
            // 🚨GROUND OFF — 유저 2026-08-13: 「원래 구상대로라면 프레임셀쪽은
            // 바탕색은 싹 없애고 … 전체적으로 반투명하게 하기로 하지
            // 않았나?」. Mounting the real row (⑩ root C) brought the
            // timeline's ground with it until the row was taught to drop it
            // (`chromeless`). ⇒ I-44: no row paints a ground any more — the
            // grid sheet under the rows does, and the overlay's sheet has no
            // ground to paint ([CollapsedRowOverlay]'s law: the artwork).
            // The row is its paper, here as in the panel.
            //
            // The panel's world, spelled the panel's way: this row bakes on
            // the one tile store now, which keeps ONE live generation.
            substrateGeneration: timelineSubstrateGeneration(
              projectId: session.repository.requireProject().id.value,
              cutId: session.activeCutId?.value,
            ),
            drawnFrameCount: session.activeCutSpan.activeCutDrawnFrameCount,
            // A sound carried over from an earlier cut reads as the
            // timeline's does: its words where the track has them, its `~`
            // at frame 0 (F-358).
            spillInLeadFrames:
                session.activeCutSpan.activeCutSpillInLeadFrames[layer.id],
            cutId: session.activeCutId,
            cutEdges: session.trackSe.cutEdges,
            geometry: geometry,
            crossAxisExtent: _layerRowHeight(),
            // A big row's blocks show their cels, as the open grid's and
            // the rail beside them do — the one rule.
            pictures: timelineBlockPicturesOf(displayRow, _state._rowPictures),
            exposureStateForLayer: session.exposureStateForLayer,
            celForLayer: session.frameVerbs.celForLayer,
            celContent: _collapsedCelContent,
            projectFrameRate: session.projectSettings.projectFrameRate,
            // The CAMERA row's union summary (B4) — the same shared
            // markers the timeline row mounts; ⑩ root C says this overlay
            // mounts the real row, columns and all.
            unionLaneFor: (layer) =>
                timelineCameraUnionLane(layer: layer, session: session),
            // `commaDrag`/`rangeGesture` stay null — display-only, same
            // reason.
            onSelectLayer: (_) {},
            onSelectFrame: (_) {},
          ),
        // 🚨WHERE YOU ARE is a separate layer on purpose, and it is the
        // whole of "인덱스는 리페인트": the row above is CURSOR-INDEPENDENT
        // by design, so the playhead cannot live in it — it lives here, on
        // a value channel, and a frame tick repaints this and rebuilds
        // nothing. That is also why the overlay needs no listener of its
        // own: 문답 7's 「커서 = 스냅샷이 정본 / 그림 = 위젯이 정본」 is
        // exactly these two children, in this order.
        //
        // 🚨THE OPEN PANEL'S CURSOR, not the editing one (유저 2026-09-27,
        // folded-row-playhead-during-playback-Q1 「재생을 따른다」): the
        // editing cursor stands still while the film plays, and this layer
        // stood with it — measured, playing frame 150, folded playhead 0.
        TimelineCursorLayer(
          frameCursor: session.playheadCursors.cutFrame,
          rows: [displayRow],
          edges: TimelineRowEdges.uniform(1, _layerRowHeight()),
          // The one row here IS the row stood on.
          activeLayer: AlwaysStoppedAnimation<LayerId?>(layer.id),
          currentRow: session.standing.currentRowListenable,
          frameStartIndex: geometry.value.frameStartIndex,
          frameEndIndexExclusive: geometry.value.frameEndIndexExclusive,
          leadingFrameSpacerWidth: 0,
          metrics: metrics,
          crossAxisExtent: _layerRowHeight(),
        ),
      ],
    );
  }
}
