/// THE SIX A SCREEN IS TOLD BY — red, yellow, green, cyan, blue and magenta,
/// each as strong as it has it —, and which two of them a colour lies
/// between, round OKLab's greys (`oklab.dart`): what fx Black & White and
/// Selective Color go by.
///
/// Between two of them a colour is so much of the one and so much of the
/// other, both by how red and how yellow it is alone.
///
/// 🚨STEP FOR STEP WITH THE ENGINE'S `sixths.wgsl`.
library;

import 'oklab.dart';

abstract final class SixHues {
  /// They, 65535 at one.
  static const List<List<int>> all = [
    [65535, 0, 0],
    [65535, 65535, 0],
    [0, 65535, 0],
    [0, 65535, 65535],
    [0, 0, 65535],
    [65535, 0, 65535],
  ];

  /// Where they lie, how red and how yellow, 2^14 at one ([oklabOf]).
  static const List<(int, int)> corners = [
    (3684, 2062),
    (-1169, 3253),
    (-3832, 2941),
    (-2448, -645),
    (-532, -5104),
    (4498, -2771),
  ];

  static const int _one = 1 << 14;

  /// What a colour of the sixth from the [at]th on goes by, for how red and
  /// for how yellow it is, 2^14 at one: [first] where it is that one, [next]
  /// where it is the next, and of one between so much of either as it is.
  static List<int> between(int at, double first, double next) {
    final (x, y) = corners[at];
    final (toX, toY) = corners[(at + 1) % 6];
    final turned = (x * toY - y * toX) / _one / _one;
    return [
      ((first * toY - next * y) / turned).round(),
      ((next * x - first * toX) / turned).round(),
    ];
  }

  /// Which of the six [at] lies past, the next not.
  static int sixthOf(Oklab at) {
    final past = [
      for (final (x, y) in corners) x * at.yellow - y * at.red >= 0,
    ];
    for (var sixth = 0; sixth < 5; sixth += 1) {
      if (past[sixth] && !past[sixth + 1]) {
        return sixth;
      }
    }
    return 5;
  }
}
