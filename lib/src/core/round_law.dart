/// A LAW THAT MAKES EACH PIXEL OF THE ONES A LITTLE WAY ROUND IT — fx
/// Sharpen, Find Edges, Emboss and Color Emboss —, as the numbers the
/// engine's kernels take (rust/src/kernels/effects/blur/round.wgsl).
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, on
/// what-reads-round-a-pixel-joins-the-fx-list).
///
/// ⛔Nothing here runs one: the eyedropper reads one pixel, which cannot
/// reach the ones beside it.
library;

import 'turn_trig.dart';

/// Which law: the engine's kernel for each (`composite_tree_plan.dart`).
enum RoundLawKind {
  /// `sharpen.wgsl`.
  sharpen,

  /// `edges.wgsl`.
  edges,

  /// `emboss.wgsl`.
  emboss,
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

  /// A pixel taken from the four beside it: by as many 64ths of what it is
  /// apart from them as [amount] says.
  RoundLaw.sharpen(double amount)
    : this._(
        RoundLawKind.sharpen,
        [(amount * _once / 64).round()],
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
