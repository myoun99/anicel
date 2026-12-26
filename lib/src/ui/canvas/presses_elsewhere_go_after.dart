import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../input/presses_on_hold.dart';
import '../playback/moves_wait_for_their_pictures.dart';
import 'presses_wait_for_the_frame.dart';

/// 🚨WHAT CAME FIRST GOES FIRST, a press's half (card a-save-leaves-out-
/// strokes-still-held-and-says-nothing, 2026-12-26): while the canvas under
/// this holds a press for the frame a move waits for
/// ([PressesWaitForTheFrame]), a press anywhere else is held too — and goes
/// where it was going once the canvas's are drawn
/// ([MovesWaitForTheirPictures.afterWhatCameFirst]), which waits for no
/// picture: a frame later, not whenever one comes. What is no press goes
/// through as it comes.
///
/// ↩️It went at once, past the strokes the hand had already drawn: an eye
/// hid the row they were for and they were never drawn, and a row, a tool, a
/// colour or a project's tab took them where they were not meant to go.
///
/// Mounted once, over the whole editor, as `PlaybackActuationGate` is and
/// for its reason: a surface that had to ask would forget to.
class PressesElsewhereGoAfter extends SingleChildRenderObjectWidget {
  const PressesElsewhereGoAfter({super.key, required this.moves, super.child});

  /// The moves the canvas on screen holds its presses for.
  final MovesWaitForTheirPictures moves;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPressesElsewhereGoAfter(moves);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderPressesElsewhereGoAfter).moves = moves;
}

class _RenderPressesElsewhereGoAfter extends RenderProxyBox {
  _RenderPressesElsewhereGoAfter(this.moves);

  MovesWaitForTheirPictures moves;

  final PressesOnHold _held = PressesOnHold();

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!moves.holdsPresses || !size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    // ⚠️The probe's answer is not asked: a hit test's return says what it
    // blocks, its path what it reached (`PlaybackActuationGate`'s absorber
    // says how that was learnt).
    final under = BoxHitTestResult();
    super.hitTest(under, position: position);
    if (under.path.any(_isTheCanvas)) {
      return super.hitTest(result, position: position);
    }
    result.add(_HeldHere(this, position, under: under));
    return true;
  }

  /// Whether [entry] is the canvas that holds its presses for [moves].
  bool _isTheCanvas(HitTestEntry entry) => switch (entry.target) {
    RenderMetaData(:final metaData) => identical(metaData, moves),
    _ => false,
  };

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (entry is! _HeldHere || _held.takes(event)) {
      return;
    }
    if (event is PointerDownEvent) {
      _held.hold(event);
      moves.afterWhatCameFirst(_held.handOn);
    } else if (event is! PointerCancelEvent) {
      // A cancel is of a press taken here, as it is handed on: what lies
      // under it never had it.
      entry.goesThrough(event);
    }
  }
}

/// The entry of a press held here — this box is on the path of every press
/// that goes through it too.
class _HeldHere extends BoxHitTestEntry {
  _HeldHere(super.target, super.localPosition, {required this.under});

  /// What lies under the pointer.
  final HitTestResult under;

  /// Hands [event] to what lies under the pointer: a wheel's notch, a
  /// trackpad's pan, a hover change nothing the strokes held are for.
  void goesThrough(PointerEvent event) {
    final here = transform;
    for (final entry in under.path) {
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
