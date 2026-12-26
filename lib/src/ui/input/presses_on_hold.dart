import 'package:flutter/gestures.dart';

/// Presses held on their way — every point of each, as the OS handed them —
/// to go where they were going once what they wait for is done ([handOn]).
/// Their order is the line's they wait in (`MovesWaitForTheirPictures`),
/// where each has its place among all else that was asked.
///
/// 🚨HANDED ON AS ITSELF: a press is let go where it was first taken (a
/// cancel), and each of its points is handed to the binding again — the
/// same events, so what was paired with them stays theirs (the driver's
/// pressure at a point, `PenPath`). The points after come the usual way.
class PressesOnHold {
  /// The points of each as they came, by pointer.
  final Map<int, List<PointerEvent>> _points = {};

  /// Whether the press [pointer] is, held here, is still down.
  bool isDown(int pointer) => switch (_points[pointer]) {
    final points? => !_isOver(points.last),
    null => false,
  };

  static bool _isOver(PointerEvent last) =>
      last is PointerUpEvent || last is PointerCancelEvent;

  /// Holds the press [down] begins.
  void hold(PointerDownEvent down) => _points[down.pointer] = [down];

  /// Takes [event] where it is a point of a press held — and says whether
  /// it is.
  bool takes(PointerEvent event) {
    final points = _points[event.pointer];
    points?.add(event);
    return points != null;
  }

  /// Hands the press [pointer] is on.
  void handOn(int pointer) {
    final points = _points.remove(pointer);
    if (points == null) {
      return;
    }
    final binding = GestureBinding.instance;
    final last = points.last;
    if (!_isOver(last)) {
      // Let go where it was first taken: its points to come are those of
      // whatever takes it now.
      binding.handlePointerEvent(
        PointerCancelEvent(
          timeStamp: last.timeStamp,
          pointer: last.pointer,
          kind: last.kind,
          device: last.device,
          position: last.position,
          viewId: last.viewId,
        ),
      );
    }
    points.forEach(binding.handlePointerEvent);
  }
}
