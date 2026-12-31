import 'package:flutter/widgets.dart';

import '../input/control_press_claim.dart';
import '../input/held_press.dart';
import '../widgets/press_menu_region.dart';

/// HOW A ROW OF A RAIL IS PRESSED — every row that stands in the rail's
/// columns, in here whole: the timeline's and the sheet's
/// (`TimelineLayerControlsRow`), the storyboard's (`_StoryboardLabelShell`),
/// and the lines the layer panel lists under one (`LayerCelRow`).
///
/// 🚨★★★THE WHOLE ROW IS 「레이어 쪽」 (유저 확정 2026-08-30): 「**레이어
/// 쪽 버튼은 탭다운, 헤더쪽은 손떼면**으로 충분할거같은데 맞지?」.
///
/// ⛔Mounting this on the swipe columns alone was not enough, and the gap
/// was visible on one row: the group-fold twirl is not a swipe column, so
/// it acted on the RELEASE while the eye and the fx beside it acted on the
/// press. The rule the user stated is about the row, so it is stated on
/// the row — and the column-title header (`timeline_layer_controls_
/// header.dart`), which is a different widget, keeps the default. In the
/// x-sheet a layer's own strip is the rail's row stood up: the sheet is the
/// rail transposed, so a layer's toggles sit at the head of its column
/// instead of along its row — and 「헤더쪽은 손떼면」 does NOT mean it.
///
/// 🗣️I-188: right-clicked or held, the row opens its press menu ([onMenu],
/// null where it has none). Its controls keep their presses — a press a
/// control owns opens nothing.
///
/// 🚨F-760 (유저 2027-01-01): 「왜 타임라인거 그대로 안쓰는건지 도대체」.
/// ↩️Each row spelled this for itself, and the layer panel's lines had only
/// the menu: their buttons waited for the release.
///
/// ⛔Which COLUMN a button stands in, and that a drag from it is its own, is
/// the button's to say (`RailSwipeColumnPointer`).
Widget railRowPresses({
  required bool Function(BuildContext context, HeldPress held)? onMenu,
  required Widget child,
}) => PressFireScope(
  fireOn: PressFire.down,
  child: onMenu == null
      ? child
      : PressMenuRegion(onMenu: onMenu, child: child),
);
