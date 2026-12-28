import 'package:flutter/rendering.dart';

/// WHAT A POINTER HELD DOWN IS OVER IS FOUND ONCE A FRAME, NOT AT EACH OF ITS
/// POINTS.
///
/// 🗣️유저 (card a-strokes-steps-are-made-off-the-screens-thread, 2026-12-28):
/// 「가능한선에서 전플랫폼 통일식 근본적이고 구조적인 해결이면 좋겠어」.
/// Flutter hits the whole window again at every move of a mouse or a pen held
/// down, to tell the boxes it came onto and left (`RendererBinding
/// .dispatchEvent`) — at each of a pen's 240 points a second, on the thread
/// that draws its line, for an answer nobody looks at till the next frame:
/// what a press passes over does not answer it (`AppTooltip`'s `_HeldOver`),
/// and what shows a hover shows it in a frame. 🔬Main PC, a cut of 63 rows, an
/// injected pen at 1200 px/s beside a load on the memory, by the app's own
/// marks (2026-12-29): a point dealt with in 0.99 ms so, 0.60 without — a
/// tenth of a stroke's time.
///
/// So a held move waits for the frame, the newest alone: found there as
/// Flutter finds it, before every other pointer is looked for again. A stroke
/// seen beneath the window asks for no frame, and is not looked for at all.
///
/// ⛔ONLY A HELD MOVE. A pointer that comes, goes, hovers, presses or lets go
/// is told at once, as it was: a hover's tooltip and cursor are asked for
/// between frames. And the move itself is no part of this — it reaches what
/// was pressed by the way the press found (`GestureBinding`), as every
/// pointer beside it does by its own, and a cancel.
mixin HeldHoverByTheFrame on RendererBinding {
  @override
  void initMouseTracker([MouseTracker? tracker]) =>
      // The one door the framework gives its tracker by.
      // ignore: invalid_use_of_visible_for_testing_member
      super.initMouseTracker(
        tracker ??
            _HeldByTheFrame((position, viewId) {
              final found = HitTestResult();
              hitTestInView(found, position, viewId);
              return found;
            }),
      );
}

class _HeldByTheFrame extends MouseTracker {
  _HeldByTheFrame(super.hitTestInView);

  /// The newest move of each device held down since the last frame.
  final Map<int, PointerMoveEvent> _waiting = {};

  @override
  void updateWithEvent(PointerEvent event, HitTestResult? hitTestResult) {
    if (event is PointerMoveEvent) {
      _waiting[event.device] = event;
      return;
    }
    // Where it is now is the newer word.
    _waiting.remove(event.device);
    super.updateWithEvent(event, hitTestResult);
  }

  @override
  void updateAllDevices() {
    final moved = [..._waiting.values];
    _waiting.clear();
    for (final move in moved) {
      super.updateWithEvent(move, null);
    }
    super.updateAllDevices();
  }
}
