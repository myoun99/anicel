// Per-lane key edits on a TransformTrack, keyed by the lane ids that
// transformPropertyLanes emits. Every function returns the edited track
// (or null when the edit is a no-op/invalid) — callers commit it as ONE
// undo step.

import 'dart:ui' show Offset;

import '../../models/canvas_point.dart';
import '../../models/key_path_walk.dart' show keyPathPulled;
import '../../models/property_track.dart';
import '../../models/transform_track.dart';
import 'lane_span_keys_shift.dart';
import 'property_lane_lens.dart';
import 'scale_lane_form.dart';
import '../text/readout_text.dart' show columnPairOf, columnValueOf;

/// Adds a key at [frameIndex] with the property's RESOLVED value there
/// (AE behavior: keying a property freezes its current value), or removes
/// the existing key — the keyframe-navigator diamond toggle.
/// [resolvedAnchorPoint]/[resolvedOpacity] feed the layer-only lanes (the
/// caller resolves them; a null anchor no-ops the anchor lane).
TransformTrack? transformTrackWithLaneKeyToggled(
  TransformTrack track, {
  required String laneId,
  required int frameIndex,
  required TransformPose resolvedPose,
  CanvasPoint? resolvedAnchorPoint,
  double resolvedOpacity = 1,
}) {
  if (frameIndex < 0 || !_hasLane(track, laneId)) {
    return null;
  }
  switch (laneId) {
    case 'anchor-point':
      if (track.anchorPoint.keyAt(frameIndex) != null) {
        return track.copyWith(
          anchorPoint: track.anchorPoint.withoutKey(frameIndex),
        );
      }
      if (resolvedAnchorPoint == null) {
        return null;
      }
      return track.copyWith(
        anchorPoint: pathLaneKeyed(
          track.anchorPoint,
          frameIndex,
          resolvedAnchorPoint,
        ),
      );
    case 'position':
      return track.copyWith(
        position: track.position.keyAt(frameIndex) != null
            ? track.position.withoutKey(frameIndex)
            : pathLaneKeyed(
                track.position,
                frameIndex,
                resolvedPose.center,
              ),
      );
    case 'position-x':
    case 'position-y':
      final (:lane, :of) = _halfOf(laneId);
      return lane.update(
        track,
        <U>(keys) => keys.keyAt(frameIndex) != null
            ? keys.withoutKey(frameIndex)
            : keys.withKey(frameIndex, of(resolvedPose.center) as U),
      );
    case 'scale':
      return track.copyWith(
        scale: track.scale.keyAt(frameIndex) != null
            ? track.scale.withoutKey(frameIndex)
            : track.scale.withKey(frameIndex, resolvedPose.scale),
      );
    case 'rotation':
      return track.copyWith(
        rotation: track.rotation.keyAt(frameIndex) != null
            ? track.rotation.withoutKey(frameIndex)
            : track.rotation.withKey(frameIndex, resolvedPose.rotationDegrees),
      );
    case 'opacity':
      return track.copyWith(
        opacity: track.opacity.keyAt(frameIndex) != null
            ? track.opacity.withoutKey(frameIndex)
            : track.opacity.withKey(
                frameIndex,
                resolvedOpacity.clamp(0.0, 1.0).toDouble(),
              ),
      );
  }
  return null;
}

// 2026-08-08: `transformTrackWithLaneKeyMoved` (and its `_moved` helper)
// went with the key marker's private drag. Re-timing is
// [transformTrackWithLaneSpanKeysShifted] now — select the span, move the
// span — and a dead single-key mover left lying here is an invitation to
// wire the second grammar back.

/// The key window's write on lane [laneId] (F-17 · I-89): the keys inside
/// [frames] named as [naming] says (a null name un-names them) — all
/// collapsed onto ONE value, the key the name already holds on [adoptFrom]
/// where it holds one (this row's 겸용 sibling, or this very track) — and
/// then as [pick] leaves them: its path and its roving time on a lane
/// whose keys walk a path alone ([walksAPath]). ONE write of the lane
/// ([PropertyTrack.withKeysWritten]). Null when nothing changed.
///
/// The range form of naming — see [PropertyTrack.withRangeNamed] for why
/// the collapse is the intent rather than a side effect. The type it
/// writes replaced a per-key Toggle Hold that only the camera's own key
/// window ever called. That window is gone, and the common one says WHICH
/// type rather than flipping whichever it was.
TransformTrack? transformTrackWithLaneKeysWritten(
  TransformTrack track, {
  required String laneId,
  required Set<int> frames,
  ({String? name, int? preferredFrame})? naming,
  TransformTrack? adoptFrom,
  KeyTypePick pick = const KeyTypePick(),
}) {
  return transformLaneLens(laneId)?.keysWritten(
    track,
    frames: frames,
    naming: naming,
    adoptFrom: adoptFrom,
    pick: laneWalksAPath(laneId) ? pick : pick.sidesAlone,
  );
}

/// Applies a value typed into a lane's value editor: sets/updates the key
/// at [frameIndex] (AE: changing an animated value keys it at the
/// playhead), preserving an existing key's sides. Accepted input
/// per lane (AE display units): position/anchor `x, y`; a half of a
/// position told apart its one number; scale as the row's
/// [scaleForm] reads it — a camera's one zoom `150%`, a layer's two
/// `150, 80%`, the one left as shown carried when [scaleLinked]
/// ([ScaleLaneForm.typed]); rotation `45` or `45°`; opacity `75` or `75%`
/// (clamped 0–100). Null on parse failure.
///
/// [unkeyedScale] is what the Scale lane holds with no key — 1 on a layer,
/// and where a reference's fx placed its picture (F-374).
TransformTrack? transformTrackWithLaneValueEdited(
  TransformTrack track, {
  required String laneId,
  required int frameIndex,
  required String input,
  required ScaleLaneForm scaleForm,
  required bool scaleLinked,
  CanvasPoint? unkeyedScale,
}) {
  if (frameIndex < 0 || !_hasLane(track, laneId)) {
    return null;
  }
  switch (laneId) {
    case 'anchor-point':
      final point = _parsePoint(input);
      if (point == null) {
        return null;
      }
      return track.copyWith(
        anchorPoint: pathLaneKeyed(track.anchorPoint, frameIndex, point),
      );
    case 'position':
      final point = _parsePoint(input);
      if (point == null) {
        return null;
      }
      return track.copyWith(
        position: pathLaneKeyed(track.position, frameIndex, point),
      );
    case 'position-x':
    case 'position-y':
      final at = columnValueOf(input);
      return at == null
          ? null
          : _halfOf(laneId).lane.update(
              track,
              <U>(keys) => keys.withKey(frameIndex, at as U),
            );
    case 'scale':
      // What the lane shows at the frame is what the typed value is read
      // against — a link carries the box that was left as it was shown.
      final scale = scaleForm.typed(
        input,
        current: track.scale.resolveAt(
          frameIndex: frameIndex,
          orElse: () => unkeyedScale ?? uniformScale(1),
          space: pointKeySpace,
        ),
        linked: scaleLinked,
      );
      if (scale == null) {
        return null;
      }
      return track.copyWith(scale: track.scale.withKey(frameIndex, scale));
    case 'rotation':
      final degrees = columnValueOf(input);
      if (degrees == null) {
        return null;
      }
      return track.copyWith(
        rotation: track.rotation.withKey(
          frameIndex,
          degrees,
        ),
      );
    case 'opacity':
      final percent = columnValueOf(input);
      if (percent == null) {
        return null;
      }
      return track.copyWith(
        opacity: track.opacity.withKey(
          frameIndex,
          opacityLaneNumbers.held(percent),
        ),
      );
  }
  return null;
}

/// Applies the canvas Position gizmo's drag: keys the dragged position at
/// [frameIndex] (AE: changing an animated value keys it at the playhead) —
/// its X and its Y both where it is told apart — preserving an existing
/// key's interpolation: the same rule as the value editor, minus the text
/// form.
TransformTrack transformTrackWithPositionDragged(
  TransformTrack track, {
  required int frameIndex,
  required CanvasPoint position,
}) => track.withPositionKeyed(frameIndex, position);

/// The two lanes a position told apart stands in ([PositionHalves]).
const List<String> positionHalfLaneIds = ['position-x', 'position-y'];

/// The lanes a row has in [laneId]'s place: a position told [apart] its two
/// halves, a half of one that is whole the position, and every other lane
/// itself.
List<String> laneIdsHeldAs(String laneId, {required bool apart}) =>
    switch (laneId) {
      'position' when apart => positionHalfLaneIds,
      'position-x' || 'position-y' when !apart => const ['position'],
      _ => [laneId],
    };

/// Whether [track] has the lane [laneId] ([transformTrackHasLane]).
bool _hasLane(TransformTrack track, String laneId) =>
    switch (transformPropertyOfLaneId(laneId)) {
      final property? => transformTrackHasLane(track, property),
      null => false,
    };

/// The half of a position told apart lane [laneId] is, and which of a
/// place's two numbers it holds.
({
  PropertyLaneLens<TransformTrack, double> lane,
  double Function(CanvasPoint place) of,
})
_halfOf(String laneId) => laneId == 'position-x'
    ? (lane: _positionXLens, of: (place) => place.x)
    : (lane: _positionYLens, of: (place) => place.y);

/// A path's knob carried on the canvas (I-89 ④ · ②): the key at
/// [frameIndex] of lane [property] — one whose keys walk a path
/// ([walksAPath]) — bends as its [handle] — the one [ahead] of it or the
/// one behind — reaching [reach] out of it leaves it ([keyPathPulled]).
/// The key's value, sides and name stay as they are, and where no such key
/// stands nothing changes.
TransformTrack transformTrackWithPathHandle(
  TransformTrack track, {
  required TransformPropertyId property,
  required int frameIndex,
  required ({bool ahead, CanvasPoint reach}) handle,
}) {
  final lane = transformPathLaneOf(track, property);
  if (lane == null || lane.keyAt(frameIndex) == null) {
    return track;
  }
  final bent = lane.withKeyPath(
    frameIndex,
    keyPathPulled(
      lane.keys,
      frameIndex,
      ahead: handle.ahead,
      reach: Offset(handle.reach.x, handle.reach.y),
    ),
  );
  if (bent == null) {
    return track;
  }
  return property == TransformPropertyId.anchorPoint
      ? track.copyWith(anchorPoint: bent)
      : track.copyWith(position: bent);
}

/// The transform box's SCALE release (R5 #10): ONE key at the playhead on
/// the scale lane alone. Dragging a corner is a statement about scale, so
/// nothing else keys. [scale] is the two the box reached — a camera's the
/// one zoom, twice.
TransformTrack transformTrackWithScaleDragged(
  TransformTrack track, {
  required int frameIndex,
  required CanvasPoint scale,
}) {
  return track.copyWith(scale: track.scale.withKey(frameIndex, scale));
}

/// The transform box's ROTATE release (R5 #10) — the rotation lane alone.
TransformTrack transformTrackWithRotationDragged(
  TransformTrack track, {
  required int frameIndex,
  required double rotationDegrees,
}) {
  return track.copyWith(
    rotation: track.rotation.withKey(
      frameIndex,
      rotationDegrees,
    ),
  );
}

/// The anchor gizmo's release (R5 #10): ONE key at the playhead, the twin
/// of [transformTrackWithPositionDragged]. The member you touch is the
/// member that keys — Position is not compensated.
TransformTrack transformTrackWithAnchorDragged(
  TransformTrack track, {
  required int frameIndex,
  required CanvasPoint anchorPoint,
}) {
  return track.copyWith(
    anchorPoint: pathLaneKeyed(track.anchorPoint, frameIndex, anchorPoint),
  );
}

// F-374: `poseWithLaneValueEdited` — a value typed into a reference fx's
// one pose — went when its lanes became keyed transform lanes. A reference
// lane's value is [transformTrackWithLaneValueEdited] on its fx now, and a
// second reader of the same three inputs is how the two would drift.

CanvasPoint? _parsePoint(String input) => switch (columnPairOf(input)) {
  (final x, final y) => CanvasPoint(x: x, y: y),
  null => null,
};


/// [lane], a lane of a group Reset puts back, at [value] at [frame] — a
/// key of it there, by [keyed] where its keys walk a path — but left as
/// it is where it already shows [value] there with no key: a reset puts
/// back values, and one already at rest is none to put back, so a reset
/// that would change nothing is one whose every value stands at rest
/// (🗣️F-583, 유저 2026-11-11 「값이 안바뀌었으면 비활성화로. 동일하게
/// 리셋버튼도 …」 — every group's Reset takes this one step).
PropertyTrack<T> laneResetAt<T>(
  PropertyTrack<T> lane,
  int frame,
  T value, {
  required KeyValueSpace<T> space,
  KeyExit? outgoing,
  PropertyTrack<T> Function(PropertyTrack<T> lane, int frame, T value)?
  keyed,
}) {
  if (lane.keyAt(frame) == null &&
      lane.resolveAt(frameIndex: frame, orElse: () => value, space: space) ==
          value) {
    return lane;
  }
  return keyed?.call(lane, frame, value) ??
      lane.withKey(frame, value, outgoing: outgoing);
}

/// [lane] put back at each of [frames] by [resetAt] — [laneResetAt] at
/// the group's rest — at every one, or, [keyedFramesOnly], at the keys it
/// holds there alone: the one walk every group's Reset takes. An unkeyed
/// lane already shows its rest everywhere and comes back as it is: a Reset
/// never authors animation (R5, 유저 2026-08-09: 「키를 삭제하진 않고 값만
/// 리셋」).
///
/// ↩️Each group walked its own copy — the transform's, the name tag's,
/// the effect's colour and number, the sound's — until the sound's
/// second lane made the scan see the fourth (audio-fx-grows-like-the-pros
/// -Q7).
PropertyTrack<T> laneResetOver<T>(
  PropertyTrack<T> lane,
  Iterable<int> frames,
  PropertyTrack<T> Function(PropertyTrack<T> lane, int frame) resetAt, {
  required bool keyedFramesOnly,
}) {
  if (lane.isEmpty) {
    return lane;
  }
  var next = lane;
  for (final frame in frames) {
    if (!keyedFramesOnly || lane.keyAt(frame) != null) {
      next = resetAt(next, frame);
    }
  }
  return next;
}

/// AE's group Reset, for the Transform group (R5, user 2026-08-09).
///
/// The rule, in the user's words: **키를 삭제하진 않고 값만 리셋**. So this
/// never removes a key, and it never authors animation where there was
/// none — an EMPTY lane is already sitting at its default, and writing one
/// there would turn a static property into a keyed one behind the user's
/// back.
///
/// [frameIndexes] is the scope: the playhead alone, or the frames of the
/// keys a live lane-range selection covers. [keyedFramesOnly] is what tells
/// those two apart — resetting AT the playhead has to write a key on an
/// animated lane (that is the only way the value THERE can be the default),
/// while resetting a SELECTION means "reset the selected keys" and must not
/// invent one at every frame the band happens to cross. A value already at
/// its default there takes no key either ([laneResetAt], F-583).
///
/// Returns null when nothing changed.
TransformTrack? transformTrackWithGroupReset(
  TransformTrack track, {
  required Iterable<int> frameIndexes,
  required TransformPose identity,
  required CanvasPoint defaultAnchorPoint,
  bool keyedFramesOnly = false,
}) {
  final frames = frameIndexes.where((frame) => frame >= 0).toSet();
  if (frames.isEmpty) {
    return null;
  }

  PropertyTrack<T>? reset<T>(
    PropertyTrack<T> lane,
    T value,
    KeyValueSpace<T> space, [
    PropertyTrack<T> Function(PropertyTrack<T> lane, int frame, T value)?
        keyed,
  ]) {
    final next = laneResetOver(
      lane,
      frames,
      (next, frame) =>
          laneResetAt(next, frame, value, space: space, keyed: keyed),
      keyedFramesOnly: keyedFramesOnly,
    );
    return next == lane ? null : next;
  }

  final anchor = reset(
    track.anchorPoint,
    defaultAnchorPoint,
    pathKeySpace,
    pathLaneKeyed,
  );
  final position = reset(
    track.position,
    identity.center,
    pathKeySpace,
    pathLaneKeyed,
  );
  PropertyTrack<double>? resetHalf(
    PropertyTrack<double>? half,
    double value,
  ) => half == null ? null : reset(half, value, doubleKeySpace);
  final x = resetHalf(track.halves?.x, identity.center.x);
  final y = resetHalf(track.halves?.y, identity.center.y);
  final scale = reset(track.scale, identity.scale, pointKeySpace);
  final rotation = reset(
    track.rotation,
    identity.rotationDegrees,
    doubleKeySpace,
  );
  final opacity = reset(track.opacity, 1.0, doubleKeySpace);
  if (anchor == null &&
      position == null &&
      x == null &&
      y == null &&
      scale == null &&
      rotation == null &&
      opacity == null) {
    return null;
  }
  return track.copyWith(
    anchorPoint: anchor ?? track.anchorPoint,
    position: position ?? track.position,
    positionX: x,
    positionY: y,
    scale: scale ?? track.scale,
    rotation: rotation ?? track.rotation,
    opacity: opacity ?? track.opacity,
  );
}

/// The transform family's lane table: where each lane id lives on the
/// track. The single-lane range move is [LaneKeysShift.keysMoved] on
/// this table; null for an id that is not a transform lane.
PropertyLaneLens<TransformTrack, Object?>? transformLaneLens(String laneId) =>
    switch (laneId) {
      'anchor-point' => PropertyLaneLens<TransformTrack, CanvasPoint>(
        get: (track) => track.anchorPoint,
        set: (track, lane) => track.copyWith(anchorPoint: lane),
      ),
      'position' => PropertyLaneLens<TransformTrack, CanvasPoint>(
        get: (track) => track.position,
        // A position told apart has no lane whole to write.
        set: (track, lane) => track.halves == null
            ? track.copyWith(position: lane)
            : track,
      ),
      'position-x' => _positionXLens,
      'position-y' => _positionYLens,
      'scale' => PropertyLaneLens<TransformTrack, CanvasPoint>(
        get: (track) => track.scale,
        set: (track, lane) => track.copyWith(scale: lane),
      ),
      'rotation' => PropertyLaneLens<TransformTrack, double>(
        get: (track) => track.rotation,
        set: (track, lane) => track.copyWith(rotation: lane),
        numbers: numbersAsHeld,
      ),
      'opacity' => PropertyLaneLens<TransformTrack, double>(
        get: (track) => track.opacity,
        set: (track, lane) => track.copyWith(opacity: lane),
        numbers: opacityLaneNumbers,
      ),
      _ => null,
    };

/// The halves of a position told apart — no lane of a track whose position
/// is whole ([transformTrackHasLane]), where they read no key and write
/// none.
final _positionXLens = PropertyLaneLens<TransformTrack, double>(
  get: (track) => track.halves?.x ?? PropertyTrack.empty(),
  set: (track, lane) =>
      track.halves == null ? track : track.copyWith(positionX: lane),
  numbers: numbersAsHeld,
);
final _positionYLens = PropertyLaneLens<TransformTrack, double>(
  get: (track) => track.halves?.y ?? PropertyTrack.empty(),
  set: (track, lane) =>
      track.halves == null ? track : track.copyWith(positionY: lane),
  numbers: numbersAsHeld,
);

/// How the Opacity lane reads its numbers: held 0–1, shown ·100 % (AE's
/// display units), a number given it clamped to 0–100 % — the one reading
/// its value column, its graph, its value editor and a key pasted from
/// another lane go by.
const LaneNumbers opacityLaneNumbers = (
  shown: _percentOf,
  held: _fractionOf,
);

double _percentOf(double opacity) => opacity * 100;

double _fractionOf(double percent) =>
    (percent / 100).clamp(0.0, 1.0).toDouble();

/// Shifts every ranged key of EVERY [laneIds] lane by [frameDelta] —
/// the MULTI-LANE range move (R26 #3): rigid group, one delta,
/// all-or-nothing ACROSS lanes. A span lane with no key in the range
/// simply rides along; a lane whose landing is blocked (below 0 or onto
/// an unshifted key) vetoes the WHOLE move. Null when blocked or when no
/// lane moves a key.
TransformTrack? transformTrackWithLaneSpanKeysShifted(
  TransformTrack track, {
  required List<String> laneIds,
  required int rangeStartIndex,
  required int rangeEndIndexExclusive,
  required int frameDelta,
}) => laneSpanKeysShifted(
  track,
  laneIds: laneIds,
  lensOf: transformLaneLens,
  rangeStartIndex: rangeStartIndex,
  rangeEndIndexExclusive: rangeEndIndexExclusive,
  frameDelta: frameDelta,
);

/// The lane's keyed frames — the keyframe navigator's ◀/▶ jump targets.
Set<int> transformLaneKeyFrames(TransformTrack track, String laneId) =>
    transformLaneLens(laneId)?.keyFrames(track) ?? const {};
