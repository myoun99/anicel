import 'canvas_point.dart';
import 'property_track.dart';
import 'property_track_cut.dart' show rowsSaidByKeys;
import 'rows_of_numbers.dart';
import 'transform_track.dart';

/// What the name `name` holds on the lane of `property` in the other rows
/// it links — null where the name is free there.
typedef NameHeldElsewhere =
    NamedKeyValue<Object?>? Function(TransformPropertyId property, String name);

/// [track] with its position TOLD APART into its X and its Y — After
/// Effects' Separate Dimensions, the one switch both ways
/// ([positionPutTogether]); [track] itself where it is already
/// (🗣️유저 2026-12-20: 「x랑 y 등, 여러개인걸 나누는것도 지금 없는건가?」 ·
/// 「ae가 기준이니까 추천대로」).
///
/// Either way every key keeps its frame: apart, each of a position's keys is
/// one of its X and one of its Y; together, every frame either half is keyed
/// on keys the two as they stood there.
///
/// ⚠️What the two cannot say is lost, as in After Effects: a path bent
/// through its keys is walked straight by an X and a Y of their own, and a
/// key's roving time is the frame it stood on. A straight way eased by its
/// keys' sides is the same move either way — a side's speed is told in its
/// own segment's average ([EaseSide]), and along a line the two halves share
/// it.
///
/// A key keeps its name on both halves, but where [heldElsewhere] says the
/// name stands for another value there: joined, the switch would move the
/// picture, here or on the other row.
TransformTrack positionToldApart(
  TransformTrack track, {
  required NameHeldElsewhere heldElsewhere,
}) {
  if (track.halves != null) {
    return track;
  }
  final (:x, :y) = positionKeysToldApart(track.position.keys);
  return track.withPositionHalves((
    x: _namesKept(
      x,
      TransformPropertyId.positionX,
      heldElsewhere,
    ).withExpression(track.position.expression),
    y: _namesKept(
      y,
      TransformPropertyId.positionY,
      heldElsewhere,
    ).withExpression(track.position.expression),
  ));
}

/// [track] with its position whole again — [track] itself where it is
/// already — a half with no key standing at [rest]'s.
///
/// Two halves by one expression are the whole by it; by two, which no whole
/// can be, they are keyed on each of [frames] first, as they stood there.
TransformTrack positionPutTogether(
  TransformTrack track, {
  required CanvasPoint rest,
  required int frames,
  required NameHeldElsewhere heldElsewhere,
}) {
  final halves = track.halves;
  if (halves == null) {
    return track;
  }
  final said = halves.x.expression;
  final asOne = said == null
      ? halves.y.expression == null
      : halves.y.expression?.saysAs(said) ?? false;
  final keyed = asOne
      ? (x: halves.x.withExpression(null), y: halves.y.withExpression(null))
      : transformWithRowsOfNumbers(
          track,
          rowsSaidByKeys(frames: frames),
          rest: TransformPose(center: rest),
        ).halves!;
  return track.withPositionWhole(
    _namesKept(
      positionKeysPutTogether(keyed, rest: rest),
      TransformPropertyId.position,
      heldElsewhere,
    ).withExpression(asOne ? said : null),
  );
}

/// [keys] as a lane of [property], each name kept that is free elsewhere or
/// holds there what the key holds here ([heldElsewhere]).
PropertyTrack<T> _namesKept<T>(
  Map<int, PropertyKey<T>> keys,
  TransformPropertyId property,
  NameHeldElsewhere heldElsewhere,
) => PropertyTrack(
  keys: keysNamedWhere(keys, (name, key) {
    final elsewhere = heldElsewhere(property, name);
    return elsewhere == null || elsewhere == key.held;
  }),
);
