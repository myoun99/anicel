import 'package:flutter/material.dart';

import '../input/control_press_claim.dart';
import '../theme/app_theme.dart';
import 'ellipsis_text.dart';

/// A quiet button of words after a glyph, at the left of the room it is
/// given: what stands under a list and adds to it, or opens the window that
/// changes it.
///
/// ↩️Written out where it stood until 2026-12-20: the instruction set's, a
/// fitted paper's boxes', the instruction window's — and the kept presets'
/// the fourth.
class GlyphTextButton extends StatelessWidget {
  const GlyphTextButton({
    super.key,
    required this.keyValue,
    required this.glyph,
    required this.label,
    required this.onPressed,
    this.adds = false,
  });

  /// The key of the button itself.
  final String keyValue;
  final IconData glyph;
  final String label;
  final VoidCallback? onPressed;

  /// 「＋가 있는 모든 곳, 공통적으로」 — its glyph is the add's
  /// ([AppColors.addGlyph]). The glyph only: the words stay the button's own
  /// colour, which is what "＋라는 아이콘에만" means beside a label.
  final bool adds;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ControlPressClaim(
      onPressed: onPressed,
      child: TextButton.icon(
        key: ValueKey<String>(keyValue),
        onPressed: silentPress(onPressed),
        icon: Icon(
          glyph,
          size: 16,
          color: adds ? AppColors.addGlyph(enabled: onPressed != null) : null,
        ),
        label: EllipsisText(label, maxLines: 1),
      ),
    ),
  );
}
