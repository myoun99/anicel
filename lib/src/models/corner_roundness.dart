import 'dart:math' as math;

/// How the corners' radius is told ([CornerRoundness.by]).
enum CornerRoundnessBy {
  /// 「비율」 — per cent of the rectangle's shorter side: 50 makes that side
  /// a half circle.
  ratio,

  /// 「길이」 — the radius itself, in canvas pixels.
  length,
}

/// How round the shape tool's rectangle draws its corners.
///
/// 🗣️I-190-Q1 (유저 2026-12-04): 「클립 스튜디오처럼 — 지정 방식(비율 | 길이)
/// + 값」 — the way it is told, and its value: a per cent of the shorter side
/// that follows the rectangle's size (「50% = 짧은 변 쪽이 반원」), or a
/// radius in pixels that does not. Each way keeps its own value, so turning
/// from one to the other never reads 30 per cent as 30 pixels.
class CornerRoundness {
  const CornerRoundness({
    this.by = CornerRoundnessBy.length,
    this.ratio = 0,
    this.length = 0,
  });

  /// Corners that are corners: no radius either way.
  static const CornerRoundness sharp = CornerRoundness();

  /// The roundest [ratio]: the shorter side a half circle.
  static const double mostRatio = 50;

  /// The longest [length], in canvas pixels.
  static const double mostLength = 500;

  final CornerRoundnessBy by;

  /// Per cent of the shorter side, 0 to [mostRatio] — told [by] ratio.
  final double ratio;

  /// The radius in canvas pixels, 0 to [mostLength] — told [by] length.
  final double length;

  /// The radius told for the corners of a [width] × [height] rectangle.
  /// The outline stops it at half the shorter side, where two corners meet
  /// (`CanvasSelectionShape.roundedRect`).
  double radiusFor(double width, double height) => switch (by) {
    CornerRoundnessBy.ratio =>
      math.min(width.abs(), height.abs()) * ratio / 100,
    CornerRoundnessBy.length => length,
  };

  /// The value [by] tells.
  double get value => switch (by) {
    CornerRoundnessBy.ratio => ratio,
    CornerRoundnessBy.length => length,
  };

  /// This roundness with the value [by] tells set to [value] — the other
  /// way's kept as it was.
  CornerRoundness withValue(double value) => switch (by) {
    CornerRoundnessBy.ratio => copyWith(ratio: value),
    CornerRoundnessBy.length => copyWith(length: value),
  };

  CornerRoundness copyWith({
    CornerRoundnessBy? by,
    double? ratio,
    double? length,
  }) => CornerRoundness(
    by: by ?? this.by,
    ratio: (ratio ?? this.ratio).clamp(0, mostRatio).toDouble(),
    length: (length ?? this.length).clamp(0, mostLength).toDouble(),
  );

  Map<String, Object?> toJson() => {
    'by': by.name,
    'ratio': ratio,
    'length': length,
  };

  /// What [json] says — each part it does not say, or says as nothing this
  /// build reads, as [sharp] has it.
  static CornerRoundness fromJson(Object? json) {
    if (json is! Map) {
      return sharp;
    }
    final ratio = json['ratio'];
    final length = json['length'];
    return sharp.copyWith(
      by: CornerRoundnessBy.values.asNameMap()[json['by']],
      ratio: ratio is num ? ratio.toDouble() : null,
      length: length is num ? length.toDouble() : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CornerRoundness &&
      other.by == by &&
      other.ratio == ratio &&
      other.length == length;

  @override
  int get hashCode => Object.hash(by, ratio, length);
}
