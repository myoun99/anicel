import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show immutable;

import 'alike_maths.dart';

/// HOW FAR THE INK OF WHAT A CHAIN HAS MADE LIES: as opaque as it likes
/// within [_whole], and past that no more than an edge there under a Gaussian
/// — so what is blurred again and again lies as far as by one blur as wide as
/// all of them, and what is cut back after lies where the cut leaves it.
///
/// 📐Gaussians one after another are one, whose variance is all of theirs.
/// And none of what is counted here — a blur, a growing or a shrinking by so
/// many pixels, a cut by a level — makes more of a picture that is less
/// everywhere, so of one that ends at an edge it makes no more, past that,
/// than of the edge by itself: what the threshold dynamics of Merriman, Bence
/// and Osher ("Diffusion generated motion by mean curvature", 1992) stand on
/// too.
///
/// ↩️A blur's reach was added to the last's each time, cut back or not, till
/// 2026-12-30 (card a-matte-choker-of-many-rounds-holds-gigabytes): a hundred
/// rounds of a Matte Choker, which leaves an edge about where it was, were
/// said to lie 9,000 pixels past a picture, and run over all of that.
@immutable
final class InkFade {
  /// All of it within [whole].
  const InkFade.within(Rect whole) : this._(whole, whole, (0, 0));

  const InkFade._(this._whole, this._reached, this._variance);

  final Rect _whole;

  /// As far as what has been done to it reads.
  final Rect _reached;

  /// The Gaussian's, across and down.
  final (double, double) _variance;

  /// How many sigmas past an edge a Gaussian of it is nothing on the
  /// engine's 16-bit scale: a fiftieth of its least there.
  static const double _nothing = 5;

  /// Where there may be any.
  Rect get any => _reached.intersect(_past(_nothing));

  /// It blurred by a Gaussian of [sigmas], across and down, that reaches so
  /// many whole pixels, [reach].
  InkFade blurred((double, double) sigmas, (int, int) reach) {
    final (across, down) = _variance;
    return InkFade._(_whole, _wider(any, reach), (
      across + sigmas.$1 * sigmas.$1,
      down + sigmas.$2 * sigmas.$2,
    ));
  }

  /// It grown by so many pixels, across and down.
  InkFade grown((int, int) by) =>
      InkFade._(_wider(_whole, by), _wider(any, by), _variance);

  /// It shrunk by so many pixels, across and down: an edge as many farther
  /// in, and what it fades by with it.
  ///
  /// ↩️It was said to lie as before (till 2026-12-31, card a-choker-that-
  /// truly-widens-passes-the-engines-thirty-seconds): of a Matte Choker that
  /// draws in by 40 and lets go by 20 only the 20 were counted, so a hundred
  /// rounds of it, which leave nothing, ran over 2,000 pixels more each way,
  /// and past the time the engine gives a picture.
  InkFade shrunk((int, int) by) =>
      InkFade._(_narrower(_whole, by), _narrower(any, by), _variance);

  /// It with nothing left of what is no more opaque than [level], whatever
  /// becomes of the rest.
  InkFade cut(double level) => InkFade.within(
    level <= 0 ? any : any.intersect(_past(_sigmasTo(level))),
  );

  /// [_whole] and what lies within so many [sigmas] of it, on whole pixels —
  /// and half a one on, as a kernel weighs a pixel by its middle.
  Rect _past(double sigmas) {
    int pixels(double variance) =>
        variance == 0 ? 0 : (sigmas * math.sqrt(variance) + 0.5).ceil();
    return _wider(_whole, (pixels(_variance.$1), pixels(_variance.$2)));
  }

  static Rect _wider(Rect of, (int, int) by) => Rect.fromLTRB(
    of.left - by.$1,
    of.top - by.$2,
    of.right + by.$1,
    of.bottom + by.$2,
  );

  /// ⛔Never past its middle: what is told of each side holds of any farther
  /// out, and one past the other is no place.
  static Rect _narrower(Rect of, (int, int) by) {
    final across = math.min(by.$1, of.width ~/ 2).toDouble();
    final down = math.min(by.$2, of.height ~/ 2).toDouble();
    return Rect.fromLTRB(
      of.left + across,
      of.top + down,
      of.right - across,
      of.bottom - down,
    );
  }

  /// How many sigmas past an edge a Gaussian of it is down to [level]: none
  /// from a half on.
  ///
  /// 📐Abramowitz and Stegun, "Handbook of Mathematical Functions", 26.2.23:
  /// within 0.00045, which is put on.
  static double _sigmasTo(double level) {
    if (level >= 0.5) {
      return 0;
    }
    final t = math.sqrt(-2 * alikeLog(level));
    return t -
        (2.515517 + t * (0.802853 + t * 0.010328)) /
            (1 + t * (1.432788 + t * (0.189269 + t * 0.001308))) +
        0.00045;
  }
}
