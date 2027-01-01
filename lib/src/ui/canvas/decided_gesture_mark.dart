import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart';
import '../theme/app_theme.dart' show AppShapes;
import 'flip_hud_overlay.dart' show FlipHudMetrics, flipHudInk, flipHudWash;

/// A gesture its resting fingers decided and none of them has begun, and
/// where above them it is told.
typedef DecidedGesture = ({CanvasTouchDragAction action, Offset over});

/// The small icon over fingers that rested until they were decided (F-769):
/// what they do from here, and that a finger more is their modifier.
///
/// 🗣️유저 2027-01-01: 「손가락 하나 둔 채로 두개 둿는데 줌 작동안했다. 어느
/// 시간이 지나야 줌이 작동안하게 되는지 모르겠다 라는 사태를 방지하기위해
/// 시각적 피드백 두고싶어」. ⛔Not the flip's: its window says it
/// (`FlipHudOverlay`).
class DecidedGestureMark extends StatelessWidget {
  const DecidedGestureMark({super.key, required this.decided});

  final ValueListenable<DecidedGesture?> decided;

  static const double side = 36;

  static IconData? iconOf(CanvasTouchDragAction action) => switch (action) {
    CanvasTouchDragAction.navigate => Icons.pinch_outlined,
    // The size panel's own (`workspace_tabs.dart`).
    CanvasTouchDragAction.brushSize => Icons.line_weight,
    _ => null,
  };

  @override
  Widget build(BuildContext context) =>
      // 🚨A LAYER OF ITS OWN, AS EVERYTHING OVER THE CANVAS IS: it lies in the
      // canvas's own stack, shown or not, and bare it was painted again with
      // every change of the tool's cursor and every lean of a pen.
      RepaintBoundary(
        child: IgnorePointer(
          child: ValueListenableBuilder<DecidedGesture?>(
            valueListenable: decided,
            builder: (context, decided, _) {
              final icon = decided == null ? null : iconOf(decided.action);
              if (decided == null || icon == null) {
                return const SizedBox.shrink();
              }
              return CustomSingleChildLayout(
                delegate: _OverTheHand(decided.over),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: flipHudWash,
                    shape: AppShapes.control(side),
                  ),
                  child: SizedBox.square(
                    dimension: side,
                    child: Icon(icon, size: 20, color: flipHudInk),
                  ),
                ),
              );
            },
          ),
        ),
      );
}

/// Above the hand as the flip's window is, inside the panel.
final class _OverTheHand extends SingleChildLayoutDelegate {
  const _OverTheHand(this.hand);

  final Offset hand;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const inset = FlipHudMetrics.edgeInset;
    double within(double at, double room) =>
        at.clamp(inset, room < inset ? inset : room);
    return Offset(
      within(
        hand.dx - childSize.width / 2,
        size.width - childSize.width - inset,
      ),
      within(
        hand.dy - FlipHudMetrics.lift - childSize.height,
        size.height - childSize.height - inset,
      ),
    );
  }

  @override
  bool shouldRelayout(_OverTheHand oldDelegate) => oldDelegate.hand != hand;
}
