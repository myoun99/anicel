import 'package:gpu_engine/gpu_engine.dart' show GpuGradient, GpuGradientShape;

import '../models/canvas_point.dart';
import '../models/fill_gradient_options.dart';

export '../models/fill_gradient_options.dart';

/// The gradient a fill's knobs lay ([FillGradientOptions]), as a drag
/// draws it — here, beside the gradient it makes, as the knobs themselves
/// went in among the models to be a shape tool's as well (I-190-Q6).
extension FillGradientBetween on FillGradientOptions {
  /// The gradient a drag from [from] to [to] lays, in [main] and the sub
  /// colour [sub]. ⚠️The clear end is [main] at no alpha, not black at none:
  /// the channels run straight, and a black one would darken the colour on
  /// its way out.
  FillGradient between(
    CanvasPoint from,
    CanvasPoint to, {
    required int main,
    required int sub,
  }) {
    final far = switch (end) {
      FillGradientEnd.sub => sub,
      FillGradientEnd.transparent => main & 0x00FFFFFF,
    };
    return FillGradient(
      shape: shape,
      from: from,
      to: to,
      startColor: reversed ? far : main,
      endColor: reversed ? main : far,
    );
  }
}

/// One gradient laid across a fill's range: [startColor] at [from],
/// [endColor] at [to] and past it — and, along a line, [startColor] behind
/// [from].
final class FillGradient {
  FillGradient({
    required this.shape,
    required this.from,
    required this.to,
    required this.startColor,
    required this.endColor,
  });

  final FillGradientShape shape;
  final CanvasPoint from;
  final CanvasPoint to;

  /// Straight `0xAARRGGBB`.
  final int startColor;
  final int endColor;

  /// This gradient as the engine paints it ([GpuGradient]): each pixel the
  /// colour at its centre — along a line its projection, held to the two
  /// ends; in a circle its distance over the radius; a press that never
  /// moved its start colour whatever the shape (I-160-Q5) — each straight
  /// channel between the two, rounded.
  ///
  /// ↩️Till 2026-11-15 that was worked out here, a pixel at a time, at
  /// every frame a gradient was dragged (board `a-gradient-fill-preview-
  /// paints-its-range-on-the-cpu-every-frame`): the engine's stamp.wgsl is
  /// the one spelling of it now.
  GpuGradient get onEngine => GpuGradient(
    shape: switch (shape) {
      FillGradientShape.linear => GpuGradientShape.line,
      FillGradientShape.radial => GpuGradientShape.circle,
    },
    from: (from.x, from.y),
    to: (to.x, to.y),
    start: startColor,
    end: endColor,
  );

  @override
  bool operator ==(Object other) =>
      other is FillGradient &&
      other.shape == shape &&
      other.from == from &&
      other.to == to &&
      other.startColor == startColor &&
      other.endColor == endColor;

  @override
  int get hashCode => Object.hash(shape, from, to, startColor, endColor);
}
