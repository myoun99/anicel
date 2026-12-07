import 'package:flutter/widgets.dart';

import '../widgets/command_pill.dart' show StrapIconButton;
import '../widgets/panel_flyout.dart';

/// A button of the timeline bar's pills, as the ROW it is (🗣️I-188, 유저
/// 2026-12-02: 「컷블록 우클릭하면 컷버튼안에있는 … 다만 추가로
/// 공용알약에 있는것도 표시」): the pill draws [row] as its button, and a
/// press menu lists the same row — one press, one gate, one name, one glyph
/// and one key for both, as a key and its menu row are one press
/// ([pressFlyoutRow]).
///
/// What only the pill draws rides beside the row.
class PillButton {
  const PillButton(this.row, {this.accent = false, this.ink, this.face});

  final PanelFlyoutItem row;

  /// The pill colours this button's glyph as an add ([AppColors.addGlyph] —
  /// 유저 확정 「＋가 있는 모든 곳」). A menu row does not: a leading glyph
  /// is one of the menu's peers there (`add_glyph_accent_test`).
  final bool accent;

  /// The colour the pill draws this button's glyph in where it is the
  /// button's own — the block marker's, the colour its caret picked
  /// (I-186) — and neither of the glyph laws ([accent], the ＋'s). A menu
  /// row inks it as its peers.
  final Color? ink;

  /// A word the pill shows in place of the glyph — the commas' 1 · 2 · 3 ·
  /// 4 · N ([CommaButton]).
  final String? face;

  /// The press, or null where the row is dark.
  VoidCallback? get press => row.enabled ? row.onSelected : null;

  /// This button as a pill's `＋` with a band ([StrapIconButton]) — the
  /// band is the row's second level, where it has one, opened under
  /// [menuKey].
  StrapIconButton strap({String? menuKey}) => StrapIconButton(
    buttonKey: row.keyValue,
    menuKey: menuKey,
    icon: row.icon!,
    accent: accent,
    ink: ink,
    tooltip: row.label,
    shortcuts: row.shortcuts,
    onPressed: press,
    entriesBuilder: row.submenuBuilder,
  );
}
