/// WHAT A PICTURE CASTS — fx Drop Shadow's and Radial Shadow's —, as the
/// numbers the engine's op takes (rust/src/kernels/effects/blur/cast.wgsl):
/// one colour where the picture is opaque, as opaque as a share of that,
/// fallen some way from it.
library;

import 'package:flutter/foundation.dart' show immutable;

import 'argb_channels.dart';

@immutable
final class PictureCast {
  /// Of the colour [argb], [opacity] of the picture's, 0…1, fallen [right]
  /// and [down] so many pixels.
  PictureCast(
    int argb, {
    required double opacity,
    double right = 0,
    double down = 0,
    double stained = 0,
  }) : colour = argbAsRgbWord(argb),
       share = (opacity * 65535).round(),
       right = (right * perPixel).round(),
       down = (down * perPixel).round(),
       stain = (stained * _once).round();

  /// How finely where it falls is told: so many to the pixel.
  static const int perPixel = 1024;

  static const int _once = 4096;

  /// R|G<<8|B<<16.
  final int colour;

  /// How opaque it is under an opaque pixel, of 65535.
  final int share;

  /// How far it falls, [perPixel] to the pixel.
  final int right;
  final int down;

  /// How much of its own colour a pixel gives the light that goes through
  /// it, [_once] to as much as goes through: at none, or where it is opaque,
  /// what it casts is all [colour].
  final int stain;

  List<int> get words => [colour, share, right, down, stain];
}
