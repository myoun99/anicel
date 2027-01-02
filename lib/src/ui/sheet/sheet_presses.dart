import 'package:flutter/material.dart';

import '../../models/canvas_viewport.dart';
import '../canvas/viewport_canvas_transform.dart' show rectOnScreen;
import '../input/control_press_claim.dart';
import '../theme/app_theme.dart' show AppCursors;
import '../widgets/hover_wash.dart' show HoverWash;
import 'sheet_hover.dart';

/// One place of a page that takes a press: [name]d apart from every other of
/// its page, [at] the paper it stands on, and what it wears while a pointer
/// hovers it — none where the press only goes to the cell it is on.
typedef SheetPress = ({
  String name,
  Rect at,
  SheetHoverLook? look,
  VoidCallback onPressed,
});

/// How much wider and taller a [sheetButton] is than its words on each side,
/// in the paper's units.
const Size _buttonPadding = Size(3, 1.75);

/// The words printed at [words] as a button, a little past them on every
/// side and never past [within]: what is pressed is the print itself (유저
/// 2026-12-30, F-756: 「초수를 클릭해야 뜨게」).
SheetPress sheetButton(
  String name,
  Rect words, {
  required Rect within,
  required VoidCallback onPressed,
}) => (
  name: name,
  at: Rect.fromLTRB(
    words.left - _buttonPadding.width,
    words.top - _buttonPadding.height,
    words.right + _buttonPadding.width,
    words.bottom + _buttonPadding.height,
  ).intersect(within),
  look: SheetHoverLook.button,
  onPressed: onPressed,
);

/// THE PRESSES of a sheet's paper — a page of the conte's, the timesheet's
/// header (F-780) — the later over the earlier, and under them the wash of
/// the one a pointer hovers: in a layer of its own, so a pointer crossing
/// the paper paints none of it again.
///
/// 🚨H24 (2026-09-15): the canvas surface under the sheet takes the arena
/// on the first movement, and one tap recogniser over the whole page lost
/// its tap to it the moment a finger wobbled. A place fires from its claim
/// instead — the timesheet's header boxes' law — and not for a press the
/// canvas turned into a pan or a pinch.
///
/// A cell of the paper is no button: a press that drags pans at once, on the
/// picture as on the cell's words ([PressFire.upInsideOrPan], H53 · F-214
/// 「픽쳐칸도 똑같음」). A button's press is its own, let go inside it
/// ([PressFire.upInside]) — and dragged off it, nobody's ([DragHeldClaim]).
class SheetPresses extends StatefulWidget {
  const SheetPresses({
    super.key,
    required this.presses,
    required this.viewport,
  });

  final List<SheetPress> presses;

  /// The view the page is shown by.
  final CanvasViewport viewport;

  @override
  State<SheetPresses> createState() => _SheetPressesState();
}

class _SheetPressesState extends State<SheetPresses> {
  /// The place hovered, by its name.
  final ValueNotifier<String?> _hover = ValueNotifier(null);

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  Rect _shown(SheetPress press) => rectOnScreen(widget.viewport, press.at);

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: HoverWash<String>(
          hover: _hover,
          washOf: (name) {
            final press = widget.presses
                .where((press) => press.name == name)
                .firstOrNull;
            return press?.look?.over(_shown(press));
          },
        ),
      ),
      for (final press in widget.presses)
        Positioned.fromRect(
          key: ValueKey<String>(press.name),
          rect: _shown(press),
          child: _hovered(press),
        ),
    ],
  );

  Widget _hovered(SheetPress press) => switch (press.look) {
    null => _box(press),
    final look => SheetHoverSpot(
      name: press.name,
      hover: _hover,
      cursor: look == SheetHoverLook.button
          ? AppCursors.press
          : MouseCursor.defer,
      child: _box(press),
    ),
  };

  Widget _box(SheetPress press) {
    final button = press.look == SheetHoverLook.button;
    return PressFireScope(
      fireOn: button ? PressFire.upInside : PressFire.upInsideOrPan,
      child: ControlPressClaim(
        onPressed: press.onPressed,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: silentPress(press.onPressed),
          // Inside the press's claim, which asks at the down whether the drag
          // is held: the deeper box hears the down first.
          child: button
              ? const DragHeldClaim(child: SizedBox.expand())
              : null,
        ),
      ),
    );
  }
}
