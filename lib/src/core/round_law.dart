/// A LAW THAT MAKES EACH PIXEL OF THE ONES A LITTLE WAY ROUND IT — fx
/// Sharpen, Find Edges, Emboss and Color Emboss, and what grows and shrinks
/// under fx Simple Choker —, as the numbers the engine's kernels take
/// (rust/src/kernels/effects/blur/round.wgsl).
///
/// 📐Sharpen is the Laplacian taken off a picture (Gonzalez and Woods,
/// "Digital Image Processing" §3.6), Find Edges how steep one is by Sobel's
/// two threes by three (Sobel and Feldman, 1968), and an emboss how much one
/// rises towards a light, on a middle grey — each kernel's head says how
/// what is clear is taken. ↩️All were read off After Effects 2027
/// (2026-12-23) till 2026-12-26 (card effects-made-our-own-way): the last
/// three came to the same, and Sharpen took what is clear for black, a
/// bright line round all that was drawn, and its Amount in 64ths.
///
/// ⛔Nothing here runs one: the eyedropper reads one pixel, which cannot
/// reach the ones beside it.
library;

import 'dart:math' as math;

import 'disc_spread.dart';
import 'turn_trig.dart';

/// Which law: the engine's kernel for each (`composite_tree_plan.dart`).
enum RoundLawKind {
  /// `sharpen.wgsl`.
  sharpen,

  /// `edges.wgsl`.
  edges,

  /// `emboss.wgsl`.
  emboss,

  /// `disc.wgsl`.
  disc,
}

/// One of them, as an effect sets it.
final class RoundLaw {
  const RoundLaw._(
    this.kind,
    this.words, {
    this.right = 1,
    this.down = 1,
    this.holdsThePaper = true,
  });

  /// A pixel carried on away from the four beside it, by [amount] of the
  /// Laplacian there: once at 1.
  RoundLaw.sharpen(double amount)
    : this._(
        RoundLawKind.sharpen,
        [(amount * _once).round()],
        holdsThePaper: false,
      );

  /// How steep the picture is at each pixel: dark lines on white, or
  /// [inverted] light ones on black — [laid] of it over the picture, 0…1.
  RoundLaw.edges({required bool inverted, required double laid})
    : this._(
        RoundLawKind.edges,
        [_yes(inverted), (laid * _whole).round()],
      );

  /// A middle grey — or, [ofItsOwnColour], each pixel's own — lit from
  /// [degrees], up at 0 and clockwise: by [times] what the picture is apart
  /// between [relief] pixels towards it and as many away — [laid] of it
  /// over the picture, 0…1.
  factory RoundLaw.emboss({
    required double degrees,
    required double relief,
    required double times,
    required bool ofItsOwnColour,
    required double laid,
  }) {
    final right = (turnSin(degrees) * relief * _parts).round();
    final down = (-turnCos(degrees) * relief * _parts).round();
    return RoundLaw._(
      RoundLawKind.emboss,
      [
        right,
        down,
        (times * _once).round(),
        _yes(ofItsOwnColour),
        (laid * _whole).round(),
      ],
      right: _reach(right),
      down: _reach(down),
    );
  }

  /// What lets a picture go [by] pixels past where it ends, or, below 0,
  /// keeps it as many within: one after another, none for none.
  static List<RoundLaw> spread(double by) => [
    for (final disc in discsOf(by.abs())) RoundLaw._disc(disc, grows: by > 0),
  ];

  RoundLaw._disc(List<DiscPlace> disc, {required bool grows})
    : this._(
        RoundLawKind.disc,
        [
          _yes(grows),
          for (final (:across, :down, :part) in disc) ...[
            across & 0xFFFF | (down & 0xFFFF) << 16,
            part,
          ],
        ],
        right: disc.map((place) => place.across).reduce(math.max),
        down: disc.map((place) => place.down).reduce(math.max),
        holdsThePaper: false,
      );

  /// What the kernels count once, a whole and a pixel as.
  static const int _once = 4096;
  static const int _whole = 65536;
  static const int _parts = 1024;

  static int _yes(bool it) => it ? 1 : 0;

  /// The last pixel read on the way to [by] parts of a pixel, between two.
  static int _reach(int by) => by.abs() ~/ _parts + 1;

  final RoundLawKind kind;

  /// The law as its kernel reads it (the kernel's head has the layout) —
  /// after the paper's four, where it [holdsThePaper].
  final List<int> words;

  /// How many pixels away it reads, either way across and either way down.
  final int right;
  final int down;

  /// Whether the paper's edge stands in for what lies past it.
  final bool holdsThePaper;
}
