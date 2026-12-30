import 'package:flutter/material.dart';

import '../../models/canvas_viewport.dart';
import '../canvas/viewport_canvas_transform.dart' show rectOnScreen;
import '../input/control_press_claim.dart';
import '../sheet/sheet_hover.dart';
import '../theme/app_theme.dart' show AppCursors;
import '../widgets/hover_wash.dart' show HoverWash;

/// One place of a page that takes a press: [name]d apart from every other of
/// its page, [at] the paper it stands on, and what it wears while a pointer
/// hovers it — none where the press only goes to the cell.
typedef ContePress = ({
  String name,
  Rect at,
  SheetHoverLook? look,
  VoidCallback onPressed,
});

/// THE PRESSES of a page of the conte's paper, the later over the earlier,
/// and under them the wash of the one a pointer hovers — in a layer of its
/// own, so a pointer crossing the page paints none of it again.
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
/// ([PressFire.upInside]) — and dragged off it, nobody's: a finger pans the
/// canvas over a claimed tap, so a button holds its drag too
/// ([DragVerbClaim]).
class ContePaperPresses extends StatefulWidget {
  const ContePaperPresses({
    super.key,
    required this.presses,
    required this.viewport,
  });

  final List<ContePress> presses;

  /// The view the page is shown by.
  final CanvasViewport viewport;

  @override
  State<ContePaperPresses> createState() => _ContePaperPressesState();
}

class _ContePaperPressesState extends State<ContePaperPresses> {
  /// The place hovered, by its name.
  final ValueNotifier<String?> _hover = ValueNotifier(null);

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  Rect _shown(ContePress press) => rectOnScreen(widget.viewport, press.at);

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

  Widget _hovered(ContePress press) => switch (press.look) {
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

  Widget _box(ContePress press) {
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
              ? const DragVerbClaim(
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox.expand(),
                )
              : null,
        ),
      ),
    );
  }
}
