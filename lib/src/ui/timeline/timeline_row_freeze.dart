import 'package:flutter/widgets.dart';

import '../../models/layer_sections.dart' show TimelineSection;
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

/// THE ROWS A SECTION PIN FREEZES, as one grid's view holds them (F-689):
/// the first [lead] of its rows along [axis] stand at the view's leading
/// edge once the scroll has brought them there, and the rest are carried
/// under them.
@immutable
final class RowFreeze {
  const RowFreeze({required this.axis, required this.lead});

  /// The axis the rows run along: down the timeline.
  final Axis axis;

  /// How far along [axis] the frozen rows reach.
  final double lead;

  /// Where along the rows a pointer [inView] from the view's leading edge
  /// stands, the view scrolled to [pixels]: on a frozen row where it is
  /// over one, on the rows the scroll carries past them.
  ///
  /// [fromUnder] is a drag pressed on the carried rows: over the frozen
  /// ones it stands on the first row they leave in sight — the view pans
  /// back as it reaches in ([edgeAutoPanLeadOf]) — until the scroll is back
  /// at the top: 🗣️「드래그할땐 제일 위까지 이동해서 그 다음이 해당섹션
  /// 선택범위 작동」 (F-689).
  double rowsAt(double inView, double pixels, {bool fromUnder = false}) {
    if (pixels <= 0 || inView >= lead) {
      return inView + pixels;
    }
    return fromUnder ? lead + pixels : inView;
  }
}

/// [freeze] to every drag pressed under it — on the frozen rows' band
/// where [onTheBand], else on the rows the scroll carries. Read as a drag
/// steps, never built from.
class RowFreezeScope extends InheritedWidget {
  const RowFreezeScope({
    super.key,
    required this.freeze,
    this.onTheBand = false,
    required super.child,
  });

  final RowFreeze freeze;
  final bool onTheBand;

  static RowFreezeScope? _of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RowFreezeScope>();

  @override
  bool updateShouldNotify(RowFreezeScope oldWidget) => false;
}

/// How far a drag pressed under [context] has to move its travel across
/// the rows — its pointer's, now at [global], with what the edge pan
/// scrolled under it since the press, [scrolled], folded in — to stand on
/// the row a freeze SHOWS there ([RowFreeze.rowsAt]); 0 under none.
///
/// A drag counts as though the row it was pressed on goes with the scroll.
/// A row of the band does not: what it is pressed on stands where it was.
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
  if (scrollable == null || view is! RenderBox || !view.hasSize) {
    return 0;
  }
  final inView = partAlong(freeze.axis, view.globalToLocal(global));
  final pixels = scrollable.position.pixels;
  final at = freeze.rowsAt(inView, pixels, fromUnder: !scope.onTheBand);
  return scope.onTheBand ? at - inView - scrolled : at - inView - pixels;
}

/// Where along the rows a position [along] them — as the scroll stands
/// them — under [context] SHOWS one ([RowFreeze.rowsAt]): over the band, a
/// frozen row; itself under no freeze.
double frozenRowsShownAt(BuildContext context, double along) {
  final scope = RowFreezeScope._of(context);
  if (scope == null) {
    return along;
  }
  final scrollable = Scrollable.maybeOf(context, axis: scope.freeze.axis);
  if (scrollable == null) {
    return along;
  }
  final pixels = scrollable.position.pixels;
  return scope.freeze.rowsAt(along - pixels, pixels);
}

/// How far into the view along [axis] a drag pressed under [context]
/// takes its leading edge to be: past the frozen rows for one pressed on
/// the rows the scroll carries while they are scrolled under them, so its
/// reach into the band pans the view back ([RowFreeze.rowsAt]); 0
/// otherwise.
double edgeAutoPanLeadOf(BuildContext context, Axis axis, double pixels) {
  final scope = RowFreezeScope._of(context);
  return scope == null ||
          scope.onTheBand ||
          scope.freeze.axis != axis ||
          pixels <= 0
      ? 0
      : scope.freeze.lead;
}
