/// A LAW THAT MAKES EACH PIXEL OF THE ONES A LITTLE WAY ROUND IT — fx
/// Sharpen, Find Edges, what grows and shrinks under fx Simple Choker, and
/// how deep a pixel lies for fx Roughen Edges —,
/// as the numbers the engine's kernels take
/// (rust/src/kernels/effects/blur/round.wgsl).
///
/// 📐Sharpen is the Laplacian taken off a picture (Gonzalez and Woods,
/// "Digital Image Processing" §3.6), and Find Edges how unlike a picture is on
/// either side of a pixel, all of its colour at once (Di Zenzo, 1986) — each
/// kernel's head says how what is clear is taken.
///
/// ↩️All were read off After Effects 2027 (2026-12-23) till 2026-12-26 (card
/// effects-made-our-own-way): Sharpen took what is clear for black, a bright
/// line round all that was drawn, and its Amount in 64ths. Find Edges, and an
/// emboss that stood here, had come to the same on the sources told for them,
/// Sobel's two threes by three and a difference towards the light, and are
/// set up anew since 2026-12-28 (🗣️유저, -Q1 of it) — the emboss as a surface
/// lit (`PaintedRelief`).
///
/// ⛔Nothing here runs one: the eyedropper reads one pixel, which cannot
/// reach the ones beside it.
library;

import 'dart:math' as math;

import 'depth_within.dart';
import 'disc_spread.dart';

/// Which law: the engine's kernel for each (`composite_tree_plan.dart`).
enum RoundLawKind {
  /// `sharpen.wgsl`.
  sharpen,

  /// `edges.wgsl`.
  edges,

  /// `disc.wgsl`.
  disc,

  /// `depth.wgsl`.
  depth,

  /// `covered.wgsl`.
  covered,
}

/// One of them, as an effect sets it.
final class RoundLaw {
  const RoundLaw._(
    this.kind,
    this.words, {
    this.right = 1,
    this.down = 1,
    this.surely = 0,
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

  /// How unlike the picture is on either side of each pixel, of the picture
  /// as OKLab has it (`in_lab.wgsl`): dark lines on white, or [inverted]
  /// light ones on black.
  RoundLaw.edges({required bool inverted})
    : this._(RoundLawKind.edges, [_yes(inverted), _asUnlike]);

  /// How many times as dark as its two sides are unlike a line is, black to
  /// white all there is: a drawn colour and its shadow lie an eighth of that
  /// apart or so, and the line between them is to be read as one.
  static const int _asUnlike = 4;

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
        surely: surelyBy(disc),
        holdsThePaper: false,
      );

  /// Whether it lets a picture go past where it ends, or keeps it within:
  /// null where it does neither.
  bool? get grows =>
      kind == RoundLawKind.disc ? words.first == _yes(true) : null;

  /// What tells how deep within its picture each pixel lies: how much of each
  /// that covers, what is fainter than two and a half of a byte's 255 taken
  /// for clear, as a tile has it and a plane; and by that the steps of
  /// [depth].
  static List<RoundLaw> within(DepthWithin depth) => [
    const RoundLaw._(
      RoundLawKind.covered,
      [643],
      right: 2,
      down: 2,
      holdsThePaper: false,
    ),
    for (final (:look, :count, :apart) in depth.steps)
      RoundLaw._(
        RoundLawKind.depth,
        [depth.pixel, count, apart, look.index],
        right: switch (look) {
          DepthLook.covered || DepthLook.down => 0,
          DepthLook.stretch => count,
          DepthLook.across => count + apart ~/ 2,
        },
        down: switch (look) {
          DepthLook.covered || DepthLook.down => count * apart,
          DepthLook.stretch || DepthLook.across => 0,
        },
        holdsThePaper: false,
      ),
  ];

  /// What the kernels count once as.
  static const int _once = 4096;

  static int _yes(bool it) => it ? 1 : 0;

  final RoundLawKind kind;

  /// The law as its kernel reads it (the kernel's head has the layout) —
  /// after the paper's four, where it [holdsThePaper].
  final List<int> words;

  /// How many pixels away it reads, either way across and either way down.
  final int right;
  final int down;

  /// How many it carries an edge by at the least, level or upright
  /// ([grows]): none where it carries none.
  final int surely;

  /// Whether the paper's edge stands in for what lies past it.
  final bool holdsThePaper;
}
