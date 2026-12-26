/// WHAT A PICTURE CASTS — fx Drop Shadow, as the numbers the engine's ops
/// take: one colour where the picture is opaque, fallen some way from it
/// (`Colour::Cast`), that blurred, and the picture over it (Porter and Duff,
/// "Compositing digital images", 1984).
///
/// ↩️Read off After Effects 2027 (2026-12-23) till 2026-12-26 (card
/// effects-made-our-own-way): it fell whole pixels, what was past the last
/// left out, so that one of 5 along a diagonal lay 3 away and one that went
/// slowly went by jerks.
library;

import 'package:flutter/foundation.dart' show immutable;

import '../core/argb_channels.dart';
import '../core/turn_trig.dart';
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
    final way = shadow.parameter('shadowDirection');
    final far = shadow.parameter('shadowDistance') * perPixel;
    return DropShadow._(
      colour: argbAsRgbWord(shadow.color('shadowColor')),
      share: (shadow.parameter('shadowOpacity') / 100 * 65535).round(),
      right: (far * turnSin(way)).round(),
      down: (-far * turnCos(way)).round(),
      reach: shadow.parameter('shadowSoftness'),
      isAlone: shadow.flag('shadowOnly'),
    );
  }

  /// How finely where it falls is told: so many to the pixel.
  static const int perPixel = 1024;

  /// The colour, R|G<<8|B<<16.
  final int colour;

  /// How opaque it is under an opaque pixel, of 65535.
  final int share;

  /// How far it falls, [perPixel] to the pixel.
  final int right;
  final int down;

  /// How far its Gaussian reaches, both ways ([blurSigmaPerRadius]) —
  /// nowhere at no Softness.
  final double reach;

  /// Whether the shadow is all there is: the picture is not laid over it.
  final bool isAlone;
}
