import 'package:flutter/foundation.dart';

/// Whether the hand is on a canvas: some canvas has an aim — a pointer that
/// could drive its tool, over it, where no control over the tools took it
/// (`_BrushCanvasPanelState._toolCursorHover`, the census every tool cursor
/// reads).
///
/// 🗣️F-658-Q2 (유저 2026-12-08, 「Alt 는 손이 있는 곳의 것」): what the held
/// eyedropper asks before it takes the tool (`EditorKeyHolds`) — Alt is the
/// eyedropper on a canvas, and over a timeline's or a conte's cells it is
/// their zoom alone, the tool as it was. Two laws met at that Alt: F-299
/// (「Alt 를 누르는 동안 스포이트, 어떤 도구를 들었든」) and I-155 (Alt+wheel
/// zooms the timeline and the conte).
///
/// ⚠️App-wide and static, as a drag in flight is (`CanvasDragInFlight`): the
/// tool is the app's, not one panel's. Each canvas says so for its own aim,
/// and lets go of it when it goes away. ⛔Not one with that one till a third
/// reads its owners alike.
abstract final class CanvasUnderTheHand {
  /// True while any canvas has an aim.
  static final ValueNotifier<bool> live = ValueNotifier<bool>(false);

  /// The canvases with an aim — by owner, so one saying it twice counts
  /// once, and one letting go leaves another's held.
  static final Set<Object> _owners = {};

  /// [owner]'s aim comes ([aimed]) or goes.
  static void report(Object owner, {required bool aimed}) {
    if (aimed) {
      _owners.add(owner);
    } else {
      _owners.remove(owner);
    }
    live.value = _owners.isNotEmpty;
  }
}
