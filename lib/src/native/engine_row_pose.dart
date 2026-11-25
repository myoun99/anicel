import 'dart:ui' as ui;

import 'package:gpu_engine/gpu_engine.dart';

import '../core/display_filter.dart';
import '../services/guide_geometry.dart' show GuideTransform;

/// The engine's sampling for [quality], the display's law's answer
/// ([filterQualityForDisplayScale]), as Flutter samples by it: `none` is
/// its Nearest, `low` its Bilinear, and `medium` — a mip chain's, which
/// the engine's one picture has none of — its Blend, a tent as wide as a
/// pixel spans.
///
/// 🗣️유저 2026-11-25 (card the-galaxy-tab-canvas-went-slow-on-build-1095
/// Q16, 「50% ~ 100% 는 쌍선형으로 바꾼다」). ↩️`low` was Blend too from
/// I-120 11-08 00:00 (브러시/렌더링) — a tent read 5.5 source pixels a
/// screen pixel at x0.85 where Flutter's had read four, and a full screen
/// at x0.63 took the GPU a quarter longer for it (RTX 4080, 11-25).
GpuSampling gpuSamplingOf(ui.FilterQuality quality) => switch (quality) {
  ui.FilterQuality.none => GpuSampling.nearest,
  ui.FilterQuality.low => GpuSampling.bilinear,
  ui.FilterQuality.medium || ui.FilterQuality.high => GpuSampling.blend,
};

/// How a row is laid at the canvas's own resolution, one of its pixels a
/// canvas pixel, whatever its pose (🗣️I-120-Q26 · Q28 — a picture baked
/// as the canvas shows it): the canvas's rows and a picture baked onto a
/// cel ask it alike.
GpuSampling get canvasResolutionSampling =>
    gpuSamplingOf(filterQualityForDisplayScale(1));

/// [inverse] — a canvas pixel to a row's own — as the nine a row is posed
/// by ([GpuPlan.row]), row-major with the homogeneous row last.
List<double> gpuRowInverse(GuideTransform inverse) {
  final GuideTransform(:a, :b, :c, :d, :tx, :ty) = inverse;
  return [a, c, tx, b, d, ty, 0, 0, 1];
}
