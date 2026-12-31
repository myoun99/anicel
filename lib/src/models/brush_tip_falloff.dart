import 'dart:math' as math;

/// How a round tip softens from its middle out to its rim, its hardness
/// under one: what the brush carries, whatever it came from.
enum BrushTipFalloff {
  /// Straight, from the hardness's share of the radius to the radius.
  ramp,

  /// By Clip Studio's curve, which starts further in and goes on past the
  /// size — half as far again at the softest.
  ///
  /// 📏Read off its stamps (검증/메인PC 2026-12-31, card
  /// every-column-of-a-clip-studio-brush-is-measured-or-guessed): 200 px at
  /// ten hardnesses, every pixel from the middle out, within 0.7 of 255, and
  /// within 1.2 at others. The numbers are a fit, not its code. ↩️Read as
  /// [ramp], a stamp of half hardness stood at 50 of 255 nine tenths of the
  /// way out, where Clip Studio's stands at 94.
  ///
  /// Under the anti-alias step's ramp ([BrushTipEdge.piling]), the one times
  /// the other, a hard tip too — and all of it piles. ↩️Given the edge of
  /// [ramp]'s, which does not pile, a hard stamp stood whole to a pixel of its
  /// rim: strokes looked alike, and a spray, whose stamps lie apart, laid a
  /// quarter more than Clip Studio's.
  soft;

  /// Whether a tip of [hardness] softens by the curve.
  bool isSoftAt(double hardness) => this == soft && hardness < 1.0;

  /// From where to where a [soft] tip of [hardness] falls from whole to
  /// nothing, of its radius: from under 0 where its middle is not whole.
  static ({double from, double to}) curveAt(double hardness) {
    final softness = 1.0 - math.max(hardness, 0.01);
    return (
      from: 1.0 - softness * (0.808 + 0.64 * softness),
      to: 1.0 + softness / 2,
    );
  }

  /// How far a tip of [hardness] lays anything, of its radius.
  double reachAt(double hardness) =>
      isSoftAt(hardness) ? curveAt(hardness).to : 1.0;

  /// [json]'s, as [toJson] wrote it into a brush's or a dab's.
  static BrushTipFalloff fromJson(Map<String, dynamic> json) =>
      json['falloff'] == soft.name ? soft : ramp;

  /// Off [ramp] only: a brush saved before it reads and writes as it did.
  Map<String, dynamic> toJson() => switch (this) {
    ramp => const {},
    soft => {'falloff': name},
  };
}
