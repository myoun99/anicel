import 'package:flutter/widgets.dart';

import '../../models/timeline_row_address.dart';
import '../input/held_press.dart';

/// The three doors a panel's rows open a PRESS MENU by (🗣️I-188 — a cut
/// block, a row's head or a frame, right-clicked or held:
/// `PressMenuRegion`). Each takes the press's own [pick] — what a tap there
/// does — runs it, then opens the noun's menu at [at] in [context]'s box
/// for the press [held] there, and says whether it opened.
///
/// ⛔An interface here, the menu elsewhere (`PanelPressMenus`): the rows
/// are the timeline's lowest widgets, and the menu reads the session and
/// the bar's pills — which reach back down to them.
abstract interface class PressMenus {
  bool frame(
    BuildContext context,
    Offset at,
    HeldPress held, {
    required VoidCallback pick,
  });

  bool cut(
    BuildContext context,
    Offset at,
    HeldPress held, {
    required VoidCallback pick,
  });

  /// [row] is the row the head is — what the row verbs then act on.
  bool row(
    BuildContext context,
    Offset at,
    HeldPress held,
    TimelineRowAddress row, {
    required VoidCallback pick,
  });
}

/// The [PressMenus] of the panel round its rows — mounted by the panel's
/// host, read where a press lands (no dependency: nothing here is drawn).
/// With none above, a row opens no menu and its press is left alone.
class PressMenuScope extends InheritedWidget {
  const PressMenuScope({super.key, required this.menus, required super.child});

  final PressMenus menus;

  static PressMenus? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PressMenuScope>()?.menus;

  @override
  bool updateShouldNotify(PressMenuScope oldWidget) => false;
}
