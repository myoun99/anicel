import 'dart:collection';

import 'camera_pose.dart';
import 'canvas_point.dart';
import 'key_path_walk.dart';
import 'property_track.dart';
import 'transform_pose.dart';

export 'transform_pose.dart';

/// The AE-unified transform property set, in After Effects order. Display
/// conventions live at the UI/clipboard layer (Scale shown as zoom·100 %,
/// Rotation shown with AE's clockwise-positive sign, Opacity as ·100 %).
enum TransformPropertyId { anchorPoint, position, scale, rotation, opacity }

/// The two lanes of a [TransformTrack] whose keys walk a path ([walksAPath]).
typedef _PathLanes = ({
  PropertyTrack<CanvasPoint> anchorPoint,
  PropertyTrack<CanvasPoint> position,
});

/// A keyframed transform in the After Effects model: every property is its
/// own independently keyed [PropertyTrack] (Position can carry three keys
/// while Scale carries none), each key easing its two sides ([KeySide]).
///
/// The original pose-keyed API ([keyframes]/[keyframeAt]/[withKeyframe]/
/// [withoutKeyframe]) survives as a FACADE: a pose key means synchronized
/// keys on position+scale+rotation at that frame, and the keyframes view
/// yields resolved poses at the union of keyed frames. The camera keeps
/// speaking pose while the property lanes speak per-property.
///
/// 🗣️F-256-Q1 (유저 2026-10-06): 「가른다 — AE 처럼 Scale X · Y」. The
/// [scale] lane holds TWO numbers, one value, like Position and Anchor
/// Point — AE's Scale is one property with two components, so its keys,
/// its names and its clipboard line stay one. The camera writes its one
/// zoom to both (the same option's terms: 「카메라는 줌 하나 그대로」)
/// through its own wrapper (`CutCamera`), which is where a [CameraPose]
/// goes in and comes out; the track itself speaks [TransformPose].
///
/// An empty track means "no transform work" — consumers supply their own
/// default pose (the camera's canvas-centered pose, a layer's identity).
class TransformTrack {
  /// [keyframes] as keys on position, scale and rotation, running straight
  /// between them — poses set whole, every lane at once (`CutCamera.new`).
  /// ⛔Not a key laid by hand: that one is smooth from the start
  /// ([pathLaneKeyed], I-89-Q10 B), and a key smooth here would bend
  /// the way between the poses it was given. ↩️An import's baked camera was
  /// kept here; it keys each lane where its file does now
  /// (`cutCameraOfFramePoses`, I-89 ⑦).
  TransformTrack({Map<int, TransformPose>? keyframes})
    : anchorPoint = PropertyTrack.empty(),
      position = PropertyTrack(
        keys: _poseComponentKeys(keyframes, (pose) => pose.center),
      ),
      scale = PropertyTrack(
        keys: _poseComponentKeys(keyframes, (pose) => pose.scale),
      ),
      rotation = PropertyTrack(
        keys: _poseComponentKeys(keyframes, (pose) => pose.rotationDegrees),
      ),
      opacity = PropertyTrack.empty(),
      _written = null;

  /// The five lanes as given — but for the roving keys of the two whose
  /// keys walk a path ([walksAPath]), each on the frame its run passes it
  /// nearest ([PropertyTrack.withRovingKeysSlotted], I-89 ④): a roving
  /// key's frame is never anywhere else, whichever edit made the track.
  TransformTrack.properties({
    required PropertyTrack<CanvasPoint> anchorPoint,
    required PropertyTrack<CanvasPoint> position,
    required this.scale,
    required this.rotation,
    required this.opacity,
  }) : anchorPoint = anchorPoint.withRovingKeysSlotted(pathKeySpace),
       position = position.withRovingKeysSlotted(pathKeySpace),
       _written = (anchorPoint: anchorPoint, position: position);

  /// A track with no key on any lane — the ONE object.
  ///
  /// 🔬Card a-cut-holds-four-thousand-objects-on-the-dart-heap
  /// (2026-11-30): a row that is not moved holds this, and each made its
  /// own — 17,004 of them in a file of 400 cuts.
  factory TransformTrack.empty() => _empty;

  static final TransformTrack _empty = TransformTrack();

  final PropertyTrack<CanvasPoint> anchorPoint;
  final PropertyTrack<CanvasPoint> position;

  /// [anchorPoint] and [position] as the edit that made this track wrote
  /// them, before their roving keys were placed — what the name link reads
  /// that edit by ([transformNamedKeyChanges]). The link pairs a key with
  /// what it was by its frame, and a roving key the edit changed may stand
  /// on another frame once placed (I-89 ④): read off the placed lane, the
  /// change would be lost on the way to the keys its name links.
  PropertyTrack<CanvasPoint> get writtenAnchorPoint =>
      _written?.anchorPoint ?? anchorPoint;
  PropertyTrack<CanvasPoint> get writtenPosition =>
      _written?.position ?? position;
  final _PathLanes? _written;

  /// The scale along each axis as ONE value — x across, y down, 1 being the
  /// size the layer has (`TransformPose.scale`).
  final PropertyTrack<CanvasPoint> scale;
  final PropertyTrack<double> rotation;
  final PropertyTrack<double> opacity;

  TransformTrack copyWith({
    PropertyTrack<CanvasPoint>? anchorPoint,
    PropertyTrack<CanvasPoint>? position,
    PropertyTrack<CanvasPoint>? scale,
    PropertyTrack<double>? rotation,
    PropertyTrack<double>? opacity,
  }) {
    return TransformTrack.properties(
      // The two path lanes as written, so an edit of another lane after
      // theirs in the same verb leaves the link their own edit to read
      // ([writtenPosition]); placed again, each stands as it stood.
      anchorPoint: anchorPoint ?? writtenAnchorPoint,
      position: position ?? writtenPosition,
      scale: scale ?? this.scale,
      rotation: rotation ?? this.rotation,
      opacity: opacity ?? this.opacity,
    );
  }

  /// Every property, in AE's order — what a reading of the whole track walks
  /// (its keys, the group header's marks and names) rather than naming the
  /// five again.
  List<PropertyTrack<Object?>> get lanes => [
    anchorPoint,
    position,
    scale,
    rotation,
    opacity,
  ];

  bool get isEmpty => lanes.every((lane) => lane.isEmpty);
  bool get isNotEmpty => !isEmpty;

  /// The union of every property's keyed frames, first to last.
  Set<int> get keyedFrames => SplayTreeSet<int>()
    ..addAll([for (final lane in lanes) ...lane.keys.keys]);

  /// POSE FACADE: resolved poses at the union of keyed frames. While keys
  /// stay pose-synchronized (the camera panel writes whole poses) this is
  /// exactly the old pose-keyed view.
  SplayTreeMap<int, TransformPose> get keyframes {
    final result = SplayTreeMap<int, TransformPose>();
    for (final frame in keyedFrames) {
      result[frame] = resolveAt(frameIndex: frame, orElse: _defaultFacadePose);
    }
    return result;
  }

  /// POSE FACADE: the resolved pose at [frameIndex] when ANY property keys
  /// there, null otherwise.
  TransformPose? keyframeAt(int frameIndex) {
    final keyed =
        anchorPoint.keyAt(frameIndex) != null ||
        position.keyAt(frameIndex) != null ||
        scale.keyAt(frameIndex) != null ||
        rotation.keyAt(frameIndex) != null ||
        opacity.keyAt(frameIndex) != null;
    if (!keyed) {
      return null;
    }
    return resolveAt(frameIndex: frameIndex, orElse: _defaultFacadePose);
  }

  /// POSE FACADE: keys position+scale+rotation together at [frameIndex].
  TransformTrack withKeyframe(int frameIndex, TransformPose pose) {
    return copyWith(
      position: pathLaneKeyed(position, frameIndex, pose.center),
      scale: scale.withKey(frameIndex, pose.scale),
      rotation: rotation.withKey(frameIndex, pose.rotationDegrees),
    );
  }

  /// POSE FACADE: removes every property's key at [frameIndex].
  TransformTrack withoutKeyframe(int frameIndex) {
    return TransformTrack.properties(
      anchorPoint: anchorPoint.withoutKey(frameIndex),
      position: position.withoutKey(frameIndex),
      scale: scale.withoutKey(frameIndex),
      rotation: rotation.withoutKey(frameIndex),
      opacity: opacity.withoutKey(frameIndex),
    );
  }

  /// Resolves the pose at [frameIndex] property by property; [orElse]
  /// supplies the empty-track defaults (e.g. the camera's canvas-centered
  /// pose, a layer's identity).
  TransformPose resolveAt({
    required int frameIndex,
    required TransformPose Function() orElse,
  }) => resolveAtTime(time: frameIndex.toDouble(), orElse: orElse);

  /// [resolveAt] at a [time] between frames as well — a header graph's
  /// curve (I-89 ③, [PropertyTrack.resolveAtTime]).
  TransformPose resolveAtTime({
    required double time,
    required TransformPose Function() orElse,
  }) {
    TransformPose? defaultPose;
    TransformPose fallback() => defaultPose ??= orElse();

    final scales = scale.resolveAtTime(
      time: time,
      orElse: () => fallback().scale,
      space: pointKeySpace,
    );
    return TransformPose(
      center: position.resolveAtTime(
        time: time,
        orElse: () => fallback().center,
        space: pathKeySpace,
      ),
      scaleX: scales.x,
      scaleY: scales.y,
      rotationDegrees: rotation.resolveAtTime(
        time: time,
        orElse: () => fallback().rotationDegrees,
        space: doubleKeySpace,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    if (anchorPoint.isNotEmpty)
      'anchorPoint': anchorPoint.toJson((value) => value.toJson()),
    if (position.isNotEmpty)
      'position': position.toJson((value) => value.toJson()),
    if (scale.isNotEmpty) 'scale': scale.toJson((value) => value.toJson()),
    if (rotation.isNotEmpty) 'rotation': rotation.toJson((value) => value),
    if (opacity.isNotEmpty) 'opacity': opacity.toJson((value) => value),
  };

  factory TransformTrack.fromJson(Map<String, dynamic> json) {
    // ↩️A pose-keyed track ({'keyframes': [{index, pose}]}) migrated to
    // per-property keys here — the shape of files whose format is refused
    // by its number now (the save law, 유저 2026-10-06).
    return TransformTrack.properties(
      anchorPoint: PropertyTrack.fromJson(
        json['anchorPoint'] as List?,
        (value) => CanvasPoint.fromJson(value! as Map<String, dynamic>),
        roves: true,
      ),
      position: PropertyTrack.fromJson(
        json['position'] as List?,
        (value) => CanvasPoint.fromJson(value! as Map<String, dynamic>),
        roves: true,
      ),
      scale: PropertyTrack.fromJson(
        json['scale'] as List?,
        (value) => CanvasPoint.fromJson(value! as Map<String, dynamic>),
      ),
      rotation: PropertyTrack.fromJson(
        json['rotation'] as List?,
        (value) => (value! as num).toDouble(),
      ),
      opacity: PropertyTrack.fromJson(
        json['opacity'] as List?,
        (value) => (value! as num).toDouble(),
      ),
    );
  }

  /// The facade default when a pose view is requested while some property
  /// has no keys at all: identity-ish components (centered pose is a
  /// CONSUMER default — the facade only needs stable placeholders for the
  /// unkeyed components, and pose-synchronized writers never hit them).
  static TransformPose _defaultFacadePose() =>
      TransformPose(center: CanvasPoint(x: 0, y: 0));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransformTrack &&
          other.anchorPoint == anchorPoint &&
          other.position == position &&
          other.scale == scale &&
          other.rotation == rotation &&
          other.opacity == opacity;

  @override
  int get hashCode =>
      Object.hash(anchorPoint, position, scale, rotation, opacity);

  @override
  String toString() => 'TransformTrack(keyframes: $keyframes)';
}

/// The named keys one transform write moved, lane by lane — a transform's
/// half of the "same name, same value" link.
///
/// Lanes stay SEPARATE because the naming space is one property: Rotation's
/// "A" and Position's "A" are different names by construction, which is
/// what lets one name sit on a whole pose without the numbers colliding
/// (user 2026-07-30). It is also why this is five maps and not one.
class TransformNamedChanges {
  const TransformNamedChanges({
    this.anchorPoint = const {},
    this.position = const {},
    this.scale = const {},
    this.rotation = const {},
    this.opacity = const {},
  });

  final Map<String, NamedKeyValue<CanvasPoint>> anchorPoint;
  final Map<String, NamedKeyValue<CanvasPoint>> position;
  final Map<String, NamedKeyValue<CanvasPoint>> scale;
  final Map<String, NamedKeyValue<double>> rotation;
  final Map<String, NamedKeyValue<double>> opacity;

  bool get isEmpty =>
      anchorPoint.isEmpty &&
      position.isEmpty &&
      scale.isEmpty &&
      rotation.isEmpty &&
      opacity.isEmpty;
}

/// What [before] → [after] hands the link — [movedNamedKeys] per lane, so
/// a transform lane and an effect parameter cannot disagree about what
/// "moved" means.
TransformNamedChanges transformNamedKeyChanges(
  TransformTrack before,
  TransformTrack after,
) => TransformNamedChanges(
  anchorPoint: movedNamedKeys(before.anchorPoint, after.writtenAnchorPoint),
  position: movedNamedKeys(before.position, after.writtenPosition),
  scale: movedNamedKeys(before.scale, after.scale),
  rotation: movedNamedKeys(before.rotation, after.rotation),
  opacity: movedNamedKeys(before.opacity, after.opacity),
);

/// [track] with every name in [changes] set to its value and type — the
/// other half of the link, applied to the written row AND to its 겸용
/// siblings.
TransformTrack transformTrackWithNamedKeys(
  TransformTrack track,
  TransformNamedChanges changes,
) {
  if (changes.isEmpty) {
    return track;
  }
  return TransformTrack.properties(
    anchorPoint: track.anchorPoint.withNamedKeys(changes.anchorPoint),
    position: track.position.withNamedKeys(changes.position),
    scale: track.scale.withNamedKeys(changes.scale),
    rotation: track.rotation.withNamedKeys(changes.rotation),
    opacity: track.opacity.withNamedKeys(changes.opacity),
  );
}

/// The property a BARE transform lane id addresses ('anchor-point',
/// 'position', 'scale', 'rotation', 'opacity'); null when [laneId] is
/// something else — an `fx:` parameter lane, a group header.
///
/// The lane ids are the UI's display spelling and the enum is the model's,
/// so the translation lives here rather than being re-guessed at each verb
/// that has to cross between them.
TransformPropertyId? transformPropertyOfLaneId(String laneId) =>
    switch (laneId) {
      'anchor-point' => TransformPropertyId.anchorPoint,
      'position' => TransformPropertyId.position,
      'scale' => TransformPropertyId.scale,
      'rotation' => TransformPropertyId.rotation,
      'opacity' => TransformPropertyId.opacity,
      _ => null,
    };

/// Whether [property]'s keys walk a path in space ([KeyPath], I-89 ④) —
/// AE's spatial properties, Position and Anchor Point
/// (anchor-walks-a-path, 유저 2026-10-13: 「구조는 최대한 AE랑 통일하려고」):
/// they resolve through [pathKeySpace], and no other lane's key is offered
/// a path. ↩️Position's alone: an anchor ran straight from key to key,
/// roved nowhere, and was keyed a corner.
bool walksAPath(TransformPropertyId property) =>
    property == TransformPropertyId.anchorPoint ||
    property == TransformPropertyId.position;

/// Whether the keys of the BARE transform lane [laneId]
/// ([transformPropertyOfLaneId]) walk a path ([walksAPath]); false for
/// any other lane.
bool laneWalksAPath(String laneId) =>
    switch (transformPropertyOfLaneId(laneId)) {
      final property? => walksAPath(property),
      null => false,
    };

/// [lane] — one whose keys walk a path ([walksAPath]) — with [value] keyed
/// at [frameIndex]: the one write of such a key. A key new there is smooth
/// through its neighbours ([KeyPath.auto]), as After Effects lays a new
/// key on a motion path (I-89-Q10 B, 유저 2026-10-12: 「AE 처럼 처음부터
/// 곡선」) — a move of two keys still runs straight, one of three or more
/// bends. A key already there keeps the path it was given. ↩️A new key was
/// a corner, the key window making it a curve (④-Q4 A).
PropertyTrack<CanvasPoint> pathLaneKeyed(
  PropertyTrack<CanvasPoint> lane,
  int frameIndex,
  CanvasPoint value,
) => lane.withKey(
  frameIndex,
  value,
  path: lane.keyAt(frameIndex) == null ? KeyPath.auto : null,
);

/// [property]'s lane of [track], read without knowing its value type — so
/// a key's NAME and its TYPE (the key window's two halves) and whether it
/// may rove come off the same read.
PropertyTrack<Object?> transformLaneOf(
  TransformTrack track,
  TransformPropertyId property,
) => switch (property) {
  TransformPropertyId.anchorPoint => track.anchorPoint,
  TransformPropertyId.position => track.position,
  TransformPropertyId.scale => track.scale,
  TransformPropertyId.rotation => track.rotation,
  TransformPropertyId.opacity => track.opacity,
};

/// [property]'s lane of [track] as the points its keys walk — Anchor
/// Point's or Position's, the lanes whose keys walk a path ([walksAPath]);
/// null for any other. What a path is drawn and bent from.
PropertyTrack<CanvasPoint>? transformPathLaneOf(
  TransformTrack track,
  TransformPropertyId property,
) => switch (property) {
  TransformPropertyId.anchorPoint => track.anchorPoint,
  TransformPropertyId.position => track.position,
  TransformPropertyId.scale ||
  TransformPropertyId.rotation ||
  TransformPropertyId.opacity => null,
};

/// Whether [property]'s key at [frameIndex] may give its time up (I-89 ④):
/// a key between the first and the last ([PropertyTrack.keyCanRove]) of a
/// lane whose keys walk a path ([walksAPath]).
bool transformLaneKeyCanRove(
  TransformTrack track,
  TransformPropertyId property,
  int frameIndex,
) =>
    walksAPath(property) &&
    transformLaneOf(track, property).keyCanRove(frameIndex);

/// Whether [name] is already used by [property]'s lane in [track] — the
/// read a rename does before it commits.
/// [excludeFrames] drops the keys a RANGE rename is about to name — they
/// are the ones joining, so they must not answer for the name.
bool transformLaneUsesName(
  TransformTrack track,
  TransformPropertyId property,
  String name, {
  Set<int> excludeFrames = const {},
}) {
  final lane = transformLaneOf(track, property);
  return lane.keyForName(name, excludeFrames: excludeFrames) != null;
}

/// Samples an AE Opacity track as a 0..1 multiplier; 1 while the track is
/// empty. Deliberately track-level and layer-agnostic — a layer's animated
/// opacity multiplies its static opacity, and the storyboard V-track fades
/// ride the same function.
double resolveOpacityTrackAt(PropertyTrack<double> track, int frameIndex) =>
    resolveOpacityTrackAtTime(track, frameIndex.toDouble());

/// [resolveOpacityTrackAt] at a [time] between frames as well (I-89 ③).
double resolveOpacityTrackAtTime(PropertyTrack<double> track, double time) {
  if (track.isEmpty) {
    return 1;
  }
  return track
      .resolveAtTime(time: time, orElse: () => 1, space: doubleKeySpace)
      .clamp(0.0, 1.0)
      .toDouble();
}

/// Samples an anchor-point track — or any lane whose keys walk a path, an
/// effect's point's (`effectPointAt`); null while the track is empty (the
/// consumer supplies its default — the canvas center for layer poses).
CanvasPoint? resolveAnchorTrackAt(
  PropertyTrack<CanvasPoint> track,
  int frameIndex,
) => resolveAnchorTrackAtTime(track, frameIndex.toDouble());

/// [resolveAnchorTrackAt] at a [time] between frames as well (I-89 ③).
CanvasPoint? resolveAnchorTrackAtTime(
  PropertyTrack<CanvasPoint> track,
  double time,
) {
  if (track.isEmpty) {
    return null;
  }
  return track.resolveAtTime(
    time: time,
    orElse: () => CanvasPoint(x: 0, y: 0),
    space: pathKeySpace,
  );
}

double lerpDouble(double a, double b, double t) => a + (b - a) * t;

/// [lerpDouble] undone: where [value] falls from [a] (0) to [b] (1).
double inverseLerpDouble(double a, double b, double value) =>
    a == b ? 0 : (value - a) / (b - a);

/// A number's [KeyValueSpace].
const KeyValueSpace<double> doubleKeySpace = KeyValueSpace(
  lerp: lerpDouble,
  inverseLerp: inverseLerpDouble,
);

/// A point's [KeyValueSpace] — Scale's two numbers. ↩️Anchor Point's too,
/// until its keys walked a path ([pathKeySpace]).
const KeyValueSpace<CanvasPoint> pointKeySpace = KeyValueSpace(
  lerp: CanvasPoint.lerp,
  inverseLerp: CanvasPoint.inverseLerp,
);

/// The [KeyValueSpace] of a lane whose keys walk a path ([walksAPath]) —
/// Position's and Anchor Point's: a point's, its segments walking the path
/// in space their keys bend ([keyPathBetween], I-89 ④).
const KeyValueSpace<CanvasPoint> pathKeySpace = KeyValueSpace(
  lerp: CanvasPoint.lerp,
  inverseLerp: CanvasPoint.inverseLerp,
  walk: keyPathBetween,
);

/// An ARGB colour's [KeyValueSpace], channel by channel like [lerpArgb].
const KeyValueSpace<int> argbKeySpace = KeyValueSpace(
  lerp: lerpArgb,
  inverseLerp: _inverseLerpArgb,
);

/// A boolean's [KeyValueSpace]: it never tweens ([lerpHold]), so no
/// value falls between two keys.
const KeyValueSpace<bool> boolHoldKeySpace = KeyValueSpace(
  lerp: lerpHold,
  inverseLerp: _nothingBetween,
);

/// A menu's [KeyValueSpace]: the number of the word it holds, which never
/// tweens either ([lerpHold]) — 🗣️I-132-Q6 (유저 2026-10-27): 「값이 메뉴,
/// 키프레임은 계단」. In the space, not in the keys' sides, so keys pasted
/// in from a number lane step all the same. An effect's flag, 1 or 0, walks
/// in it too (`EffectParameterUnit.flag`).
const KeyValueSpace<double> menuKeySpace = KeyValueSpace(
  lerp: lerpHold,
  inverseLerp: _nothingBetween,
);

/// ARGB interpolation, channel by channel (R5 #7 — the first colour lanes).
///
/// Straight sRGB, not linear light: these are UI inks picked off a swatch
/// roster, and someone who keys white → red expects the midpoint they see
/// in the picker. Gamma-correct blending is the compositor's business, not
/// the value track's.
int lerpArgb(int a, int b, double t) {
  int channel(int shift) {
    final from = (a >> shift) & 0xFF;
    final to = (b >> shift) & 0xFF;
    return (from + (to - from) * t).round().clamp(0, 255);
  }

  return (channel(24) << 24) |
      (channel(16) << 16) |
      (channel(8) << 8) |
      channel(0);
}

/// A value that never tweens: half a shown line is not a state (R5 #7),
/// and half of a menu's two words is neither (I-132-Q6).
///
/// Written as a lerp rather than special-cased at each call so a flag or a
/// menu lane rides the ordinary [PropertyTrack.resolveAt] path — the value
/// HOLDS until the next key, which is what AE's checkbox and pop-up
/// properties do.
T lerpHold<T>(T a, T b, double t) => a;

/// [lerpArgb] undone: [value]'s channels projected onto the line from [a]
/// to [b].
double _inverseLerpArgb(int a, int b, int value) {
  var along = 0.0;
  var length = 0.0;
  for (final shift in const [24, 16, 8, 0]) {
    final from = (a >> shift) & 0xFF;
    final step = ((b >> shift) & 0xFF) - from;
    along += (((value >> shift) & 0xFF) - from) * step;
    length += step * step;
  }
  return length == 0 ? 0 : along / length;
}

double _nothingBetween<T>(T a, T b, T value) => 0;

Map<int, PropertyKey<T>> _poseComponentKeys<T>(
  Map<int, TransformPose>? keyframes,
  T Function(TransformPose pose) component,
) {
  if (keyframes == null) {
    return const {};
  }
  return {
    for (final entry in keyframes.entries)
      entry.key: PropertyKey(component(entry.value)),
  };
}
