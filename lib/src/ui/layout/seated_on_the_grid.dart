import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'device_grid.dart';
import 'render_shifted_child.dart';

/// [child] — a dialog, that stands what it shows in the middle of the room
/// it is given — with what it shows on the device grid: [CentredOnTheGrid]
/// is put round that, inside.
///
/// A middle is half of what is left over, and half a pixel is off the grid:
/// a window then stood between two device rows with everything in it, and a
/// canvas in one, laid a tile at a time, showed a line through the drawing
/// at every tile's edge (🔬2026-12-20, the first launch's window at 1.6).
/// What is left over is known once the window is laid out, so the whole
/// dialog is painted that fraction over — its surface and what is on it
/// alike. ⛔Nothing is measured ([DeviceGrid]).
///
/// ⚠️For the room's own edge to be on the grid is the dialog's part.
class SeatsItsWindow extends SingleChildRenderObjectWidget {
  const SeatsItsWindow({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSeatsItsWindow();
}

class _RenderSeatsItsWindow extends RenderProxyBox
    with RenderShiftedChildHitTest {
  @override
  Offset get childPaintOffset => _over;
  Offset _over = Offset.zero;

  /// Paints the dialog [value] over — told as its window is laid out.
  void stand(Offset value) {
    if (value == _over) return;
    _over = value;
    markNeedsPaint();
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) =>
      transform.translateByDouble(_over.dx, _over.dy, 0, 1);

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, offset + _over);
}

/// What [SeatsItsWindow]'s dialog stands in the middle of its room.
class CentredOnTheGrid extends SingleChildRenderObjectWidget {
  const CentredOnTheGrid({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCentredOnTheGrid(DeviceGrid.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderCentredOnTheGrid).grid = DeviceGrid.of(context);
}

/// A box laid out to [grid]: another grid lays it out again.
abstract class _RenderOnGrid extends RenderProxyBox {
  _RenderOnGrid(this._grid);

  DeviceGrid get grid => _grid;
  DeviceGrid _grid;
  set grid(DeviceGrid value) {
    if (value == _grid) return;
    _grid = value;
    markNeedsLayout();
  }
}

class _RenderCentredOnTheGrid extends _RenderOnGrid {
  _RenderCentredOnTheGrid(super.grid);

  @override
  void performLayout() {
    super.performLayout();
    double over(double room, double side) {
      final start = (room - side) / 2;
      return start.isFinite ? grid.nearest(start) - start : 0;
    }

    var above = parent;
    while (above != null && above is! _RenderSeatsItsWindow) {
      above = above.parent;
    }
    (above as _RenderSeatsItsWindow?)?.stand(
      Offset(
        over(constraints.maxWidth, size.width),
        over(constraints.maxHeight, size.height),
      ),
    );
  }
}

/// [child], and under it what is left of its last device row: what follows
/// it down a column starts on the grid whatever the words in it came to.
class EndsOnTheGrid extends SingleChildRenderObjectWidget {
  const EndsOnTheGrid({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEndsOnTheGrid(DeviceGrid.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderEndsOnTheGrid).grid = DeviceGrid.of(context);
}

class _RenderEndsOnTheGrid extends _RenderOnGrid {
  _RenderEndsOnTheGrid(super.grid);

  Size _ended(Size child, BoxConstraints constraints) => constraints.constrain(
    Size(child.width, grid.clearance(child.height)),
  );

  @override
  void performLayout() {
    super.performLayout();
    size = _ended(size, constraints);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _ended(super.computeDryLayout(constraints), constraints);
}
