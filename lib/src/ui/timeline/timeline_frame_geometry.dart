import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../layout/render_shifted_child.dart';
import '../listenable_rebind.dart';
import 'axis_turn.dart';
import 'timeline_frame_coordinate_policy.dart';
import 'timeline_frame_window.dart'
    show timelineFrameWindowSpanFor, visibleFrameWindowFor;

/// The frame-axis geometry of a timeline row — everything a ZOOM STEP moves.
///
/// It travels as a [ValueListenable] rather than as constructor scalars so a
/// zoom step reaches the rows as a REPAINT/RELAYOUT instead of a rebuild
/// (R28 #4). `frameCellWidth` used to sit in the row memo key, which is
/// correct for a key made of build-time inputs and was exactly the problem:
/// every visible row missed the memo at once and re-built its whole subtree.
/// Measured at 24 layers, that rebuild was ~60% of the step; the painting the
/// rebuild existed to trigger was ~4%.
@immutable
class TimelineFrameGeometry {
  const TimelineFrameGeometry({
    required this.frameCellExtent,
    required this.frameStartIndex,
    required this.frameEndIndexExclusive,
    this.leadingFrameSpacerWidth = 0,
    this.trailingFrameSpacerWidth = 0,
    this.viewExtentPx = 0,
  }) : windowOriginPx = 0,
       windowExtentPx = 0;

  const TimelineFrameGeometry._windowed({
    required this.frameCellExtent,
    required this.frameStartIndex,
    required this.frameEndIndexExclusive,
    required this.leadingFrameSpacerWidth,
    required this.trailingFrameSpacerWidth,
    required this.viewExtentPx,
    required this.windowOriginPx,
    required this.windowExtentPx,
  });

  /// How far along the frames the VIEW reaches — the panel's breadth beside
  /// its rail — and so how many frames a row's painters draw and bake from
  /// the bucket they stand in ([visibleFrameWindowFor]). Zero where nothing
  /// was measured.
  ///
  /// 🚨THE RESIZE LAW (device report 2026-08-17): a view that widens must
  /// reach every row's request set, or the newly exposed cells stay outside
  /// it — a project opened in a small window and enlarged left the new
  /// width's blocks unrendered. It rides here, live, rather than as a
  /// build-time scalar of each painter (row-extent-drag-rebuilds-every-
  /// visible-row, 2026-10-30): ↩️as a scalar it was a memo key, and every
  /// pixel the rail splitter, the dock or the window moved missed every
  /// row's memo at once and built every row of cells again (299 widgets a
  /// splitter step on the default project). A kept row repaints on it.
  final double viewExtentPx;

  /// Main-axis extent of one frame cell (cell width in the horizontal
  /// timeline, frame row height in the X-sheet).
  final double frameCellExtent;

  final int frameStartIndex;
  final int frameEndIndexExclusive;

  /// Main-axis offset of [frameStartIndex]'s leading edge in the ROW's own
  /// coordinates. Under a window (below) this is the content's leading spacer
  /// MINUS [windowOriginPx], so it goes negative as the view scrolls — every
  /// consumer that positions from it lands in window-local coordinates
  /// without knowing the window exists.
  final double leadingFrameSpacerWidth;
  final double trailingFrameSpacerWidth;

  /// THE frame-axis window (zoom round): where the row's laid-out box starts
  /// in content space, and how wide it is. Both zero = no window, and every
  /// getter below collapses to the pre-window behavior.
  ///
  /// The point is that [windowExtentPx] is a PIXEL quantity — viewport plus a
  /// fixed margin — so it does not move when the cell width does. A row whose
  /// box is `frames * cellWidth` re-lays-out its whole subtree on every zoom
  /// step (~25 render objects a row, measured); a row whose box is a constant
  /// window only re-lays-out the box itself and its children's constraints
  /// come back unchanged, which Flutter skips. The scrolled position rides
  /// [windowOriginPx] instead, quantized to the shared window bucket, so it
  /// moves once per bucket crossing rather than per pixel.
  final double windowOriginPx;
  final double windowExtentPx;

  bool get isWindowed => windowExtentPx > 0;

  /// The extent the row's box is LAID OUT at — the window when there is one.
  double get mainExtent => isWindowed ? windowExtentPx : contentMainExtent;

  /// The row's total main-axis extent in CONTENT space, spacers included —
  /// what the row still REPORTS as its size, so the grid's Stack, the
  /// scrolled content and every absolute overlay above see no change.
  double get contentMainExtent =>
      windowOriginPx +
      leadingFrameSpacerWidth +
      frameRangeVisibleWidth(
        startFrameIndex: frameStartIndex,
        endFrameIndexExclusive: frameEndIndexExclusive,
        frameCellWidth: frameCellExtent,
      ) +
      trailingFrameSpacerWidth;

  /// Row-local main-axis offset of [frameIndex]'s leading edge.
  double edgeAt(int frameIndex) => frameVisibleX(
    frameIndex: frameIndex,
    frameStartIndex: frameStartIndex,
    frameCellWidth: frameCellExtent,
    leadingFrameSpacerWidth: leadingFrameSpacerWidth,
  );

  bool contains(int frameIndex) =>
      frameIndex >= frameStartIndex && frameIndex < frameEndIndexExclusive;

  /// The frame whose cell holds [mainOffset] — [edgeAt] read backwards, and
  /// it lives beside it so the two cannot drift. Row-local coordinates, so a
  /// windowed row's scrolled offsets answer without knowing about the window.
  /// Never below frame 0, and held to nothing else: what a press lands on,
  /// which its row then asks whether it is one of its cells
  /// ([frameAtVisibleX]).
  int cellAt(double mainOffset) => frameAtVisibleX(
    visibleX: mainOffset,
    frameStartIndex: frameStartIndex,
    frameCellWidth: frameCellExtent,
    leadingFrameSpacerWidth: leadingFrameSpacerWidth,
  );

  /// [cellAt] clamped INTO the row: a drop past either end names the end
  /// frame rather than an index the row does not have.
  int frameIndexAt(double mainOffset) {
    if (frameCellExtent <= 0 || frameEndIndexExclusive <= frameStartIndex) {
      return frameStartIndex;
    }
    return cellAt(
      mainOffset,
    ).clamp(frameStartIndex, frameEndIndexExclusive - 1);
  }

  /// The window a grid lays its rows in while its view stands in [bucket]
  /// ([timelineFrameWindowSpanFor]): from a margin before the bucket's span
  /// to a margin past the view ([timelineFrameWindowMarginPx]) — moved once
  /// a crossing, exactly when the painters re-window. Itself where there is
  /// no view or no cell to window by: every row keeps the content's box.
  ///
  /// ONE answer for every grid: the timeline's rows, the X-sheet's columns
  /// and the conte's strips (🗣️a-live-dock-frame-costs-a-whole-draw-Q8 —
  /// 「타임라인 · X시트 · 콘티 한 법」). ↩️The timeline and the X-sheet each
  /// worked it out, until the conte came third.
  TimelineFrameGeometry windowedAt(int bucket) {
    if (viewExtentPx <= 0 || frameCellExtent <= 0) {
      return this;
    }
    final spanPx =
        timelineFrameWindowSpanFor(frameCellExtent) * frameCellExtent;
    return windowed(
      originPx: math.max(0.0, bucket * spanPx - timelineFrameWindowMarginPx),
      extentPx: viewExtentPx + 2 * timelineFrameWindowMarginPx,
    );
  }

  /// The same geometry seen through a window starting at [originPx] and
  /// [extentPx] wide, over the same view — [windowedAt]'s, and a test's.
  TimelineFrameGeometry windowed({
    required double originPx,
    required double extentPx,
  }) => TimelineFrameGeometry._windowed(
    frameCellExtent: frameCellExtent,
    frameStartIndex: frameStartIndex,
    frameEndIndexExclusive: frameEndIndexExclusive,
    leadingFrameSpacerWidth: leadingFrameSpacerWidth - originPx,
    trailingFrameSpacerWidth: trailingFrameSpacerWidth,
    viewExtentPx: viewExtentPx,
    windowOriginPx: originPx,
    windowExtentPx: extentPx,
  );

  /// Whether a row laid out under [other] stands laid out under this: all
  /// a layout reads the same — where the window stands along the content
  /// and how far the view reaches are read where the row paints, never
  /// where its pieces are laid ([TimelineFrameAxisRenderMixin]).
  ///
  /// The content's own spacer is compared within a hair: [windowed] takes
  /// the origin off it, and adding it back is not exact for every origin.
  bool laysOutAs(TimelineFrameGeometry other) =>
      laysPiecesOutAs(other) &&
      other.frameEndIndexExclusive == frameEndIndexExclusive &&
      other.trailingFrameSpacerWidth == trailingFrameSpacerWidth;

  /// Whether a piece laid out by frames inside a row's window under [other]
  /// stands laid out under this ([laysOutAs], but for where the axis ends):
  /// a piece is laid by the edges of its own frames ([edgeAt]), and only
  /// the row's box reaches the axis' end (a-live-dock-frame-costs-a-whole-
  /// draw-Q8).
  bool laysPiecesOutAs(TimelineFrameGeometry other) =>
      other.frameCellExtent == frameCellExtent &&
      other.frameStartIndex == frameStartIndex &&
      ((other.leadingFrameSpacerWidth + other.windowOriginPx) -
                  (leadingFrameSpacerWidth + windowOriginPx))
              .abs() <
          1e-6 &&
      other.windowExtentPx == windowExtentPx;

  /// Whether a row that windows itself off [bucket] draws its window
  /// ([rowDrawnFrames]) — it has one.
  bool rowDrawsItsWindow(ValueListenable<int>? bucket) =>
      bucket != null && viewExtentPx > 0 && frameCellExtent > 0;

  /// The frames a ROW draws off [bucket]: with a window, its bucket's
  /// whole — not cut where the axis ends, which a drag past it grows
  /// ([drawsAs]) — and without one, every frame of the axis
  /// ([visibleFrameWindowFor]).
  ({int startIndex, int endIndexExclusive}) rowDrawnFrames(
    ValueListenable<int>? bucket,
  ) => visibleFrameWindowFor(
    bucket: bucket,
    viewportMainExtent: viewExtentPx,
    cellExtent: frameCellExtent,
    frameStartIndex: frameStartIndex,
    frameEndIndexExclusive: rowDrawsTo(bucket),
  );

  /// Where what a ROW draws off [bucket] is cut along the axis
  /// ([rowDrawnFrames]): where the axis ends, for a row with no window.
  int rowDrawsTo(ValueListenable<int>? bucket) =>
      rowDrawsItsWindow(bucket) ? noEnd : frameEndIndexExclusive;

  /// A frame no axis reaches.
  static const int noEnd = 1 << 30;

  /// Whether a row draws under [other] what it draws under this
  /// ([timelineFrameDrawing]): every field it is drawn by — and where the
  /// axis ends only for a row with no window, which draws every frame.
  ///
  /// 🗣️a-live-dock-frame-costs-a-whole-draw-Q8 (유저 2026-11-07): a row
  /// with a window draws its window, not what the axis' end clips
  /// ([rowDrawnFrames]) — so the end a drag grows repaints no row: what it
  /// brings into view the row has drawn already.
  ///
  /// ⛔So nothing a row draws may be read off the axis' end. ↩️It said
  /// 「nothing a row draws stands past the end」 (🔬a cut's own rows, whose
  /// blocks the axis holds), and a TRACK's row stands past it: an S row
  /// shows the sounds after the cut's. What a row builds block by block is
  /// built to the block past the end, and further as the axis reaches it
  /// (`timelineRowBuiltTo`).
  bool drawsAs(TimelineFrameGeometry other) =>
      other.frameCellExtent == frameCellExtent &&
      other.frameStartIndex == frameStartIndex &&
      other.leadingFrameSpacerWidth == leadingFrameSpacerWidth &&
      other.viewExtentPx == viewExtentPx &&
      other.windowOriginPx == windowOriginPx &&
      other.windowExtentPx == windowExtentPx &&
      (isWindowed || other.frameEndIndexExclusive == frameEndIndexExclusive);

  @override
  bool operator ==(Object other) =>
      other is TimelineFrameGeometry &&
      other.frameCellExtent == frameCellExtent &&
      other.frameStartIndex == frameStartIndex &&
      other.frameEndIndexExclusive == frameEndIndexExclusive &&
      other.leadingFrameSpacerWidth == leadingFrameSpacerWidth &&
      other.trailingFrameSpacerWidth == trailingFrameSpacerWidth &&
      other.viewExtentPx == viewExtentPx &&
      other.windowOriginPx == windowOriginPx &&
      other.windowExtentPx == windowExtentPx;

  @override
  int get hashCode => Object.hash(
    frameCellExtent,
    frameStartIndex,
    frameEndIndexExclusive,
    leadingFrameSpacerWidth,
    trailingFrameSpacerWidth,
    viewExtentPx,
    windowOriginPx,
    windowExtentPx,
  );

  @override
  String toString() =>
      'TimelineFrameGeometry(cell $frameCellExtent, '
      '[$frameStartIndex, $frameEndIndexExclusive), '
      'spacers $leadingFrameSpacerWidth/$trailingFrameSpacerWidth, '
      'view $viewExtentPx'
      '${isWindowed ? ', window $windowOriginPx+$windowExtentPx' : ''})';
}

/// Margin the frame-axis window keeps on both sides of the viewport.
///
/// It has to cover everything the view can reveal while the scroll offset
/// stays inside one window bucket, plus the painters' own overscan: a bucket
/// spans at most 4 cells and a cell is at most
/// [TimelineZoomLimits.maxPixelsPerFrame] (38.4), so 153.6 + 2 cells =
/// 230.4px is the worst case. 1024 keeps a wide margin AND is a constant, which is the
/// whole point — a zoom-dependent margin would put the cell width back into
/// the row's constraints.
const double timelineFrameWindowMarginPx = 1024;

/// The live geometry handle a row holds. Its IDENTITY is what the row memo
/// keys on, so it must outlive the zoom steps it reports — owners keep it in
/// their `State` and republish the value.
///
/// Publishing from inside `build` is deliberate and safe HERE because every
/// listener is a render object ([TimelineFrameAxisBox], the row painters'
/// `repaint`): they mark themselves dirty for layout/paint, both of which run
/// after build in the same frame. Do NOT attach a `ValueListenableBuilder` or
/// any `setState` listener to it — that would be a rebuild during build.
typedef TimelineFrameGeometryHandle = ValueNotifier<TimelineFrameGeometry>;

/// What a row's pieces repaint by: [geometry] moving anything they are
/// drawn by ([TimelineFrameGeometry.drawsAs]) — and not its end alone,
/// which a drag past it grows a screen at a time (Q8).
Listenable timelineFrameDrawing(
  ValueListenable<TimelineFrameGeometry> geometry,
) => _drawings[geometry] ??= _TimelineFrameDrawing(geometry);

final Expando<_TimelineFrameDrawing> _drawings = Expando();

/// [timelineFrameDrawing]'s listenable: told by its geometry, it tells its
/// listeners only of what a row draws differently.
class _TimelineFrameDrawing extends ChangeNotifier {
  _TimelineFrameDrawing(this._geometry) : _drawn = _geometry.value;

  final ValueListenable<TimelineFrameGeometry> _geometry;

  /// What the listeners last heard of.
  TimelineFrameGeometry _drawn;

  void _heard() {
    final now = _geometry.value;
    if (now.drawsAs(_drawn)) {
      return;
    }
    _drawn = now;
    notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) {
      _drawn = _geometry.value;
      _geometry.addListener(_heard);
    }
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _geometry.removeListener(_heard);
    }
  }
}

/// Sizes its child along the frame axis from the live geometry.
///
/// This is the geometry's LAYOUT arm: a zoom step changes the row's total
/// width, and this render object relays that out without a single widget
/// rebuilding. Faithful to the `SizedBox` it replaced — the incoming
/// constraints still win.
class TimelineFrameAxisBox extends SingleChildRenderObjectWidget {
  const TimelineFrameAxisBox({
    super.key,
    required this.geometry,
    required this.crossAxisExtent,
    required this.axis,
    required super.child,
  });

  final TimelineFrameGeometryHandle geometry;

  /// How far across the frames the child is laid — or, infinite, as far
  /// across as the box is let: a grid sheet, under every row of its host.
  final double crossAxisExtent;
  final Axis axis;

  @override
  RenderTimelineFrameAxisBox createRenderObject(BuildContext context) =>
      RenderTimelineFrameAxisBox(
        geometry: geometry,
        crossAxisExtent: crossAxisExtent,
        axis: axis,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTimelineFrameAxisBox renderObject,
  ) => renderObject
    ..geometry = geometry
    ..crossAxisExtent = crossAxisExtent
    ..axis = axis;
}

/// [child] laid in [geometry]'s window box, as far across as it is let —
/// a picture of a frame axis that keeps itself while the axis' end grows
/// (Q8: the rows', and a host's grid sheet and ruler under the same law);
/// with no [geometry], [child] as its host lays it.
///
/// [child] is laid at the window's extent, so it draws the window: its
/// frames land [TimelineFrameGeometry.windowOriginPx] back from where the
/// content has them. A child that keeps its picture is a repaint boundary
/// of its own.
Widget timelineFrameWindowed({
  required TimelineFrameGeometryHandle? geometry,
  required Axis axis,
  required Widget child,
}) => geometry == null
    ? child
    : TimelineFrameAxisBox(
        geometry: geometry,
        crossAxisExtent: double.infinity,
        axis: axis,
        child: child,
      );

/// Where a child laid in [geometry]'s window box begins along the content
/// — the window's origin, as the offset the box paints it forward by
/// ([TimelineFrameAxisRenderMixin.windowShift]); none with no geometry.
Offset timelineFrameWindowShift(
  ValueListenable<TimelineFrameGeometry>? geometry,
  Axis axis,
) => offsetAlong(axis, along: geometry?.value.windowOriginPx ?? 0, across: 0);

/// [paint] onto the canvas of a child laid in [geometry]'s window box
/// ([timelineFrameWindowed]) in the content's coordinates: moved back by
/// the very shift the box paints it forward by ([timelineFrameWindowShift]).
void paintAlongTheContent(
  Canvas canvas, {
  required ValueListenable<TimelineFrameGeometry>? geometry,
  required Axis axis,
  required VoidCallback paint,
}) {
  final shift = timelineFrameWindowShift(geometry, axis);
  if (shift == Offset.zero) {
    paint();
    return;
  }
  canvas
    ..save()
    ..translate(-shift.dx, -shift.dy);
  paint();
  canvas.restore();
}

/// A render object subscribed to the live geometry handle for its lifetime,
/// with the row's cross extent and axis beside it — the frame-axis render
/// objects' shared arm ([RenderTimelineFrameAxisBox],
/// [RenderTimelineFrameSpanLayout]), the way the SDK shares
/// `RenderAnimatedOpacityMixin` across two base classes.
///
/// This is the geometry's LAYOUT arm: a zoom step changes the row's total
/// extent through the live handle, and the render object relays that out
/// without a single widget rebuilding. Swapping the handle moves the
/// subscription with it; every setter marks layout, never a rebuild.
mixin TimelineFrameAxisRenderMixin on RenderBox {
  TimelineFrameGeometryHandle? _geometryHandle;
  TimelineFrameGeometryHandle get geometry => _geometryHandle!;
  set geometry(TimelineFrameGeometryHandle value) {
    final current = _geometryHandle;
    if (identical(current, value)) {
      return;
    }
    if (attached) {
      rebindListener(current, value, _follow);
    }
    _geometryHandle = value;
    markNeedsLayout();
  }

  /// What the last layout was laid under ([layOutUnder]).
  TimelineFrameGeometry? _laidOutUnder;

  /// What the last layout or paint this asked for was asked under.
  TimelineFrameGeometry? _heard;

  /// The geometry a layout reads — remembered, so that a window moving
  /// along the content alone is answered with a paint ([_follow]).
  TimelineFrameGeometry layOutUnder() =>
      _laidOutUnder = _heard = geometry.value;

  /// 🚨A WINDOW THAT MOVED IS PAINTED, NOT LAID OUT
  /// (frame-axis-box-at-window-size, 2026-10-30): where the window stands
  /// is read where the row paints, hit-tests and says where its pieces are,
  /// so a crossing lays nothing out. ↩️Every row's box and every span layer
  /// in it was laid out again at each crossing past the window's margin —
  /// 43 on the timeline, 76 on the sheet (24 layers, measured) — each
  /// measuring its semantics again with it.
  ///
  /// 🚨AND WHAT IT DRAWS THE SAME IS NOT PAINTED AGAIN (Q8): the axis' end a
  /// drag grows moves the row's box alone ([standsLaidOutUnder]).
  void _follow() {
    final now = geometry.value;
    final heard = _heard;
    _heard = now;
    final laid = _laidOutUnder;
    if (laid != null && standsLaidOutUnder(now, laid)) {
      if (heard == null || !now.drawsAs(heard)) {
        markNeedsPaint();
        markNeedsSemanticsUpdate();
      }
      return;
    }
    markNeedsLayout();
  }

  /// Whether what this laid out under [laid] stands under [now] — the
  /// row's box, by default, whose size reaches the axis' end
  /// ([TimelineFrameGeometry.laysOutAs]).
  bool standsLaidOutUnder(
    TimelineFrameGeometry now,
    TimelineFrameGeometry laid,
  ) => now.laysOutAs(laid);

  /// Where the window stands along the content, as an offset — what a
  /// piece laid out free of it is painted back by.
  Offset get windowShift => timelineFrameWindowShift(geometry, axis);

  double _crossAxisExtent = 0;
  double get crossAxisExtent => _crossAxisExtent;
  set crossAxisExtent(double value) {
    if (_crossAxisExtent == value) {
      return;
    }
    _crossAxisExtent = value;
    markNeedsLayout();
  }

  Axis _axis = Axis.horizontal;
  Axis get axis => _axis;
  set axis(Axis value) {
    if (_axis == value) {
      return;
    }
    _axis = value;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _geometryHandle!.addListener(_follow);
  }

  @override
  void detach() {
    _geometryHandle!.removeListener(_follow);
    super.detach();
  }
}

class RenderTimelineFrameAxisBox extends RenderProxyBox
    with TimelineFrameAxisRenderMixin, RenderShiftedChildHitTest {
  RenderTimelineFrameAxisBox({
    required TimelineFrameGeometryHandle geometry,
    required double crossAxisExtent,
    required Axis axis,
  }) {
    this.geometry = geometry;
    this.crossAxisExtent = crossAxisExtent;
    this.axis = axis;
  }

  Size _sizeFor(double main, double across) =>
      sizeAlong(axis, along: main, across: across);

  /// How far across the frames the child is laid under [constraints]
  /// ([TimelineFrameAxisBox.crossAxisExtent]).
  double _acrossIn(BoxConstraints constraints) => crossAxisExtent.isFinite
      ? crossAxisExtent
      : extentAcross(axis, constraints.biggest);

  /// [crossAxisExtent] where no constraints are asked: none, where it is
  /// as far as the box is let.
  double get _acrossUnasked => crossAxisExtent.isFinite ? crossAxisExtent : 0;

  /// What the CHILD is laid out at. Windowed, it is the constant window
  /// extent and the incoming constraints are deliberately NOT enforced: the
  /// parent's max is the content width, and clamping to it would put the
  /// content — and so the cell width — back into the child's constraints,
  /// which is the whole thing this exists to avoid. Overflow past the box is
  /// off-screen by construction (the window covers the viewport with margin)
  /// and nothing here clips.
  BoxConstraints _innerConstraints(BoxConstraints constraints) {
    final frames = geometry.value;
    final inner = BoxConstraints.tight(
      _sizeFor(frames.mainExtent, _acrossIn(constraints)),
    );
    return frames.isWindowed ? inner : inner.enforce(constraints);
  }

  /// The box's OWN size stays content-space, so everything above the row —
  /// the grid Stack, the scrolled content, the absolute overlays — sees the
  /// row it always saw.
  Size _outerSize(BoxConstraints constraints) => constraints.constrain(
    _sizeFor(geometry.value.contentMainExtent, _acrossIn(constraints)),
  );

  /// Where the child sits inside this box — read live, so a window that
  /// moved paints it there without a layout ([TimelineFrameAxisRenderMixin]).
  Offset get _childOffset => windowShift;

  @override
  void performLayout() {
    final frames = layOutUnder();
    final child = this.child;
    if (child == null) {
      size = _outerSize(constraints);
      return;
    }
    child.layout(_innerConstraints(constraints), parentUsesSize: true);
    size = frames.isWindowed ? _outerSize(constraints) : child.size;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) {
      context.paintChild(child, offset + _childOffset);
    }
  }

  /// Paint and hit-test read the SAME [_childOffset] — the two cannot drift
  /// into a row that draws in one place and answers pointers in another.
  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    final childOffset = _childOffset;
    transform.translateByDouble(childOffset.dx, childOffset.dy, 0, 1);
  }

  @override
  Offset get childPaintOffset => _childOffset;

  @override
  double computeMinIntrinsicWidth(double height) =>
      _sizeFor(geometry.value.contentMainExtent, _acrossUnasked).width;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      computeMinIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _sizeFor(geometry.value.contentMainExtent, _acrossUnasked).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    if (geometry.value.isWindowed) {
      return _outerSize(constraints);
    }
    return child?.getDryLayout(_innerConstraints(constraints)) ??
        _innerConstraints(constraints).smallest;
  }
}
