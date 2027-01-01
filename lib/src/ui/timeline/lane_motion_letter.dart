import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../../models/value_motion.dart';
import '../text/app_strings.dart' show AppText;
import '../widgets/ellipsis_text.dart';
import '../widgets/named.dart';
import '../widgets/panel_flyout.dart' show showPanelFlyout;
import 'axis_turn.dart' show pastAlong;
import 'lane_motion.dart';
import 'property_lane_model.dart';
import 'timeline_frame_geometry.dart' show TimelineFrameGeometryHandle;
import 'timeline_frame_span_layout.dart';
import 'timeline_run_end_handles.dart'
    show
        TimelineRunLetterButton,
        timelineRunClusterMainExtent,
        timelineRunGlyphColor;

/// [letter] as the span it stands in, from [at] — its lane's
/// [laneMotionFrame] as the row draws it — and in no frame at or past
/// [before] where the row has one that is not the lane's (another cut's, on
/// the conte's camera row).
///
/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 —
/// of the mock's 「마지막 키 옆의 글자가 그 줄의 움직임입니다」.
TimelineFrameSpan laneMotionLetterSpan(
  LaneMotionLetter letter, {
  required int at,
  int? before,
}) => TimelineFrameSpan(
  placement: TimelineFrameSpanPlacement(
    startIndex: at,
    mainExtent: _nameExtent,
    atMost: before == null
        ? null
        : (startIndex: at, endIndexExclusive: before),
  ),
  child: letter,
);

/// The room the letter and the name beside it may take.
const double _nameExtent = 184;

/// THE LETTER AFTER A LANE'S LAST KEY: how its value goes on by itself
/// ([ValueMotion]), and where another way is picked — in a row, found by
/// what its row's marks are ([keyPrefix]).
///
/// 🚨IT IS A BUTTON, A RUN'S PROPERTY TAG FOR A LANE
/// ([TimelineRunLetterButton], F-773): half of its cell, as wide as that tag
/// is, and the other half is the cell's — where its frame is stood on, keyed
/// and swept from.
///
/// ↩️It was its cell's picture (41741aba13): a press on it stood on the
/// frame, and one let go there opened its list as well. That was for a
/// button that had filled its cell (12-30), so that a lane without a key
/// could not be stood on at its second frame.
class LaneMotionLetter extends StatelessWidget {
  LaneMotionLetter({
    required String keyPrefix,
    required this.layer,
    required this.lane,
    required this.hooks,
    required this.axis,
    required this.geometry,
    this.atTheKey = false,
  }) : super(
         key: ValueKey<String>(
           '$keyPrefix-lane-motion-${layer.id}-${lane.laneId}',
         ),
       );

  final Layer layer;
  final PropertyLaneRow lane;
  final LaneMotionHooks hooks;
  final Axis axis;
  final TimelineFrameGeometryHandle geometry;

  /// Whether its cell is the last key's own, no frame of the lane's being
  /// left after it: it stands in the half past the key's middle then.
  final bool atTheKey;

  /// Where the button is along its cell, [cell] long: a run's tag's extent —
  /// one cell where the keys it stands beside are shorter than that, as the
  /// tag by a short run ([timelineRunClusterRect]) —, and never past half of
  /// a cell something else is pressed in: the last key's, or the first of a
  /// lane without any.
  ({double from, double extent}) _alongIts(double cell) {
    final own = timelineRunClusterMainExtent(cell);
    if (atTheKey || lane.keyMarks.isEmpty) {
      final extent = math.min(own, cell / 2);
      return (from: atTheKey ? cell - extent : 0, extent: extent);
    }
    final keys = lane.keyMarks.keys;
    final held = (keys.reduce(math.max) - keys.reduce(math.min) + 1) * cell;
    return (from: 0, extent: held < own ? math.min(own, cell) : own);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: geometry,
    builder: (context, _) {
      final cell = geometry.value.frameCellExtent;
      final (:from, :extent) = _alongIts(cell);
      final across = axis == Axis.horizontal;
      final name = hooks.nameOf(layer, lane);
      return Stack(
        children: [
          Positioned(
            left: across ? from : 0,
            top: across ? 0 : from,
            width: across ? extent : null,
            height: across ? null : extent,
            right: across ? null : 0,
            bottom: across ? 0 : null,
            child: Named(
              'lane-motion-letter-${layer.id}-${lane.laneId}',
              child: TimelineRunLetterButton(
                letter: laneValueMotion(lane).letter,
                label:
                    '${lane.label} · ${laneMotionWord(laneValueMotion(lane))}',
                frameCellExtent: cell,
                fit: extent / timelineRunClusterMainExtent(cell),
                open: _open,
              ),
            ),
          ),
          if (name != null) _beside(context, name, from + extent),
        ],
      );
    },
  );

  Future<void> _open(BuildContext context) => showPanelFlyout(
    context,
    entries: hooks.entries(context, layer, lane),
    anchorRect: Offset.zero & (context.findRenderObject()! as RenderBox).size,
  );

  /// What the letter is of by name — the row followed, the kept way worn —
  /// past it, reading down its column on the sheet. A press on it is the
  /// cell's under it.
  Widget _beside(
    BuildContext context,
    ({Listenable changes, String Function() name}) said,
    double along,
  ) => pastAlong(
    axis,
    along: along,
    child: IgnorePointer(
      child: RotatedBox(
        quarterTurns: axis == Axis.horizontal ? 0 : 1,
        child: Align(
          alignment: Alignment.centerLeft,
          child: ListenableBuilder(
            listenable: said.changes,
            builder: (context, _) => EllipsisText(
              said.name(),
              maxLines: 1,
              style: TextStyle(
                fontSize: 11,
                color: timelineRunGlyphColor(
                  Theme.of(context).colorScheme,
                  hovered: false,
                  operating: false,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What [motion] is called in the letter's list.
String laneMotionWord(ValueMotion motion) => switch (motion) {
  ValueMotion.hold => AppText.strings.tlRunEdgeHold,
  ValueMotion.repeat => AppText.strings.tlRepeat,
  ValueMotion.pingPong => AppText.strings.tlMotionPingPong,
  ValueMotion.goOn => AppText.strings.tlMotionContinue,
  ValueMotion.wiggle => AppText.strings.tlMotionWiggle,
  ValueMotion.follow => AppText.strings.tlMotionFollow,
  ValueMotion.written => AppText.strings.tlExpression,
};
