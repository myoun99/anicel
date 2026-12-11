import 'package:flutter/material.dart';

/// The warning a row wears after its name where this build cannot do what
/// the row asks of it — an effect's plugin that failed to draw at the
/// frame, an element of a kind this build has no word for: a layer, an
/// effect, a guide.
///
/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3): 「fx 경고 UI 와 법 통일」 — ONE glyph, size and ink for every such
/// row. Unlit it is see-through, so a row whose warning comes and goes keeps
/// its place either way.
///
/// ★An [Icon], so whatever reads one reads this.
class WarningGlyph extends Icon {
  WarningGlyph(ColorScheme colorScheme, {super.key, bool lit = true})
    : super(
        Icons.warning_rounded,
        size: 12,
        color: lit ? colorScheme.error : Colors.transparent,
      );
}
