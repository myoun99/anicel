import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../../models/value_motion.dart';
import '../input/control_press_claim.dart' show PressFire, PressFireScope;
import '../text/app_strings.dart' show AppText;
import '../theme/app_theme.dart' show AppShapes;
import '../widgets/ellipsis_text.dart';
import '../widgets/panel_flyout.dart' show RailFlyoutTrigger;
import 'lane_motion.dart';
import 'property_lane_model.dart';
import 'timeline_frame_span_layout.dart';
import 'timeline_run_end_handles.dart' show timelineRunGlyphColor;

/// The letter of [lane] as the span it stands in, from [at] — its
/// [laneMotionFrame] as the row draws it — in a row [crossExtent] across,
/// and in no frame at or past [before] where the row has one that is not the
/// lane's (another cut's, on the conte's camera row).
///
/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 —
/// of the mock's 「마지막 키 옆의 글자가 그 줄의 움직임입니다」.
TimelineFrameSpan laneMotionLetterSpan({
  required String keyPrefix,
  required Layer layer,
  required PropertyLaneRow lane,
  required LaneMotionHooks hooks,
  required double crossExtent,
  required Axis axis,
  required int at,
  int? before,
}) {
  final side = crossExtent < _letterSide ? crossExtent : _letterSide;
  return TimelineFrameSpan(
    placement: TimelineFrameSpanPlacement(
      startIndex: at,
      mainExtent: side + _nameExtent,
      crossInset: (crossExtent - side) / 2,
      crossExtent: side,
      atMost: before == null
          ? null
          : (startIndex: at, endIndexExclusive: before),
    ),
    child: LaneMotionLetter(
      key: ValueKey<String>(
        '$keyPrefix-lane-motion-${layer.id}-${lane.laneId}',
      ),
      layer: layer,
      lane: lane,
      hooks: hooks,
      axis: axis,
      side: side,
    ),
  );
}

/// The letter's box, a press as a finger makes it.
const double _letterSide = 24;

/// The room the name beside it may take.
const double _nameExtent = 160;

/// THE LETTER AFTER A LANE'S LAST KEY: how its value goes on by itself
/// ([ValueMotion]), and the button that picks another way.
class LaneMotionLetter extends StatelessWidget {
  const LaneMotionLetter({
    super.key,
    required this.layer,
    required this.lane,
    required this.hooks,
    required this.axis,
    required this.side,
  });

  final Layer layer;
  final PropertyLaneRow lane;
  final LaneMotionHooks hooks;
  final Axis axis;
  final double side;

  @override
  Widget build(BuildContext context) {
    final ink = timelineRunGlyphColor(
      Theme.of(context).colorScheme,
      hovered: false,
      operating: false,
    );
    final name = hooks.nameOf(layer, lane);
    final across = axis == Axis.horizontal;
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          width: side,
          height: side,
          child: PressFireScope(
            fireOn: PressFire.upInside,
            child: RailFlyoutTrigger(
              name: 'lane-motion-letter-${layer.id}-${lane.laneId}',
              tooltip: '',
              semanticLabel:
                  '${lane.label} · ${laneMotionWord(laneValueMotion(lane))}',
              shape: AppShapes.control(side),
              entriesBuilder: () => hooks.entries(context, layer, lane),
              child: Center(
                child: Text(
                  laneValueMotion(lane).letter,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (name != null)
          Positioned(
            left: across ? side : 0,
            top: across ? 0 : side,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: RotatedBox(
                quarterTurns: axis == Axis.vertical ? 1 : 0,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ListenableBuilder(
                    listenable: name.changes,
                    builder: (context, _) => EllipsisText(
                      name.name(),
                      maxLines: 1,
                      style: TextStyle(fontSize: 11, color: ink),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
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
