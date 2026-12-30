import '../../models/layer.dart';
import '../../models/layer_kind.dart';
import '../../models/se_name_tag.dart';
import 'effect_lane_policy.dart' show parseEffectLaneId;
import 'number_lane.dart' show laneBearing;
import 'reference_lane_policy.dart' show laneIsReference;
import 'se_name_tag_lane_policy.dart'
    show laneIsSeNameTag, seNameTagGroupLaneId;
import 'se_sound_lane_policy.dart' show laneIsSeSound;
import 'transform_lane_policy.dart' show transformGroupHeaderLane;

/// What a LANE ROW of [layer] shows for [rowLaneId] — the object whose identity
/// changes when, and only when, a preview can change that row.
///
/// 🔬F-195 (measured 2026-09-27): a lane edit in flight hands EVERY row of
/// its layer a new Layer through the row gates, and a value scrubbed on one
/// lane rebuilt all fourteen lane rows (rail and frames) — 646 widgets a step
/// against the opacity drag's 66 — to redraw two of them. The rows gate on
/// this instead ([TimelineDragPreviewRowGate.slice]).
///
/// It answers with the row's OWN part because the model keeps what an edit
/// did not touch as the same object: `TransformTrack.copyWith` keeps its
/// other properties, an effect edit its other effects and parameters, a
/// transform edit the name tag.
///
/// ⛔ANYTHING THIS DOES NOT KNOW ANSWERS WITH THE WHOLE LAYER — a lane family
/// added later, the camera row (whose lanes are the cut's camera, read
/// through the session: its marker is a fresh clone per step) — so a row
/// nobody taught this rebuilds exactly as it always did. Only a WRONG
/// answer here can leave a row stale. ↩️The SE audio lane answered so too
/// (its band was the row's blocks), until it went (I-140).
Object laneRowSlice(Layer layer, String rowLaneId) {
  // A number of what a lane goes by is in that lane's own row.
  final laneId = laneBearing(rowLaneId);
  if (layer.kind == LayerKind.camera) {
    return layer;
  }
  final track = layer.transformTrack;
  switch (laneId) {
    case 'anchor-point':
      return track.anchorPoint;
    case 'position':
      return track.position;
    case 'position-x':
      return track.halves?.x ?? track;
    case 'position-y':
      return track.halves?.y ?? track;
    case 'scale':
      return track.scale;
    case 'rotation':
      return track.rotation;
    case 'opacity':
      return track.opacity;
  }
  if (laneId == transformGroupHeaderLane.laneId) {
    return track;
  }
  if (laneIsSeSound(laneId)) {
    return layer.seSound;
  }
  // The name tag's header shows its pose's keys beside its own
  // (`SeNameTagPose`): two families, so the whole layer.
  if (laneId == seNameTagGroupLaneId) {
    return layer;
  }
  // A tag never typed is the default its rows read
  // (`property_lanes_for_row`), not the whole layer — ↩️it was the layer,
  // and with the pose's lanes beside them a pose scrub rebuilt every tag
  // lane of a row whose tag was never typed.
  if (laneIsSeNameTag(laneId)) {
    return layer.seNameTag ?? const SeNameTag();
  }
  // I-68: the reference fx's rows show its keys over the pose they rest on
  // (F-374), and only an edit of either makes a new reference.
  if (laneIsReference(laneId)) {
    return layer.mediaReference ?? layer;
  }
  final address = parseEffectLaneId(laneId);
  if (address == null) {
    return layer;
  }
  for (final effect in layer.effects) {
    if (effect.id == address.effectId) {
      final parameterId = address.parameterId;
      if (parameterId == null) {
        return effect;
      }
      // Where the effect stands its picture and its points are a
      // transform's lanes of their own, and its colours and what is drawn by
      // hand lanes of their own too.
      return effect.transformLaneAt(parameterId) == null &&
              effect.colors[parameterId] == null &&
              effect.handDrawn[parameterId] == null
          ? effect.parameters[parameterId] ?? effect
          : effect.laneTrack(parameterId)!;
    }
  }
  return layer;
}
