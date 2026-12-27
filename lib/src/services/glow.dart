/// A PICTURE'S BRIGHT PART BLURRED AND LAID WITH IT — fx Glow, as the
/// numbers the engine's two ops take: the bright part its Gaussian blurs
/// (`bright.wgsl`), and the light that Gaussian made with the picture it
/// came of (`glow.wgsl`): what a bright thing spills in an eye or a lens
/// (Spencer, Shirley, Zimmerman and Greenberg, "Physically-based glare
/// effects for digital images", 1995), drawn by the bright part blurred and
/// added (James and O'Rorke, "Real-time glow", GPU Gems 21, 2004).
///
/// ↩️Read off a hundred and ten glows of After Effects 2027's till
/// 2026-12-26 (card effects-made-our-own-way): a threshold sixteen levels
/// soft either way, each channel past it by itself, and the light added as
/// colours are stored. Its lanes are still named and set as After Effects
/// has them (I-132-Q4).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import '../core/argb_channels.dart';
import '../core/light_table.dart';
import '../core/oklab.dart';
import '../models/layer_effect.dart';
import 'effect_operation.dart';

/// One glow as the engine takes it.
@immutable
final class Glow {
  const Glow._({
    required this.bright,
    required this.reach,
    required this.operation,
    required this.light,
  });

  factory Glow.of(ResolvedLayerEffect glow) {
    final none = (glow.parameter('glowThreshold') / 100 * _all).round();
    final intensity = glow.parameter('glowIntensity');
    final times = intensity.floor();
    // The words of Color Looping, in order: the two that start from A, and
    // the same from B.
    final looping = glow.parameter('colorLooping').round();
    final (first, second) = switch (looping.isEven) {
      true => ('glowColorA', 'glowColorB'),
      false => ('glowColorB', 'glowColorA'),
    };
    final phase = glow.parameter('colorPhase') / 360;
    return Glow._(
      bright: [
        if (isBasedOnAlpha(glow)) 1 else 0,
        none,
        math.max(1, _all - none),
        ...LightTable.srgb.words,
      ],
      reach: glow.parameter('glowRadius'),
      operation: EffectOperation.of(glow, 'glowOperation'),
      light: [
        // The words of Composite Original are the engine's, in its order.
        glow.parameter('compositeOriginal').round(),
        times,
        ((intensity - times) * _all).round(),
        // The words of Glow Colors: its own, or the two.
        if (glow.parameter('glowColors').round() == 1)
          looping ~/ 2 + 1
        else
          0,
        (glow.parameter('colorLoops') * 256).round(),
        ((phase - phase.floorToDouble()) * 0x10000).round() & 0xFFFF,
        (glow.parameter('glowMidpoint') / 100 * 0x10000).round(),
        ..._placeOf(glow.color(first)),
        ..._placeOf(glow.color(second)),
        ...oklabWords,
      ],
    );
  }

  /// The first of the words of Glow Based On: what is asked of a pixel, and
  /// not what it shines in — that is what Glow Colors says, of a glow based
  /// on the alpha as of any. One in its own colours is the picture's own
  /// light, however dark, spilled round it.
  ///
  /// ↩️Till 2026-12-28 one based on the alpha was in the two colours whatever
  /// Glow Colors said, for 「the alpha has no colour of its own to shine in」
  /// — but what shines is the pixel, which has. Till the 26th it said here:
  /// 「After Effects, handed one in Original Colors, turns the menu to A & B
  /// Colors itself.」 (🗣️유저 12-28, card effects-made-our-own-way-Q1.)
  static bool isBasedOnAlpha(ResolvedLayerEffect glow) =>
      glow.parameter('glowBasedOn').round() == 0;

  /// The whole of a channel, a strength and a share.
  static const int _all = 65535;

  /// Where [color] lies in OKLab.
  static List<int> _placeOf(int color) {
    final (:light, :red, :yellow) = oklabOf([
      for (final byte in [argbRed(color), argbGreen(color), argbBlue(color)])
        byte * 257,
    ]);
    return [light, red, yellow];
  }

  /// What of the picture its Gaussian blurs: the words of `bright.wgsl` and
  /// the light it works in.
  final List<int> bright;

  /// How far its Gaussian reaches, along the ways of its Glow Dimensions
  /// ([blurSigmaPerRadius]).
  final double reach;

  /// What it lays its picture onto the light by.
  final EffectOperation operation;

  /// The words of `glow.wgsl` after its operation, OKLab's last.
  final List<int> light;
}
