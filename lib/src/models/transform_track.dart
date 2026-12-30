import 'dart:collection';

import 'camera_pose.dart';
import 'canvas_point.dart';
import 'key_value_spaces.dart';
import 'position_halves.dart';
import 'property_track.dart';
import 'transform_pose.dart';

export 'key_value_spaces.dart';
export 'position_halves.dart';
export 'transform_pose.dart';

/// The AE-unified transform property set, in After Effects order. Display
/// conventions live at the UI/clipboard layer (Scale shown as zoom·100 %,
/// Rotation shown with AE's clockwise-positive sign, Opacity as ·100 %).
///
/// Position is one property or two: [positionX] and [positionY] stand in its
/// place while it is told apart ([TransformTrack.halves]).
enum TransformPropertyId {
  anchorPoint,
  position,
  positionX,
  positionY,
  scale,
  rotation,
  opacity,
}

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
/// scale to both (the same option's terms: 「카메라는 줌 하나 그대로」)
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
      halves = null,
      _written = null;

  /// The five lanes as given — but for the roving keys of the two whose
  /// keys walk a path ([walksAPath]), each on the frame its run passes it
  /// nearest ([PropertyTrack.withRovingKeysSlotted], I-89 ④): a roving
  /// key's frame is never anywhere else, whichever edit made the track.
  ///
  /// ⛔[halves] is asked of every caller, null and all: a lane left out of a
  /// track built anew is a lane lost, and nothing says so.
  TransformTrack.properties({
    required PropertyTrack<CanvasPoint> anchorPoint,
    required PropertyTrack<CanvasPoint> position,
    required this.halves,
    required this.scale,
    required this.rotation,
    required this.opacity,
  }) : assert(
         halves == null || position.isEmpty,
         'A position is keyed whole or told apart, never both.',
       ),
       anchorPoint = anchorPoint.withRovingKeysSlotted(pathKeySpace),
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

  /// The position as one value — with no key while it is told apart
  /// ([halves]), as After Effects' is.
  ///
  /// ⛔Where the row STANDS is not read here: [resolveAtTime] reads whichever
  /// of the two it is, [withPositionKeyed] writes it.
  final PropertyTrack<CanvasPoint> position;

  /// The position told apart into its X and its Y, or null while it is one
  /// value ([position]). Told apart it stays so with no key on either.
  final PositionHalves? halves;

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
    PropertyTrack<double>? positionX,
    PropertyTrack<double>? positionY,
    PropertyTrack<CanvasPoint>? scale,
    PropertyTrack<double>? rotation,
    PropertyTrack<double>? opacity,
  }) {
    final halves = this.halves;
    assert(
      halves != null || (positionX == null && positionY == null),
      'A position keyed whole has no X and no Y to write.',
    );
    return TransformTrack.properties(
      // The two path lanes as written, so an edit of another lane after
      // theirs in the same verb leaves the link their own edit to read
      // ([writtenPosition]); placed again, each stands as it stood.
      anchorPoint: anchorPoint ?? writtenAnchorPoint,
      position: position ?? writtenPosition,
      halves: halves == null
          ? null
          : (x: positionX ?? halves.x, y: positionY ?? halves.y),
      scale: scale ?? this.scale,
      rotation: rotation ?? this.rotation,
      opacity: opacity ?? this.opacity,
    );
  }

  /// Every property, in AE's order — what a reading of the whole track walks
  /// (its keys, the group header's marks and names) rather than naming them
  /// again: five, or six with the position told apart.
  List<PropertyTrack<Object?>> get lanes => [
    anchorPoint,
    ...positionLanes,
    scale,
    rotation,
    opacity,
  ];

  /// The position's lanes: one, or its two halves.
  List<PropertyTrack<Object?>> get positionLanes => switch (halves) {
    (:final x, :final y) => [x, y],
    null => [position],
  };

  /// Whether nothing moves it or puts it anywhere: no key, and no
  /// expression.
  bool get isEmpty => !lanes.any((lane) => lane.goesInTime);
  bool get isNotEmpty => !isEmpty;

  /// Whether nothing was ever done to it: empty, and its position not told
  /// apart — what a file leaves out.
  bool get isUntouched => isEmpty && halves == null;

  /// Whether a key or an expression moves, sizes or turns what it carries —
  /// the lanes that
  /// make a pose; an animated Opacity alone makes none.
  bool get poses =>
      anchorPoint.goesInTime ||
      positionLanes.any((lane) => lane.goesInTime) ||
      scale.goesInTime ||
      rotation.goesInTime;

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
    if (lanes.every((lane) => lane.keyAt(frameIndex) == null)) {
      return null;
    }
    return resolveAt(frameIndex: frameIndex, orElse: _defaultFacadePose);
  }

  /// The row standing at [center] at [frameIndex]: a key of its position
  /// there, or of its X and of its Y where they are told apart — a hand
  /// that puts the picture down says both. The one write of where it stands.
  TransformTrack withPositionKeyed(int frameIndex, CanvasPoint center) =>
      switch (halves) {
        (:final x, :final y) => copyWith(
          positionX: x.withKey(frameIndex, x.heldToShow(frameIndex, center.x)),
          positionY: y.withKey(frameIndex, y.heldToShow(frameIndex, center.y)),
        ),
        null => copyWith(
          position: pathLaneShown(position, frameIndex, center),
        ),
      };

  /// This track with its position whole, keyed as [position] — whichever of
  /// the two it was.
  TransformTrack withPositionWhole(PropertyTrack<CanvasPoint> position) =>
      _standingBy(position, null);

  /// This track with its position told apart into [halves] — whichever of
  /// the two it was.
  TransformTrack withPositionHalves(PositionHalves halves) =>
      _standingBy(PropertyTrack.empty(), halves);

  TransformTrack _standingBy(
    PropertyTrack<CanvasPoint> position,
    PositionHalves? halves,
  ) => TransformTrack.properties(
    anchorPoint: writtenAnchorPoint,
    position: position,
    halves: halves,
    scale: scale,
    rotation: rotation,
    opacity: opacity,
  );

  /// POSE FACADE: keys position+scale+rotation together at [frameIndex].
  TransformTrack withKeyframe(int frameIndex, TransformPose pose) {
    return withPositionKeyed(frameIndex, pose.center).copyWith(
      scale: scale.withKey(
        frameIndex,
        scale.heldToShow(frameIndex, pose.scale),
      ),
      rotation: rotation.withKey(
        frameIndex,
        rotation.heldToShow(frameIndex, pose.rotationDegrees),
      ),
    );
  }

  /// POSE FACADE: removes every property's key at [frameIndex].
  TransformTrack withoutKeyframe(int frameIndex) {
    return TransformTrack.properties(
      anchorPoint: anchorPoint.withoutKey(frameIndex),
      position: position.withoutKey(frameIndex),
      halves: switch (halves) {
        (:final x, :final y) => (
          x: x.withoutKey(frameIndex),
          y: y.withoutKey(frameIndex),
        ),
        null => null,
      },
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
      center: _centerAt(time, () => fallback().center),
      scaleX: scales.x,
      scaleY: scales.y,
      rotationDegrees: rotation.resolveAtTime(
        time: time,
        orElse: () => fallback().rotationDegrees,
        space: doubleKeySpace,
      ),
    );
  }

  /// Where it stands at [time] — its position, or its X and its Y — [rest]
  /// while it has no key.
  CanvasPoint _centerAt(double time, CanvasPoint Function() rest) =>
      switch (halves) {
        final halves? => positionHalvesAt(halves, time, rest),
        null => position.resolveAtTime(
          time: time,
          orElse: rest,
          space: pathKeySpace,
        ),
      };

  /// [rest]: where it stands with no key, for the `position` of one told
  /// apart ([_positionAsWasSaid]).
  Map<String, dynamic> toJson({CanvasPoint? rest}) {
    final whole = _positionAsWasSaid(rest);
    return {
      if (anchorPoint.isNotEmpty)
        'anchorPoint': anchorPoint.toJson((value) => value.toJson()),
      if (whole.isNotEmpty)
        'position': whole.toJson((value) => value.toJson()),
      // Both, keyed or not: that they are there is what says it is told
      // apart.
      if (halves case (:final x, :final y)) ...{
        'positionX': x.toJson((value) => value),
        'positionY': y.toJson((value) => value),
      },
      if (scale.isNotEmpty) 'scale': scale.toJson((value) => value.toJson()),
      if (rotation.isNotEmpty) 'rotation': rotation.toJson((value) => value),
      if (opacity.isNotEmpty) 'opacity': opacity.toJson((value) => value),
      if (_expressionsToJson() case final said when said.isNotEmpty)
        'expressions': said,
    };
  }

  Map<String, dynamic> _expressionsToJson() => expressionsToJson({
    'anchorPoint': anchorPoint,
    'position': position,
    'positionX': halves?.x,
    'positionY': halves?.y,
    'scale': scale,
    'rotation': rotation,
    'opacity': opacity,
  });

  /// The position as a file has always said it: its own keys; and told
  /// apart, the two halves' put together ([positionKeysPutTogether]) for a
  /// build from before the two (format 42 and older), which passes the
  /// halves over and would stand the picture in the middle of its canvas.
  /// This build reads the halves and not this ([TransformTrack.fromJson]).
  ///
  /// A half with no key stands at [rest]'s; where the writer cannot say it
  /// — a track's own rows are posed in a frame they do not know — nothing
  /// is said rather than a place made up.
  PropertyTrack<CanvasPoint> _positionAsWasSaid(CanvasPoint? rest) {
    final halves = this.halves;
    if (halves == null) {
      return position;
    }
    final (:x, :y) = halves;
    if (rest == null && (x.isEmpty || y.isEmpty)) {
      return PropertyTrack.empty();
    }
    return PropertyTrack(
      keys: positionKeysPutTogether(
        halves,
        rest: rest ?? CanvasPoint(x: 0, y: 0),
      ),
    );
  }

  factory TransformTrack.fromJson(Map<String, dynamic> json) {
    // ↩️A pose-keyed track ({'keyframes': [{index, pose}]}) migrated to
    // per-property keys here — the shape of files whose format is refused
    // by its number now (the save law, 유저 2026-10-06).
    final expressions = json['expressions'] as Map<String, dynamic>?;
    PropertyTrack<double> numbers(String lane) => PropertyTrack.fromJson(
      json[lane] as List?,
      (value) => (value! as num).toDouble(),
      expression: expressions?[lane],
    );
    PropertyTrack<CanvasPoint> points(String lane, {bool roves = false}) =>
        PropertyTrack.fromJson(
          json[lane] as List?,
          (value) => CanvasPoint.fromJson(value! as Map<String, dynamic>),
          roves: roves,
          expression: expressions?[lane],
        );
    final apart =
        json.containsKey('positionX') || json.containsKey('positionY');
    return TransformTrack.properties(
      anchorPoint: points('anchorPoint', roves: true),
      position: apart
          ? PropertyTrack.empty()
          : points('position', roves: true),
      halves: apart
          ? (x: numbers('positionX'), y: numbers('positionY'))
          : null,
      scale: points('scale'),
      rotation: numbers('rotation'),
      opacity: numbers('opacity'),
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
          other.halves == halves &&
          other.scale == scale &&
          other.rotation == rotation &&
          other.opacity == opacity;

  @override
  int get hashCode =>
      Object.hash(anchorPoint, position, halves, scale, rotation, opacity);

  @override
  String toString() => 'TransformTrack(keyframes: $keyframes)';
}

/// The named keys one transform write moved, lane by lane — a transform's
/// half of the "same name, same value" link.
///
/// Lanes stay SEPARATE because the naming space is one property: Rotation's
/// "A" and Position's "A" are different names by construction, which is
/// what lets one name sit on a whole pose without the numbers colliding
/// (user 2026-07-30). It is also why this is a map a lane and not one.
class TransformNamedChanges {
  const TransformNamedChanges({
    this.anchorPoint = const {},
    this.position = const {},
    this.positionX = const {},
    this.positionY = const {},
    this.scale = const {},
    this.rotation = const {},
    this.opacity = const {},
  });

  final Map<String, NamedKeyValue<CanvasPoint>> anchorPoint;
  final Map<String, NamedKeyValue<CanvasPoint>> position;
  final Map<String, NamedKeyValue<double>> positionX;
  final Map<String, NamedKeyValue<double>> positionY;
  final Map<String, NamedKeyValue<CanvasPoint>> scale;
  final Map<String, NamedKeyValue<double>> rotation;
  final Map<String, NamedKeyValue<double>> opacity;

  bool get isEmpty =>
      anchorPoint.isEmpty &&
      position.isEmpty &&
      positionX.isEmpty &&
      positionY.isEmpty &&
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
  positionX: _movedHalf(before, after, (halves) => halves.x),
  positionY: _movedHalf(before, after, (halves) => halves.y),
  scale: movedNamedKeys(before.scale, after.scale),
  rotation: movedNamedKeys(before.rotation, after.rotation),
  opacity: movedNamedKeys(before.opacity, after.opacity),
);

/// What [before] → [after] moved of one half of a position told apart in
/// both — telling it apart, and putting it together again, move no name.
Map<String, NamedKeyValue<double>> _movedHalf(
  TransformTrack before,
  TransformTrack after,
  PropertyTrack<double> Function(PositionHalves halves) half,
) => switch ((before.halves, after.halves)) {
  (final was?, final now?) => movedNamedKeys(half(was), half(now)),
  _ => const {},
};

/// Every name [track] uses, with what it holds, lane by lane — what a row
/// that joins its naming space takes ([transformTrackWithNamedKeys]).
TransformNamedChanges transformNamesHeld(TransformTrack track) =>
    TransformNamedChanges(
      anchorPoint: track.anchorPoint.heldByName,
      position: track.position.heldByName,
      positionX: track.halves?.x.heldByName ?? const {},
      positionY: track.halves?.y.heldByName ?? const {},
      scale: track.scale.heldByName,
      rotation: track.rotation.heldByName,
      opacity: track.opacity.heldByName,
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
    halves: switch (track.halves) {
      (:final x, :final y) => (
        x: x.withNamedKeys(changes.positionX),
        y: y.withNamedKeys(changes.positionY),
      ),
      null => null,
    },
    scale: track.scale.withNamedKeys(changes.scale),
    rotation: track.rotation.withNamedKeys(changes.rotation),
    opacity: track.opacity.withNamedKeys(changes.opacity),
  );
}

/// The property a BARE transform lane id addresses ('anchor-point',
/// 'position', 'position-x', 'position-y', 'scale', 'rotation',
/// 'opacity'); null when [laneId] is something else — an `fx:` parameter
/// lane, a group header.
///
/// The lane ids are the UI's display spelling and the enum is the model's,
/// so the translation lives here rather than being re-guessed at each verb
/// that has to cross between them.
TransformPropertyId? transformPropertyOfLaneId(String laneId) =>
    switch (laneId) {
      'anchor-point' => TransformPropertyId.anchorPoint,
      'position' => TransformPropertyId.position,
      'position-x' => TransformPropertyId.positionX,
      'position-y' => TransformPropertyId.positionY,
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

/// [pathLaneKeyed] so that the row shows [value]
/// ([PropertyTrack.heldToShow]).
PropertyTrack<CanvasPoint> pathLaneShown(
  PropertyTrack<CanvasPoint> lane,
  int frameIndex,
  CanvasPoint value,
) => pathLaneKeyed(lane, frameIndex, lane.heldToShow(frameIndex, value));

/// Whether [track] has the lane [property] names: its position is one lane
/// or two ([TransformTrack.halves]), and every other property is always its
/// one.
bool transformTrackHasLane(
  TransformTrack track,
  TransformPropertyId property,
) => switch (property) {
  TransformPropertyId.position => track.halves == null,
  TransformPropertyId.positionX ||
  TransformPropertyId.positionY => track.halves != null,
  _ => true,
};

/// [property]'s lane of [track], read without knowing its value type — so
/// a key's NAME and its TYPE (the key window's two halves) and whether it
/// may rove come off the same read. A half of a position that is not told
/// apart has no key.
PropertyTrack<Object?> transformLaneOf(
  TransformTrack track,
  TransformPropertyId property,
) => switch (property) {
  TransformPropertyId.anchorPoint => track.anchorPoint,
  TransformPropertyId.position => track.position,
  TransformPropertyId.positionX => track.halves?.x ?? PropertyTrack.empty(),
  TransformPropertyId.positionY => track.halves?.y ?? PropertyTrack.empty(),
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
  TransformPropertyId.positionX ||
  TransformPropertyId.positionY ||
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
  if (!track.goesInTime) {
    return 1;
  }
  return track
      .resolveAtTime(time: time, orElse: () => 1, space: doubleKeySpace)
      .clamp(0.0, 1.0)
      .toDouble();
}

/// Samples an anchor-point track — or any lane whose keys walk a path, an
/// effect's point's (`effectPointAt`); null while it rests (the consumer
/// supplies its default — the canvas center for layer poses). By an
/// expression it does not, once what holds the row has said where that is
/// ([ExpressionFooting.rest]).
CanvasPoint? resolveAnchorTrackAt(
  PropertyTrack<CanvasPoint> track,
  int frameIndex,
) => resolveAnchorTrackAtTime(track, frameIndex.toDouble());

/// [resolveAnchorTrackAt] at a [time] between frames as well (I-89 ③).
CanvasPoint? resolveAnchorTrackAtTime(
  PropertyTrack<CanvasPoint> track,
  double time,
) {
  final middle = track.expression?.footing?.rest;
  if (track.isEmpty && middle == null) {
    return null;
  }
  return track.resolveAtTime(
    time: time,
    orElse: () => middle! as CanvasPoint,
    space: pathKeySpace,
  );
}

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
