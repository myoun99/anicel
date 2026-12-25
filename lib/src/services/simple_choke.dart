/// WHERE A MATTE IS CUT — After Effects' Simple Choker as the numbers the
/// engine's ops take: how far the picture is blurred, and the two levels of
/// that blur's alpha between which the picture's own goes from clear to
/// opaque (`Op::Matte`). Under what is drawn the matte shrinks, past it it
/// grows.
///
/// 🔬Read off After Effects 2027 (관제 2026-12-23, on
/// levels-shadow-and-choker-join-the-fx-list): twenty-five chokes from -100
/// to 100, each of the whole picture and its borders within a tenth of 255,
/// root mean square — one of -100 along the border alone 1.1 —, by its own
/// blurs. By the Gaussian here as wide as they are, an edge moves a 20th of
/// a pixel up to 5, a 7th at 20 and one at 100, where the blur is 27 wide.
///
/// ⏳Its View is not here: the matte in white on black in place of the
/// picture, for looking at while it is set.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import '../core/alike_maths.dart';
import 'softness.dart';

/// One choke as the engine takes it.
@immutable
final class SimpleChoke {
  const SimpleChoke._({
    required this.reach,
    required this.low,
    required this.high,
  });

  /// Of [matte], AE's Choke Matte: over 0 it shrinks, under it it grows.
  factory SimpleChoke.of(double matte) {
    final far = matte.abs();
    // An eighth of the way up from what the matte is choked of.
    final middle = matte < 0 ? 32 : 255 - 32;
    int level(double at) => at.clamp(0, 255).floor();
    return SimpleChoke._(
      reach: 3 * math.sqrt(2 * _variance(far)),
      low: level(middle - 96 / far),
      high: level(middle + 96 / far),
    );
  }

  /// The variance of either of the two blurs of a choke of [far]: up to 5 a
  /// bell of whole weights cut at its foot, past it a softness's.
  static double _variance(double far) {
    if (far > 5) {
      return softnessVariance(far);
    }
    const steepness = 2.375;
    final foot = alikeExp(-steepness);
    final end = 1 + far / 2;
    var whole = 255;
    var squares = 0;
    for (var away = 1; away < end; away += 1) {
      final along = away / end;
      final bell = alikeExp(-steepness * along * along);
      final weight = (255 * (bell - foot) / (1 - foot)).floor();
      whole += 2 * weight;
      squares += 2 * weight * away * away;
    }
    return squares / whole;
  }

  /// One of no choke, whose matte is as opaque as it is.
  static const none = SimpleChoke._(reach: 0, low: 0, high: 255);

  /// How far its Gaussian reaches, both ways: three sigma — nowhere for a
  /// choke of none, which changes no pixel.
  final double reach;

  /// The levels, of 255: clear up to the one, opaque from the other.
  final int low;
  final int high;
}
