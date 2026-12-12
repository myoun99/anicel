import 'package:flutter/material.dart' show Theme;
import 'package:flutter/widgets.dart';

import '../../models/layer_sections.dart' show TimelineSection;
import '../layout/device_grid_scroll_controller.dart'
    show ScrollStill, ScrollStillHold;
import 'axis_turn.dart' show partAlong;
import 'timeline_section_runs.dart';

/// HOW MANY ROWS A SECTION PIN KEEPS IN VIEW — counted from the end the
/// sections stand at, along [runsFromTheEnd]: the timeline's top (camera,
/// then SE), the X-sheet's right end (camera, then SE; F-689-Q3 「X시트도
/// 같은 법으로 열을 고정」). Those rows stay in view while the rest scroll
/// under them.
///
/// 🗣️F-689 (유저 2026-12-10): 「각 버튼 위에 섹션 고정 버튼 넣음 … 동작은
/// 엑셀이나 구글스프레드시트 행/열 고정이랑 똑같음. 스크롤해도 항상
/// 표시되는거고」.
///
/// THE ONE ANSWER every surface reads: which rows stand frozen, and
/// nothing else, is decided here.
///
/// 🗣️The freeze is ONE LINE, as Excel's is: it falls under the last of the
/// leading sections that is pinned, so a pinned SE takes the camera rows
/// over it along — F-689-Q4 (유저 12-10, after correcting Q2 「아니 답변
/// 정정 엑셀처럼 위에 붙도록」): 「엑셀 틀 고정처럼 — 고정선 하나, 그 위는
/// 함께 고정」.
///
/// Only the LEADING runs count: the sections stand in their order from the
/// end, and the first drawing run ends them — a camera row a folder holds
/// among the drawing rows is no part of a section at the end. A hidden
/// section draws no rows, so it has no run here, pinned or not (F-689-Q1).
int timelineFrozenRowCount(
  Iterable<TimelineSectionRun> runsFromTheEnd,
  Set<TimelineSection> pinned,
) {
  var rows = 0;
  var frozen = 0;
  for (final run in runsFromTheEnd) {
    if (run.section == TimelineSection.drawing) {
      break;
    }
    rows += run.rowCount;
    if (pinned.contains(run.section)) {
      frozen = rows;
    }
  }
  return frozen;
}

/// How far in from a view's two edges along its rows the rows a freeze
/// holds there reach ([RowFreeze]) — what the view shows of the rest lies
/// between.
/// The edge of the view a frozen rows' band holds its rows at: the
/// leading one ([RowFreeze.lead]) or the trailing one ([RowFreeze.trail]).
enum FrozenEdge { lead, trail }

typedef FrozenInsets = ({double lead, double trail});

/// No rows held at either edge.
const FrozenInsets noFrozenInsets = (lead: 0, trail: 0);

/// THE ROWS A SECTION PIN FREEZES, as one grid's view holds them (F-689):
/// the first [lead] of its rows along [axis] stand at the view's leading
/// edge once the scroll has carried the rows past their start, and the
/// last [trail] at its trailing edge while the rows run on past it — the
/// timeline's top, the X-sheet's right end (F-689-Q3 「X시트도 같은 법으로
/// 열을 고정」) — and the rest are carried between them.
@immutable
final class RowFreeze {
  const RowFreeze({required this.axis, this.lead = 0, this.trail = 0});

  /// The axis the rows run along: down the timeline, across the X-sheet.
  final Axis axis;

  /// How far along [axis] the rows frozen at the view's leading edge reach.
  final double lead;

  /// [lead] and [trail], as the rows they hold reach into a view.
  FrozenInsets get insets => (lead: lead, trail: trail);

  /// How far along [axis] the rows frozen at its trailing edge reach.
  final double trail;

  /// Whether, scrolled as [view] says, the leading rows stand still: the
  /// rows are carried past their start.
  bool holdsLead(ScrollMetrics view) => lead > 0 && view.pixels > 0;

  /// Whether, scrolled as [view] says, the trailing rows stand still: the
  /// rows run on past the view's trailing edge.
  bool holdsTrail(ScrollMetrics view) =>
      trail > 0 && view.pixels < view.maxScrollExtent;

  /// Where along the rows a pointer [inView] from the view's leading edge
  /// stands, the view scrolled as [view] says: on a frozen row where it is
  /// over one, on the rows the scroll carries between them elsewhere.
  ///
  /// [fromUnder] is a drag pressed on the carried rows: over the frozen
  /// ones it stands on the nearest carried row they leave in sight — the
  /// view pans as it reaches in ([edgeAutoPanInsetsOf]) — until the scroll
  /// has brought them home: 🗣️「드래그할땐 제일 위까지 이동해서 그 다음이
  /// 해당섹션 선택범위 작동」 (F-689).
  double rowsAt(double inView, ScrollMetrics view, {bool fromUnder = false}) {
    final pixels = view.pixels;
    if (holdsLead(view) && inView < lead) {
      return fromUnder ? pixels + lead : inView;
    }
    final trailFrom = view.viewportDimension - trail;
    if (holdsTrail(view) && inView >= trailFrom) {
      // Half a pixel short of the band: the last carried row in sight.
      return fromUnder
          ? pixels + trailFrom - 0.5
          : view.maxScrollExtent + inView;
    }
    return inView + pixels;
  }

  /// Where along the rows the band of these rows at [edge]
  /// ([FrozenRowsBand]) lays what shows [inView] from the view's leading
  /// edge while it is held — the band is laid over all of the rows and held
  /// at its edge.
  double bandAt(double inView, ScrollMetrics view, FrozenEdge edge) =>
      edge == FrozenEdge.trail ? view.maxScrollExtent + inView : inView;

  /// Where along the rows a position [along] them — as the scroll stands
  /// them — SHOWS one, the view scrolled as [view] says ([rowsAt]): itself
  /// in a view not laid out yet.
  double shownAt(double along, ScrollMetrics? view) =>
      view == null || !_laid(view) ? along : rowsAt(along - view.pixels, view);
}

/// [pane] — a grid pane's own layers, laid over all [extent] of its rows
/// as the pane lays them — cut to the rows [freeze] holds at [edge] and
/// held at that edge of the view once the scroll ([controller]) brings them
/// there ([ScrollStillHold]): THE FROZEN ROWS' BAND (F-689). On the
/// grids' ground, and taking every press inside it, so nothing of the rows scrolled under
/// it shows or is pressed; every drag pressed in it is told it was, and at
/// which edge ([RowFreezeScope.band]). A scroll moves its layer and builds
/// nothing.
///
/// A grid that freezes rows at both edges lays a band at each (I-219: the
/// conte's pinned sections at its top, its words row at its foot).
class FrozenRowsBand extends StatelessWidget {
  const FrozenRowsBand({
    super.key,
    required this.freeze,
    required this.edge,
    required this.controller,
    required this.extent,
    required this.pane,
  });

  final RowFreeze freeze;
  final FrozenEdge edge;
  final ScrollController controller;
  final double extent;
  final Widget pane;

  @override
  Widget build(BuildContext context) {
    final atEnd = edge == FrozenEdge.trail;
    final reach = atEnd ? freeze.trail : freeze.lead;
    final down = freeze.axis == Axis.vertical;
    final corner = switch ((down, atEnd)) {
      (true, false) => Alignment.topLeft,
      (true, true) => Alignment.bottomLeft,
      (false, false) => Alignment.topLeft,
      (false, true) => Alignment.topRight,
    };
    return ScrollStill(
      controller: controller,
      axisDirection: down ? AxisDirection.down : AxisDirection.right,
      hold: atEnd
          ? ScrollStillHold.atTrailingEdge
          : ScrollStillHold.atLeadingEdge,
      child: Align(
        alignment: corner,
        child: SizedBox(
          width: down ? double.infinity : reach,
          height: down ? reach : double.infinity,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            child: ClipRect(
              child: OverflowBox(
                alignment: corner,
                minWidth: down ? null : extent,
                maxWidth: down ? null : extent,
                minHeight: down ? extent : null,
                maxHeight: down ? extent : null,
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: RowFreezeScope(
                    freeze: freeze,
                    band: edge,
                    child: pane,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [freeze] to every drag pressed under it — on the frozen rows' band at
/// the edge [band] names, else (null) on the rows the scroll carries. Read
/// as a drag steps, never built from.
class RowFreezeScope extends InheritedWidget {
  const RowFreezeScope({
    super.key,
    required this.freeze,
    this.band,
    required super.child,
  });

  final RowFreeze freeze;
  final FrozenEdge? band;

  static RowFreezeScope? _of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RowFreezeScope>();

  @override
  bool updateShouldNotify(RowFreezeScope oldWidget) => false;
}

/// A [FrozenRowsBand] at each edge [freeze] holds rows at, over a pane
/// [extent] long — [pane] — by the edge it stands at; none where it holds
/// none.
Map<FrozenEdge, Widget> frozenRowsBandsOf({
  required RowFreeze freeze,
  required ScrollController controller,
  required double extent,
  required Widget Function() pane,
}) => {
  for (final (edge, reach) in [
    (FrozenEdge.lead, freeze.lead),
    (FrozenEdge.trail, freeze.trail),
  ])
    if (reach > 0)
      edge: FrozenRowsBand(
        freeze: freeze,
        edge: edge,
        controller: controller,
        extent: extent,
        pane: pane(),
      ),
};

/// How far a drag pressed under [context] has to move its travel across
/// the rows — its pointer's, now at [global], with what the edge pan
/// scrolled under it since the press, [scrolled], folded in — to stand on
/// the row a freeze SHOWS there ([RowFreeze.rowsAt]); 0 under none.
///
/// A drag counts as though the row it was pressed on goes with the scroll.
/// A row of the band does not: it counts where the band lays the pointer
/// ([RowFreeze.bandAt]).
double frozenRowsTravelFix(
  BuildContext context, {
  required Offset global,
  required double scrolled,
}) {
  final scope = RowFreezeScope._of(context);
  if (scope == null) {
    return 0;
  }
  final freeze = scope.freeze;
  final scrollable = Scrollable.maybeOf(context, axis: freeze.axis);
  final view = scrollable?.context.findRenderObject();
  final position = scrollable?.position;
  if (position == null ||
      !_laid(position) ||
      view is! RenderBox ||
      !view.hasSize) {
    return 0;
  }
  final inView = partAlong(freeze.axis, view.globalToLocal(global));
  final band = scope.band;
  final at = freeze.rowsAt(inView, position, fromUnder: band == null);
  return band != null
      ? at - freeze.bandAt(inView, position, band) - scrolled
      : at - inView - position.pixels;
}

/// Where along the rows a position [along] them — as the scroll stands
/// them — under [context] SHOWS one ([RowFreeze.rowsAt]): over the band, a
/// frozen row; itself under no freeze.
double frozenRowsShownAt(BuildContext context, double along) {
  final scope = RowFreezeScope._of(context);
  return scope == null
      ? along
      : scope.freeze.shownAt(
          along,
          Scrollable.maybeOf(context, axis: scope.freeze.axis)?.position,
        );
}

/// The edge of the frozen rows' band [context] stands on
/// ([FrozenRowsBand]) — a pane laid there lays that band's frozen rows
/// alone — or null off every band.
FrozenEdge? frozenBandOf(BuildContext context) =>
    RowFreezeScope._of(context)?.band;

/// How far in from the view's two edges along [axis], scrolled as [view]
/// says, a drag pressed under [context] takes them to stand: past the
/// frozen rows for one pressed on the rows the scroll carries under them,
/// so its reach into the band pans the view ([RowFreeze.rowsAt]); none
/// otherwise.
FrozenInsets edgeAutoPanInsetsOf(
  BuildContext context,
  Axis axis,
  ScrollMetrics view,
) {
  final scope = RowFreezeScope._of(context);
  if (scope == null || scope.band != null || scope.freeze.axis != axis) {
    return noFrozenInsets;
  }
  final freeze = scope.freeze;
  return (
    lead: freeze.holdsLead(view) ? freeze.lead : 0.0,
    trail: freeze.holdsTrail(view) ? freeze.trail : 0.0,
  );
}

/// Whether [position] is laid out: it has its pixels and its extents.
bool _laid(ScrollMetrics position) =>
    position.hasPixels &&
    position.hasContentDimensions &&
    position.hasViewportDimension;
