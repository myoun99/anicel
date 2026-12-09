enum BrushTipShape {
  round,
  square;

  String toJson() => name;

  /// [toJson] read back — and a shape this build has no word for, or none
  /// written, read as [round]: what the writer leaves out
  /// (`BrushDab.toJson`). 🗣️An unknown value of a field reads as that
  /// field's default (card files-open-across-versions-from-the-public-
  /// release ⓒ2, 유저 12-09: a newer Anicel's file opens in an older one).
  static BrushTipShape fromJson(Object? json) =>
      values.asNameMap()[json] ?? round;
}
