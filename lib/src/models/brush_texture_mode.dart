/// How a brush's paper texture meets the coverage of each dab — Clip
/// Studio's 紙質適用方法, Photoshop's texture Mode.
///
/// The first ten are Clip Studio's, in its menu's order, each by the law it
/// was measured to lay in Clip Studio itself (12-20, card
/// clip-studios-ten-paper-modes; dab.wgsl `dab_papered` has them). 🗣️유저
/// 12-19: 「기본적으로 다 클튜대로」. In the words below C is the coverage and
/// P the paper, drawn towards white by what the density leaves of it.
enum BrushTextureMode {
  /// 通常 — `C * (P + 0.5)`.
  normal,

  /// 乗算 — the paper darkens the coverage by its density:
  /// `coverage * ((1 - density) + density * sample)`. Every brush drew this
  /// and only this before F-451, so the dab's silhouette is always the
  /// tip's own.
  multiply,

  /// 減算 — `C + P - 1`.
  subtract,

  /// 比較 — the lesser of the two.
  compare,

  /// 輪郭 — `C + density * (C + P - 1)`, its P the paper as it is: the one
  /// whose density takes what the mode does, not the paper.
  outline,

  /// オーバーレイ, the coverage its backdrop.
  overlay,

  /// 覆い焼きカラー — `C / (1 - P)`.
  colorDodge,

  /// 焼き込みカラー — `1 - (1 - C) / P`.
  colorBurn,

  /// ハードミックス — `2 * C + P - 1`.
  hardMix,

  /// 高さ as Clip Studio lays it — `10 * density * C - P`, its P the paper
  /// as it is: the paper's dark fills first, and steeply. ⚠️Not [height],
  /// which is this app's own.
  clipHeight,

  /// This app's own 高さ — the paper's HEIGHT decides where the dab touches
  /// it: the texture's sample is how high the paper stands there, and the
  /// coverage times the density is how deep the dab reaches into it. Where
  /// the tip presses less — towards its rim — only the paper's peaks are
  /// reached, so the paper cuts into the silhouette itself (Clip Studio:
  /// 「ストロークの縁にだけ」).
  ///
  /// 🗣️F-451 (유저 2026-10-23): 「사각형을 지키면서 질감으로 얼버무리고
  /// 있는거고. 그런 실루엣적인 변화를 원함」 — the line a real pencil
  /// leaves misses a pixel here and there at its edge, and a multiplied
  /// texture never can.
  ///
  /// ↩️No built-in pencil wears it since F-456 (유저 2026-10-23: 「결여가
  /// 너무 일정함(같은부분 다시 그려도 결여된 픽셀이 안채워짐)」): a valley
  /// deeper than the reach takes nothing at all, so the same pixels stay
  /// bare however often a line is laid again. Their edges break by the
  /// faces they throw per dab instead (`BrushShape.tipsPerTurn`). The
  /// gouache wears it, that cost said (10-24): its dry brush is exactly a
  /// light touch reaching only the peaks.
  ///
  /// ⚠️THE DENSITY READS DIFFERENTLY HERE, as Photoshop's depth does under
  /// its Height mode: not how much of the paper shows, but how far the dab
  /// presses into it — at 0 it reaches nothing.
  height,

  // Photoshop's seven that Clip Studio has not, each by the law it was
  // measured to lay in Photoshop itself (12-20, card photoshops-ten-texture-
  // modes-have-their-laws; dab.wgsl `dab_papered_as_photoshop`). D is the
  // depth, and E that of 248 in 255.

  /// Subtract — `C - D * P`.
  photoshopSubtract,

  /// Overlay, the coverage its backdrop: `C + D * (overlay - C)`.
  photoshopOverlay,

  /// Color Dodge — `C / (1 - E * P)`.
  photoshopColorDodge,

  /// Color Burn — `1 - (1 - C) / (1 - E + E * P)`.
  photoshopColorBurn,

  /// Hard Mix — `4 * C - 3 * (1 - D * P)`.
  photoshopHardMix,

  /// Height — `12 * D * C - P`.
  photoshopHeight,

  /// Linear Height — the more of `12 * D * C - P` and
  /// `12 * D * C * (1 - P)`.
  photoshopLinearHeight;

  static BrushTextureMode fromName(Object? name) =>
      values.asNameMap()[name] ?? multiply;
}
