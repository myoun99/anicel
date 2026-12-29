/// A LAW THAT READS EACH PIXEL OF A PICTURE FROM ANOTHER PLACE — what the fx
/// list has under Distort —, as the numbers its kernel in the engine takes
/// (rust/src/kernels/effects/blur/): the picture moved about a centre or
/// along a line, laid whole somewhere else, over and over, or bent round.
///
/// ⛔Nothing here moves a pixel: the eyedropper reads one, which cannot
/// reach another.
library;

import 'dart:ui' show Rect;

/// Which law: the engine's kernel for each (`composite_tree_plan.dart`).
enum PlaceLawKind {
  /// `moved.wgsl`, `moved_about.dart`.
  moved,

  /// `placed.wgsl`, `placed_picture.dart`.
  placed,

  /// `tiled.wgsl`, `tiled_wall.dart`.
  tiled,

  /// `polar.wgsl`, `polar_turn.dart`.
  polar,

  /// `rows.wgsl`, `picture_by_rows.dart`.
  rows,

  /// `stirred.wgsl`, `stirred_about.dart`.
  stirred,

  /// `warped.wgsl`, `warped_patch.dart`.
  warped,
}

/// One of them, as an effect sets it on a paper.
abstract interface class PlaceLaw {
  PlaceLawKind get kind;

  /// The law as its kernel reads it (the kernel's head has the layout).
  List<int> get words;

  /// As far as what is [drawn] may show: there, and where it is laid.
  Rect past(Rect drawn);

  /// What says what [shows]: that itself, and where it is read from.
  Rect takes(Rect shows);
}

/// All there is to see round [paper]: the widest pasteboard.
Rect widestPasteboardOf(Rect paper) => Rect.fromLTRB(
  paper.left - paper.width,
  paper.top - paper.height,
  paper.right + paper.width,
  paper.bottom + paper.height,
);

/// The whole pixels any of [rect] lies on.
Rect wholePixelsOver(Rect rect) => Rect.fromLTRB(
  rect.left.floorToDouble(),
  rect.top.floorToDouble(),
  rect.right.ceilToDouble(),
  rect.bottom.ceilToDouble(),
);

/// What a kernel is told it [lays] — one pixel of [paper]'s where that holds
/// none: its rectangle holds one, and none of it shows but where that is
/// asked.
Rect somethingOf(Rect lays, Rect paper) => lays.isEmpty
    ? Rect.fromLTWH(paper.left, paper.top, 1, 1)
    : lays;

/// [sides] of whole pixels, as the kernels count a rectangle's.
List<int> sidesOf(Rect sides) => [
  sides.left.round(),
  sides.top.round(),
  sides.right.round(),
  sides.bottom.round(),
];

/// A number of 64 bits as two of a kernel's words, the low one first.
List<int> wordPairOf(int number) => [
  number & 0xffffffff,
  number >> 32 & 0xffffffff,
];
