import 'dart:math' as math;

import 'package:flutter/widgets.dart' show BuildContext, Listenable;

import '../../models/layer.dart';
import '../../models/value_motion.dart';
import '../widgets/panel_flyout.dart' show PanelFlyoutEntry;
import 'property_lane_model.dart';

/// What the letters of a panel's lanes are told and tell
/// ([LaneMotionLetter]).
typedef LaneMotionHooks = ({
  /// The name standing beside a lane's letter — the row it follows, the kept
  /// way of moving it wears — with what tells when it is another. Null for
  /// a letter that says all there is.
  ({Listenable changes, String Function() name})? Function(
    Layer layer,
    PropertyLaneRow lane,
  )
  nameOf,

  /// The list a tap on the letter opens.
  List<PanelFlyoutEntry> Function(
    BuildContext context,
    Layer layer,
    PropertyLaneRow lane,
  )
  entries,
});

ValueMotion laneValueMotion(PropertyLaneRow lane) =>
    ValueMotion.of(lane.motion?.expression);

/// The frame [lane]'s letter stands at: the one after its last key, and the
/// first where it has none.
///
/// 🗣️F-773 (유저 2027-01-01): 「키 하나 안찍고도 가능한건 장점이니까 차라리
/// 그럼 지금 키없어도 두번째 인덱스에 H가 뜨는데, 키없으면 그 자리에
/// 첫번째인덱스에 뜨게하던가?」 ↩️Past the first frame (ae631454ab): it filled
/// its cell then, and the frame it stood on could not be keyed.
int laneMotionFrame(PropertyLaneRow lane) => lane.keyMarks.isEmpty
    ? 0
    : lane.keyMarks.keys.reduce(math.max) + 1;
