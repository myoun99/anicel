import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../services/input/pen_sidecars.dart';
import '../input/control_press_claim.dart' show pointerIsStillOnBox;
import '../input/heard_hand.dart';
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
/// A held press opens it only while it has stayed on the BUTTON it came
/// down on — this box ([pointerIsStillOnBox]), and in a strip of buttons
/// the one under it ([PressMenuRegion.buttonAt]) — and no drag took a step
/// with it ([pointerDragTookAStep]) — and while the button has stayed where
/// it was. Past that it is the sweep, the move or the scroll it already is,
/// and no menu comes.
///
/// 🐛(card a-finger-scrolling-the-layer-panel-opens-the-press-menu, 검증
/// 2027-01-02, Surface) ↩️Only the finger was asked whether it had left. A
/// list scrolled under it takes its rows along, so a slow scroll was always
/// still on the row it began on: the menu opened halfway and the scroll
/// stopped. Asked of the button ([RenderPressMenuRegion._wasCarriedOff]),
/// it holds for every list, whatever scrolls it — none has to say that it
/// does.
///
/// 🐛(card a-finger-dragged-off-its-cell-still-opens-the-frame-menu, 검증
/// 12-17 갤탭) ↩️A strip of cells was a box of buttons whose own drag told
/// them apart: a select takes its first step as the press leaves the cell
/// it pressed (F-138-Q1). A finger the timeline's scroll owns (결정 10: one
/// finger set to anything but 그리기) is no edit drag's, so a finger that
/// crept into the next cell — or dragged along the row and rested — opened
/// the menu of the cell it came down on.
///
/// 🗣️F-709 (유저 2026-12-15): 「이 앱은 항상 그런데 버튼안의 제스처만
/// 인식하도록. 지금은 룰러에서 클릭하고 미세하게 다른 칸 이동해도
/// 우클릭창이뜸. 같은 룰러 버튼 안에만 길게 있어야 우클릭창떠야하는데」 —
/// the one question a press on a control asks (`pointerIsStillOn`), with
/// no threshold. ↩️It asked the tap's slop (12px, I-188): a hold that
/// crept into the next cell opened that one's menu, and one that wandered
/// 13px inside its own button opened none.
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
    this.opensOnHold = true,
    this.opensOnPress,
    this.buttonAt,
    required Widget super.child,
  });

  /// The button under a point of this box, in its coordinates, where the
  /// box is a strip of them — a row's cells, a track's cut blocks: a press
  /// held over another than the one it came down on has left its button.
  /// Null: the box is one button.
  final Object? Function(Offset localPosition)? buttonAt;

  /// Opens the menu for [held], the press still down; [context] is this
  /// region, whose box the press's place ([HeldPress.at]) is in. Says
  /// whether a menu opened — only then is the press taken. Null: no menu
  /// here.
  final bool Function(BuildContext context, HeldPress held)? onMenu;

  /// Whether a primary press held for the long-press time opens the menu.
  /// ↩️F-709 (유저 2026-12-15): 「룰러는 한 칸에서 길게 눌러서 좀
  /// 고민한다던가 하는 상황 많아서 길게누르기가 아니라 같은칸 더블클릭으로
  /// 바꾸고싶음. 우클릭창 여는거」 — not on a ruler ([opensOnPress]).
  final bool opensOnHold;

  /// Whether a primary press opens the menu as it comes down — the second
  /// click of a ruler's double click on one cell (F-709), which its host
  /// heard first: a press reaches the deepest handler first. Null: none
  /// does.
  final bool Function(PointerDownEvent press)? opensOnPress;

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
  bool _opensOnHold = true;
  bool Function(PointerDownEvent press)? _opensOnPress;
  Object? Function(Offset localPosition)? _buttonAt;

  /// The region's own element — the box [_onMenu]'s presses are in. A
  /// render object lives exactly as long as the element that made it.
  BuildContext? _context;

  void _wear(PressMenuRegion region, BuildContext context) {
    _onMenu = region.onMenu;
    _opensOnHold = region.opensOnHold;
    _opensOnPress = region.opensOnPress;
    _buttonAt = region.buttonAt;
    _context = context;
  }

  /// The primary press being held toward the long-press time.
  PointerDownEvent? _press;

  /// Where this box stood as [_press] came down.
  Offset? _stood;

  /// The button of the strip [_press] came down on ([_buttonAt]).
  Object? _button;
  bool _leftItsButton = false;
  Timer? _hold;

  /// The button of the strip under [globalPosition] — null where the box is
  /// one button.
  Object? _buttonUnder(Offset globalPosition) =>
      _buttonAt?.call(globalToLocal(globalPosition));

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    switch (event) {
      case PointerDownEvent():
        _down(event);
      case PointerMoveEvent(:final pointer, :final position)
          when pointer == _press?.pointer:
        if (!pointerIsStillOnBox(this, position) ||
            _buttonUnder(position) != _button) {
          _leftItsButton = true;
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
    if (_opensOnPress?.call(event) ?? false) {
      _open(event);
      return;
    }
    if (!_opensOnHold) {
      return;
    }
    _forget();
    _press = event;
    _button = _buttonUnder(event.position);
    _stood = localToGlobal(Offset.zero);
    _hold = Timer(kLongPressTimeout, _held);
  }

  /// The press held for the long-press time: still on its button once the
  /// hand is heard ([onceTheHandIsHeard]), it opens the menu.
  void _held() {
    final due = _press;
    _hold = null;
    onceTheHandIsHeard(() {
      final press = _press;
      if (press == null || !identical(press, due)) {
        return;
      }
      final stillOnIt =
          !_leftItsButton &&
          !_wasCarriedOff(press) &&
          !pointerDragTookAStep(press.pointer);
      _forget();
      if (stillOnIt) {
        _open(press);
      }
    });
  }

  /// Whether a scroll took this box along since [press]: it stands further
  /// from where it was than a drag begins at. ⛔Not any move at all — where
  /// nothing but the list listens to a press, the list goes with a finger's
  /// every tremble, and a finger held still on a row trembles.
  bool _wasCarriedOff(PointerDownEvent press) {
    final stood = _stood;
    return !attached ||
        stood == null ||
        (localToGlobal(Offset.zero) - stood).distance >
            PenSidecars.hitSlopOf(press.kind, null);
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
    _stood = null;
    _button = null;
    _leftItsButton = false;
  }

  @override
  void detach() {
    _forget();
    super.detach();
  }
}
