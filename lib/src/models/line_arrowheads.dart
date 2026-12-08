/// Which ends of the shape tool's line carry a head ([LineArrowheads.ends]).
enum ArrowEnds {
  /// A line, as it always was.
  none,

  /// 「시작」 — where the drag went down.
  start,

  /// 「끝」 — where the hand let go.
  end,

  /// 「양쪽」 — both.
  both,
}

/// The heads the shape tool's line is drawn with.
///
/// 🗣️I-190-Q7 (유저 2026-12-04): 「직선에 화살촉(시작 · 끝 · 양쪽)」 — the
/// line tile's 「화살촉」 row, and a size; the 「일반」 line lays its heads as
/// the area it is, the brush type with the brush in hand
/// (`arrowLinePath` — one path for both).
class LineArrowheads {
  const LineArrowheads({this.ends = ArrowEnds.none, this.size = defaultSize});

  /// A line with no heads.
  static const LineArrowheads none = LineArrowheads();

  /// A head's length before anyone has set one, in canvas pixels.
  static const double defaultSize = 20;

  /// The shortest and longest head, in canvas pixels.
  static const double leastSize = 1;
  static const double mostSize = 500;

  final ArrowEnds ends;

  /// How long a head is, from its point to its base, in canvas pixels —
  /// and as long, at most, as the line it stands on lets it be
  /// (`arrowLinePath`).
  final double size;

  /// Whether the line's start carries a head.
  bool get atStart => ends == ArrowEnds.start || ends == ArrowEnds.both;

  /// Whether the line's end carries a head.
  bool get atEnd => ends == ArrowEnds.end || ends == ArrowEnds.both;

  LineArrowheads copyWith({ArrowEnds? ends, double? size}) => LineArrowheads(
    ends: ends ?? this.ends,
    size: (size ?? this.size).clamp(leastSize, mostSize).toDouble(),
  );

  Map<String, Object?> toJson() => {'ends': ends.name, 'size': size};

  /// What [json] says — each part it does not say, or says as nothing this
  /// build reads, as [none] has it.
  static LineArrowheads fromJson(Object? json) {
    if (json is! Map) {
      return none;
    }
    final size = json['size'];
    return none.copyWith(
      ends: ArrowEnds.values.asNameMap()[json['ends']],
      size: size is num && size.isFinite ? size.toDouble() : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LineArrowheads && other.ends == ends && other.size == size;

  @override
  int get hashCode => Object.hash(ends, size);
}
