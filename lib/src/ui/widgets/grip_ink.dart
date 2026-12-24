import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The one colour ladder a grip climbs: three rungs, on the three things a
/// hand does.
///
/// ↩️It was half of `GripBand`, the thin rule along an edge that said "there
/// is a handle here" — on a panel's tab (R2 #9 / R3 #9) and then a strip's
/// button (I-147). The bands went on 2026-12-24: the button itself is what
/// one drags (`LiftingButton`). What still wears the ladder is the command
/// pill's caret (`StrapIconButton`).
abstract final class GripInk {
  /// Something is NEARBY (기본색) → the grip itself is under the pointer
  /// (호버색) → it is being used (클릭색).
  ///
  /// [idle] is what the grip is when nothing is near — the pill's caret is
  /// [AppColors.hairlineStrong], because a menu nobody can see is a menu
  /// nobody opens, and a tablet has no pointer to hover with.
  static Color of({
    required bool nearby,
    required bool hovered,
    required bool active,
    Color idle = Colors.transparent,
  }) {
    if (active) {
      return AppColors.accent;
    }
    if (hovered) {
      return AppColors.gripHover;
    }
    return nearby ? AppColors.hairlineStrong : idle;
  }
}
