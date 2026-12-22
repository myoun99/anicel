/// WHAT A PICTURE CASTS — After Effects' Drop Shadow, as the numbers the
/// engine's ops take: one colour where the picture is opaque, fallen some
/// whole pixels from it (`Op::Cast`), that blurred, and the picture over it.
///
/// 🔬Read off After Effects 2027 (관제 2026-12-23, on
/// levels-shadow-and-choker-join-the-fx-list).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import '../core/alike_maths.dart';
import '../core/argb_channels.dart';
import '../models/layer_effect.dart';

/// One shadow as the engine takes it.
@immutable
final class DropShadow {
  const DropShadow._({
    required this.colour,
    required this.share,
    required this.right,
    required this.down,
    required this.reach,
    required this.isAlone,
  });

  factory DropShadow.of(ResolvedLayerEffect shadow) {
    // Up at 0, and clockwise.
    final way = shadow.parameter('shadowDirection') * math.pi / 180;
    final far = shadow.parameter('shadowDistance');
    return DropShadow._(
      colour: argbAsRgbWord(shadow.color('shadowColor')),
      share: (shadow.parameter('shadowOpacity') / 100 * 65535).round(),
      // It falls a whole number of pixels each way, what is past the last
      // left out: After Effects' of 5 along a diagonal lies 3 away, not 4,
      // and its of 20 at 30 degrees 9 across — half of 20, as a sine of 30
      // degrees has it, is a last bit short of 10.
      right: (far * alikeSin(way)).truncate(),
      down: (-far * alikeCos(way)).truncate(),
      reach: _reachOf(shadow.parameter('shadowSoftness')),
      isAlone: shadow.flag('shadowOnly'),
    );
  }

  /// How far a shadow's Gaussian reaches for its Softness — nowhere at
  /// none: After Effects' sigma is 0.19 of it and half a pixel, and a
  /// Gaussian here reaches three of its own.
  static double _reachOf(double softness) =>
      softness > 0 ? (0.19 * softness + 0.5) * 3 : 0;

  /// The colour, R|G<<8|B<<16.
  final int colour;

  /// How opaque it is under an opaque pixel, of 65535.
  final int share;

  final int right;
  final int down;

  /// How far its Gaussian reaches, both ways.
  final double reach;

  /// Whether the shadow is all there is: the picture is not laid over it.
  final bool isAlone;
}
