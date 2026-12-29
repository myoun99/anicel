/// THE PAPER'S RIM LIT AS FOUR SLOPES — fx Bevel Edges as one pixel's law,
/// by where it lies: the paper as a slab whose edges are cut away aslant,
/// the slopes meeting along its corners' diagonals.
///
/// 📐Each is lit by how squarely it faces the light (Lambert's cosine law),
/// and a pixel by how much of it each covers (Catmull, "A hidden-surface
/// algorithm with anti-aliasing", 1978).
///
/// ↩️A draft of it, never landed, was held to seven of After Effects 2027's
/// (2026-12-26, card warps-edges-and-light-join-the-fx-list), where a pixel
/// in a corner is one slope's or the other's. This is another formula (card
/// effects-made-our-own-way).
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `rim.wgsl`: the engine
/// runs it over a picture and this over the eyedropper's one pixel, from the
/// same [LitRim.words].
library;

import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'argb_channels.dart';
import 'pixel_law.dart';
import 'place_law.dart' show sidesOf;
import 'turn_trig.dart';

final class LitRim {
  const LitRim._(this.words);

  /// [paper]'s, as deep as [share] of its shorter side, 0…1, lit from
  /// [degrees] — up at 0 and clockwise — by [intensity] of the colour
  /// [argb], 0…1.
  factory LitRim.of(
    Rect paper, {
    required double share,
    required double degrees,
    required int argb,
    required double intensity,
  }) {
    List<int> litBy(double facing) => [
      for (final channel in const [argbRed, argbGreen, argbBlue])
        (channel(argb) / 255 * intensity * facing * _one).round(),
    ];
    return LitRim._([
      ...sidesOf(paper),
      (share * math.min(paper.width, paper.height) * _parts).round(),
      ...litBy(turnSin(degrees)),
      ...litBy(-turnCos(degrees)),
    ]);
  }

  static const int _one = 65535;
  static const int _parts = 1024;

  /// The eleven the engine's `rim_words` takes.
  final List<int> words;

  /// How much of a pixel [deep] pixels in from its side that side's slope
  /// covers, of [_parts] — on a diagonal half of what the two meeting there
  /// do.
  int _covers(int deep, {required bool shared}) {
    final covers = (words[4] - deep * _parts).clamp(0, _parts);
    return shared ? (covers * (2 * _parts - covers)) >> 11 : covers;
  }

  /// One straight colour of the pixel [at] under it, each channel 0…65535.
  WideColour through(int red, int green, int blue, ({int x, int y}) at) {
    final [left, top, right, bottom, _, ...lights] = words;
    final (nearX, nearY) = (at.x - left, at.y - top);
    final (farX, farY) = (right - 1 - at.x, bottom - 1 - at.y);
    if (nearX < 0 || nearY < 0 || farX < 0 || farY < 0) {
      return (red: red, green: green, blue: blue);
    }
    final deepX = math.min(nearX, farX);
    final deepY = math.min(nearY, farY);
    // What the right's and the bottom's cover, less the left's and the
    // top's: in the middle of an odd paper the two may meet.
    int faces(int near, int far, {required bool nearest}) => nearest
        ? _covers(far, shared: deepX == deepY) -
              _covers(near, shared: deepX == deepY)
        : 0;
    final across = faces(nearX, farX, nearest: deepX <= deepY);
    final down = faces(nearY, farY, nearest: deepY <= deepX);
    int lit(int own, int channel) {
      final light = lights[channel] * across + lights[3 + channel] * down;
      return (own + ((light + _parts ~/ 2) >> 10)).clamp(0, _one);
    }

    return (red: lit(red, 0), green: lit(green, 1), blue: lit(blue, 2));
  }
}
