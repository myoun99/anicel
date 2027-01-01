import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// What says a word each — a strip's pills, strips side by side, buttons that
/// list values — in a row, [gap] apart: each its OWN width while they all fit
/// the room, and where they do not, the widest give width up first (their
/// words ellipsising), down to one cap they share, so a short word is never
/// cut for a long one. It never overflows the room it is given.
///
/// Made wider than they are, what they do with the rest is [rest]'s.
///
/// ↩️A `Flex` of loose `Flexible`s stood in each of its places. It caps
/// everyone at an EQUAL share of the room whether or not they fit, so the
/// long word is cut while room stands empty beside the short one: 「디렉션」
/// beside 「셀」 in the export window's rules column (2026-10-06); the export
/// band's direction pills beside CAM and 「가이드」, 0 px of a 41 px word
/// (I-105, 2026-10-17); 「In place」 beside 「Blocks」 in the onion panel on a
/// Galaxy Tab (card the-onion-buttons-cut-their-words-on-a-tablet).
class OwnWidthRow extends MultiChildRenderObjectWidget {
  const OwnWidthRow({
    super.key,
    this.gap = 0,
    this.rest = RestOfTheRow.empty,
    required super.children,
  });

  final double gap;
  final RestOfTheRow rest;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderOwnWidthRow(gap: gap, rest: rest);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderOwnWidthRow)
        ..gap = gap
        ..rest = rest;
}

/// The room an [OwnWidthRow] is made to take past the widths of its own.
enum RestOfTheRow {
  /// Left empty after the last of them.
  empty,

  /// Everyone's alike: a strip's outline holds pills to its edge. 🗣️I-202
  /// (유저 2026-12-08): 「이름편집창 색, 다른 환경설정같은데서도 여러번
  /// 말한거같은데 흰색 오른쪽 비어있잖아. 알약 테두리 딱 맞추게 하라니까」 — a
  /// window's field stretches what it holds, and the outline ran on past the
  /// last pill, empty.
  everyones,

  /// The narrowest's first: they stand one width, all of them, but for one
  /// whose word asks more — buttons of a panel, which a pick that fits
  /// leaves where they are.
  theNarrowests,
}

class _OwnWidthRowParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderOwnWidthRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _OwnWidthRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _OwnWidthRowParentData> {
  _RenderOwnWidthRow({required double gap, required RestOfTheRow rest})
    : _gap = gap,
      _rest = rest;

  double _gap;
  double get gap => _gap;
  set gap(double gap) {
    if (gap != _gap) {
      _gap = gap;
      markNeedsLayout();
    }
  }

  /// What lies between them, all of it.
  double get _gaps => childCount < 2 ? 0 : _gap * (childCount - 1);

  RestOfTheRow _rest;
  RestOfTheRow get rest => _rest;
  set rest(RestOfTheRow rest) {
    if (rest != _rest) {
      _rest = rest;
      markNeedsLayout();
    }
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _OwnWidthRowParentData) {
      child.parentData = _OwnWidthRowParentData();
    }
  }

  /// What each of [natural] widths is given of [room], [least] of it taken
  /// whatever they are: its own while they all fit, and of what is left over
  /// what [rest] says — else the narrowest keep theirs and the others share
  /// what is left evenly.
  List<double> _sharesOf(List<double> natural, double room, double least) {
    final own = natural.fold(0.0, (sum, width) => sum + width);
    // A row that fits to the hair is a row that fits: one short of its own
    // width by a rounding would wear an ellipsis for it.
    if (own > room + 0.01) {
      return _sharedAfter(
        natural,
        room,
        keeps: (width, share) => width <= share + _hair,
        from: (a, b) => a.compareTo(b),
      );
    }
    if (own >= least) {
      return natural;
    }
    return switch (rest) {
      RestOfTheRow.empty => natural,
      RestOfTheRow.everyones => [
        for (final width in natural) width + (least - own) / natural.length,
      ],
      RestOfTheRow.theNarrowests => _sharedAfter(
        natural,
        least,
        keeps: (width, share) => width > share,
        from: (a, b) => b.compareTo(a),
      ),
    };
  }

  /// [room] shared evenly after those of [natural] that keep their own: asked
  /// one by one [from] an end of them, each with what an even share would be.
  static List<double> _sharedAfter(
    List<double> natural,
    double room, {
    required bool Function(double width, double share) keeps,
    required Comparator<double> from,
  }) {
    final inOrder = [for (var i = 0; i < natural.length; i += 1) i]
      ..sort((a, b) => from(natural[a], natural[b]));
    final shares = [...natural];
    var left = room;
    for (var kept = 0; kept < inOrder.length; kept += 1) {
      final share = left / (inOrder.length - kept);
      if (!keeps(natural[inOrder[kept]], share)) {
        for (final index in inOrder.skip(kept)) {
          shares[index] = share;
        }
        break;
      }
      left -= natural[inOrder[kept]];
    }
    return shares;
  }

  /// How far past its share one may stand and still be kept whole. An
  /// ellipsis costs a word its last glyph and more: taking it from a pill a
  /// third of a pixel over would save the others a third of a pixel (「美術」
  /// read 「美…」 beside two words that were being cut anyway).
  static const double _hair = 1;

  List<double> _sharesIn(BoxConstraints constraints) => _sharesOf(
    [
      for (var child = firstChild; child != null; child = childAfter(child))
        child.getMaxIntrinsicWidth(double.infinity),
    ],
    math.max(0.0, constraints.maxWidth - _gaps),
    constraints.minWidth - _gaps,
  );

  /// The row's size for [constraints], each in it measured by [layOut] at
  /// the width it is given.
  Size _sizeFor(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) layOut,
  ) {
    final shares = _sharesIn(constraints);
    var width = _gaps;
    var height = 0.0;
    var index = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final size = layOut(
        child,
        BoxConstraints(
          minWidth: shares[index],
          maxWidth: shares[index],
          maxHeight: constraints.maxHeight,
        ),
      );
      width += size.width;
      height = height > size.height ? height : size.height;
      index += 1;
    }
    return constraints.constrain(Size(width, height));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _sizeFor(constraints, (child, given) => child.getDryLayout(given));

  @override
  void performLayout() {
    size = _sizeFor(constraints, (child, given) {
      child.layout(given, parentUsesSize: true);
      return child.size;
    });
    var left = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      // In the middle of the row's height, as a `Row` sets its children.
      (child.parentData! as _OwnWidthRowParentData).offset = Offset(
        left,
        (size.height - child.size.height) / 2,
      );
      left += child.size.width + _gap;
    }
  }

  double _across(double Function(RenderBox child) widthOf) {
    var sum = _gaps;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      sum += widthOf(child);
    }
    return sum;
  }

  double _tallest(double Function(RenderBox child) heightOf) {
    var most = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final height = heightOf(child);
      most = most > height ? most : height;
    }
    return most;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _across((child) => child.getMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _across((child) => child.getMaxIntrinsicWidth(height));

  @override
  double computeMinIntrinsicHeight(double width) =>
      _tallest((child) => child.getMinIntrinsicHeight(double.infinity));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _tallest((child) => child.getMaxIntrinsicHeight(double.infinity));

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToHighestActualBaseline(baseline);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
