/// HOW DEEP WITHIN ITS PICTURE EACH PIXEL LIES, as the engine is told to work
/// it out (rust/src/kernels/effects/blur/depth.wgsl, which has where it is
/// from): what fx Roughen Edges eats a picture's edges by.
library;

import 'dart:math' as math;

/// What one step of it does, numbered as its kernel does.
enum DepthLook {
  /// Down the columns, by how much of each pixel is covered.
  covered,

  /// And again, by what that put.
  down,

  /// The nearest of a stretch of a row.
  stretch,

  /// Along the rows, stretch by stretch.
  across,
}

/// One step: how many pixels it looks at either way, and how many each is
/// from the one before — or, [DepthLook.across], how far it looks, and how
/// long a stretch is.
typedef DepthStep = ({DepthLook look, int count, int apart});

/// Depths up to [most] pixels: past that one is as deep as any.
final class DepthWithin {
  const DepthWithin(this.most) : assert(most > 0 && most <= 1000);

  final double most;

  /// How many pixels away an edge as deep as that may lie.
  int get reach => (most + .5).ceil();

  /// How much a pixel of depth is of all a channel holds: an edge itself is
  /// half of one, as a pixel it goes through the middle of is half covered.
  int get pixel => 65535 ~/ reach;

  /// How far it looks at every pixel on the way: farther than that two steps
  /// more cost less than they save.
  ///
  /// 🔬A new project's canvas on the Surface Pro 11, beside other work
  /// (캔버스 베이스 2026-12-27, `what_the_formulas_cost`), every pixel looked
  /// at and in fewer: 15 pixels deep 24 and 16 ms where all of it is
  /// painted, 13 and 17 of a figure; 60 deep 85 and 32, 22 and 25; 500 deep
  /// 241 and 43, 20 and 24.
  static const int _near = 20;

  /// The steps that tell it, one after another: down each column, and along
  /// the rows. Of a far one, down each column by as many pixels one beside
  /// another as then lie that many apart, and by stretches of a row as long
  /// as there are stretches either way.
  List<DepthStep> get steps {
    if (reach <= _near) {
      return [
        (look: DepthLook.covered, count: reach, apart: 1),
        (look: DepthLook.across, count: reach, apart: 1),
      ];
    }
    final apart = math.sqrt(reach + 1).ceil();
    final half = math.sqrt(reach / 2).round();
    return [
      (look: DepthLook.covered, count: apart - 1, apart: 1),
      (look: DepthLook.down, count: reach ~/ apart, apart: apart),
      (look: DepthLook.stretch, count: half, apart: 1),
      (look: DepthLook.across, count: reach, apart: 2 * half + 1),
    ];
  }
}
