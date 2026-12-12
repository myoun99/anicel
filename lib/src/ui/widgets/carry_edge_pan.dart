import 'package:flutter/widgets.dart';

import '../timeline/timeline_edge_auto_pan.dart' show edgeAutoPanApply;

/// A scroll view — [child], scrolled by [scrolled] along [axis] — panned
/// while a drag carries its own items, as a layer rail is panned while a
/// drag carries its rows: by the app's one drag-borne edge pan
/// ([edgeAutoPanApply]), per pointer move, the hand reaching into the band
/// at either end. A hand held still at the edge holds still.
///
/// 🗣️F-702-Q8 (유저 2026-12-13): 「전부 「움직일 때만」 — 브러시 격자 · 탭
/// 줄도 레일처럼」 — the media pool's two views (F-702 ⑦: 「드래그해서
/// 다른곳 두려할때 세로스크롤 발생도 안하네」), the brush grid, and the lists
/// whose rows are stood on and moved (`StandOnReorderList`: the brush
/// groups' tabs, the palettes). ↩️The grid and the lists scrolled by
/// Flutter's `EdgeDraggingAutoScroller`, which went on under a still hand.
///
/// The carrier says when it carries ([CarryEdgePanState.carrying]): a
/// sweep of rows pans already, through the rail's own drag, and a press
/// that carries nothing pans nothing.
///
/// Heard around the view, not on the item carried: an item scrolled out of
/// the view is let go of, and its drag hears no more moves — the view hears
/// every one the pointer makes from a press inside it, and hears it before
/// the drag does, so what the drag aims at next is read on the view panned.
///
/// ⚠️MY call (F-702 ⑦): the view pans only while the hand is over it. A
/// pool's carry goes on out to the timeline, and the reach past a view's
/// edge grows with the distance ([edgeAutoPanApply]) — the pool ran to its
/// end under a hand placing a file on a row.
class CarryEdgePan extends StatefulWidget {
  const CarryEdgePan({
    super.key,
    required this.scrolled,
    this.axis = Axis.vertical,
    required this.child,
  });

  /// What scrolls the view.
  final ScrollController scrolled;

  /// Which way the view scrolls.
  final Axis axis;

  final Widget child;

  /// The view around [context] — null outside one.
  static CarryEdgePanState? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_CarryEdgePanScope>()?.pan;

  @override
  State<CarryEdgePan> createState() => CarryEdgePanState();
}

class CarryEdgePanState extends State<CarryEdgePan> {
  /// Whether a drag carries the view's own items now.
  bool carrying = false;

  void _moved(PointerMoveEvent event) {
    final scrolled = widget.scrolled;
    final view = context.findRenderObject();
    if (!carrying || !scrolled.hasClients || view is! RenderBox) {
      return;
    }
    final inside = scrolled.position.context.notificationContext;
    final over = (Offset.zero & view.size).contains(
      view.globalToLocal(event.position),
    );
    if (inside == null || !over) {
      return;
    }
    edgeAutoPanApply(
      context: inside,
      update: DragUpdateDetails(
        globalPosition: event.position,
        delta: event.delta,
      ),
      axis: widget.axis,
    );
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerMove: _moved,
    child: _CarryEdgePanScope(pan: this, child: widget.child),
  );
}

class _CarryEdgePanScope extends InheritedWidget {
  const _CarryEdgePanScope({required this.pan, required super.child});

  final CarryEdgePanState pan;

  @override
  bool updateShouldNotify(_CarryEdgePanScope oldWidget) => false;
}
