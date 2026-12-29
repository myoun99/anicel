part of '../expression.dart';

/// What a number is where it is handed to an [ExpressionWord].
enum ExpressionPlace {
  /// How many times a second.
  speed,

  /// How far, in the value's own units.
  strength,

  /// How many go together, each twice as fast as the one before.
  layers,

  /// How strong each of them is of the one before.
  share,

  /// A time, in seconds.
  at,

  /// How many of the keys, from the end it loops at.
  keys,

  /// How much more than the row it follows.
  more,

  /// What is brought from one stretch to another.
  number,

  /// Where a stretch begins, and where it ends.
  from,
  to,

  /// What it is at the one end, and at the other.
  first,
  last,

  /// The least and the most.
  least,
  most,

  /// A way to loop, or a row: words, not a number.
  loop,
  row;

  bool get _isWords => this == loop || this == row;
}

/// How a [ExpressionWord.loopOut] goes on, by After Effects' names.
enum ExpressionLoop {
  cycle,
  pingpong,
  offset,

  /// On as fast as it was at the key.
  proceed('continue');

  const ExpressionLoop([this._said]);

  final String? _said;

  /// Its word in a text.
  String get said => _said ?? name;

  static ExpressionLoop? named(String said) =>
      values.where((loop) => loop.said == said).firstOrNull;
}

/// The functions an expression may call, and what each takes: the places of
/// the longest way to call it, the fewest it can do with, and whether any
/// number between will do.
enum ExpressionWord {
  loopOut([ExpressionPlace.loop, ExpressionPlace.keys], least: 0),
  loopIn([ExpressionPlace.loop, ExpressionPlace.keys], least: 0),
  wiggle([
    ExpressionPlace.speed,
    ExpressionPlace.strength,
    ExpressionPlace.layers,
    ExpressionPlace.share,
    ExpressionPlace.at,
  ], least: 2),
  follow([ExpressionPlace.row, ExpressionPlace.more], least: 1),
  linear(_across, least: 3),
  ease(_across, least: 3),
  clamp([
    ExpressionPlace.number,
    ExpressionPlace.least,
    ExpressionPlace.most,
  ]),
  min([ExpressionPlace.number, ExpressionPlace.number]),
  max([ExpressionPlace.number, ExpressionPlace.number]),
  abs(_one),
  floor(_one),
  round(_one),
  sin(_one),
  cos(_one),
  random([ExpressionPlace.least, ExpressionPlace.most], least: 0),
  valueAtTime([ExpressionPlace.at]);

  const ExpressionWord(this._places, {int? least}) : _least = least;

  static const List<ExpressionPlace> _one = [ExpressionPlace.number];
  static const List<ExpressionPlace> _across = [
    ExpressionPlace.number,
    ExpressionPlace.from,
    ExpressionPlace.to,
    ExpressionPlace.first,
    ExpressionPlace.last,
  ];

  final List<ExpressionPlace> _places;
  final int? _least;

  /// What each of [count] numbers handed to it is, or null where it takes no
  /// such many.
  List<ExpressionPlace>? placesOf(int count) {
    if (count > _places.length || count < (_least ?? _places.length)) {
      return null;
    }
    return switch (this) {
      // A stretch with no ends said is 0 to 1, and has both or neither.
      linear || ease when count == 3 => const [
        ExpressionPlace.number,
        ExpressionPlace.first,
        ExpressionPlace.last,
      ],
      linear || ease when count == 4 => null,
      // One alone is the most, from nought.
      random when count == 1 => const [ExpressionPlace.most],
      _ => _places.sublist(0, count),
    };
  }
}

/// What an expression reads that is no function.
enum _Given {
  value,
  time,
  frame,

  /// Half a turn, in the radians a sine is of (`Math.PI`).
  half('PI'),
  yes('true'),
  no('false');

  const _Given([this._said]);

  final String? _said;

  static _Given? named(String said) =>
      values.where((given) => (given._said ?? given.name) == said).firstOrNull;
}
