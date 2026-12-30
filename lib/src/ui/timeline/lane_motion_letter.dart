import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../../models/value_motion.dart';
import '../text/app_strings.dart' show AppText;
import '../widgets/ellipsis_text.dart';
import '../widgets/instant_tap_region.dart';
import '../widgets/named.dart';
import '../widgets/panel_flyout.dart' show showPanelFlyout;
import 'axis_turn.dart' show pastAlong;
import 'lane_motion.dart';
import 'property_lane_model.dart';
import 'timeline_frame_span_layout.dart';
import 'timeline_run_end_handles.dart' show timelineRunGlyphColor;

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
    mainExtent: letter.side + _nameExtent,
    crossInset: (letter.crossExtent - letter.side) / 2,
    crossExtent: letter.side,
    atMost: before == null
        ? null
        : (startIndex: at, endIndexExclusive: before),
  ),
  child: letter,
);

/// The letter's box, a tap as a finger makes it.
const double _letterSide = 24;

/// The room the name beside it may take.
const double _nameExtent = 160;

/// THE LETTER AFTER A LANE'S LAST KEY: how its value goes on by itself
/// ([ValueMotion]), and where another way is picked — in a row
/// [crossExtent] across, found by what its row's marks are ([keyPrefix]).
///
/// 🚨IT IS ITS CELL'S PICTURE, NOT A BUTTON OVER IT: a press there is the
/// cell's, whatever it turns out to be — a stand, a sweep, a Shift select, a
/// move, the frame's press menu — and one that turns out to be a tap, let go
/// on the letter, opens its list as well. So the letter hears the press and
/// takes none of it, in every row that shows one, and asks the cells' own
/// question of the release ([InstantTapRegion.onSettledTap]).
///
/// ↩️It was a button of its own for a day (12-30): in a cell no wider than
/// it, a lane without a key could not be stood on at its second frame, nor
/// swept from there.
class LaneMotionLetter extends StatelessWidget {
  LaneMotionLetter({
    required String keyPrefix,
    required this.layer,
    required this.lane,
    required this.hooks,
    required this.axis,
    required this.crossExtent,
  }) : super(
         key: ValueKey<String>(
           '$keyPrefix-lane-motion-${layer.id}-${lane.laneId}',
         ),
       );

  final Layer layer;
  final PropertyLaneRow lane;
  final LaneMotionHooks hooks;
  final Axis axis;
  final double crossExtent;

  double get side => crossExtent < _letterSide ? crossExtent : _letterSide;

  @override
  Widget build(BuildContext context) {
    final ink = timelineRunGlyphColor(
      Theme.of(context).colorScheme,
      hovered: false,
      operating: false,
    );
    final name = hooks.nameOf(layer, lane);
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          width: side,
          height: side,
          child: Semantics(
            button: true,
            label: '${lane.label} · ${laneMotionWord(laneValueMotion(lane))}',
            onTap: () => _open(context),
            child: Named(
              'lane-motion-letter-${layer.id}-${lane.laneId}',
              child: InstantTapRegion(
                behavior: HitTestBehavior.translucent,
                // What a press picks, and what a Shift press selects, is the
                // cell's to say.
                onTap: (_) {},
                onShiftTap: (_) {},
                settlesInside: true,
                onSettledTap: (_) => _open(context),
                child: IgnorePointer(
                  child: ExcludeSemantics(child: Center(child: _glyph(ink))),
                ),
              ),
            ),
          ),
        ),
        if (name != null) _beside(name, ink),
      ],
    );
  }

  Widget _glyph(Color ink) => Text(
    laneValueMotion(lane).letter,
    style: TextStyle(
      fontSize: 12,
      height: 1,
      fontWeight: FontWeight.w700,
      color: ink,
    ),
  );

  void _open(BuildContext context) => unawaited(
    showPanelFlyout(
      context,
      entries: hooks.entries(context, layer, lane),
      anchorRect: Offset.zero & Size.square(side),
    ),
  );

  /// What the letter is of by name — the row followed, the kept way worn —
  /// past it, reading down its column on the sheet.
  Widget _beside(
    ({Listenable changes, String Function() name}) said,
    Color ink,
  ) {
    final across = axis == Axis.horizontal;
    return pastAlong(
      axis,
      along: side,
      child: IgnorePointer(
        child: RotatedBox(
          quarterTurns: across ? 0 : 1,
          child: Align(
            alignment: Alignment.centerLeft,
            child: ListenableBuilder(
              listenable: said.changes,
              builder: (context, _) => EllipsisText(
                said.name(),
                maxLines: 1,
                style: TextStyle(fontSize: 11, color: ink),
              ),
            ),
          ),
        ),
      ),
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
