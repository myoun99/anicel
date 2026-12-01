import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';

import '../../services/input/modifier_keys.dart';
import '../canvas/canvas_touch_contacts.dart';

/// Whether a press by [kind] is a SHIFT press: what selects from where you
/// stand to where it lands (🗣️I-182, 유저 2026-11-30: 「일반적인 프로툴처럼
/// 쉬프트 누른채로 대상레이어 선택하면 현재랑 대상이랑 범위선택하는기능.
/// 이는 범위선택가능한 곳 모두」).
///
/// The key held — or, for a pen's or a mouse's press, a finger resting on
/// the glass: on a tablet the modifier is a touch (I-69-Q5), and a press
/// takes one as a move drag does ([CanvasTouchContacts.
/// aFingerHoldsAMovesShift], I-136). A finger's own press takes none — its
/// second finger stays a pinch.
bool aPressHoldsShift(PointerDeviceKind kind) =>
    ModifierKeys.isShiftPressed ||
    CanvasTouchContacts.aFingerHoldsAMovesShift(
      byTouch: kind == PointerDeviceKind.touch,
    );

/// What a pick does on a SHIFT press where the range layer over it takes
/// the press (🗣️I-182): nothing. The range selects from where you stand,
/// and standing on the cell pressed would move where it selects from — the
/// rail rows' Shift press stands nowhere either ([ShiftPressScope]).
void standDownForTheRange(Offset _) {}

/// What a SHIFT press inside [child] selects, for a press region that names
/// no Shift action of its own (`InstantTapRegion.onShiftTap`): a rail row's
/// span from the row you stand on (🗣️I-182). The row is what is pressed
/// wherever its pick lands — its name, a lane's label, the blank beside
/// them — so the row says it once, around all of them, and a pick inside
/// it does not stand there instead.
class ShiftPressScope extends InheritedWidget {
  const ShiftPressScope({
    super.key,
    required this.onShiftPress,
    required super.child,
  });

  final VoidCallback onShiftPress;

  /// The Shift press of the nearest scope around [context], or null.
  static VoidCallback? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShiftPressScope>()
          ?.onShiftPress;

  @override
  bool updateShouldNotify(ShiftPressScope oldWidget) =>
      oldWidget.onShiftPress != onShiftPress;
}
