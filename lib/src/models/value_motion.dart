import '../core/expression.dart';
import 'property_track.dart';

/// HOW A ROW'S VALUE GOES ON BY ITSELF, as the letter after its last key
/// says it: what its expression is, where that is one picked by a letter.
///
/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 —
/// every one of them is an expression, one kept under a name no less
/// (`MotionPreset`), so the letter is read off what is written and says no
/// more than that.
enum ValueMotion {
  /// It stays at its last key.
  hold('H', 'value'),
  repeat('R', 'loopOut()'),
  pingPong('P', 'loopOut("pingpong")'),
  goOn('C', 'loopOut("continue")'),
  wiggle('S', 'wiggle(8, 24)'),

  /// It goes as another row does ([following]).
  follow('F', null),

  /// Something else is written.
  written('=', null);

  const ValueMotion(this.letter, this.text);

  final String letter;

  /// What picking it writes — null for one that takes more than a pick.
  final String? text;

  static final Map<String, ValueMotion> _byShape = {
    for (final motion in values)
      if (motion.text case final text?) Expression.read(text).shape: motion,
  };

  /// The one [expression] is — [hold] where a row has none.
  static ValueMotion of(ValueExpression? expression) {
    final said = expression?.expression;
    if (expression == null) {
      return hold;
    }
    return said == null
        ? written
        : _byShape[said.shape] ??
              (_followsAlone(said) ? follow : written);
  }

  static bool _followsAlone(Expression said) {
    final row = said.follows.singleOrNull;
    return row != null &&
        [
          following(row),
          'follow("$row")',
        ].any((text) => Expression.read(text).shape == said.shape);
  }

  /// The frames before [past] where the keys at [keyed] come round again
  /// after the last of them — none for one that does not go round.
  Iterable<int> comesRoundAt(Iterable<int> keyed, {required int past}) sync* {
    if (this != repeat && this != pingPong || keyed.length < 2) {
      return;
    }
    final at = keyed.toList()..sort();
    final long = at.last - at.first;
    final onward = [for (final frame in at.skip(1)) frame - at.first];
    final back = [
      for (final frame in at.reversed.skip(1)) at.last - frame,
    ];
    for (var turn = 0, from = at.last; from < past; turn += 1, from += long) {
      yield* (this == pingPong && turn.isEven ? back : onward)
          .map((frame) => from + frame)
          .where((frame) => frame < past);
    }
  }

  /// What [follow] writes of the row called [row].
  static String following(String row) => 'follow("$row", 0)';
}
