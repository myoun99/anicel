import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// One stretch of the ground under a piece of writing, along the writing's
/// own x axis: it ENDS at [end] — a fraction of the writing's width, the
/// previous run's end being where it starts — and the writing takes [ink]
/// over it.
typedef GroundInkRun = ({double end, Color ink});

/// The runs over a bar with a fill: the empty track, the fill between [near]
/// and [far] (fractions of the writing's width, ordered), the track again.
List<GroundInkRun> groundInkRunsForFill({
  required double near,
  required double far,
  required Color onFill,
  required Color onTrack,
}) {
  if (far <= near) {
    return [(end: 1.0, ink: onTrack)];
  }
  return [
    if (near > 0) (end: near, ink: onTrack),
    (end: far, ink: onFill),
    if (far < 1) (end: 1.0, ink: onTrack),
  ];
}

/// How far a writing [need] long stands in from each end of a box [room]
/// long that keeps [inset] at each: the whole inset while the writing fits
/// between the two, and what it does not fit taken from both alike — as
/// far as the box's ends.
///
/// 🗣️F-577-Q1 (유저 2026-11-16): 「애초에 막대안에 숫자 공간 끝까지 채워서
/// 여백 다 쓰는건줄알았는데 그게 아닌게 의도가아니었음. 여백까지 다
/// 쓸수있게하도록. 모든막대 공용」 — a bar's insets are where its writing
/// rests, not walls, on every bar. 🔬What asked: 「200」 on the S rows'
/// Total is 25.07 px in the app's face where the 40 px bar left 24 between
/// its 8s, and it broke a glyph to a line and showed 「20」. The bar keeps
/// its length (F-409: 「100이라는 숫자가 딱 들어갈 정도면 됨」).
double insetGivenWay({
  required double room,
  required double need,
  required double inset,
}) => math.min(inset, math.max(0.0, (room - need) / 2));

/// Writing whose ink follows the ground under it — the text-on-ground law
/// (`textOnColor`) applied run by run, so one string changes ink PART WAY
/// THROUGH a word where the ground changes under it.
///
/// 🚨ONE WRITING FOR EVERY SURFACE THAT PAINTS BEHIND ITS TEXT (유저
/// 2026-09-11, H38 again): 「브러시 스트로크 프리뷰쪽 이름도 … 전엔 텍스트
/// 전체를 바꿨잖아. 그게아니라 슬라이더 공용 텍스트ui 그대로 재사용」. The
/// bar's fill and a brush row's stroke were two grounds that change along the
/// writing, and both answered the question the same way — here. ↩️F-82
/// (유저 2026-09-11 19:28) took the brush row off it: its name sits on a plate
/// in a fixed colour now (`BrushNameLabel`), and the column-by-column runs
/// only that row needed went with it.
///
/// 🚨THE WRITING IS SET ONCE FOR EACH STRETCH OF THE GROUND, in that
/// stretch's ink and clipped to it — as a stood column is
/// (`VerticalWritingText.inks`). ⛔NOT ONE GRADIENT OVER THE GLYPHS, which is
/// how it was until 2026-12-19: the engine does not draw glyphs in a shader
/// the way it draws them in a colour, and drawn so they parted between a
/// still region's image and the same writing live. 🔬The Surface,
/// `still_edge_probe_main` (card a-live-dock-frame-costs-a-whole-draw): a bar
/// at 56% parted 57/255 over some 75 px of its digits; at 0% and at 100% —
/// one ink, no shader — 2 to 5, and no pixel past 8.
///
/// ⛔Nor a `ShaderMask`, how the bar did this before that (2026-09-08 ~
/// 09-10): that is an offscreen layer per writing on every frame the app
/// produces, and the brush list once measured that kind of layer
/// (`ColorFiltered`) at 7.4 ms a frame for four rows.
///
/// ↩️Laid twice and clipped was the first shape the bar tried, left because
/// assistive tech read it twice. One of the settings is read now, and found;
/// the others are it again in another ink
/// ([_RenderWritingBox.visitChildrenForSemantics], [_WritingElement]).
class GroundInkWriting extends StatelessWidget {
  const GroundInkWriting({
    super.key,
    required this.runs,
    this.inset = 0,
    this.alignment,
    required this.builder,
  });

  /// The ground under the writing, left to right — see [GroundInkRun].
  final List<GroundInkRun> runs;

  /// How far the writing stands in from each end of its box while it fits
  /// there; a writing that does not takes it, both ends alike, as far as
  /// the box's ends ([insetGivenWay]). The runs are fractions of the WHOLE
  /// box, inset and all.
  final double inset;

  /// Where the writing stands between its insets — an [Align] round it — or
  /// null for a writing that fills that room.
  final Alignment? alignment;

  /// Builds the writing with [ink] — a `color` — merged into its text
  /// styles; asked once for each stretch of a ground that changes.
  /// ⚠️`TextStyle.merge` hands the ink over whatever colour the styles
  /// carried, so they need not clear their own.
  final Widget Function(BuildContext context, TextStyle ink) builder;

  /// 🪶The box right above the writing stands it in its place — the
  /// [inset] and the [alignment] — where a [Padding] and an [Align] were
  /// two boxes more for every bar a tab reopens (card frame-panels-build-
  /// in-one-frame, 2026-10-28).
  @override
  Widget build(BuildContext context) {
    // Two runs side by side in one ink are one stretch to a writing.
    final inks = <Color>[];
    final ends = <double>[];
    for (final run in runs) {
      if (inks.isNotEmpty && inks.last == run.ink) {
        ends.last = run.end;
      } else {
        inks.add(run.ink);
        ends.add(run.end);
      }
    }
    return _WritingBox(
      inset: inset,
      alignment: alignment,
      stretches: ends,
      writings: [
        for (final ink in inks) builder(context, TextStyle(color: ink)),
      ],
    );
  }
}

/// The box a writing stands in, holding it once for each of its [stretches]
/// — all laid out alike, in one place, each painted in its own.
///
/// 🚨(2026-09-26) A ground that starts or stops changing under the writing
/// lays out this box and nothing above it. The bar's own fixed-height box is
/// not a relayout boundary (its height is fixed; the row above it is not),
/// so a bar whose fill crossed into or out of its words laid out everything
/// up to the row's first boundary — on a brush pick, three bars flipped and
/// laid the whole tool settings column out again, each object laid out a
/// semantics update too. Every bar hands its writing tight constraints, and
/// a box laid out under tight constraints IS a relayout boundary. A change
/// that only MOVES under the writing lays out nothing: it is painted again.
///
/// It is also the box right above the writing, so it stands the writing in
/// its place ([GroundInkWriting.inset], [GroundInkWriting.alignment]) —
/// laid out as a [Padding] round an [Align] lays it out, the padding an
/// inset that gives way to a writing that needs it.
class _WritingBox extends MultiChildRenderObjectWidget {
  const _WritingBox({
    required this.inset,
    required this.alignment,
    required this.stretches,
    required List<Widget> writings,
  }) : assert(stretches.length == writings.length),
       super(children: writings);

  final double inset;
  final Alignment? alignment;

  /// Where each writing's stretch of the box ends, as fractions of its
  /// width, left to right.
  final List<double> stretches;

  @override
  MultiChildRenderObjectElement createElement() => _WritingElement(this);

  @override
  _RenderWritingBox createRenderObject(BuildContext context) =>
      _RenderWritingBox(
        inset: inset,
        alignment: alignment,
        stretches: stretches,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderWritingBox renderObject,
  ) {
    renderObject
      ..inset = inset
      ..alignment = alignment
      ..stretches = stretches;
  }
}

class _WritingElement extends MultiChildRenderObjectElement {
  _WritingElement(super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) =>
      children.take(1).forEach(visitor);
}

class _WritingParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderWritingBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _WritingParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _WritingParentData> {
  _RenderWritingBox({
    required double inset,
    required Alignment? alignment,
    required List<double> stretches,
  }) : _inset = inset,
       _alignment = alignment,
       _stretches = stretches;

  double get inset => _inset;
  double _inset;
  set inset(double value) {
    if (_inset == value) {
      return;
    }
    _inset = value;
    markNeedsLayout();
  }

  Alignment? get alignment => _alignment;
  Alignment? _alignment;
  set alignment(Alignment? value) {
    if (_alignment == value) {
      return;
    }
    _alignment = value;
    markNeedsLayout();
  }

  List<double> get stretches => _stretches;
  List<double> _stretches;
  set stretches(List<double> value) {
    if (listEquals(_stretches, value)) {
      return;
    }
    _stretches = value;
    markNeedsPaint();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _WritingParentData) {
      child.parentData = _WritingParentData();
    }
  }

  /// How far the writing stands in from each end of this box [room] wide:
  /// its [inset], given way as far as the writing needs ([insetGivenWay]).
  /// All of it in a box that states no width.
  double _insetIn(double room) {
    final child = firstChild;
    if (_inset == 0 || child == null || room == double.infinity) {
      return _inset;
    }
    return insetGivenWay(
      room: room,
      need: child.getMaxIntrinsicWidth(double.infinity),
      inset: _inset,
    );
  }

  /// The box and where the child stands in it, under [constraints], with
  /// [layChild] laying the child out — a [Padding]'s answer round an
  /// [Align]'s, each as its own render object gives it, the padding being
  /// what the writing leaves of its inset ([_insetIn]).
  ///
  /// 🪶A writing that stands in its room is laid between whole insets
  /// first, and asked what it needs only where it filled that room — a
  /// text's width is its one-line width clamped to the room, so a text
  /// that fits did not. 🔬Asked of every bar, the ask was about a ninth of
  /// laying 240 rail bars out (debug, 2026-11-16: 40 → 45 ms, and 31 → 36
  /// on a change of every value); asked so, they cost what they did before
  /// the law (39–41 ms, 30–36). A writing that fills its room asks always:
  /// it says nothing by its width.
  ({Size size, Offset childAt}) _place(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) layChild,
  ) {
    BoxConstraints within(double inset) =>
        constraints.deflate(EdgeInsets.symmetric(horizontal: inset));
    final child = firstChild;
    var inset = _inset;
    var innerSize = Size.zero;
    var at = Offset.zero;
    if (_alignment case final alignment?) {
      var inner = within(inset);
      var laid = child == null ? null : layChild(child, inner.loosen());
      if (child != null && laid != null && laid.width >= inner.maxWidth) {
        final given = _insetIn(constraints.maxWidth);
        if (given != inset) {
          inset = given;
          inner = within(inset);
          laid = layChild(child, inner.loosen());
        }
      }
      innerSize = inner.constrain(
        Size(
          inner.maxWidth == double.infinity
              ? laid?.width ?? 0
              : double.infinity,
          inner.maxHeight == double.infinity
              ? laid?.height ?? 0
              : double.infinity,
        ),
      );
      if (laid != null) {
        at = alignment.alongOffset(innerSize - laid as Offset);
      }
    } else if (child != null) {
      inset = _insetIn(constraints.maxWidth);
      innerSize = layChild(child, within(inset));
    }
    return (
      size: constraints.constrain(
        Size(inset * 2 + innerSize.width, innerSize.height),
      ),
      childAt: Offset(inset, 0) + at,
    );
  }

  @override
  void performLayout() {
    var within = constraints;
    final placed = _place(constraints, (child, constraints) {
      within = constraints;
      child.layout(constraints, parentUsesSize: true);
      return child.size;
    });
    size = placed.size;
    final first = firstChild;
    for (var child = first; child != null; child = childAfter(child)) {
      if (child != first) {
        child.layout(within);
      }
      (child.parentData! as _WritingParentData).offset = placed.childAt;
    }
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) => _place(
    constraints,
    (child, constraints) => child.getDryLayout(constraints),
  ).size;

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = firstChild;
    if (child == null) {
      return null;
    }
    BoxConstraints? childConstraints;
    final placed = _place(constraints, (child, constraints) {
      childConstraints = constraints;
      return child.getDryLayout(constraints);
    });
    final distance = child.getDryBaseline(childConstraints!, baseline);
    return distance == null ? null : distance + placed.childAt.dy;
  }

  // The intrinsics answer for the writing at rest, its insets whole: what a
  // host that sizes itself round the writing gives it.
  @override
  double computeMinIntrinsicWidth(double height) =>
      _inset * 2 + (firstChild?.getMinIntrinsicWidth(height) ?? 0);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _inset * 2 + (firstChild?.getMaxIntrinsicWidth(height) ?? 0);

  @override
  double computeMinIntrinsicHeight(double width) =>
      firstChild?.getMinIntrinsicHeight(_innerWidth(width)) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      firstChild?.getMaxIntrinsicHeight(_innerWidth(width)) ?? 0;

  double _innerWidth(double width) => math.max(0.0, width - _inset * 2);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final first = firstChild;
    final distance = first?.getDistanceToActualBaseline(baseline);
    return distance == null ? null : distance + _offsetOf(first!).dy;
  }

  Offset _offsetOf(RenderBox child) =>
      (child.parentData! as _WritingParentData).offset;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (firstChild case final first?) {
      visitor(first);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final first = firstChild;
    return first != null &&
        result.addWithPaintOffset(
          offset: _offsetOf(first),
          position: position,
          hitTest: (result, position) =>
              first.hitTest(result, position: position),
        );
  }

  /// Each writing in its stretch. The box's own edges cut nothing — one ink
  /// is not clipped, so the same writing in two must not lose a glyph's
  /// overhang — and where the ink changes the cut is hard, at a whole pixel:
  /// two soft cuts that meet let the ground through between them.
  @override
  void paint(PaintingContext context, Offset offset) {
    void paintWriting(RenderBox writing, PaintingContext context, Offset at) =>
        context.paintChild(writing, at + _offsetOf(writing));
    if (childCount == 1) {
      paintWriting(firstChild!, context, offset);
      return;
    }
    final open = (Offset.zero & size).inflate(size.height);
    var from = open.left;
    for (final (index, writing) in getChildrenAsList().indexed) {
      final to = writing == lastChild
          ? open.right
          : _stretches[index] * size.width;
      context.pushClipRect(
        writing.needsCompositing,
        offset,
        Rect.fromLTRB(from, open.top, to, open.bottom),
        (context, offset) => paintWriting(writing, context, offset),
        clipBehavior: Clip.hardEdge,
      );
      from = to;
    }
  }
}
