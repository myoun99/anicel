/// The shapes a fill's gradient takes — 유저 답 I-160-Q4 「직선 + 원형」, the
/// two Clip Studio and Photoshop share.
enum FillGradientShape { linear, radial }

/// What a fill's gradient runs to from the main colour — 유저 답 I-160-Q3
/// (「애초에 앱에 서브색있음. 그거로하거나 투명으로하거나 여러설정가능하게.
/// 클튜나 포토샵 참고」): the two Clip Studio (メインカラー→サブカラー ·
/// 描画色→透明色) and Photoshop (foreground → background · foreground →
/// transparent) share.
enum FillGradientEnd { sub, transparent }

/// A fill's gradient knobs (I-160): with [enabled], a fill's press picks
/// the range and the next press lays a gradient across it, from where it
/// lands to where it lifts.
///
/// Each tool that fills keeps its own (🗣️I-190-Q6: 「설정자체를 같이쓰는건
/// 별로인거아닌가 … 도구가 다르니까 다르게 두는게 보통」 · Q8 「타일마다 전부
/// 따로」): the fill tool's tiles in their `FloodFillOptions`, the shape
/// tool's in its `ShapeToolOptions` — the same knobs, laid by the same
/// code (`FillGradient`).
class FillGradientOptions {
  const FillGradientOptions({
    this.enabled = false,
    this.end = FillGradientEnd.sub,
    this.reversed = false,
    this.shape = FillGradientShape.linear,
  });

  final bool enabled;
  final FillGradientEnd end;

  /// The two colours swapped — Photoshop's Reverse.
  final bool reversed;
  final FillGradientShape shape;

  FillGradientOptions copyWith({
    bool? enabled,
    FillGradientEnd? end,
    bool? reversed,
    FillGradientShape? shape,
  }) => FillGradientOptions(
    enabled: enabled ?? this.enabled,
    end: end ?? this.end,
    reversed: reversed ?? this.reversed,
    shape: shape ?? this.shape,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'end': end.name,
    'reversed': reversed,
    'shape': shape.name,
  };

  /// What [json] says — each part it does not say, or says as nothing this
  /// build reads, as a gradient nobody has set has it.
  static FillGradientOptions fromJson(Object? json) {
    const fresh = FillGradientOptions();
    if (json is! Map) {
      return fresh;
    }
    final enabled = json['enabled'];
    final reversed = json['reversed'];
    return fresh.copyWith(
      enabled: enabled is bool ? enabled : null,
      end: FillGradientEnd.values.asNameMap()[json['end']],
      reversed: reversed is bool ? reversed : null,
      shape: FillGradientShape.values.asNameMap()[json['shape']],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FillGradientOptions &&
      other.enabled == enabled &&
      other.end == end &&
      other.reversed == reversed &&
      other.shape == shape;

  @override
  int get hashCode => Object.hash(enabled, end, reversed, shape);
}
