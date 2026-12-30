import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart';
import '../widgets/tick_layer.dart';
import 'axis_turn.dart' show stripAcross;
import 'property_lane_model.dart';
import 'timeline_beat_lines.dart';
import 'timeline_current_row.dart';
import 'timeline_frame_geometry.dart' show TimelineFrameGeometryHandle;
import 'timeline_row_edges.dart';

/// What a display row's ground is decided from — the same for every row of
/// one sheet, so the sheet reads it once and hands it to each: the host's
/// own colour, the active layer, the row the verbs stand on, and the scheme
/// the standing wash comes from.
typedef TimelineGridStand = ({
  Color hostGround,
  LayerId? activeLayerId,
  TimelineRowAddress? standing,
  ColorScheme colorScheme,
});

/// THE ground of one display row — what the grid sheet paints under it.
///
/// ⛔ONE answer for every row kind, and the sheet is its only reader (I-44).
/// It used to be three, each painted by the row itself: the cells row's
/// `surface` underlay plus its active wash (UI-R21 #2), the fx band's
/// composited wash ([timelineLaneGround], F-7 + F-25) and the SE audio
/// lane's raw 60% wash — which never lit at all while its rail half did,
/// F-25's own law broken on the one lane nobody had handed the standing row.
Color timelineRowGround(TimelineDisplayRow row, TimelineGridStand stand) {
  final (:hostGround, :activeLayerId, :standing, :colorScheme) = stand;
  final lane = row.lane;
  if (lane == null) {
    return row.layer.id == activeLayerId
        ? timelineStandingGround(hostGround, colorScheme)
        : hostGround;
  }
  final resting = timelineLaneGround(hostGround);
  // 🚨F-25 (유저 2026-08-24): 「레이어 영역은 fx멤버에 서있을경우 레이어/헤더/
  // 멤버 3군데가 바탕이 강조색되는데 프레임영역은 그러지 않으니 통일」 — the
  // rail's own test ([currentRowIsLane] / [currentRowIsInsideGroup]), so the
  // chain lights on both sides of the splitter.
  final lit =
      currentRowIsLane(standing, row.layer.id, lane.laneId) ||
      (lane.isGroupHeader &&
          currentRowIsInsideGroup(
            standing,
            row.layer.id,
            lane.laneId,
            effects: row.layer.effects,
          ));
  return lit ? timelineStandingGround(resting, colorScheme) : resting;
}

/// The grid sheet of the two grids whose rows are DISPLAY rows — the
/// timeline and the X-sheet — every row where [edges] puts it, each on its
/// [timelineRowGround].
///
/// [rows] is the list the rows body draws from (the silhouette row
/// included), so the sheet's row k and the body's row k are the same row.
///
/// An open graph's lanes are ONE sheet row, the room after them included
/// (I-89 ③): the graph is one picture, so no seam runs through it.
///
/// 🚨THE ROWS THE STAND LIGHTS ARE NOT THE DOCK'S TO HOLD (card
/// a-row-pick-breaks-the-timeline-dock-image, 12-18). The sheet lays every
/// row on its RESTING ground — the stand nowhere — and each row the stand
/// lights is a sheet of its own over its row, on its lit ground: a still
/// region the size of the row ([TimelineGridSheet.standsStill]), on a tick
/// its dock draws live ([TickLayer.alwaysLive]). Same painter, same rows,
/// same law ([timelineRowGround]) — the lit row's sheet paints over its
/// row all the one sheet did there, and its ground is opaque.
/// 🔬↩️The one sheet was folded into the dock's image while it stood
/// still, so a rail click — moving the grounds of the two rows it stood
/// between — changed the dock, and the dock was taken again whole in the
/// press's own frame and again once the sheet stood still — the grid's box
/// alone 2323×1148 (HomePage 2544×1361, a widget probe), and 18–31 ms a
/// take on the Surface. ⛔Not the whole sheet live: a tick is
/// drawn whole in every frame, and the sheet rules every boundary of the
/// rows' window on every stretch — the row's own image is one blit.
class TimelineRowsGridSheet extends StatelessWidget {
  const TimelineRowsGridSheet({
    super.key,
    required this.rows,
    required this.edges,
    required this.frameCellExtent,
    required this.activeLayer,
    this.standing,
    this.axis = Axis.horizontal,
    this.geometry,
    this.windowBucket,
  });

  final List<TimelineDisplayRow> rows;

  /// Where [rows] sit across the cross axis — down the timeline, across
  /// the X-sheet.
  final TimelineRowEdges edges;
  final double frameCellExtent;
  final ValueListenable<LayerId?> activeLayer;

  /// The row the verbs act on; the fx lanes light with it. Null leaves
  /// every lane unlit (harnesses that mount a grid with no session).
  final ValueListenable<TimelineRowAddress?>? standing;
  final Axis axis;

  /// The window the rows are laid in ([TimelineGridSheet.geometry]).
  final TimelineFrameGeometryHandle? geometry;

  /// See [TimelineGridSheetPainter.windowBucket].
  final ValueListenable<int>? windowBucket;

  @override
  Widget build(BuildContext context) {
    final hostGround = TimelineGridLaw.maybeOf(context)?.ground;
    // No ground = rows lying on the artwork: nothing to paint under them
    // and, by the same law, no seam between them.
    if (hostGround == null) {
      return _sheetOf(TimelineGridRows.none);
    }
    final resting = (
      hostGround: hostGround,
      activeLayerId: null,
      standing: null,
      colorScheme: Theme.of(context).colorScheme,
    );
    final standing = this.standing;
    return Stack(
      children: [
        Positioned.fill(child: _sheetOf(_rowsOn(resting))),
        Positioned.fill(
          child: TickLayer(
            alwaysLive: true,
            child: ListenableBuilder(
              listenable: Listenable.merge([activeLayer, ?standing]),
              builder: (context, _) => _litRows(resting, (
                hostGround: hostGround,
                activeLayerId: activeLayer.value,
                standing: standing?.value,
                colorScheme: resting.colorScheme,
              )),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sheetOf(TimelineGridRows rows, {bool standsStill = false}) =>
      TimelineGridSheet(
        frameCellExtent: frameCellExtent,
        axis: axis,
        geometry: geometry,
        windowBucket: windowBucket,
        rows: rows,
        standsStill: standsStill,
      );

  TimelineGridRows _rowsOn(TimelineGridStand stand) {
    final sheet = <TimelineGridRow>[];
    var index = 0;
    while (index < rows.length) {
      sheet.add((
        extent: edges.unitSpanOf(index).extent,
        ground: _groundOf(rows[index], stand),
      ));
      index = edges.unitOf(index).last + 1;
    }
    return TimelineGridRows(sheet);
  }

  /// Each row whose ground [stand] lights off its [resting] one, a sheet of
  /// its own over its row.
  Widget _litRows(TimelineGridStand resting, TimelineGridStand stand) {
    final lit = <Widget>[];
    var index = 0;
    while (index < rows.length) {
      final ground = _groundOf(rows[index], stand);
      if (ground != _groundOf(rows[index], resting)) {
        final (:start, :extent) = edges.unitSpanOf(index);
        lit.add(
          stripAcross(
            axis,
            across: start,
            acrossExtent: extent,
            child: _sheetOf(
              TimelineGridRows([(extent: extent, ground: ground)]),
              standsStill: true,
            ),
          ),
        );
      }
      index = edges.unitOf(index).last + 1;
    }
    return Stack(children: lit);
  }

  // A graph rests on the lane ground — what is stood on inside it shows on
  // its curves, not as a wash across the whole picture.
  Color _groundOf(TimelineDisplayRow row, TimelineGridStand stand) =>
      row.graph == null
      ? timelineRowGround(row, stand)
      : timelineLaneGround(stand.hostGround);
}
