/// How a paper's brightness and contrast change it (`brushTipMaskWithLevels`):
/// what the brush carries, whatever it came from.
enum BrushPaperLevels {
  /// The brightness draws the paper towards white or black by its share, and
  /// the contrast spreads it about the middle by as much more.
  scaled,

  /// Clip Studio's: the brightness moves the paper by half of itself, and the
  /// contrast spreads it about the middle by `1 / (1 - contrast)`, or by
  /// `1 + contrast` under none.
  ///
  /// 📏A stamp with the paper against one without, each pixel within one of
  /// 255 (검증/메인PC 2026-12-31, card every-column-of-a-clip-studio-brush-
  /// is-measured-or-guessed). ↩️Read as [scaled], a paper at a brightness of
  /// 75 kept a quarter of its grain where Clip Studio's keeps the deepest of
  /// it whole.
  shifted,

  /// [shifted], and Clip Studio's 濃度強調 over it: the paper spread about its
  /// own mean by ten times the density, which goes there and not to how much
  /// of the paper the stamp takes ([BrushShape.stampTextureDensity]). Under
  /// 高さ, whose density is a depth, it does nothing. Same measure; ↩️it was
  /// not read, and a brush that has it came in with no grain to see.
  stressed;

  /// [json]'s, as [toJson] wrote it into a brush's.
  static BrushPaperLevels fromJson(Map<String, dynamic> json) =>
      values.asNameMap()[json['textureLevels']] ?? scaled;

  /// Off [scaled] only: a brush saved before it reads and writes as it did.
  Map<String, dynamic> toJson() => switch (this) {
    scaled => const {},
    shifted || stressed => {'textureLevels': name},
  };
}
