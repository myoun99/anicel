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
/// and lets go of it when it goes away — a playing canvas from the run
/// layer over it (`PlaybackRunLayer`), which its census cannot hear under. ⛔Not one with that one till a third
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

  /// Whether a held eyedropper waits for the hand — held, and kept from the
  /// tool only because no canvas has an aim: what a press that comes onto a
  /// canvas is taken for ([takeAtThePress]). Asked at the press's hit test,
  /// so the tool's layers are never hit by it. The held keys answer
  /// (`EditorKeyHolds`); with none, none waits.
  ///
  /// 🗣️유저 2026-12-08 21:0x (F-658-Q2 뒤따름): 「손이 있는 곳」은 호버와
  /// 누름이 같다 — Alt 를 쥔 채 캔버스를 누르면 호버가 없어도 그 누름이
  /// 스포이트, 타임라인 · 콘티 칸을 누르면 칸의 것. 누름 시작에 정하고, 누름
  /// 중에 도구를 바꾸지 않는다. A pen that never hovers and a finger that
  /// draws have no aim before they press: the press is the hand.
  static bool Function() awaitsTheHand = _noneWaits;

  /// Takes the eyedropper that waits for the hand ([awaitsTheHand]) for a
  /// press onto a canvas, before the press goes on — whether one waited.
  static bool Function() takeAtThePress = _noneWaits;

  static bool _noneWaits() => false;
}
