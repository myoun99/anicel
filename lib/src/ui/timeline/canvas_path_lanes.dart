import '../../models/layer.dart';
import '../../models/layer_effect.dart';
import '../../models/transform_track.dart' show TransformTrack, laneWalksAPath;
import 'effect_lane_editing.dart' show effectLaneWalksAPath;
import 'effect_lane_policy.dart' show effectLaneId, parseEffectLaneId;
import 'reference_lane_policy.dart'
    show
        laneIsReference,
        referenceGroupLaneId,
        referenceLaneDisplayOrder,
        referenceMemberTransformLane;
import 'transform_lane_policy.dart'
    show headerLeadsTransform, transformLaneDisplayOrder;

/// The lanes whose path the canvas shows while [laneId] of a row with
/// [effects] is stood on, in the order their paths are drawn: a lane whose
/// keys walk a path, itself; a header, all its members' — an fx declares
/// its own manipulators, and its header every one of them
/// (`canvasManipulatorsForLane`, `effectBoxedOn`). None on any other lane.
///
/// 🗣️every-path-is-bent-where-its-key-stands (유저 2026-12-20): 「머리줄엔
/// 조작가능한게 전부 나오니까 기준점의 길과 손잡이도 보여야하는거아닌가?
/// fx컨셉 지금까지 그러지않았나」. ↩️The Position and the Anchor Point lanes
/// alone showed one: a header wore its box and its cross and no path, and
/// an effect's point, which walks one as a Position does, never showed it.
List<String> canvasPathLanesOn(String laneId, List<LayerEffect> effects) {
  if (headerLeadsTransform(laneId)) {
    return transformLaneDisplayOrder.where(laneWalksAPath).toList();
  }
  if (laneIsReference(laneId)) {
    return [
      for (final member in referenceLaneDisplayOrder)
        if ((laneId == referenceGroupLaneId || laneId == member) &&
            laneWalksAPath(referenceMemberTransformLane(member)!))
          member,
    ];
  }
  final address = parseEffectLaneId(laneId);
  if (address == null) {
    return [if (laneWalksAPath(laneId)) laneId];
  }
  return [
    for (final effect in effects)
      if (effect.id == address.effectId)
        for (final lane in effect.lanes)
          if ((address.parameterId ?? lane) == lane)
            if (effectLaneId(effect.id, lane) case final id
                when effectLaneWalksAPath(effects, id))
              id,
  ];
}

/// The keys lane [laneId] of [row] is kept in as a transform's lane, and
/// which of their lanes it is, by the transform lane's id: the row's own
/// transform, its reference fx's, or those an effect stands its picture or
/// a point by ([LayerEffect.transformLaneAt]). Null for a lane of none —
/// a header, and an effect's number or colour.
({TransformTrack keys, String lane})? transformKeysOfLane(
  Layer row,
  String laneId,
) {
  if (laneIsReference(laneId)) {
    final reference = row.mediaReference;
    final lane = referenceMemberTransformLane(laneId);
    return reference == null || lane == null
        ? null
        : (keys: reference.fx, lane: lane);
  }
  final address = parseEffectLaneId(laneId);
  if (address == null) {
    return (keys: row.transformTrack, lane: laneId);
  }
  final lane = address.parameterId;
  for (final effect in row.effects) {
    if (effect.id == address.effectId && lane != null) {
      return effect.transformLaneAt(lane);
    }
  }
  return null;
}
