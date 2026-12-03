import 'dart:async';

import 'package:flutter/gestures.dart';

/// THE PRESS A MENU OPENED ON, STILL DOWN AS THE MENU COMES UP (🗣️I-188 ②,
/// 유저 2026-12-03: 「꾹누른채로 띄우면 호버할때 버튼들 호버되고, 떼면 뗀
/// 자리가 버튼이면 바로 버튼발동하는거 가능한가? 프로들 그런식이잖아. 펜이든
/// 뭐든 왼클릭꾹이든 마우스로 우클릭꾹이든」).
///
/// The menu takes the press from what it was pressed on (`PressMenuRegion`
/// cancels it for everyone on its path), and a menu that wants the hand
/// [follow]s it: the hand's moves and its lift come to it, and to nothing
/// else on screen. Every kind of press — a right button, a held mouse, a
/// pen, a finger — is one [HeldPress], followed the one way.
///
/// ★HOW IT IS FOLLOWED. The binding forgets a cancelled pointer: its later
/// moves and its lift reach no one, the menu included. So once the cancel
/// has gone round ([taken]), the press is laid down again where no view is
/// ([_noView]): the binding hit-tests nothing there but itself, the press's
/// path is the binding alone, and the pointer route laid for it — this —
/// is all that hears the hand from then on. ⛔Not a layer of the menu's
/// own to land on: one is laid out a frame later, and a hand let go in
/// that frame would be heard by no one, leaving a press held for ever.
class HeldPress {
  HeldPress(this.down);

  /// The press's own down.
  final PointerDownEvent down;

  /// A view id no view has: a press laid down there lands on the binding
  /// alone.
  static const int _noView = -1;

  void Function(PointerEvent event)? _onMove;
  void Function(PointerEvent? lift)? _onLift;
  bool _lifted = false;
  bool _following = false;

  /// Hands the press to [onMove] and [onLift] once the menu has taken it.
  /// [onLift] hears the hand let go — or null, the press cancelled. Asked
  /// while the menu opens, before it has taken the press.
  void follow({
    required void Function(PointerEvent event) onMove,
    required void Function(PointerEvent? lift) onLift,
  }) {
    _onMove = onMove;
    _onLift = onLift;
  }

  /// The hand let go before the menu took the press: there is nothing to
  /// follow.
  void lifted() => _lifted = true;

  /// The menu has taken the press — its cancel has gone round everyone on
  /// its path. Laid down again once that cancel is done with, never inside
  /// it.
  void taken() {
    if (_lifted || _onMove == null) {
      return;
    }
    scheduleMicrotask(_layDownAgain);
  }

  void _layDownAgain() {
    if (_lifted || _onMove == null) {
      return;
    }
    final binding = GestureBinding.instance;
    _following = true;
    binding.pointerRouter.addRoute(down.pointer, _hear);
    binding.handlePointerEvent(
      PointerDownEvent(
        timeStamp: down.timeStamp,
        pointer: down.pointer,
        kind: down.kind,
        device: down.device,
        position: down.position,
        buttons: down.buttons,
        viewId: _noView,
      ),
    );
  }

  void _hear(PointerEvent event) {
    switch (event) {
      case PointerMoveEvent():
        _onMove?.call(event);
      case PointerUpEvent():
        final onLift = _onLift;
        letGo();
        onLift?.call(event);
      case PointerCancelEvent():
        final onLift = _onLift;
        letGo();
        onLift?.call(null);
      default:
    }
  }

  /// The menu is done with the hand: it closed while the press was still
  /// down. Its lift, when it comes, reaches no one.
  void letGo() {
    _onMove = null;
    _onLift = null;
    if (_following) {
      _following = false;
      GestureBinding.instance.pointerRouter.removeRoute(down.pointer, _hear);
    }
  }
}
