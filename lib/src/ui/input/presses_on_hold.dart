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
///
/// 🚨WHAT WAS DOWN TOGETHER GOES TOGETHER, point by point as it came: the
/// fingers of a pinch are one hand. ↩️Each press went whole, one after the
/// other: two fingers were one finger twice, and where a finger draws a tap
/// of two for an undo drew two dots (2026-12-27, card an-undo-pressed-
/// between-two-quick-strokes-is-lost-while-a-frame-comes).
class PressesOnHold {
  /// Whether the press [down] began is held on its way — by whoever holds
  /// it: asked of a contact, which knows of no holder (`ContactCensus`).
  static bool holds(PointerDownEvent down) => _held[_asItCame(down)] ?? false;

  static final Expando<bool> _held = Expando();

  /// The event itself, which each it is handed to is given moved.
  static PointerEvent _asItCame(PointerEvent event) => event.original ?? event;

  /// The hand each press held is of, by its pointer.
  final Map<int, _Hand> _hands = {};

  /// Whether anything is still down of the hand held here that [pointer] is
  /// of.
  bool isDown(int pointer) => _hands[pointer]?.down.isNotEmpty ?? false;

  /// Holds the press [down] begins — and says whether a hand begins with
  /// it, to be handed on in its turn: one that comes while another held here
  /// is down is of that one's.
  bool hold(PointerDownEvent down) {
    final under = _hands.values
        .where((hand) => hand.down.isNotEmpty)
        .firstOrNull;
    final hand = _hands[down.pointer] = under ?? _Hand();
    hand.takes(down);
    _held[_asItCame(down)] = true;
    return under == null;
  }

  /// Takes [event] where it is a point of a press held here.
  void takes(PointerEvent event) => _hands[event.pointer]?.takes(event);

  /// Hands on the hand [pointer] is of.
  void handOn(int pointer) {
    final hand = _hands[pointer];
    if (hand == null) {
      return;
    }
    _hands.removeWhere((_, of) => identical(of, hand));
    for (final point in hand.points) {
      _held[_asItCame(point)] = null;
    }
    final binding = GestureBinding.instance;
    for (final last in hand.down.values) {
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
    hand.points.forEach(binding.handlePointerEvent);
  }
}

/// Presses that were down together.
final class _Hand {
  /// Every point of them, as they came.
  final List<PointerEvent> points = [];

  /// The last point of each that is still down, by its pointer.
  final Map<int, PointerEvent> down = {};

  void takes(PointerEvent event) {
    points.add(event);
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      down.remove(event.pointer);
    } else {
      down[event.pointer] = event;
    }
  }
}
