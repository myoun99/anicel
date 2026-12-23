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

  /// How far a shadow's Gaussian reaches for its Softness — three sigma, as
  /// a Gaussian here does, and nowhere at none.
  ///
  /// 🔬After Effects 2027 blurs it by three boxes on end, each reaching
  /// 0.1845 of the Softness either side of a pixel, the last pixel each way
  /// by the part of it reached (2026-12-23: eleven softnesses from 0.1 to
  /// 35, each a hundred thousandth of the whole apart, root mean square). A
  /// blur here is the Gaussian itself (🗣️gpu-canonical-store-Q2), so this is
  /// the one as wide as the three: its variance theirs. An edge under it
  /// lies within 3.3 of 255 of theirs at each of the eight from 1 up.
  static double _reachOf(double softness) {
    final radius = 0.1845 * softness;
    final whole = radius.floor();
    final past = whole + 1;
    final squares =
        whole * past * (whole + past) / 6 + (radius - whole) * past * past;
    final variance = 3 * 2 * squares / (2 * radius + 1);
    return 3 * math.sqrt(variance);
  }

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
