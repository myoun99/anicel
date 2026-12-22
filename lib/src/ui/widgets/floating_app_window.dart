import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show DragGestureRecognizer, DragStartBehavior;
import 'package:flutter/material.dart';

import 'over_the_page.dart';
import 'travel_debt.dart';

/// A window that FLOATS over the workspace: the canvas under it keeps taking
/// strokes while it is open, its title bar moves it, and it opens where it
/// was left (I-141-Q3, 유저 2026-10-29: 「떠 있는 창(클튜처럼)」 — the brush
/// detail window, tried against the canvas while it stays open).
///
/// 🚨IT IS NOT A ROUTE: a route's barrier eats input aimed at everything
/// under it even when it is transparent, so a window that has to survive a
/// canvas stroke cannot be one. It rides an [OverlayPortal], as the colour
/// window's pinned popup did (gone with I-131; its reason is kept in
/// `anchored_popup.dart`), which buys three things a raw overlay entry
/// would each need code for:
///
///  * the window rebuilds when its anchor ([child]) rebuilds, so what it
///    shows is the anchor's values as they stand;
///  * `Theme`, `MediaQuery` and the rest flow in from the anchor's place in
///    the tree;
///  * the anchor going away takes the window with it, so nothing is left
///    floating with no one to close it.
///
/// Only the window's own box takes hits: there is no fill and no barrier
/// between it and the canvas. What opens and closes it is its host's —
/// [controller] — and the window's own close button.
class FloatingAppWindow extends StatefulWidget {
  const FloatingAppWindow({
    super.key,
    required this.controller,
    required this.at,
    required this.size,
    required this.window,
    required this.child,
  });

  final OverlayPortalController controller;

  /// Where the window's top-left stands in the overlay — null until it has
  /// been moved, which centres it. Held by the host, so it can outlive the
  /// window.
  final ValueNotifier<Offset?> at;

  /// The window's size, kept inside the screen.
  final Size size;

  /// The window at [Size], handed what its title bar moves it by
  /// (`AppWindow.titleGrip`). Built as the window opens and as its anchor
  /// rebuilds, never as it moves.
  final Widget Function(
    BuildContext context,
    Size size,
    void Function(DragGestureRecognizer recognizer) titleGrip,
  )
  window;

  /// The anchor: what the window lives and dies with.
  final Widget child;

  @override
  State<FloatingAppWindow> createState() => _FloatingAppWindowState();
}

class _FloatingAppWindowState extends State<FloatingAppWindow> {
  /// How far the hand has run past the screen's edge, an axis each: the
  /// window waits there till it is back.
  final _x = TravelDebt();
  final _y = TravelDebt();

  final _box = GlobalKey();

  /// The window's box while it is up ([OverThePage]).
  RenderBox? _window() =>
      _box.currentContext?.findRenderObject() as RenderBox?;

  @override
  void initState() {
    super.initState();
    OverThePage.stands(_window);
  }

  @override
  void dispose() {
    OverThePage.goes(_window);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: widget.controller,
    // The overlay's own size, not the media's: it is what the window stands
    // in. Measured as it is laid out, so the window follows a screen that
    // changes shape — kept inside it as a layout clamp, not a stored one:
    // the screen growing back puts the window back where it was left.
    // ⚠️The Stack takes no press of its own: only the window's box does.
    overlayChildBuilder: (_) => LayoutBuilder(
      builder: (context, room) => _standing(context, room.biggest),
    ),
    child: widget.child,
  );

  /// The window where it stands in [screen].
  Widget _standing(BuildContext context, Size screen) {
    final box = Size(
      math.min(widget.size.width, screen.width),
      math.min(widget.size.height, screen.height),
    );
    Offset place() => _inside(
      widget.at.value ?? screen.center(Offset.zero) - box.center(Offset.zero),
      screen,
      box,
    );
    return ValueListenableBuilder<Offset?>(
      valueListenable: widget.at,
      builder: (context, _, window) {
        final Offset(:dx, :dy) = place();
        return Stack(
          children: [
            Positioned(
              left: dx,
              top: dy,
              width: box.width,
              height: box.height,
              child: window!,
            ),
          ],
        );
      },
      // 🚨ONE WINDOW, MOVED: built and painted here once, and a move lays it
      // elsewhere (F-733, 유저 2026-12-20 「커서대로 안따라옴 … 렉」 — every
      // move built every row of the brush's settings again).
      child: RepaintBoundary(
        key: _box,
        child: widget.window(
          context,
          box,
          (recognizer) => recognizer
            ..dragStartBehavior = DragStartBehavior.down
            ..onDown = ((_) {
              _x.clear();
              _y.clear();
            })
            ..onUpdate = (drag) => _move(
              drag.delta,
              place(),
              (place) => _inside(place, screen, box),
            ),
        ),
      ),
    );
  }

  /// Moves the window by [delta] from where it stands NOW, [from] — not from
  /// where the last frame drew it: a mouse or a pen moves several times a
  /// frame, and every move but the frame's last was lost (F-733). What
  /// [inside] keeps back at the screen's edge the hand pays on its way back
  /// ([TravelDebt]), so the spot it took stays under it.
  void _move(
    Offset delta,
    Offset from,
    Offset Function(Offset place) inside,
  ) {
    var to = from;
    _x.apply(delta.dx, (dx) {
      to = inside(to + Offset(dx, 0));
      return to.dx - from.dx;
    });
    _y.apply(delta.dy, (dy) {
      to = inside(to + Offset(0, dy));
      return to.dy - from.dy;
    });
    widget.at.value = to;
  }

  /// [place] moved as little as it takes for a [box] there to stand inside
  /// [screen].
  static Offset _inside(Offset place, Size screen, Size box) => Offset(
    place.dx.clamp(0, screen.width - box.width).toDouble(),
    place.dy.clamp(0, screen.height - box.height).toDouble(),
  );
}
