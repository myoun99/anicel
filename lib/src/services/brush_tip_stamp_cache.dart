import 'dart:math' as math;
import 'dart:typed_data';

import '../core/lru.dart';
import '../models/brush_dab.dart';
import '../models/brush_tip_mask.dart';
import '../models/brush_tip_shape.dart';
import 'mark_under_a_pixel.dart';

/// The prerendered tip-stamp cache (R20-B — the CSP/Photoshop brush
/// architecture): every ANALYTIC tip renders ONCE per quantized parameter
/// set into a raster coverage mask, and dabs are REWRITTEN at generation
/// time to consume that mask as an unrotated [BrushTipMask].
///
/// Why this shape:
///  - Rotation is baked into the mask (1° steps), so every dab —
///    including direction-following rotated raster tips, previously the
///    slow per-pixel-rotation path — rides the fast unrotated-lattice
///    path in the rasterizers (and the C kernel that stood then), with
///    NO engine changes.
///    ↩️Not raster tips any more — see below.
///  - Subpixel placement needs no phase quantization: the existing
///    bilinear lattice sampling shifts the mask continuously.
///  - live == commit parity holds by construction: dabs resolve ONCE at
///    generation (the same place stroke dynamics run), and the resolved
///    dab is what the overlay rasterizer, the commit materializer, undo
///    replay and the .anicel all see.
///
/// 🚨★★★A RASTER TIP IS NOT BAKED — the kernels sample it where it is,
/// under the dab's own angle and roundness (board F-251, 2026-10-01,
/// measured). Baking one costs its SOURCE's resolution per 1° of angle: a
/// 6px dab of a 256px tip rendered 65,536 texels and uploaded 512KB, and
/// with a random or stroke-following angle nearly every dab missed — 227
/// such masks fill the whole budget — so the user's TVPaint pencil spent
/// ~3ms a dab. Sampled in place the same dab costs ~10µs, at the source's
/// full detail (one resample, not two), and keeps its CORNERS: the baked
/// mask held only the dab's axis-aligned box, so a rotated tip lost
/// whatever reached past it. ⛔Do not buy the speed back by baking at a
/// lower resolution — that was measured too, and the grain went with it.
/// 🚨★★★NOR IS A ROUND TIP, since 2026-10-25 — it is its profile
/// ([resolveDab] has why), so a square is all this still bakes.
///
/// Quantization (user-approved: stroke bytes may change vs the old
/// direct-analytic path): size 1/16 px steps up to 64 px then ~1.1%
/// log steps ([quantizeSizeStep] has why); hardness/roundness 1/128 steps; angle 1° steps — and none
/// for a circle, whose stamp is the same at every angle.
class BrushTipStampCache {
  BrushTipStampCache({this.byteBudget = defaultByteBudget});

  /// What a cache holds at the automatic allowance — the memory tab
  /// scales it ([CacheBudgets.brushTips]).
  static const int defaultByteBudget = 128 * 1024 * 1024;

  static final BrushTipStampCache instance = BrushTipStampCache();

  /// Resolved-mask id prefix — marks a dab as already cache-resolved
  /// (resolution is idempotent).
  static const String resolvedIdPrefix = 'tipstamp|';

  /// LRU byte budget for rendered masks. A mask costs `size² × 5` bytes
  /// resident ([_maskCost]).
  int byteBudget;

  late final Lru<String, BrushTipMask> _masks = Lru(
    limit: () => byteBudget,
    costOf: _maskCost,
  );

  int get residentBytes => _masks.held;
  int get entryCount => _masks.length;

  /// Rewrites an analytic [raw] dab to the form it is laid in: a round tip
  /// quantized (below), a square to its prerendered mask with
  /// `angleDegrees: 0` and `roundness: 1`. A dab that already carries a
  /// mask — a raster tip, or one this cache resolved — and a stamp dab
  /// (lift/fill pixels) pass through untouched, but for a size under a
  /// pixel ([liftedToOnePixel] — every dab a stroke lays comes through
  /// here).
  ///
  /// A dab of no size passes through too: it lays nothing
  /// (`dirtyRegionForBrushDab`), and the lift leaves it as it is — 「nothing
  /// here says what it is」 (`markUnderAPixel`). ↩️Till 2026-11-12 its size
  /// went on to the smallest step ([quantizeSizeStep]'s floor, from before
  /// a mark under a pixel was lifted to one): a quarter of a pixel then, at the
  /// dab's whole opacity, a speck where a pen's pressure — or a vector
  /// line's width (`clipVectorTiles`) — came to nothing.
  BrushDab resolveDab(BrushDab raw) {
    final dab = liftedToOnePixel(raw);
    if (dab.stamp != null || dab.tipMask != null || dab.size <= 0.0) {
      return dab;
    }
    final sizeQ = quantizeSizeStep(dab.size);
    final size = dequantizeSize(sizeQ);
    final hardnessQ = (dab.hardness.clamp(0.0, 1.0) * 128).round();
    if (dab.tipShape == BrushTipShape.round) {
      // 🚨★★★A ROUND TIP IS NOT BAKED — it is its profile, read along its
      // radius ([RoundTipProfile]), and its pile beside it (board
      // a-one-pixel-dab-drops-out-by-where-it-lies Q4, 2026-10-25): a stamp
      // a texel a pixel, sampled bilinearly, blurred the profile a second
      // time (measured there). What it is quantized by is what keys its
      // profile; its roundness and angle turn the pixel into its space and
      // are left as they are.
      final hardness = hardnessQ / 128.0;
      return size == dab.size && hardness == dab.hardness
          ? dab
          : dab.copyWith(size: size, hardness: hardness);
    }
    final roundnessQ = (dab.roundness.clamp(0.0, 1.0) * 128).round().clamp(
      1,
      128,
    );
    final angleQ = ((dab.angleDegrees.round() % 360) + 360) % 360;
    final key =
        '${resolvedIdPrefix}analytic:${dab.tipShape.name}'
        '|$sizeQ|$hardnessQ|$roundnessQ|$angleQ';

    final mask = _masks.resolve(
      key,
      () => _render(key: key, size: size),
    );

    return dab.copyWith(
      size: size,
      tipMask: mask,
      angleDegrees: 0.0,
      roundness: 1.0,
    );
  }

  List<BrushDab> resolveDabs(List<BrushDab> dabs) {
    if (dabs.isEmpty) {
      return dabs;
    }
    return [for (final dab in dabs) resolveDab(dab)];
  }

  /// What [mask] holds in RAM while it lives: its alpha, a byte a texel
  /// ([BrushTipMask.alpha]), and the engine's words of it once a stroke
  /// has laid it, four bytes a texel (`GpuDabTexture` — the rasterizer
  /// keeps it with the mask, rust `kernels/dab` `Texture.words`). ↩️Till
  /// 2026-12-03 nine: the alpha and the Float64 copy a mask kept beside it
  /// (F-627 — [alphaByteOnUnit] says why it went), the engine's
  /// words weighed by none.
  static int _maskCost(BrushTipMask mask) => mask.size * mask.size * 5;

  /// Size quantizer: 1/16 px steps up to 64 px, then ~1.1% relative log
  /// steps — fine enough that a pen's pressure is seen to widen a line and
  /// not to step it, coarse enough that a stroke meets a size again.
  ///
  /// 🔬A line drawn as the pressure rose evenly, both read at 100% (검증/
  /// 서피스 2026-12-30, card a-strokes-look-is-held-against-clip-studio): the
  /// widest step of its width was 0.06 px in Clip Studio at 10 px, and 0.26
  /// here. ↩️The step was a quarter of a pixel till then, from when every
  /// round tip was a stamp of its own (2026-07); it is a table along its
  /// radius now, 4 µs to make.
  static int quantizeSizeStep(double size) {
    final clamped = size.clamp(1.0 / _stepsAPixel, 1e6);
    if (clamped <= _evenUpTo) {
      return (clamped * _stepsAPixel).round();
    }
    return _evenSteps +
        (_stepsAnOctave * (math.log(clamped / _evenUpTo) / math.ln2)).round();
  }

  static double dequantizeSize(int step) {
    if (step <= _evenSteps) {
      return step / _stepsAPixel;
    }
    return _evenUpTo *
        math.pow(2.0, (step - _evenSteps) / _stepsAnOctave).toDouble();
  }

  static const int _stepsAPixel = 16;
  static const int _evenUpTo = 64;
  static const int _evenSteps = _evenUpTo * _stepsAPixel;
  static const int _stepsAnOctave = 64;

  /// One cache mask: a square tip baked whole, every texel 255 — its
  /// bounds are its edge, read as the engine reads a picture's square
  /// (dab.wgsl `dab_tip`); its anti-alias step is the dab's to lay
  /// (`brushDabEdgeLaw`).
  ///
  /// ↩️Till 2026-12-17 each texel asked the CPU's read of a tip
  /// (`tipCoverageAt`) at the canvas offset the engine maps it to. A
  /// square answered 1 wherever it was asked — a dab refuses a turned or
  /// squashed one, and its hardness was never a square's — and a round tip
  /// is not baked (its profile, above), so that was every answer the bake
  /// ever had; the read went when only tests read it otherwise.
  BrushTipMask _render({required String key, required double size}) {
    // ≈1 texel per canvas pixel, CAPPED for huge brushes (R21): a 1000px
    // tip at full resolution meant a ~1M-texel render (plus an 8MB
    // Float64 table and an 8MB engine upload) PER cache miss, on the UI
    // thread, and pressure-driven size sweeps miss constantly — the
    // reported 8K/1000px stall. Above the cap the bilinear lattice
    // upsamples the mask; an analytic tip's edge softens by at most
    // ~radius/cap pixels (≈2px at 1000px — the CSP/PS big-brush
    // contract).
    final maskSize = (size.ceil() + 2).clamp(4, 256);
    final texels = maskSize * maskSize;
    return BrushTipMask(
      id: key,
      size: maskSize,
      alpha: Uint8List(texels)..fillRange(0, texels, 255),
    );
  }
}
