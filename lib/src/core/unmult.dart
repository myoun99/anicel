/// A PICTURE LIFTED OFF THE BLACK OR THE WHITE IT IS LAID ON — fx Unmult: a
/// pixel as opaque as it is far from that background, its colour what lay
/// over it. Of all that could have, the least: over black a pixel of c is
/// one of c/a at an alpha of a for any a from its strongest channel up
/// (Smith and Blinn, "Blue screen matting", 1996), and at that one its
/// strongest channel is whole. So laid back over the background it is the
/// pixel again, where the two levels leave it be.
///
/// ↩️Till 2026-12-26 it said here: 「🔬Read off After Effects 2027 (검증
/// 2026-12-24, six settings over 32,768 colours and eight alphas, on
/// the-fx-list-grows-on-its-laid-floor): to 0.02 of 255, on the straight
/// colour, the pixel's own alpha beside it.」 The sums are the same still;
/// what they stand on is told anew since (유저: our own, on published
/// formulas — card effects-made-our-own-way). ⚠️The source has the alpha and
/// the colour; of the level and the straight way its softness goes, nothing.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `unmult.wgsl`.
library;

import 'dart:math' as math;

import 'pixel_law.dart';

final class Unmult {
  /// Off a black that is black up to [level], or a white that is white from
  /// it on, and all there from [softness] past that — each of 255. Where not
  /// [lifted] a pixel keeps the colour it shows in, the background in it.
  Unmult({
    required this.white,
    required double level,
    required double softness,
    required this.lifted,
  }) : _level = _wide(level),
       // One step of the scale at the least: past the level is all there.
       _softness = (softness * 257).round().clamp(1, 4 * _all);

  /// Off white, not black.
  final bool white;
  final bool lifted;
  final int _level;
  final int _softness;

  static const int _all = 65535;

  static int _wide(double of255) => (of255 * 257).round().clamp(0, _all);

  /// It as its kernel reads it (the kernel's head has the layout).
  List<int> get words => [
    if (white) 1 else 0,
    _level,
    _softness,
    if (lifted) 1 else 0,
  ];

  /// One straight pixel lifted.
  WidePixel through(WidePixel pixel) {
    final (red: r, green: g, blue: b, :alpha) = pixel;
    final past = math.max(
      0,
      white
          ? _level - math.min(r, math.min(g, b))
          : math.max(r, math.max(g, b)) - _level,
    );
    final kept = past >= _softness
        ? _all
        : (past * _all + _softness ~/ 2) ~/ _softness;
    if (kept == 0) {
      return (red: 0, green: 0, blue: 0, alpha: 0);
    }
    final ground = _of(_level, _all - kept);
    int over(int channel) => lifted
        ? (channel - ground).clamp(0, kept) * _all ~/ kept
        : channel;
    return (
      red: over(r),
      green: over(g),
      blue: over(b),
      alpha: _of(kept, alpha),
    );
  }

  /// As much of [a] as [b] of 65535 is, as the engine's `blend_mul`.
  static int _of(int a, int b) => (a * b + _all ~/ 2) ~/ _all;
}
