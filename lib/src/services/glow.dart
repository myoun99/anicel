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
import '../models/layer_blend_mode.dart';
import '../models/layer_effect.dart';

/// What a glow lays its picture onto its light by — the words of Glow
/// Operation, in their order.
///
/// After Effects' menu holds seven more, which the app has no blend for:
/// Dissolve, the two stencils and the two silhouettes, Luminescent Premul
/// and Alpha Add — so each says its number there ([inAfterEffects]).
enum GlowOperation {
  /// The light alone, its picture not laid onto it.
  none(null, inAfterEffects: 1),
  normal(LayerBlendMode.normal, inAfterEffects: 2),
  add(LayerBlendMode.add, inAfterEffects: 3),
  multiply(LayerBlendMode.multiply, inAfterEffects: 4),
  screen(LayerBlendMode.screen, inAfterEffects: 6),
  overlay(LayerBlendMode.overlay, inAfterEffects: 7),
  softLight(LayerBlendMode.softLight, inAfterEffects: 8),
  hardLight(LayerBlendMode.hardLight, inAfterEffects: 9),
  darken(LayerBlendMode.darken, inAfterEffects: 10),
  lighten(LayerBlendMode.lighten, inAfterEffects: 11),
  difference(LayerBlendMode.difference, inAfterEffects: 12),
  hue(LayerBlendMode.hue, inAfterEffects: 13),
  saturation(LayerBlendMode.saturation, inAfterEffects: 14),
  color(LayerBlendMode.chroma, inAfterEffects: 15),
  luminosity(LayerBlendMode.luminosity, inAfterEffects: 16),
  colorDodge(LayerBlendMode.colorDodge, inAfterEffects: 17),
  colorBurn(LayerBlendMode.colorBurn, inAfterEffects: 18),
  exclusion(LayerBlendMode.exclusion, inAfterEffects: 19);

  const GlowOperation(this.mode, {required this.inAfterEffects});

  /// The app's blend it is; null where there is none.
  final LayerBlendMode? mode;

  /// Its number in After Effects' own menu, counted from 1.
  final int inAfterEffects;

  static GlowOperation of(ResolvedLayerEffect glow) =>
      values[glow.parameter('glowOperation').round()];
}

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
      operation: GlowOperation.of(glow),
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
  final GlowOperation operation;

  /// The words of `glow.wgsl` after its operation.
  final List<int> light;
}
