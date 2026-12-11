part of '../storyboard_panel.dart';

/// WHERE THE STORYBOARD STANDS — the ring around the standing cell, the
/// block under the playhead and the band a track row spans — as its own
/// object.
///
/// 🚨A collaborator carved out of `_StoryboardPanelState` (the audit's SRP
/// cut, 2026-09-02). Measured before cutting: one State member shared.
/// It reaches the State through `_state`.
///
/// ↩️It answered two more questions for the V row's head — a track's ACTIVE
/// cut, and the cut under the playhead on a track (UI-R13 #2: the row's eye
/// acted on that one, each track independently, a gap a no-op rather than a
/// grey button). The eye left the head with I-73 (2026-10-08, see
/// [StoryboardTrackLabelRow.trackFxState]) and nobody asks either any more.
class _StoryboardStanding {
  _StoryboardStanding(this._state);

  final _StoryboardPanelState _state;

  /// Where you STAND on this track, said to semantics and to the probes that
  /// read it: the cell under the playhead on the row you stand on. It
  /// paints nothing — the timeline's standing cell ([TimelineCursorLayer]),
  /// on this rail's own row geometry, on every row kind (S rows, the V row
  /// and the lane rows of both).
  ///
  /// 🗣️F-212 (유저 2026-09-28): 「현재 블록이나 갭 등 위치를 알리는 실루엣
  /// 라인 … 삭제하고싶음. 현재 재생헤드의 세로 바탕색 오버레이만으로
  /// 충분」 — the playhead's wash says where you stand. ↩️The row you stood
  /// on wore a ring round the block under the playhead (the cut on the V
  /// row, the sound or the transition span on the S rows — riding a drag,
  /// H12) and a 3px ring on a cell with no block (R5 ③b).
  ///
  /// Subscribes to the cursor and the current row itself, the cursor-layer
  /// pattern: a playhead tick or a stand-elsewhere moves THIS overlay and
  /// rebuilds no rows. 🚨[TimelineCurrentRowHooks.currentRow] publishes
  /// WITHOUT a session notify, so it has to be read inside its own
  /// subscription — read outside, this would answer for the row the user
  /// has already left.
  ///
  /// That current row is the session's GLOBAL answer, and its default is a
  /// cel layer inside the active cut — a row this rail does not have. So a
  /// row this rail cannot place falls back to [StoryboardPanel.selectedRow],
  /// the rail's own answer, exactly as the timeline's falls back from an
  /// off-screen lane to the active layer's row: showing nothing reads as
  /// broken rather than as elsewhere.
  ///
  /// A zoom step builds it again with the playhead's, as laid
  /// ([_StoryboardPanelState._laidZoom]).
  ///
  /// The block the pointer hovers in the group wears the same wash
  /// ([_hoverWash]) — stood on or not, so it stands here whether or not
  /// you stand in this group.
  Widget trackStandingCell(Track track) {
    final currentRow = _state.widget.currentRowHooks?.currentRow;
    final playhead = _state.widget.playheadFrame;
    if (currentRow == null || playhead == null) {
      return _washes(track, null, null);
    }
    return ValueListenableBuilder<TimelineRowAddress?>(
      valueListenable: currentRow,
      builder: (context, standing, _) {
        final on = _standingOn(track, standing);
        // 🚨A group you do not stand in hears no playhead: a playing tick
        // would build its washes again for nothing.
        return _washes(track, on, on == null ? null : playhead);
      },
    );
  }

  /// [track]'s group's washes: the unit you stand on ([on], under the
  /// [playhead]) and the block the pointer hovers, with the standing cell
  /// said to semantics.
  Widget _washes(
    Track track,
    ({TimelineRowAddress row, ({double top, double height}) band})? on,
    ValueListenable<int?>? playhead,
  ) {
    final dragPreview = _state.widget.dragPreview;
    return ListenableBuilder(
      listenable: Listenable.merge([
        ?playhead,
        ?dragPreview,
        _state._laidZoom.shown,
      ]),
      builder: (context, _) {
        final scale = _state._scale;
        if (scale.pixelsPerFrame <= 0) {
          return const SizedBox.shrink();
        }
        final frame = playhead?.value;
        final stood = on == null || frame == null
            ? null
            : (
                row: on.row,
                band: on.band,
                unit: _standingUnit(track, on.row, frame),
              );
        final unit = stood?.unit;
        return Stack(
          children: [
            if (stood != null && unit != null)
              _washOver(unit, stood.band, scale),
            _hoverWash(
              track,
              scale,
              Theme.of(context).colorScheme,
              stood: unit == null ? null : (row: stood!.row, unit: unit),
            ),
            if (stood != null && frame != null)
              Positioned(
                left: scale.leftForFrame(frame),
                top: stood.band.top,
                width: scale.spanWidth(frame, frame + 1),
                height: stood.band.height,
                child: Semantics(
                  key: const ValueKey<String>('storyboard-standing-cell'),
                  label: AppText.strings.tlSelectedCell,
                  container: true,
                  child: const SizedBox.expand(),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The unit the pointer hovers in [track]'s group wears the hover's wash
  /// (`timelineHoverWashDecorationAt` — a block, the standing wash; a cell
  /// with none, the hover's lift), at the standing wash's place
  /// ([_rectOn]): the unit a click there would stand on ([_hoveredUnit]),
  /// where it is not the one [stood] is on — 🗣️I-211-Q1 (유저 2026-12-10)
  /// 「호버하면서 서있는곳이면 색은 딱히 안바뀜. 중첩안됨」, the timeline's
  /// way (`TimelineCursorLayer`).
  Widget _hoverWash(
    Track track,
    TimelineScale scale,
    ColorScheme colorScheme, {
    required ({TimelineRowAddress row, StandingUnit unit})? stood,
  }) => Positioned.fill(
    child: TimelineHoverWash(
      hover: _state._rulerScrub.frameHover.at,
      washOf: (at) {
        final row = at.row;
        final band = row == null ? null : _trackRowBand(track, row);
        final unit = row == null ? null : _hoveredUnit(track, row, at);
        if (row == null ||
            band == null ||
            unit == null ||
            (row == stood?.row && unit == stood?.unit)) {
          return null;
        }
        return (
          rect: _rectOn(unit, band, scale),
          decoration: timelineHoverWashDecorationAt(
            colorScheme: colorScheme,
            cellExtent: scale.pixelsPerFrame,
            crossExtent: band.height,
            block: unit.block,
          ),
        );
      },
    ),
  );

  /// The unit [at] hovers on [row] of [track]'s group — what a click there
  /// would stand on ([_standingUnit]), and on the V row, where that names
  /// none, the cell of a gap: the cut over it wears the wash on its bands
  /// instead, by the cut row's own paint
  /// (`StoryboardCutBlockVisual.wearsTheStandingWash`).
  StandingUnit? _hoveredUnit(
    Track track,
    TimelineRowAddress row,
    TimelineFrameHover at,
  ) => switch (row) {
    TrackRowAddress() =>
      _state._cutUnder(at) == null
          ? (startIndex: at.frame, endIndexExclusive: at.frame + 1, block: false)
          : null,
    _ => _standingUnit(track, row, at.frame),
  };

  /// The row you stand on in [track]'s group and the band it lies in: the
  /// session's [current] row where this rail has it, the rail's own
  /// [StoryboardPanel.selectedRow] otherwise (see [trackStandingCell]) — ONE
  /// answer for the standing cell, the wash and the V row's bands.
  ({TimelineRowAddress row, ({double top, double height}) band})? _standingOn(
    Track track,
    TimelineRowAddress? current,
  ) {
    for (final row in _standingCandidates(current)) {
      final band = _trackRowBand(track, row);
      if (band != null) {
        return (row: row, band: band);
      }
    }
    return null;
  }

  /// The rows the rail may stand you on, in the order it asks them: the
  /// session's [current] row, then the rail's own
  /// [StoryboardPanel.selectedRow] (see [trackStandingCell]).
  List<TimelineRowAddress> _standingCandidates(TimelineRowAddress? current) =>
      [?current, ?_state.widget.selectedRow];

  /// The row you stand on as a reveal brings it into view, [margin] of
  /// neighbour kept in sight — at its place along the WHOLE rail, every
  /// track group above it counted; null where the rail draws neither row
  /// it would stand you on ([_standingCandidates]).
  ///
  /// 🗣️F-361 (유저 2026-10-14): 「콘티패널만 위아래 플립할때 스크롤바 알아서
  /// 작동안함. 법 통일」 — the row half of the reveal the timeline's grid
  /// answers ([revealSelectionOnBothAxes]). ↩️This panel answered the tick
  /// on its frames alone, so a walk off the rows it showed went unseen.
  RevealedItem? standingRowItem(double margin) {
    final table = _state._railRows._railTable();
    final addresses = [
      for (final slot in table.slots) _standingAddressOf(slot),
    ];
    final current = _state.widget.currentRowHooks?.currentRow.value;
    for (final row in _standingCandidates(current)) {
      final at = addresses.indexOf(row);
      if (at >= 0) {
        return revealedRowOf(table.edges, at, margin);
      }
    }
    return null;
  }

  /// The cut whose bands wear the standing wash on [track]'s V row — the cut
  /// under the playhead while that row is the one you stand on; null where
  /// the panel is handed no cut.
  ///
  /// 🚨ONE A TRACK, HELD (I-57, 10-14). The V row is kept while what it
  /// shows holds, and a kept row's painter hears the cut it was built with —
  /// so the cut is held from build to build, answers of the panel as it
  /// stands when asked (the track by its id), and is heard to change only
  /// when its answer does ([SlicedListenable]): through what it listens to,
  /// and at every build, where what else it reads — the rail's own
  /// [StoryboardPanel.selectedRow], the rows the track lays out — moves with
  /// nothing to say so. ↩️Made anew at every build, it repainted every V
  /// row at every build, and at every cut crossed whether or not the row
  /// was the one stood on.
  ValueListenable<CutId?>? standingCutOn(Track track) {
    final cut = _state.widget.cutUnderPlayhead;
    if (cut == null) {
      return null;
    }
    final currentRow = _state.widget.currentRowHooks?.currentRow;
    _heldCuts.removeWhere((trackId, held) {
      final gone = !_state.widget.project.tracks.any(
        (track) => track.id == trackId,
      );
      if (gone) {
        held.heard.dispose();
      }
      return gone;
    });
    final held = _heldCuts[track.id];
    if (held != null &&
        identical(held.standing.cut, cut) &&
        identical(held.currentRow, currentRow)) {
      held.heard.recheck();
      return held.standing;
    }
    held?.heard.dispose();
    final trackId = track.id;
    bool standsOnRow() {
      final now = _state.widget.project.tracks
          .where((track) => track.id == trackId)
          .firstOrNull;
      return now != null &&
          _standingOn(now, currentRow?.value)?.row ==
              TrackRowAddress(trackId);
    }

    final heard = SlicedListenable<CutId?>(
      Listenable.merge([cut, ?currentRow]),
      () => standsOnRow() ? cut.value : null,
    );
    final standing = StandingCut(
      changes: heard,
      standsOnRow: standsOnRow,
      cut: cut,
    );
    _heldCuts[trackId] = (
      standing: standing,
      currentRow: currentRow,
      heard: heard,
    );
    return standing;
  }

  /// [standingCutOn]'s cut of each track, with the current row it was made
  /// to hear and what it is heard through.
  final Map<
    TrackId,
    ({
      StandingCut standing,
      ValueListenable<TimelineRowAddress?>? currentRow,
      SlicedListenable<CutId?> heard,
    })
  >
  _heldCuts = {};

  /// Lets go of [standingCutOn]'s cuts.
  void dispose() {
    for (final held in _heldCuts.values) {
      held.heard.dispose();
    }
    _heldCuts.clear();
  }

  /// 🗣️F-248 (유저 2026-09-30 「외곽라인말고 블럭을 바탕색으로서 강조색
  /// 표시. 전처럼 연하게」, 10-01 「재생헤드가 선 블록」): the unit you stand on
  /// wears the standing wash, as on the timeline — an S row's sound or span,
  /// a lane's cell. The V row's cut wears it on its bands instead, never
  /// over its pictures ([standingCutOn]; 10-01 「썸네일 제외한 띠 부분」) —
  /// so no unit here.
  StandingUnit? _standingUnit(
    Track track,
    TimelineRowAddress row,
    int frame,
  ) => switch (row) {
    TrackRowAddress() => null,
    LaneRowAddress() => (
      startIndex: frame,
      endIndexExclusive: frame + 1,
      block: false,
    ),
    LayerRowAddress(:final layerId) => _unitOn(track, layerId, frame),
  };

  /// The standing wash over [unit], in the row's [band].
  Widget _washOver(
    StandingUnit unit,
    ({double top, double height}) band,
    TimelineScale scale,
  ) {
    final wash = _washOn(unit, band, scale);
    return Positioned.fromRect(
      rect: wash.rect,
      child: DecoratedBox(
        key: const ValueKey<String>('storyboard-standing-wash'),
        decoration: wash.decoration,
      ),
    );
  }

  /// The standing wash over [unit] in the row's [band] — where it stands
  /// ([_rectOn]) and what it wears.
  TimelineWash _washOn(
    StandingUnit unit,
    ({double top, double height}) band,
    TimelineScale scale,
  ) => (
    rect: _rectOn(unit, band, scale),
    decoration: timelineStandingWashDecorationAt(
      cellExtent: scale.pixelsPerFrame,
      crossExtent: band.height,
      block: unit.block,
    ),
  );

  /// Where a wash over [unit] in the row's [band] stands — one answer for
  /// the unit you stand on ([_washOn]) and the unit you hover
  /// ([_hoverWash]).
  Rect _rectOn(
    StandingUnit unit,
    ({double top, double height}) band,
    TimelineScale scale,
  ) => Rect.fromLTWH(
    scale.leftForFrame(unit.startIndex),
    band.top,
    scale.spanWidth(unit.startIndex, unit.endIndexExclusive),
    band.height,
  );

  /// The unit under [frame] on a layer row of the track: what a click there
  /// selects ([standingUnitOnRow] — its sound, its span or its panel, else
  /// the one cell: a cut's row's law), read off the row as it is shown:
  /// through a drag, previewed (H12); while a take rolls, the take.
  ///
  /// The CONTE row is shown as the cuts' conte layers on the track's axis
  /// ([trackConteRowShown]), on the cuts as a drag in flight lays them — so
  /// its unit is the panel, and a cut with no conte layer holds one cell.
  StandingUnit _unitOn(
    Track track,
    LayerId layerId,
    int frame,
  ) {
    final conteRow = trackConteRowOf(layerId);
    if (conteRow != null) {
      return standingUnitOnRow(
        trackConteRowShown(
          track.id,
          _cutsAsShownOn(track),
          seat: conteRow.seat,
        ),
        frame,
      );
    }
    var shown = timelineDragPreviewGlobalLayerFor(
      _state.widget.dragPreview?.value,
      layerId,
    );
    if (shown == null && layerId == track.transitionLayer.id) {
      shown = track.transitionLayer;
    }
    for (var slot = 0; shown == null && slot < _seSlotCount(track); slot++) {
      if (_trackSeAt(track, slot)?.id == layerId) {
        shown = _state._seDisplayAt(track, slot);
      }
    }
    return shown == null
        ? standingUnitAt(lanes: const [], index: frame)
        : standingUnitOnRow(shown, frame);
  }

  /// [track]'s cuts on its axis as the panel shows them now — re-timed by a
  /// drag in flight ([_StoryboardRailRows._previewedEntriesFor]), else as
  /// committed.
  List<StoryboardTimelineLayoutEntry> _cutsAsShownOn(Track track) {
    final trackIndex = _state.widget.project.tracks.indexOf(track);
    return _state._railRows._previewedEntriesFor(
      trackIndex,
      _state.widget.dragPreview?.value,
      [
        for (final entry in buildStoryboardTimelineLayout(
          _state.widget.project,
        ))
          if (entry.trackIndex == trackIndex) entry,
      ],
    );
  }

  /// The cross-axis band [row] occupies inside this track's group, or null
  /// when the row belongs to another track (or is not on screen).
  ///
  /// Reads the SAME table the selection bands and the select-drag's row
  /// resolver read, so the row a visual lands on and the row the gesture
  /// reaches cannot become two different answers.
  ({double top, double height})? _trackRowBand(
    Track track,
    TimelineRowAddress row,
  ) {
    var y = 0.0;
    for (final slot in _state._railRows._trackGroupRowGeometry(track)) {
      if (_standingAddressOf(slot) == row) {
        return (top: y, height: slot.height);
      }
      y += slot.height;
    }
    return null;
  }
}
