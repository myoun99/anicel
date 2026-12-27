/// A PICTURE LIFTED OFF THE BLACK OR THE WHITE IT IS LAID ON — fx Unmult: a
/// pixel as opaque as it must be to have come of that background, its colour
/// what lay over it.
///
/// 📐Of all that could have, the least (Smith and Blinn, "Blue screen
/// matting", 1996, solved for a background of one grey): over a black of g a
/// pixel of c is one of (c - (1 - a) · g) / a at an alpha of a, for any a
/// from (c - g) / (1 - g) of its strongest channel up, and at that one its
/// strongest channel is whole. So laid back over the background it is the
/// pixel again, and at no level is what is white any less than all there. A
/// level is the background's own grey; nothing darker is told from a black
/// one, nor lighter from a white one.
///
/// How gently a pixel comes in off the background is Schlick's bias of that
/// alpha ("Fast alternatives to Perlin's bias and gain functions", Graphics
/// Gems IV, 1994), its softness over 255 how many times as slowly it begins:
/// at 255 the alpha is as it must be, at none whatever is off the background
/// is all there, and past it what is faint is fainter — and no colour's
/// alpha is under what it takes to give it back but by the user's own
/// softness.
///
/// ↩️Till 2026-12-28 the alpha was how far a pixel lay past the level, over
/// the softness, and all there past that. Of it this said: 「🔬Read off After
/// Effects 2027 (검증 2026-12-24, six settings over 32,768 colours and eight
/// alphas, on the-fx-list-grows-on-its-laid-floor): to 0.02 of 255, on the
/// straight colour, the pixel's own alpha beside it.」 — and since
/// 2026-12-26: 「⚠️The source has the alpha and the colour; of the level and
/// the straight way its softness goes, nothing」. 🗣️유저 12-28 (card
/// effects-made-our-own-way-Q1): 「공개 전까지 새로 세우고」. Off a black of
/// nought or a white of all there is, at the softness it is added with, the
/// two are one: the source's own answer.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `unmult.wgsl`.
library;

import 'dart:math' as math;

import 'pixel_law.dart';

final class Unmult {
  /// Off a black, or a [white], as bright as [level], coming in as gently as
  /// [softness] says — each of 255. Where not [lifted] a pixel keeps the
  /// colour it shows in, the background in it.
  Unmult({
    required this.white,
    required double level,
    required double softness,
    required this.lifted,
  }) : _level = _wide(level),
       _softness = (softness / 255 * _once).round().clamp(0, 4 * _once);

  /// Off white, not black.
  final bool white;
  final bool lifted;
  final int _level;
  final int _softness;

  static const int _all = 65535;

  /// What the kernel counts a softness of one as.
  static const int _once = 4096;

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
    final toGo = white ? _level : _all - _level;
    final off = math.max(
      0,
      white
          ? _level - math.min(r, math.min(g, b))
          : math.max(r, math.max(g, b)) - _level,
    );
    final whole = math.max(
      off + ((toGo - off) * _softness + _once ~/ 2) ~/ _once,
      1,
    );
    final kept = (off * _all + whole ~/ 2) ~/ whole;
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
