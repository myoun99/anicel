part of '../storyboard_panel.dart';

/// One track's GROUP of the sheet as its rows are drawn: the track, its V
/// row's name, and its cuts on the track's axis — what the V row's blocks
/// are made of.
typedef _SheetTrackGroup = ({
  Track track,
  String vRowName,
  List<StoryboardTimelineLayoutEntry> cuts,
});

/// THE STORYBOARD AS A SHEET — the rows this panel stacks, in its order, and
/// the flip window's picture of them — handed to the shell
/// ([StoryboardRowsChannel]) for the time the storyboard is the panel being
/// worked in.
///
/// 🗣️유저 2026-09-24: 「마지막으로 만진 패널 … v행에 서있다가 위 키 누르면
/// S1행으로 … 위아래 이동이 타임라인 내부로 샌다거나 그런거 싹 다 해결」.
///
/// ★Read off [_StoryboardRailRows._trackGroupRowGeometry] — the one table
/// this rail, its bands and its select-drag already read — so the walk, the
/// window and the screen are the same list.
///
/// A collaborator of `_StoryboardPanelState`, reaching it through `_state`.
class _StoryboardSheet {
  _StoryboardSheet(this._state);

  final _StoryboardPanelState _state;

  /// Every track's rows, top to bottom — each track's group as the strip
  /// column stacks it (the camera row, the transition row, the S rows and
  /// their lanes, the V row and its lanes, the conte rows) — by the address
  /// each is stood on ([_standingAddressOf]).
  List<TimelineRowAddress> rows() => [
    for (final track in _state.widget.project.tracks)
      for (final slot in _state._railRows._trackGroupRowGeometry(track))
        ?_standingAddressOf(slot),
  ];

  /// The flip window's picture of [rows]: each row's blocks on the TRACK's
  /// axis — the storyboard's rows are the track's own, not a cut's copy —
  /// drawn by the builders the timeline's window uses — standing on
  /// [standing] when it is given (the folded overlay's row, F-322), else on
  /// the row the panel being worked in stands on.
  FlipHudSnapshot flipHudSnapshot(
    FlipHudAxis axis, {
    TimelineRowAddress? standing,
  }) {
    final project = _state.widget.project;
    final layout = buildStoryboardTimelineLayout(project);
    final addresses = rows();
    if (addresses.isEmpty || layout.isEmpty) {
      return FlipHudSnapshot.empty;
    }
    final stood = standing ?? _state.widget.currentRowHooks?.currentRow.value;
    var rowIndex = stood == null ? -1 : addresses.indexOf(stood);
    if (rowIndex == -1) {
      rowIndex = _state.widget.selectedRow == null
          ? -1
          : addresses.indexOf(_state.widget.selectedRow!);
    }
    if (rowIndex == -1) {
      rowIndex = 0;
    }
    // A frame-axis window draws ONE row — the timeline window's rule.
    final onlyCurrent = axis == FlipHudAxis.frame;
    final hudRows = <FlipHudRow>[];
    for (var trackIndex = 0; trackIndex < project.tracks.length; trackIndex++) {
      final track = project.tracks[trackIndex];
      final group = (
        track: track,
        vRowName: storyboardVideoRowName(trackIndex),
        cuts: [
          for (final entry in layout)
            if (entry.trackId == track.id) entry,
        ],
      );
      for (final slot in _state._railRows._trackGroupRowGeometry(track)) {
        final address = _standingAddressOf(slot);
        if (address == null) {
          continue;
        }
        final withRuns = !onlyCurrent || hudRows.length == rowIndex;
        hudRows.add(
          isTrackConteWordsRow(address)
              ? _wordsRowFor(group, withRuns: withRuns)
              : _rowFor(group, address, withRuns: withRuns),
        );
      }
    }
    final frame = _state.widget.playheadFrame?.value ?? 0;
    var end = 0;
    for (final entry in layout) {
      end = entry.endFrame > end ? entry.endFrame : end;
    }
    return FlipHudSnapshot(
      rows: hudRows,
      rowIndex: rowIndex,
      frameIndex: frame,
      // Rightwards never runs out: the axis reaches wherever the playhead
      // stands, past the last cut included.
      frameCount: frame + 1 > end ? frame + 1 : end,
      countsTrackFrames: true,
    );
  }

  FlipHudRow _rowFor(
    _SheetTrackGroup group,
    TimelineRowAddress address, {
    required bool withRuns,
  }) {
    final track = group.track;
    switch (address) {
      case TrackRowAddress():
        return flipHudTrackRow(
          name: group.vRowName,
          cuts: withRuns ? group.cuts : const [],
        );
      case LayerRowAddress(:final layerId):
        final slot = _seSlotOf(track, layerId);
        final cameraRuns = withRuns && trackIdOfCameraRow(layerId) != null;
        return flipHudLayerRow(
          // The conte row as this rail draws it — the cuts' conte layers on
          // the track's axis; the camera row as the walks see it (no
          // blocks — its keys come as its strip draws them, [_cameraKeys]);
          // the S row as this rail draws it (a take in flight stands in for
          // its lane); else the one other layer row a track group has.
          trackConteRowOf(layerId) != null
              ? trackConteRowShown(
                  track.id,
                  group.cuts,
                  seat: trackConteRowOf(layerId)!.seat,
                )
              : trackIdOfCameraRow(layerId) != null
              ? trackCameraRowShown(
                  track.id,
                  track.cuts,
                  standingIn: _state._stoodIn,
                )
              : slot == -1
              ? _state.widget.transitionRowShown?.call(
                      track,
                      track.transitionLayer,
                    ) ??
                    track.transitionLayer
              : (_state._seDisplayAt(track, slot) ?? track.transitionLayer),
          withRuns: withRuns,
          // The strip's own writing on its blocks: the cel each opens with.
          celAt: timelineOwnCelAt,
          spanDefById: _state.widget.transitionDefById,
          unionKeys: cameraRuns ? _cameraKeys(track) : const [],
          keyLineStretches: cameraRuns ? _cameraLineStretches(track) : null,
        );
      case LaneRowAddress(:final layerId, :final laneId):
        final carried = trackIdOfTransformLaneCarrier(layerId) != null;
        final lanes = carried
            ? _state._railRows._trackEffectLanes(track)
            : _state._railRows._seLanes(track, _seSlotOf(track, layerId));
        final lane = lanes.where((lane) => lane.laneId == laneId).firstOrNull;
        if (lane == null) {
          return const FlipHudRow(name: '', kind: LayerKind.se, runs: []);
        }
        return flipHudLaneRow(
          lane,
          // A V track's lanes belong to no layer — the track row's kind.
          kind: carried ? LayerKind.storyboard : LayerKind.se,
          withRuns: withRuns,
        );
    }
  }

  /// The words row (I-219): each panel's words over its frames, as the row
  /// lays them — writing, and no drawings.
  static FlipHudRow _wordsRowFor(
    _SheetTrackGroup group, {
    required bool withRuns,
  }) => FlipHudRow(
    name: AppText.strings.cnHeadAction,
    kind: LayerKind.storyboard,
    showsKindIcon: false,
    holdsDrawings: false,
    runs: [
      if (withRuns)
        for (final block in conteWordsBlocksOn(group.cuts))
          FlipHudRun(
            startIndex: block.startFrame,
            length: block.endFrameExclusive - block.startFrame,
            label: block.words,
          ),
    ],
  );

  /// The camera row's keys as its strip lays them on [track]: each cut's
  /// union ([cameraUnionHeader]) where the cut's own frames reach.
  List<FlipHudRun> _cameraKeys(Track track) => [
    for (final reach in _state._railRows._reachesNow(track))
      if (reach.entry.cut.layers.cameraLayer != null)
        ..._cutCameraKeys(reach),
  ];

  List<FlipHudRun> _cutCameraKeys(CameraRowReach reach) {
    final union = _cutCameraUnion(reach);
    return [
      for (final frame in union.keyedFrames)
        if (reach.reaches(reach.trackFrameOf(frame)))
          flipHudKeyRun(union, frame, at: reach.trackFrameOf(frame)),
    ];
  }

  /// Where the camera row's line runs on [track], as its strip draws it:
  /// each cut's ([timelineKeysLineStretches]) from where the cut's own
  /// frames reach, held to their end.
  List<KeyLineStretch> _cameraLineStretches(Track track) => [
    for (final reach in _state._railRows._reachesNow(track))
      if (reach.entry.cut.layers.cameraLayer != null)
        for (final span in timelineKeysLineStretches(_cutCameraUnion(reach)))
          if ((
                first: reach.trackFrameOf(span.first),
                last: math.min(
                  reach.trackFrameOf(span.last),
                  reach.mediaEnd - 1,
                ),
              )
              case final held
              when reach.reaches(held.first) && held.last > held.first)
            held,
  ];

  PropertyLaneRow _cutCameraUnion(CameraRowReach reach) => cameraUnionHeader(
    reach.entry.cut.camera.track,
    defById: _state.widget.project.cameraInstructions.defById,
  );

  int _seSlotOf(Track track, LayerId layerId) {
    for (var slot = 0; slot < _seSlotCount(track); slot += 1) {
      if (_trackSeAt(track, slot)?.id == layerId) {
        return slot;
      }
    }
    return -1;
  }
}
