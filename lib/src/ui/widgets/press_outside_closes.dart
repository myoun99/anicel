/// 🚨A PRESS OUTSIDE A WINDOW CLOSES IT, ON THE PRESS'S DOWN — whatever the
/// press goes on to be: a click, a drag, the other button.
///
/// Flutter's modal barrier closes on a completed TAP, so a drag begun
/// outside — a slider grab, a canvas stroke — left the window standing.
/// 「드래그든 뭐든 다른곳 조작하면 사라지도록」 (R27 #5, 2026-07-22) was
/// kept by the anchored popups alone, on a field of their own; the dialogs
/// and the lists kept the barrier's tap. 🗣️F-712 (유저 2026-12-15): 「마커
/// 편집창같은 우클릭창, 창 이외 클릭하면 잘 사라지는데 창 이외 드래그하면
/// 안사라짐」 — so the field is this one widget, and every window carries it:
/// the window shell (`AppWindow`), the anchored popup and the flyout's list.
///
/// 🗣️fx-button-first-click-after-install-is-swallowed-Q1 (유저 11-11):
/// 「지금대로 — 닫기만 한다」 — the press outside closes the window and
/// reaches nothing under it.
///
/// It is the ROUTE's: a window whose barrier would not dismiss it
/// ([ModalRoute.barrierDismissible] false — the window that stays until it
/// is answered) carries no field, and a route that is not the top one —
/// on its way out, or under another — takes no press through it.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lays [child] out as it is, and over the route it stands in a field that
/// takes every press the route's page does not and closes the route on that
/// press's down. The field wears the key `<label>-dismiss-field`.
///
/// ⚠️Over the page, not under it: a window's page is not always the app's
/// to build (the flyout's list is Flutter's `showMenu`), and an entry of
/// its own between the barrier and the page is moved to the top of the
/// overlay by the next push ([Overlay.rearrange] puts the entries the
/// navigator does not name above the ones it does). An [OverlayPortal]'s
/// child is painted right after the entry its portal stands in, and moves
/// with it — so the field lies over the page and asks the page, point by
/// point, whether it is there ([ModalRoute.subtreeContext]).
class PressOutsideCloses extends StatefulWidget {
  const PressOutsideCloses({
    super.key,
    required this.label,
    required this.child,
  });

  /// Names the field: `<label>-dismiss-field`.
  final String label;

  final Widget child;

  @override
  State<PressOutsideCloses> createState() => _PressOutsideClosesState();
}

class _PressOutsideClosesState extends State<PressOutsideCloses> {
  final _field = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    _field.show();
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route == null || !route.barrierDismissible) {
      return widget.child;
    }
    return OverlayPortal(
      controller: _field,
      overlayChildBuilder: (_) => _OutsideField(
        key: ValueKey<String>('${widget.label}-dismiss-field'),
        route: route,
      ),
      child: widget.child,
    );
  }
}

class _OutsideField extends LeafRenderObjectWidget {
  const _OutsideField({super.key, required this.route});

  final ModalRoute<Object?> route;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderOutsideField(route);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderOutsideField renderObject,
  ) {
    renderObject.route = route;
  }
}

class _RenderOutsideField extends RenderBox {
  _RenderOutsideField(this.route);

  ModalRoute<Object?> route;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position) ||
        !route.isCurrent ||
        _thePageIsAt(position)) {
      return false;
    }
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  bool _thePageIsAt(Offset position) {
    final page = route.subtreeContext?.findRenderObject();
    if (page is! RenderBox || !page.hasSize) {
      return false;
    }
    return page.hitTest(
      BoxHitTestResult(),
      position: page.globalToLocal(localToGlobal(position)),
    );
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent && route.isCurrent) {
      route.navigator?.maybePop();
    }
  }
}
