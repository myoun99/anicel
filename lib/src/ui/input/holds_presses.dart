import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'presses_on_hold.dart';

/// Holds a press on its way to what lies under it where [holds] says so —
/// asked as it comes, by what stands then and not as of the last frame —
/// and takes every point of it ([held]) till whoever mounted this hands it
/// on. What is no press goes through as it comes: a wheel's notch, a
/// trackpad's pan, a hover.
///
/// 🚨THE MOUSE STANDS WHERE IT STOOD: the mouse regions under the pointer
/// stay on its path, so nothing it hovers is left and come to again. A key
/// that steps the canvas is answered a frame later, and a pen in the air
/// tells of itself several times in that frame — its cursor would blink at
/// every step.
class HoldsPresses extends SingleChildRenderObjectWidget {
  const HoldsPresses({
    super.key,
    required this.held,
    required this.holds,
    required this.onHeld,
    super.child,
  });

  /// Where a press held is kept.
  final PressesOnHold held;

  /// Whether a press that would reach [under] is held.
  final bool Function(HitTestResult Function() under) holds;

  /// Told as a hand is held ([PressesOnHold.hold]), by the pointer it began
  /// with.
  final void Function(int pointer) onHeld;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHoldsPresses(this);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderHoldsPresses).asked = this;
}

class _RenderHoldsPresses extends RenderProxyBox {
  _RenderHoldsPresses(this.asked);

  HoldsPresses asked;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position) || !asked.holds(() => _whatLiesAt(position))) {
      return super.hitTest(result, position: position);
    }
    final under = _whatLiesAt(position);
    for (final entry in under.path) {
      if (entry.target case final RenderMouseRegion region) {
        result.addWithRawTransform(
          transform: entry.transform,
          position: position,
          hitTest: (result, position) {
            result.add(BoxHitTestEntry(region, position));
            return true;
          },
        );
      }
    }
    result.add(_HeldHere(this, position, under: under));
    return true;
  }

  /// ⚠️The probe's answer is not asked: a hit test's return says what it
  /// blocks, its path what it reached (`PlaybackActuationGate`'s absorber
  /// says how that was learnt).
  HitTestResult _whatLiesAt(Offset position) {
    final found = BoxHitTestResult();
    super.hitTest(found, position: position);
    return found;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (entry is! _HeldHere) {
      return;
    }
    switch (event) {
      case PointerDownEvent():
        if (asked.held.hold(event)) {
          asked.onHeld(event.pointer);
        }
      case PointerMoveEvent() || PointerUpEvent() || PointerCancelEvent():
        // One handed on is let go of here, and taken no more.
        asked.held.takes(event);
      case _:
        entry.goesThrough(event);
    }
  }
}


/// The entry of a press held here — the box is on the path of every press
/// that goes through it too.
class _HeldHere extends BoxHitTestEntry {
  _HeldHere(super.target, super.localPosition, {required this.under});

  /// What lies under the pointer.
  final HitTestResult under;

  /// Hands [event] to what lies under the pointer — but the mouse regions,
  /// on its path themselves.
  void goesThrough(PointerEvent event) {
    final here = transform;
    for (final entry in under.path) {
      if (entry.target is RenderMouseRegion) {
        continue;
      }
      final there = entry.transform;
      entry.target.handleEvent(
        event.transformed(
          here == null || there == null
              ? here ?? there
              : there.multiplied(here),
        ),
        entry,
      );
    }
  }
}
