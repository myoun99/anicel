/// How the corners' radius is told ([CornerRoundness.by]).
enum CornerRoundnessBy {
  /// 「비율」 — how near the roundest its outline can be, as a per cent of
  /// twice that radius: 50 is the roundest — a rectangle's shorter side a
  /// half circle, a regular polygon its inscribed circle.
  ratio,

  /// 「길이」 — the radius itself, in canvas pixels.
  length,
}

/// How round the shape tool's rectangle — and its regular polygon — draws
/// its corners.
///
/// 🗣️I-190-Q1 (유저 2026-12-04): 「클립 스튜디오처럼 — 지정 방식(비율 | 길이)
/// + 값」 — the way it is told, and its value: a per cent that follows the
/// shape's size (「50% = 짧은 변 쪽이 반원」), or a radius in pixels that
/// does not. Each way keeps its own value, so turning from one to the other
/// never reads 30 per cent as 30 pixels.
///
/// 🗣️I-190-Q3 (유저 2026-12-04): the regular polygon takes it 「사각형과 같은
/// 법으로」. So the per cent is of the ROUNDEST radius the outline can take
/// — where neighbouring corners meet ([radiusFor]): on a rectangle that is
/// half its shorter side, so 「50% = 짧은 변 쪽이 반원」 reads as it did.
/// ↩️It was a per cent of the shorter side, the rectangle's alone.
class CornerRoundness {
  const CornerRoundness({
    this.by = CornerRoundnessBy.length,
    this.ratio = 0,
    this.length = 0,
  });

  /// Corners that are corners: no radius either way.
  static const CornerRoundness sharp = CornerRoundness();

  /// The roundest [ratio]: the outline as round as it goes.
  static const double mostRatio = 50;

  /// The longest [length], in canvas pixels.
  static const double mostLength = 500;

  final CornerRoundnessBy by;

  /// 0 to [mostRatio] — told [by] ratio ([CornerRoundnessBy.ratio]).
  final double ratio;

  /// The radius in canvas pixels, 0 to [mostLength] — told [by] length.
  final double length;

  /// The radius told for an outline whose corners meet at [roundest] —
  /// the radius past which neighbouring corners would overlap. The outline
  /// stops a longer one there (`CanvasSelectionShape.roundedPolygon`).
  double radiusFor(double roundest) => switch (by) {
    CornerRoundnessBy.ratio => roundest * ratio / mostRatio,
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
