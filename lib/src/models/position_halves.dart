import 'canvas_point.dart';
import 'key_value_spaces.dart';
import 'property_track.dart';

/// A Position TOLD APART into its X and its Y — After Effects' Separate
/// Dimensions: each a number of its own, keyed and eased by itself
/// (🗣️유저 2026-12-20: 「x랑 y 등, 여러개인걸 나누는것도 지금 없는건가?」 ·
/// 「ae가 기준이니까 추천대로」 → Position alone).
typedef PositionHalves = ({
  PropertyTrack<double> x,
  PropertyTrack<double> y,
});

/// Where [halves] stand at [time], each half [rest]'s own while it has no
/// key.
CanvasPoint positionHalvesAt(
  PositionHalves halves,
  double time,
  CanvasPoint Function() rest,
) => CanvasPoint(
  x: halves.x.resolveAtTime(
    time: time,
    orElse: () => rest().x,
    space: doubleKeySpace,
  ),
  y: halves.y.resolveAtTime(
    time: time,
    orElse: () => rest().y,
    space: doubleKeySpace,
  ),
);

/// [keys] of a position as the keys of its X and of its Y: each half its own
/// number, with the key's sides and its name.
({Map<int, PropertyKey<double>> x, Map<int, PropertyKey<double>> y})
positionKeysToldApart(Map<int, PropertyKey<CanvasPoint>> keys) {
  Map<int, PropertyKey<double>> half(double Function(CanvasPoint at) of) => {
    for (final MapEntry(key: frame, value: key) in keys.entries)
      frame: PropertyKey(
        of(key.value),
        incoming: key.incoming,
        outgoing: key.outgoing,
        name: key.name,
      ),
  };
  return (x: half((at) => at.x), y: half((at) => at.y));
}

/// [halves]' keys as a position's, one on every frame either half is keyed
/// on: where the two stood there ([positionHalvesAt]), a side as the halves
/// keyed there agree on it and straight where they do not, a name as they
/// agree on it and on one place.
Map<int, PropertyKey<CanvasPoint>> positionKeysPutTogether(
  PositionHalves halves, {
  required CanvasPoint rest,
}) {
  final (:x, :y) = halves;
  final frames = {...x.keys.keys, ...y.keys.keys}.toList()..sort();
  final together = {
    for (final frame in frames)
      frame: _putTogether(
        [?x.keyAt(frame), ?y.keyAt(frame)],
        positionHalvesAt(halves, frame.toDouble(), () => rest),
      ),
  };
  // One name, one value: a half keyed where the other passes by stands at
  // another place on each of the name's frames.
  final places = <String, Set<NamedKeyValue<CanvasPoint>>>{};
  for (final key in together.values) {
    if (key.name case final name?) {
      (places[name] ??= {}).add(key.held);
    }
  }
  return {
    for (final MapEntry(key: frame, value: key) in together.entries)
      frame: (places[key.name]?.length ?? 1) == 1
          ? key
          : key.copyWith(name: () => null),
  };
}

/// The key of a position at [place], out of the halves' keys there.
PropertyKey<CanvasPoint> _putTogether(
  List<PropertyKey<double>> halves,
  CanvasPoint place,
) {
  T agreed<T>(T Function(PropertyKey<double> key) of, T otherwise) {
    final first = of(halves.first);
    return halves.every((key) => of(key) == first) ? first : otherwise;
  }

  return PropertyKey(
    place,
    incoming: agreed((key) => key.incoming, KeySide.linear),
    outgoing: agreed<KeyExit>((key) => key.outgoing, KeySide.linear),
    name: agreed((key) => key.name, null),
  );
}
