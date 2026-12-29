import 'dart:math' as math;

/// The whole of the square root of [n], under 2^62, as the engine's
/// `wide_isqrt` has it: a double's root is one out at the most.
int wholeRootOf(int n) {
  final near = math.sqrt(n).floor();
  return near * near > n
      ? near - 1
      : (near + 1) * (near + 1) <= n
      ? near + 1
      : near;
}

/// The nearest whole number to the square root of [n], under 2^62, as the
/// engine's `isqrt_round` has it: no whole one's lies halfway.
int nearestRootOf(int n) {
  final root = wholeRootOf(n);
  return n - root * root > root ? root + 1 : root;
}
