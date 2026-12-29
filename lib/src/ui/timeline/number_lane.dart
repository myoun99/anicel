import '../../core/expression.dart';
import '../../models/key_line.dart' show keyLineStretchesOf;
import '../../models/key_mark.dart' show keyMarksOf;
import '../../models/property_track.dart';
import '../text/app_strings.dart' show AppText;
import '../text/readout_text.dart' show columnValueOf, columnValueText;
import 'property_lane_lens.dart';
import 'property_lane_model.dart';

/// A NUMBER OF A ROW'S EXPRESSION AS A LANE OF ITS OWN
/// ([ValueExpression.keyed]) — the row right under the one it is a number
/// of, dragged, typed and keyed as every value is.
///
/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 — of
/// the mock where the speed and the strength of a wiggle are rows, 「여느
/// 값처럼 끌거나 키를 찍을 수 있습니다」.

const String _numbered = 'number:';

/// The lane of the number at [place] of what lane [laneId] goes by.
///
/// ⛔Before the lane's own id, not after it: a plugin's parameters are named
/// by the plugin (I-132), and one may end in anything.
String numberLaneId(String laneId, int place) => '$_numbered$place:$laneId';

/// The lane [laneId] is a number of, and which — null for every other lane.
({String laneId, int place})? numberLaneOf(String laneId) {
  if (!laneId.startsWith(_numbered)) {
    return null;
  }
  final past = laneId.indexOf(':', _numbered.length);
  final place = past < 0
      ? null
      : int.tryParse(laneId.substring(_numbered.length, past));
  return place == null
      ? null
      : (laneId: laneId.substring(past + 1), place: place);
}

const String _worded = 'expression:';

/// The row the text of what lane [laneId] goes by is typed in.
String expressionLaneId(String laneId) => '$_worded$laneId';

/// The lane [laneId] is the text of — null for every other lane.
String? expressionLaneOf(String laneId) => laneId.startsWith(_worded)
    ? laneId.substring(_worded.length)
    : null;

/// The lane whose keys [laneId] stands among: the one it is a number or the
/// text of, or itself — what a question of a lane's family is asked of.
String laneBearing(String laneId) =>
    numberLaneOf(laneId)?.laneId ?? expressionLaneOf(laneId) ?? laneId;

/// [laneId] with [called] of the lane it stands among in that one's place —
/// null where that is.
String? laneIdBorneBy(String laneId, String? Function(String laneId) called) {
  final number = numberLaneOf(laneId);
  final own = called(number?.laneId ?? laneId);
  return own == null || number == null
      ? own
      : numberLaneId(own, number.place);
}

/// [lensOf], reaching a lane's numbers as well as the lane.
LaneLens<Track>? Function(String laneId) reachingNumbers<Track>(
  LaneLens<Track>? Function(String laneId) lensOf,
) => (laneId) => switch (numberLaneOf(laneId)) {
  (laneId: final own, :final place) => switch (lensOf(own)) {
    final lens? => NumberLaneLens(lens, place),
    null => null,
  },
  null => lensOf(laneId),
};

/// [lanes], each number of what one of them goes by in a row of its own under
/// it — [numberAt] a frame as the lane's own value is read there, null on a
/// rail with nothing to read it in — and its text under those, where that
/// row [isOpen].
List<PropertyLaneRow> withNumberLanes(
  List<PropertyLaneRow> lanes, {
  required double? Function(String laneId, int place, int frame)? numberAt,
  required bool Function(String laneId) isOpen,
}) => lanes.every((lane) => _numbersOf(lane).isEmpty && !_says(lane, isOpen))
    ? lanes
    : [
        for (final lane in lanes) ...[
          lane,
          for (final (place, name) in _namesOf(_numbersOf(lane)).indexed)
            _numberLane(
              lane,
              place,
              name,
              valueAt: numberAt == null
                  ? null
                  : (frame) =>
                        numberAt(lane.laneId, place, frame) ??
                        _numbersOf(lane)[place].value,
            ),
          if (_says(lane, isOpen))
            PropertyLaneRow(
              laneId: expressionLaneId(lane.laneId),
              label: AppText.strings.tlExpression,
              keyMarks: const {},
              valueKind: PropertyLaneValueKind.expression,
              showsKeyNavigator: false,
            ),
        ],
      ];

bool _says(PropertyLaneRow lane, bool Function(String laneId) isOpen) =>
    lane.motion != null && isOpen(expressionLaneId(lane.laneId));

List<ExpressionNumber> _numbersOf(PropertyLaneRow lane) =>
    lane.motion?.expression?.expression?.numbers ?? const [];

/// What each of [numbers] is called, the second of a name saying so.
List<String> _namesOf(List<ExpressionNumber> numbers) {
  final met = <String, int>{};
  return [
    for (final number in numbers)
      if (number.name ?? _placeName(number.place!.place) case final name)
        switch (met[name] = (met[name] ?? 0) + 1) {
          1 => name,
          final again => '$name $again',
        },
  ];
}

String _placeName(ExpressionPlace place) => switch (place) {
  ExpressionPlace.speed => AppText.strings.tlNumberSpeed,
  ExpressionPlace.strength => AppText.strings.tlNumberStrength,
  ExpressionPlace.layers => AppText.strings.tlNumberLayers,
  ExpressionPlace.share => AppText.strings.tlNumberShare,
  ExpressionPlace.at => AppText.strings.tlNumberTime,
  ExpressionPlace.keys => AppText.strings.tlNumberKeys,
  ExpressionPlace.more => AppText.strings.tlNumberMore,
  ExpressionPlace.number => AppText.strings.tlNumberPlain,
  ExpressionPlace.from => AppText.strings.tlNumberFrom,
  ExpressionPlace.to => AppText.strings.tlNumberTo,
  ExpressionPlace.first => AppText.strings.tlNumberFirst,
  ExpressionPlace.last => AppText.strings.tlNumberLast,
  ExpressionPlace.least => AppText.strings.tlNumberLeast,
  ExpressionPlace.most => AppText.strings.tlNumberMost,
  // Words, handed to a function as no number is.
  ExpressionPlace.loop || ExpressionPlace.row => place.name,
};

PropertyLaneRow _numberLane(
  PropertyLaneRow lane,
  int place,
  String name, {
  required double Function(int frame)? valueAt,
}) {
  final expression = lane.motion!.expression!;
  final keys = expression.keysOf(place)!;
  return PropertyLaneRow(
    laneId: numberLaneId(lane.laneId, place),
    label: name,
    keyMarks: keyMarksOf(keys),
    keyLineStretches: keyLineStretchesOf(keys),
    keyNames: keys.namedKeysByFrame,
    valueLabel: valueAt == null
        ? null
        : (frame) => columnValueText(valueAt(frame)),
    scrubValue: (label, delta) => switch (columnValueOf(label)) {
      final number? => columnValueText(scrubbedNumber(number, delta)),
      null => null,
    },
    bar: _barOf(lane, place),
  );
}

/// The bar the number at [place] of what [lane] goes by lies on: one with an
/// end of its own — how often a second, a share of one — or measured in the
/// lane's values, on as long a bar as the lane's. Null, a number in a box,
/// where it has no end, and where it is past the one it has.
LaneValueBar? _barOf(PropertyLaneRow lane, int place) {
  final expression = lane.motion!.expression!;
  final number = expression.expression!.numbers[place];
  final whole = switch (lane.bar) {
    final bar? => (reach: bar.max - bar.min, unit: bar.unit),
    null => null,
  };
  final ends = switch (number.place?.place) {
    ExpressionPlace.speed => (0.0, _oftenest, ''),
    ExpressionPlace.share => (0.0, 1.0, ''),
    ExpressionPlace.strength when whole != null => (
      0.0,
      whole.reach,
      whole.unit,
    ),
    ExpressionPlace.more when whole != null => (
      -whole.reach,
      whole.reach,
      whole.unit,
    ),
    _ => null,
  };
  if (ends == null) {
    return null;
  }
  final (min, max, unit) = ends;
  final held = [
    number.value,
    for (final key in expression.keysOf(place)!.keys.values) key.value,
  ];
  return held.any((value) => value < min || value > max)
      ? null
      : (
          min: min,
          max: max,
          unit: unit,
          origin: min < 0 ? 0 : null,
          read: columnValueOf,
          write: columnValueText,
          words: null,
        );
}

/// How many times a second a wiggle's bar goes to: past it the throws come
/// quicker than a second has frames.
const double _oftenest = 24;

/// What the lane [lens] reaches in [track] goes by, beside its keys.
ValueExpression? laneExpressionIn<Track>(LaneLens<Track> lens, Track track) {
  ValueExpression? met;
  lens.update(track, <U>(lane) {
    met = lane.expression;
    return null;
  });
  return met;
}

/// [LaneLens] of the number at [place] of what the lane [lens] reaches goes
/// by.
final class NumberLaneLens<Track> implements LaneLens<Track> {
  const NumberLaneLens(this.lens, this.place);

  final LaneLens<Track> lens;
  final int place;

  /// [track] with what [edit] makes of the expression the number is in.
  Track? _written(
    Track track,
    ValueExpression? Function(ValueExpression expression) edit,
  ) => lens.update(track, <U>(lane) {
    final was = lane.expression;
    final now = was == null ? null : edit(was);
    return now == null || now == was ? null : lane.withExpression(now);
  });

  @override
  Track? update(Track track, PropertyLaneEdit edit) =>
      _written(track, (expression) {
        final keys = expression.keysOf(place);
        final next = keys == null ? null : edit<double>(keys);
        return next == null ? null : expression.withKeysOf(place, next);
      });

  /// [track] with a key of the number at [frame], frozen at what it is
  /// there — or the one there taken away.
  Track? toggledAt(Track track, int frame) => _written(track, (expression) {
    final keys = expression.keysOf(place);
    if (keys == null) {
      return null;
    }
    return expression.withKeysOf(
      place,
      keys.keyAt(frame) != null
          ? keys.withoutKey(frame)
          : keys.withKey(frame, expression.numberAt(place, frame.toDouble())!),
    );
  });

  /// [track] with the number made [value] at [frame]
  /// ([ValueExpression.withNumber]).
  Track? madeAt(Track track, int frame, double value) => _written(
    track,
    (expression) => expression.withNumber(place, value, frame: frame),
  );

  @override
  Set<int> keyFrames(Track track) => keysOf(track).keys.toSet();

  @override
  Map<int, PropertyKey<Object?>> keysOf(Track track) =>
      laneExpressionIn(lens, track)?.keysOf(place)?.keys ?? const {};

  @override
  double? numberShown(Track track, double held) => held;

  @override
  double? numberHeld(Track track, double shown) => shown;
}
