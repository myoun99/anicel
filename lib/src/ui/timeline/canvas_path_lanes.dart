import '../../models/camera_work_marks.dart' show CameraPathLook;
import '../../models/effect_layouts.dart' show lanesUnder;
import '../../models/layer.dart';
import '../../models/layer_effect.dart';
import '../../models/transform_track.dart' show TransformTrack, laneWalksAPath;
import 'effect_lane_editing.dart' show effectLaneWalksAPath;
import 'effect_lane_policy.dart'
    show effectGroupLaneId, effectLaneId, parseEffectLaneId;
import 'reference_lane_policy.dart'
    show
        laneIsReference,
        referenceGroupLaneId,
        referenceLaneDisplayOrder,
        referenceMemberTransformLane;
import 'transform_lane_policy.dart'
    show headerLeadsTransform, transformLaneDisplayOrder;

/// The lanes whose path the canvas shows while [laneId] of a row with
/// [effects] is stood on, in the order their paths are drawn — a
/// transform's position before its anchor, whose path is told from it
/// ([canvasPathLookOf]): a lane whose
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
    final lanes = transformLaneDisplayOrder.where(laneWalksAPath);
    return lanes.toList().reversed.toList();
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
    return switch (laneId) {
      // The path is the two halves' together, whichever is stood on: a
      // number of its own walks none.
      'position-x' || 'position-y' => const ['position'],
      _ => [if (laneWalksAPath(laneId)) laneId],
    };
  }
  return [
    for (final effect in effects)
      if (effect.id == address.effectId)
        for (final lane in lanesUnder(effect, address.parameterId))
          if (effectLaneId(effect.id, lane) case final id
              when effectLaneWalksAPath(effects, id))
            id,
  ];
}

const String _anchorLane = 'anchor-point';

/// How the path of lane [laneId] of a row with [effects] is told from the
/// others its header shows with it — on its own lane as on the header, so a
/// path wears one look wherever it is stood on: a transform's anchor point
/// from its position, and of an effect's points every second one from the
/// one before it.
CameraPathLook canvasPathLookOf(String laneId, List<LayerEffect> effects) {
  final effect = parseEffectLaneId(laneId)?.effectId;
  if (effect == null) {
    return laneId == _anchorLane ? CameraPathLook.anchor : CameraPathLook.own;
  }
  final points = canvasPathLanesOn(effectGroupLaneId(effect), effects);
  return points.indexOf(laneId).isOdd
      ? CameraPathLook.next
      : CameraPathLook.own;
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
