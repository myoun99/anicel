/// A PICTURE'S BRIGHT PART BLURRED AND LAID WITH IT — After Effects' Glow,
/// as the numbers the engine's two ops take: the bright part its Gaussian
/// blurs (`bright.wgsl`), and the light that Gaussian made with the picture
/// it came of (`glow.wgsl`).
///
/// 🔬Read off After Effects 2027 (관제 2026-12-23, a hundred and ten glows,
/// on a-glow-joins-the-fx-list).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import '../core/argb_channels.dart';
import '../models/layer_effect.dart';
import 'effect_operation.dart';

/// How far a glow's Gaussian reaches for its Glow Radius: After Effects'
/// sigma is 0.392 of the radius (4, 10, 25 and 60 alike), and a Gaussian
/// here reaches three of its own.
const double glowReachPerRadius = 0.392 * 3;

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
    final byAlpha = isBasedOnAlpha(glow);
    final inTwoColours = isInTwoColours(glow);
    final threshold = glow.parameter('glowThreshold') * 2.55;
    final none = (math.max(0, threshold - _fade) * 257).round();
    final all = (math.min(255, threshold + _fade) * 257).round();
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
        if (byAlpha) 2 else if (inTwoColours) 1 else 0,
        none,
        all - none,
      ],
      reach: glow.parameter('glowRadius') * glowReachPerRadius,
      operation: EffectOperation.of(glow, 'glowOperation'),
      light: [
        // The words of Composite Original are the engine's, in its order.
        glow.parameter('compositeOriginal').round(),
        times,
        ((intensity - times) * 65535).round(),
        if (inTwoColours) looping ~/ 2 + 1 else 0,
        argbAsRgbWord(glow.color(first)),
        argbAsRgbWord(glow.color(second)),
        (glow.parameter('colorLoops') * 256).round(),
        ((phase - phase.floorToDouble()) * 0x10000).round() & 0xFFFF,
        (glow.parameter('glowMidpoint') / 100 * 0x10000).round(),
      ],
    );
  }

  /// The first of the words of Glow Based On.
  static bool isBasedOnAlpha(ResolvedLayerEffect glow) =>
      glow.parameter('glowBasedOn').round() == 0;

  /// The second of the words of Glow Colors — and every glow based on the
  /// alpha: After Effects, handed one in Original Colors, turns the menu to
  /// A & B Colors itself.
  static bool isInTwoColours(ResolvedLayerEffect glow) =>
      isBasedOnAlpha(glow) || glow.parameter('glowColors').round() == 1;

  /// The levels either way of the threshold that the bright part fades in
  /// over.
  static const double _fade = 16;

  /// What of the picture its Gaussian blurs: the three words of
  /// `bright.wgsl`.
  final List<int> bright;

  /// How far its Gaussian reaches, along the ways of its Glow Dimensions.
  final double reach;

  /// What it lays its picture onto the light by.
  final EffectOperation operation;

  /// The words of `glow.wgsl` after its operation.
  final List<int> light;
}
