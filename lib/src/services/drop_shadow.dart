/// WHAT A PICTURE CASTS AS IT FALLS — fx Drop Shadow, as the numbers the
/// engine's ops take: its cast ([PictureCast]), that blurred, and the picture
/// over it (Porter and Duff, "Compositing digital images", 1984).
///
/// ↩️Read off After Effects 2027 (2026-12-23) till 2026-12-26 (card
/// effects-made-our-own-way): it fell whole pixels, what was past the last
/// left out, so that one of 5 along a diagonal lay 3 away and one that went
/// slowly went by jerks.
library;

import 'package:flutter/foundation.dart' show immutable;

import '../core/picture_cast.dart';
import '../core/turn_trig.dart';
import '../models/layer_effect.dart';

/// One shadow as the engine takes it.
@immutable
final class DropShadow {
  const DropShadow._({
    required this.cast,
    required this.reach,
    required this.isAlone,
  });

  factory DropShadow.of(ResolvedLayerEffect shadow) {
    // Up at 0, and clockwise.
    final way = shadow.parameter('shadowDirection');
    final far = shadow.parameter('shadowDistance');
    return DropShadow._(
      cast: PictureCast(
        shadow.color('shadowColor'),
        opacity: shadow.parameter('shadowOpacity') / 100,
        right: far * turnSin(way),
        down: -far * turnCos(way),
      ),
      reach: shadow.parameter('shadowSoftness'),
      isAlone: shadow.flag('shadowOnly'),
    );
  }

  final PictureCast cast;

  /// How far its Gaussian reaches, both ways ([blurSigmaPerRadius]) —
  /// nowhere at no Softness.
  final double reach;

  /// Whether the shadow is all there is: the picture is not laid over it.
  final bool isAlone;
}
