import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';
import 'drag_chip.dart';

/// A drag that LINKS what it is drawn out of to what it is let go on: a
/// straight line to the pointer from each place in [from], for as long as
/// it is held.
///
/// 🗣️F-734 (유저 2026-12-20), of a row's matte button: 「현재 레이어를
/// 그랩카드ui로서 집는데, 그게아니라 ae처럼 커서까지 그냥 직선으로 이어서 뭔가
/// 이어진다는 느낌 내도록」 — it picks nothing up, so it hangs no chip at the
/// pointer: a [DragChip] is what a drag carries.
///
/// What the place under it says is the line's colour, as it is the chip's
/// edge: danger wherever letting go does nothing, over no place at all as
/// much as over one that says no (F-372), and the accent where it links.
///
/// ⚠️Its TOP-LEFT is the pointer, as a chip's is: the drag's anchor is
/// `pointerDragAnchorStrategy`.
class DragLink extends LeafRenderObjectWidget {
  const DragLink({super.key, required this.from, this.moved, this.verdict});

  /// Where on the screen the lines start, asked as they are drawn: what
  /// they are drawn out of may be scrolled while the drag is held.
  final List<Offset> Function() from;

  /// Told when they move under a pointer that stands still — by a scroll, or
  /// a push of the window they stand in.
  final Listenable? moved;

  /// What the place under the pointer says (`DropVerdictScope`).
  final ValueListenable<bool?>? verdict;

  @override
  RenderDragLink createRenderObject(BuildContext context) => RenderDragLink(
    link: this,
    linked: Theme.of(context).colorScheme.primary,
  );

  @override
  void updateRenderObject(BuildContext context, RenderDragLink renderObject) =>
      renderObject.show(this, linked: Theme.of(context).colorScheme.primary);
}

/// [DragLink]'s lines, of no size of their own: painted from the pointer
/// out, over whatever the overlay they hang in covers.
class RenderDragLink extends RenderBox {
  RenderDragLink({required DragLink link, required Color linked})
    : _link = link,
      _linked = linked;

  static const double _width = 2;

  DragLink _link;
  Color _linked;

  late Listenable _repaint = _repaintOf(_link);

  static Listenable _repaintOf(DragLink link) =>
      Listenable.merge([link.moved, link.verdict]);

  void show(DragLink link, {required Color linked}) {
    if (attached) {
      _repaint.removeListener(markNeedsPaint);
    }
    _link = link;
    _linked = linked;
    _repaint = _repaintOf(link);
    if (attached) {
      _repaint.addListener(markNeedsPaint);
    }
    markNeedsPaint();
  }

  /// The lines as they stand now: from where, to the pointer, in which
  /// colour.
  @visibleForTesting
  ({List<Offset> from, Offset to, Color color}) get debugLines =>
      (from: _link.from(), to: localToGlobal(Offset.zero), color: _color);

  Color get _color =>
      _link.verdict?.value ?? false ? _linked : AppColors.danger;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.smallest;

  @override
  void paint(PaintingContext context, Offset offset) {
    final paint = Paint()
      ..color = _color
      ..strokeWidth = _width
      ..strokeCap = StrokeCap.round;
    for (final start in _link.from()) {
      context.canvas.drawLine(offset + globalToLocal(start), offset, paint);
    }
  }
}
