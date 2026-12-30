/// WHAT OF A PAPER HOLDS ITS PICTURE STILL while a wave or a noise moves its
/// pixels: a pixel keeps less and less of its move towards there, and none of
/// it there, with no crease at either end (3p² − 2p³). As the engine's kernel
/// takes it (rust/src/kernels/effects/blur/kept.wgsl).
library;

import 'dart:math' as math;
import 'dart:ui' show Rect;

/// What holds it, in the order the fx list's Pinning menus have them.
enum Pinning {
  none,
  allEdges(left: true, top: true, right: true, bottom: true),
  center,
  leftEdge(left: true),
  topEdge(top: true),
  rightEdge(right: true),
  bottomEdge(bottom: true),
  horizontalEdges(top: true, bottom: true),
  verticalEdges(left: true, right: true);

  const Pinning({
    this.left = false,
    this.top = false,
    this.right = false,
    this.bottom = false,
  });

  final bool left;
  final bool top;
  final bool right;
  final bool bottom;
}

final class LetGo {
  const LetGo._(this.sides, this.words);

  /// Nothing let go of.
  static const LetGo none = LetGo._(0, [0, 0, 0, 0, 0, 0]);

  /// Let go of towards the [pins] of [paper]: whole again [over] pixels from
  /// them, across and down, or half the paper where that is less.
  factory LetGo.towards(
    Rect paper,
    Pinning pins, {
    required (double, double) over,
  }) {
    if (pins == Pinning.none) {
      return none;
    }
    final isMiddle = pins == Pinning.center;
    final (across, down) = (
      math.min(over.$1, paper.width / 2),
      math.min(over.$2, paper.height / 2),
    );
    final (right, below) = isMiddle
        ? (math.min(across, down), math.min(across, down))
        : (across, down);
    final first = isMiddle ? paper.center : paper.topLeft;
    final last = isMiddle ? null : paper.bottomRight;
    int parts(double pixels) => ((pixels - 0.5) * 1024).round();
    int each(double pixels) => ((1 << 24) / pixels).round();
    return LetGo._(
      isMiddle
          ? 256
          : (pins.left ? 16 : 0) |
                (pins.top ? 32 : 0) |
                (pins.right ? 64 : 0) |
                (pins.bottom ? 128 : 0),
      List.unmodifiable([
        parts(first.dx),
        parts(first.dy),
        if (last == null) 0 else parts(last.dx),
        if (last == null) 0 else parts(last.dy),
        each(right),
        each(below),
      ]),
    );
  }

  /// The kernel's bits: which of the paper's sides, or its middle.
  final int sides;

  /// Where that lies and how much of its whole each pixel from there is, as
  /// the kernel has them.
  final List<int> words;
}
