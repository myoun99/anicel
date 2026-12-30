import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../timeline/timeline_visible_range.dart'
    show TimelineVisibleRange, calculateVisibleIndexRange;

/// ROWS OF ONE HEIGHT IN A LIST THAT SCROLLS WHOLE, built where the list
/// shows them and nowhere else — it is as tall as all of them.
///
/// For a list that is no [ListView]: Material's menu lays every entry it is
/// handed, to know how wide it is and to scroll them as one. ↩️A menu of
/// 1,500 cuts built 1,500 rows as it opened — the window answered nothing
/// for 239–296 ms, and 68–77 more as it closed (🔬Surface Pro 11, 검증
/// 12-29, card the-cut-list-of-a-long-film-stands-the-app).
///
/// How wide it is, the rows [widest] say: they are built wherever they
/// stand, for the list is laid as wide as its widest row before it is known
/// which rows show.
class RowsBuiltAsSeen extends StatefulWidget {
  const RowsBuiltAsSeen({
    super.key,
    required this.count,
    required this.extent,
    required this.above,
    required this.whole,
    required this.window,
    required this.widest,
    required this.builder,
    this.shows,
  });

  final int count;

  /// How tall each row is.
  final double extent;

  /// How much of the list stands above the first of these rows, and how
  /// tall the [whole] of it is.
  final double above;
  final double whole;

  /// The most of the list shown at once.
  final double window;

  /// The rows no other is wider than — asked only where some are not shown.
  final Iterable<int> Function(BuildContext context) widest;

  final Widget Function(BuildContext context, int index) builder;

  /// The row the list opens showing, where one is named: it stands in the
  /// middle if the list's top would not show it.
  final int? shows;

  @override
  State<RowsBuiltAsSeen> createState() => _RowsBuiltAsSeenState();
}

class _RowsBuiltAsSeenState extends State<RowsBuiltAsSeen> {
  ScrollPosition? _position;
  late TimelineVisibleRange _seen;
  List<int>? _widest;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _widest = null;
    final position = Scrollable.maybeOf(context)?.position;
    if (!identical(position, _position)) {
      final opens = _position == null;
      _position?.removeListener(_scrolled);
      _position = position?..addListener(_scrolled);
      if (opens && position != null) {
        _openShowing(position);
      }
    }
    _seen = _range();
  }

  @override
  void didUpdateWidget(RowsBuiltAsSeen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _widest = null;
    _seen = _range();
  }

  @override
  void dispose() {
    _position?.removeListener(_scrolled);
    super.dispose();
  }

  /// Stands the list where it shows [RowsBuiltAsSeen.shows] — before it is
  /// laid, so no frame shows it elsewhere.
  void _openShowing(ScrollPosition position) {
    final row = widget.shows;
    if (row == null || position.pixels != 0) {
      return;
    }
    final top = widget.above + row * widget.extent;
    final past = widget.whole - widget.window;
    if (past <= 0 || top + widget.extent <= widget.window) {
      return;
    }
    position.correctPixels(
      (top - (widget.window - widget.extent) / 2).clamp(0.0, past),
    );
  }

  void _scrolled() {
    final range = _range();
    if (range != _seen) {
      setState(() => _seen = range);
    }
  }

  TimelineVisibleRange _range() {
    final position = _position;
    if (position == null) {
      return TimelineVisibleRange(
        startIndex: 0,
        endIndexExclusive: widget.count,
      );
    }
    final from = position.pixels - widget.above;
    return calculateVisibleIndexRange(
      scrollOffset: from,
      // What of the window these rows can stand in.
      viewportExtent: math.max(0, widget.window + math.min(0, from)),
      itemExtent: widget.extent,
      itemCount: widget.count,
    );
  }

  @override
  Widget build(BuildContext context) {
    final seen = _seen;
    final indexes = {
      if (seen.count < widget.count) ..._widest ??= [...widget.widest(context)],
      for (var at = seen.startIndex; at < seen.endIndexExclusive; at += 1) at,
    }.toList()..sort();
    return _Rows(
      count: widget.count,
      extent: widget.extent,
      children: [
        for (final index in indexes)
          _RowAt(
            key: ValueKey<int>(index),
            index: index,
            child: widget.builder(context, index),
          ),
      ],
    );
  }
}

class _Place extends ContainerBoxParentData<RenderBox> {
  int index = 0;
}

class _RowAt extends ParentDataWidget<_Place> {
  const _RowAt({super.key, required this.index, required super.child});

  final int index;

  @override
  void applyParentData(RenderObject renderObject) {
    final place = renderObject.parentData! as _Place;
    if (place.index != index) {
      place.index = index;
      renderObject.parent?.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _Rows;
}

class _Rows extends MultiChildRenderObjectWidget {
  const _Rows({
    required this.count,
    required this.extent,
    required super.children,
  });

  final int count;
  final double extent;

  @override
  _RenderRows createRenderObject(BuildContext context) =>
      _RenderRows(count, extent);

  @override
  void updateRenderObject(BuildContext context, _RenderRows renderObject) =>
      renderObject.of(count, extent);
}

class _RenderRows extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _Place>,
        RenderBoxContainerDefaultsMixin<RenderBox, _Place> {
  _RenderRows(this._count, this._extent);

  int _count;
  double _extent;

  void of(int count, double extent) {
    if (count == _count && extent == _extent) {
      return;
    }
    _count = count;
    _extent = extent;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Place) {
      child.parentData = _Place();
    }
  }

  double _widestBy(double Function(RenderBox child) width) =>
      getChildrenAsList().fold(0, (most, row) => math.max(most, width(row)));

  @override
  double computeMinIntrinsicWidth(double height) =>
      _widestBy((row) => row.getMinIntrinsicWidth(_extent));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _widestBy((row) => row.getMaxIntrinsicWidth(_extent));

  @override
  double computeMinIntrinsicHeight(double width) => _count * _extent;

  @override
  double computeMaxIntrinsicHeight(double width) => _count * _extent;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(Size(constraints.maxWidth, _count * _extent));

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    final row = BoxConstraints.tightFor(width: size.width, height: _extent);
    for (final child in getChildrenAsList()) {
      child.layout(row);
      final place = child.parentData! as _Place;
      place.offset = Offset(0, place.index * _extent);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
