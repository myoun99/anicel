import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../input/held_press.dart';
import '../input/value_control_pointers.dart';
import 'instant_tap_region.dart';

/// THE TWO DOORS OF A PRESS MENU, AS ONE BOX (🗣️I-188, 유저 2026-12-02:
/// 「우클릭에 있는 버튼은 비 마우스사용자. 즉 펜이나 터치온리 사용자도 가능한
/// 동작이어야함 … 이 우클릭, 입구 두개로 두고싶음. 역시 우클릭 말고도
/// 길게누르기로도 통일작동하게」): a press of the SECONDARY button — a mouse's
/// right button, a pen's barrel — and a primary press HELD for the
/// platform's long-press time. Both call [onMenu], the one menu.
///
/// A held press opens it only while it is still the TAP it would be if let
/// go now ([InstantTapRegion.pressIsATap]): it has not travelled as far as no
/// tap does, and no edit drag took a step with it. Past that it is the sweep
/// or the move it already is, and no menu comes.
///
/// ★THE MENU TAKES THE PRESS. Once [onMenu] says it opened, the pointer is
/// cancelled for everyone on its path ([HeldPress.take]), so the hand let
/// go after it is no tap — a tap inside a selection would let the selection
/// go — and moved after it is no sweep (I-188 drawing: 「그 뒤 손을 떼도
/// 아무것도 안 함」). Every handler on the path already treats a cancel as
/// 「not a release」, so nothing new has to listen for it. The press goes on
/// to the menu ([HeldPress], 🗣️I-188 ②).
///
/// ⛔A press a CONTROL owns is the control's ([controlOwnsTap]): a button's
/// long press is its tooltip (I-188 drawing: 「메뉴는 버튼이 아닌 곳에서만」).
///
/// One render box and no state, as [InstantTapRegion] is: the rows of a
/// panel mount one each.
///
/// It hears every press in its box, hit child or not, and leaves to its
/// child whether the press goes on to what lies below
/// ([HitTestBehavior.translucent]): the rows' press layers are translucent
/// themselves, so a box that deferred to them would hear none.
class PressMenuRegion extends SingleChildRenderObjectWidget {
  const PressMenuRegion({
    super.key,
    required this.onMenu,
    required Widget super.child,
  });

  /// Opens the menu for [held], the press still down; [context] is this
  /// region, whose box the press's place ([HeldPress.at]) is in. Says
  /// whether a menu opened — only then is the press taken. Null: no menu
  /// here.
  final bool Function(BuildContext context, HeldPress held)? onMenu;

  @override
  RenderPressMenuRegion createRenderObject(BuildContext context) =>
      RenderPressMenuRegion().._wear(this, context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPressMenuRegion renderObject,
  ) => renderObject._wear(this, context);
}

/// [PressMenuRegion]'s box: the press it holds, and the time it is held.
class RenderPressMenuRegion extends RenderProxyBoxWithHitTestBehavior {
  RenderPressMenuRegion() : super(behavior: HitTestBehavior.translucent);

  bool Function(BuildContext context, HeldPress held)? _onMenu;

  /// The region's own element — the box [_onMenu]'s presses are in. A
  /// render object lives exactly as long as the element that made it.
  BuildContext? _context;

  void _wear(PressMenuRegion region, BuildContext context) {
    _onMenu = region.onMenu;
    _context = context;
  }

  /// The primary press being held toward the long-press time.
  PointerDownEvent? _press;
  bool _travelled = false;
  Timer? _hold;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    switch (event) {
      case PointerDownEvent():
        _down(event);
      case PointerMoveEvent(:final pointer, :final position)
          when pointer == _press?.pointer:
        if (InstantTapRegion.travelledPast(_press!.position, position)) {
          _travelled = true;
        }
      case PointerUpEvent(:final pointer) || PointerCancelEvent(:final pointer)
          when pointer == _press?.pointer:
        _forget();
      default:
    }
  }

  void _down(PointerDownEvent event) {
    if (_onMenu == null || controlOwnsTap(event.pointer)) {
      return;
    }
    if ((event.buttons & kSecondaryButton) != 0) {
      _open(event);
      return;
    }
    if (!InstantTapRegion.pressIsPrimary(event)) {
      return;
    }
    _forget();
    _press = event;
    _hold = Timer(kLongPressTimeout, _held);
  }

  /// The press held for the long-press time: still a tap, it opens the menu.
  void _held() {
    final press = _press;
    _hold = null;
    if (press == null) {
      return;
    }
    final stillATap = InstantTapRegion.pressIsATap(
      press.pointer,
      travelled: _travelled,
    );
    _forget();
    if (stillATap) {
      _open(press);
    }
  }

  void _open(PointerDownEvent press) {
    final context = _context;
    final onMenu = _onMenu;
    if (!attached || context == null || onMenu == null) {
      return;
    }
    final held = HeldPress(press);
    if (onMenu(context, held)) {
      held.take();
    }
  }

  void _forget() {
    _hold?.cancel();
    _hold = null;
    _press = null;
    _travelled = false;
  }

  @override
  void detach() {
    _forget();
    super.detach();
  }
}
