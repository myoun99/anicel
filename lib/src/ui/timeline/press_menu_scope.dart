import 'package:flutter/widgets.dart';

import '../../models/timeline_row_address.dart';
import '../input/held_press.dart';
import '../widgets/press_menu_region.dart';

/// The doors a panel's rows open a PRESS MENU by (🗣️I-188 — a cut block, a
/// row's head or a frame, right-clicked or held: `PressMenuRegion`; and a
/// marker, I-202). Each takes the press's own [pick] — what a tap there
/// does — runs it, then opens the noun's menu where the press [held] came
/// down ([HeldPress.at], in [context]'s box), and says whether it opened.
///
/// ⛔An interface here, the menu elsewhere (`PanelPressMenus`): the rows
/// are the timeline's lowest widgets, and the menu reads the session and
/// the bar's pills — which reach back down to them.
abstract interface class PressMenus {
  bool frame(
    BuildContext context,
    HeldPress held, {
    required VoidCallback pick,
  });

  bool cut(BuildContext context, HeldPress held, {required VoidCallback pick});

  /// [row] is the row the head is — what the row verbs then act on.
  bool row(
    BuildContext context,
    HeldPress held,
    TimelineRowAddress row, {
    required VoidCallback pick,
  });

  /// A MARKER's menu — a block's or a ruler's: [edit] opens its window,
  /// [delete] takes it off. A press on a marker is the marker's (I-169's
  /// control law), so there is no pick.
  ///
  /// 🗣️I-202 (유저 2026-12-08): 「우클릭 범위 확장해서 마커에도 우클릭
  /// 가능하게. 누르면 편집/삭제 버튼. 이는 룰러마커에도 동일. 우클릭으로
  /// 편집/삭제. 통일」.
  bool marker(
    BuildContext context,
    HeldPress held, {
    required VoidCallback edit,
    required VoidCallback delete,
  });

  /// A RULER's menu, pressed where no marker stands: [add] makes a marker
  /// at the frame pressed. A press on the ruler selects nothing, so there
  /// is no pick — the marker's menu's law ([marker]).
  ///
  /// 🗣️F-670 (유저 2026-12-09): 「룰러 마커, 룰러 더블클릭으로 열리는거
  /// 없애고, 우클릭통해서 마커 추가하는 버튼 두도록」.
  bool ruler(BuildContext context, HeldPress held, {required VoidCallback add});

  /// The press [pointer] lets the selections go on its DOWN, before a hold
  /// can be told from a tap (R5 #12, the range layer): they are noted as
  /// it found them, for the menu its hold may open to put back (🗣️F-676).
  void downLetsGo(int pointer);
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

/// A MARKER's press menu over [child], its ribbon — a block's marker and a
/// ruler's through the one door ([PressMenus.marker], 🗣️I-202 「통일」).
///
/// 🚨Mounted INSIDE the marker's grip: the grip claims its press as the
/// press goes down, deepest first, and a region above it would read the
/// press as a control's and stand down (`controlOwnsTap`).
class MarkerPressMenu extends StatelessWidget {
  const MarkerPressMenu({
    super.key,
    required this.edit,
    required this.delete,
    required this.child,
  });

  final VoidCallback edit;
  final VoidCallback delete;
  final Widget child;

  @override
  Widget build(BuildContext context) => PressMenuRegion(
    onMenu: (menuContext, held) =>
        PressMenuScope.maybeOf(
          menuContext,
        )?.marker(menuContext, held, edit: edit, delete: delete) ??
        false,
    child: child,
  );
}
