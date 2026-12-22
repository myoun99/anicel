part of '../storyboard_panel.dart';

/// THE ROW THE STORYBOARD STANDS ON, AS ITS FOLDED OVERLAY SHOWS IT.
///
/// 🗣️F-322 (유저 2026-10-09): 「콘티패널 간편오버레이가 제대로 서있는곳 행에
/// 맞춰서 안보여주고 V행고정인데 서있는곳 보여주도록. 타임라인패널이랑
/// 통일」. The timeline's folded row is the row you stand on, mounted as the
/// timeline draws it (⑩ 뿌리 C: the overlay owns no drawing code of its
/// own) at that row's height (D15: 「간편오버레이 높이도 해당 행
/// 높이에따라서 맞춤」). This is that, for this rail: the row's own label
/// and its own strip, built by this panel — display-only and chromeless —
/// for the workspace's overlay to lay over the artwork.
///
/// ↩️The folded storyboard showed its V row whatever row stood: the
/// workspace drew the track row itself and never asked which row it was.
///
/// The V row is the overlay's own track row still, and a lane is drawn from
/// the window's picture of it, as the timeline's folded lanes are.
///
/// A collaborator of `_StoryboardPanelState`, reaching it through `_state`.
class _StoryboardFolded {
  _StoryboardFolded(this._state);

  final _StoryboardPanelState _state;

  /// A window that never moves: the overlay lays its strip out over the
  /// frames it shows, so nothing is windowed past them (a zero viewport
  /// asks the painters for the strip's own bounds).
  static const ValueListenable<int> _still = AlwaysStoppedAnimation<int>(0);

  /// [standing] as the folded overlay shows it; null for the V row, and
  /// for a row this rail does not draw.
  ///
  /// Laid by the rail's own table from the rail's inputs as the session
  /// holds them NOW ([StoryboardPanel.railNow]): the workspace asks before
  /// this panel is rebuilt with them.
  StoryboardFoldedRow? rowFor(TimelineRowAddress standing) {
    final rows = switch (_state.widget.railNow) {
      final now? => _StoryboardRailRows(_state, inputs: now()),
      null => _state._railRows,
    };
    final project = rows._in.project;
    final tracks = project.tracks;
    for (var index = 0; index < tracks.length; index += 1) {
      for (final slot in rows._trackGroupRowGeometry(tracks[index])) {
        if (_standingAddressOf(slot) == standing) {
          return _rowOf(
            rows,
            _readBy(tracks, standing) ?? index,
            slot,
            standing,
          );
        }
      }
    }
    return null;
  }

  /// The track a row another track's group lays reads: the words row, which
  /// closes the last group and reads the cut stood in's (I-219-Q1 b) — none
  /// for every other row, which its own group's track lays.
  static int? _readBy(List<Track> tracks, TimelineRowAddress standing) {
    if (standing case LayerRowAddress(:final layerId)) {
      if (trackIdOfConteWordsRow(layerId) case final id?) {
        return tracks.indexWhere((track) => track.id == id);
      }
    }
    return null;
  }

  /// [slot] of the [trackIndex]th track [rows] lay, stood on as
  /// [standing].
  StoryboardFoldedRow? _rowOf(
    _StoryboardRailRows rows,
    int trackIndex,
    _StoryboardRailSlot slot,
    TimelineRowAddress standing,
  ) {
    final project = rows._in.project;
    final track = project.tracks[trackIndex];
    if (slot.row is TrackRowAddress) {
      return null;
    }
    FlipHudSnapshot snapshot() =>
        _state._sheet.flipHudSnapshot(FlipHudAxis.frame, standing: standing);
    if (slot.lane) {
      return (
        height: slot.height,
        snapshot: snapshot,
        rail: null,
        frames: null,
        dashes: const [],
      );
    }
    final entries = [
      for (final entry in buildStoryboardTimelineLayout(project))
        if (entry.trackId == track.id) entry,
    ];
    final strip = _stripOf(rows, trackIndex, slot, entries);
    return (
      height: slot.height,
      snapshot: snapshot,
      rail: () => _state._underTheStand(strip.rail()),
      frames: strip.frames,
      dashes: _StoryboardRailRows._dashedOn(slot, entries),
    );
  }

  /// [slot]'s label and strip — the rail's own widgets for its kind.
  _FoldedStrip _stripOf(
    _StoryboardRailRows rows,
    int trackIndex,
    _StoryboardRailSlot slot,
    List<StoryboardTimelineLayoutEntry> entries,
  ) {
    final project = rows._in.project;
    final track = project.tracks[trackIndex];
    if (slot.standRow case final stood?) {
      if (isTrackConteWordsRow(stood)) {
        return _words(track, entries, slot.height);
      }
      return switch (trackConteRowOf(stood.layerId)) {
        final conte? => _conte(rows, track, conte.seat, entries),
        null => _camera(project, track, entries, slot.height),
      };
    }
    if (slot.seSlot case final seSlot?) {
      return _se(rows, track, (index: trackIndex, slot: seSlot));
    }
    return _transition(rows, track);
  }

  /// The conte row at [seat] as [rows] lay it: its height and whether it
  /// shows its blocks' pictures, the one answer of its slot's
  /// ([_StoryboardRailRows._conteExtent] · `_contePictures`).
  _FoldedStrip _conte(
    _StoryboardRailRows rows,
    Track track,
    int seat,
    List<StoryboardTimelineLayoutEntry> entries,
  ) => (
    rail: () => _state._rows._conteLabel(track, seat, chromeless: true),
    frames: (context, geometry) => _StoryboardConteRow(
      trackId: track.id,
      seat: seat,
      layoutEntries: entries,
      height: rows._conteExtent(track, seat),
      frameGeometry: geometry,
      windowBucket: _still,
      showSeconds: _state.widget.showSeconds,
      projectFrameRate: _state.widget.projectFrameRate,
      conteCelContent: _state.widget.conteCelContent,
      stepsUntilShown: _state.widget.stepsUntilShown,
      pictures: rows._contePictures(track, seat),
    ),
  );

  _FoldedStrip _camera(
    Project project,
    Track track,
    List<StoryboardTimelineLayoutEntry> entries,
    double height,
  ) {
    final instructions = project.cameraInstructions;
    return (
      rail: () => _state._rows._cameraLabel(track, chromeless: true),
      frames: (context, geometry) => _StoryboardCameraRow(
        trackId: track.id,
        reaches: cameraRowReachesOf(
          entries,
          transitionRowSpans(track.transitionLayer, instructions),
        ),
        height: height,
        frameGeometry: geometry,
        windowBucket: _still,
        instructionDefById: instructions.defById,
      ),
    );
  }

  /// The WORDS row (I-219), its blocks' words and all, display-only.
  _FoldedStrip _words(
    Track track,
    List<StoryboardTimelineLayoutEntry> entries,
    double height,
  ) => (
    rail: () => _state._rows.conteWordsLabel(track, chromeless: true),
    frames: (context, geometry) => _StoryboardConteWordsRow(
      trackId: track.id,
      layoutEntries: entries,
      height: height,
      frameGeometry: geometry,
      windowBucket: _still,
    ),
  );

  /// An S row as [rows] lay it: [at] is its track's place among the tracks
  /// and its slot.
  _FoldedStrip _se(
    _StoryboardRailRows rows,
    Track track,
    ({int index, int slot}) at,
  ) => (
    rail: () => _state._rows._seLabel(track, at.slot, chromeless: true),
    frames: (context, geometry) => _StoryboardSeRow(
      trackIndex: at.index,
      slot: at.slot,
      layer: _state._seDisplayAt(track, at.slot),
      cutEdges: CutEdges.of(track.cuts),
      height: rows._seExtent(track, at.slot),
      big: rows._standsBig(_trackSeAt(track, at.slot)),
      projectFrameRate: _state.widget.projectFrameRate,
      frameGeometry: geometry,
      windowBucket: _still,
      showSeconds: _state.widget.showSeconds,
      audioPeaksFor: _state.widget.audioPeaksFor,
    ),
  );

  _FoldedStrip _transition(_StoryboardRailRows rows, Track track) {
    final widget = _state.widget;
    final transition = track.transitionLayer;
    return (
      rail: () => _state._rows._transitionLabel(track, chromeless: true),
      frames: (context, geometry) => _StoryboardTransitionRow(
        trackId: track.id,
        layer:
            widget.transitionRowShown?.call(track, transition) ?? transition,
        height: rows._transitionExtent(track),
        big: rows._standsBig(transition),
        frameGeometry: geometry,
        windowBucket: _still,
        showSeconds: widget.showSeconds,
        projectFrameRate: widget.projectFrameRate,
        defById: widget.transitionDefById,
      ),
    );
  }
}

/// A folded row's label and strip ([_StoryboardFolded]).
typedef _FoldedStrip = ({
  Widget Function() rail,
  Widget Function(BuildContext, TimelineFrameGeometryHandle) frames,
});
