import 'package:flutter/widgets.dart';

import '../timeline/timeline_edge_auto_pan.dart' show edgeAutoPanApply;

/// The view of the pool's lines — a list's, or the big pictures' — [child]
/// scrolled by [down], panned while a drag carries its own files and
/// folders as a layer rail is panned while a drag carries its rows: by the
/// app's one drag-borne edge pan ([edgeAutoPanApply]), per pointer move,
/// the hand reaching into the band at its top or bottom.
///
/// 🗣️F-702 ⑦ (유저 2026-12-13, 관제 전달): 「드래그해서 다른곳 두려할때
/// 세로스크롤 발생도 안하네」 — and ④ 「레이어처럼 똑같은 법으로」, so the
/// rail's law, not a timer: a hand held still at the edge holds still.
/// A sweep of the picks pans already, through the rail's own drag
/// (`LayerRowDragTarget`); this is the carry's, which Flutter's drag lifts.
///
/// Heard here, around the view, not on the line carried: a line scrolled
/// out of the view is let go of, and its drag hears no more moves — the
/// view hears every one the pointer makes from a press on its lines.
///
/// ⚠️MY call (F-702 ⑦): the view pans only while the hand is over it. A
/// carry goes on out of the pool to the timeline, and the reach past a
/// view's edge grows with the distance ([edgeAutoPanApply]) — the pool ran
/// to its end under a hand placing a file on a row.
class MediaPoolCarryPan extends StatefulWidget {
  const MediaPoolCarryPan({super.key, required this.down, required this.child});

  /// What scrolls the view down.
  final ScrollController down;

  final Widget child;

  /// The view around [context] — null outside one — told a drag lifted its
  /// lines: [MediaPoolCarryPanState.carrying] until the drag is let go.
  static MediaPoolCarryPanState? of(BuildContext context) => context
      .getInheritedWidgetOfExactType<_CarryPanScope>()
      ?.pan;

  @override
  State<MediaPoolCarryPan> createState() => MediaPoolCarryPanState();
}

class MediaPoolCarryPanState extends State<MediaPoolCarryPan> {
  /// Whether a drag carries the view's lines now.
  bool carrying = false;

  void _moved(PointerMoveEvent event) {
    final down = widget.down;
    final view = context.findRenderObject();
    if (!carrying || !down.hasClients || view is! RenderBox) {
      return;
    }
    final inside = down.position.context.notificationContext;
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
      axis: Axis.vertical,
    );
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerMove: _moved,
    child: _CarryPanScope(pan: this, child: widget.child),
  );
}

class _CarryPanScope extends InheritedWidget {
  const _CarryPanScope({required this.pan, required super.child});

  final MediaPoolCarryPanState pan;

  @override
  bool updateShouldNotify(_CarryPanScope oldWidget) => false;
}
