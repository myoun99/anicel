import 'package:flutter/gestures.dart';

/// Presses held on their way — every point of each, as the OS handed them —
/// to go where they were going once what they wait for is done ([handOn]).
///
/// 🚨HANDED ON AS ITSELF: a press is let go where it was first taken (a
/// cancel), and each of its points is handed to the binding again — the
/// same events, so what was paired with them stays theirs (the driver's
/// pressure at a point, `PenPath`). The points after come the usual way.
class PressesOnHold {
  /// The points of each as they came — by pointer, in the order they went
  /// down.
  final Map<int, List<PointerEvent>> _points = {};

  bool get isEmpty => _points.isEmpty;

  /// Whether one of them is still down.
  bool get anyDown => _points.values.any((points) => !_isOver(points.last));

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

  /// Hands every press held on, in the order they went down.
  void handOn() {
    final held = List.of(_points.values);
    _points.clear();
    final binding = GestureBinding.instance;
    for (final points in held) {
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
}
