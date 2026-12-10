import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../layout/device_grid_scroll_controller.dart' show ScrollFollower;
import '../panels/panel_collapsed_scope.dart';
import 'axis_turn.dart' show extentAlong, partAlong;
import 'timeline_grid_screen.dart' show TimelineGridScreenHost;
import 'timeline_grid_tile_store.dart';
import 'timeline_row_edges.dart';
import 'timeline_row_freeze.dart'
    show FrozenInsets, edgeAutoPanInsetsOf, noFrozenInsets;

/// How far a drag at [pos] has pushed past either end of a [extent]-long
/// axis, once it enters the [edge]-wide band at either end: negative near
/// the start, positive near the end, zero in the middle. The caller adds
/// this to its scroll offset to auto-pan.
///
/// Every timeline and storyboard edge-scroll shares this 24px band, so the
/// band width and the past-the-edge math live here once.
///
/// The band NARROWS with the viewport, never past a quarter of it, so half
/// the viewport is always neutral middle.
///
/// R10 R6 made small viewports reachable for the first time — the x-sheet's
/// frame rail is 66–96px at real dock heights and can be smaller — and a
/// fixed 24px band there is most of the rail: two of them leave 18px of
/// middle in a 66px rail, so a plain press (the rail scrubs from
/// `onPointerDown`, not only from a drag) reads as an edge push and the
/// playhead runs away under a stationary pen. Zeroing only below 48px, as
/// the first fix did, was a cliff rather than an answer: it left every
/// viewport a user can actually produce on the wrong side of it.
/// The scroll offset that brings `[start, start + extent)` inside a
/// [viewport]-long window currently at [offset], or [offset] unchanged when
/// it is already there.
///
/// R5 (user, 2026-08-09): the arrow keys walk rows and frames, and the walk
/// used to leave the viewport behind — you kept selecting things you could
/// not see. NEAREST-EDGE reveal, like every list in every editor: it moves
/// the least it can, so a step that only just goes off screen brings the
/// view along by one step instead of re-centring and losing your place.
///
/// [margin] keeps a sliver of the neighbour visible past the revealed item,
/// which is what makes a walk read as a walk rather than as a series of
/// jumps to the very edge. A margin the viewport cannot afford stands down
/// instead of fighting itself.
/// The window a reveal measures against: where it is scrolled to, and how
/// long it is.
typedef ScrollWindow = ({double offset, double viewport});

/// The item a reveal is for: where it starts, how long it is, and how much
/// of its neighbour to keep visible past it.
typedef RevealedItem = ({double start, double extent, double margin});

double revealScrollOffset(ScrollWindow window, RevealedItem item) {
  if (window.viewport <= 0) {
    return window.offset;
  }
  final pad = math.min(
    item.margin,
    math.max(0.0, (window.viewport - item.extent) / 2),
  );
  if (item.start - pad < window.offset) {
    return item.start - pad;
  }
  final end = item.start + item.extent + pad;
  if (end > window.offset + window.viewport) {
    return end - window.viewport;
  }
  return window.offset;
}

/// The scroll offset that PAGES a [window] to [item] — it stands at the
/// window's start, or the window does not move at all.
///
/// 🚨F-110 (유저 2026-09-12): 「재생시에도 플레이헤드 밖 나갈때 스크롤하도록.
/// **룰러 드래그랑은 다르게 다음 페이지? 로 간다는 느낌**임. 뭐냐면 넘어가면
/// **룰러가 왼쪽에 오도록 스크롤바 한번만 이동**」.
///
/// ⛔THE OPPOSITE OF [revealScrollOffset], ON PURPOSE. A walk moves the
/// least it can, so a step that only just goes off screen brings the view
/// along by one step and you keep your place. Playback is not walking: the
/// playhead crosses the whole window every few seconds, and a nearest-edge
/// reveal would drag the view under it continuously. One jump per window,
/// and the frame that left stands at the start of the new one.
///
/// ⚠️[RevealedItem.margin] is NOT read here, and that is the decision, not
/// an oversight: a margin is exactly what makes a walk read as a walk
/// rather than as a jump to the very edge, and this IS the jump to the very
/// edge — 유저 asked for the ruler to come to the left. The type is shared
/// because the callers already hold one and the two laws must be swappable
/// at a call site.
double pageScrollOffset(ScrollWindow window, RevealedItem item) {
  if (window.viewport <= 0) {
    return window.offset;
  }
  final inside =
      item.start >= window.offset &&
      item.start + item.extent <= window.offset + window.viewport;
  return inside ? window.offset : item.start;
}

/// Where a playing run's NEXT turn pages [window] ([pageScrollOffset]): the
/// first of its [extent]-long steps the playhead leaves the window by,
/// going on, comes to its start — unless a run of [runSteps] wraps before
/// it gets there, and then its first step's page is the next: [window]
/// itself while that step is inside it, where no turn comes.
///
/// ⚠️A run behind its clock drops frames ([playheadWay]) and may leave by a
/// later step: that turn is not told before it comes.
double nextPageScrollOffset(
  ScrollWindow window, {
  required double extent,
  required int runSteps,
}) {
  if (extent <= 0) {
    return window.offset;
  }
  final leaving = ((window.offset + window.viewport) / extent).floor();
  return pageScrollOffset(
    window,
    _itemAt(leaving < runSteps ? leaving : 0, extent),
  );
}

/// Applies [law] to [controller]'s live position, within the scrollable's
/// own range, and not at all when it would not move.
///
/// ⛔The tail is written ONCE. [jumpToReveal] and [jumpToPage] differ in the
/// offset they ask for and in nothing else; two copies of a clamp-and-jump
/// is how the two laws start disagreeing about the range.
///
/// 🚨A FOLDED PANEL'S SCROLLABLES MOVE NOTHING (유저 2026-09-27,
/// folded-row-playhead-during-playback-Q1: 「접힌 오버레이도 … 스크롤이동이나
/// 다 구조적으로 동기화」). A folded panel keeps its grid mounted, and that
/// grid still heard every playback tick and every walk: it turned the shared
/// frame axis against a window nobody sees — 19 cells where the folded row
/// shows 22, measured 09-27 — and in the sheet's orientation the folded
/// row's axis had nobody turning it at all. The row on screen turns its own
/// axis now ([pageKeptAxis], [revealKeptAxis]).
///
/// ⚠️It is the FOLD that is asked, not the size: the grid folds to zero
/// height, but its frame axis scrolls inside the rows' viewport and keeps
/// the size it had (measured: 472×168 inside a 936×0 grid). A scrollable
/// never laid out has no window to measure either, and stands down too.
///
/// 🗣️F-225 (유저 2026-09-29): 「플립으로 컷너머 넘어가는등 스크롤 움직이는
/// 조작 … 타임라인에서는 발생안하고 … 빈공간인 갭부분? 엔드라인 너머부분이
/// 조작안하는거같음. … 언제든 넘어가도록 통일」. A FRAME axis is endless
/// (UI-R12 #16): its cells exist because they are shown, so a move that has
/// to show a frame past the built end goes there, and the axis's growth
/// builds the cells it stands on — what the ruler's edge drag always did
/// ([edgeAutoPanOvershoot]). ↩️Every move was held to the built end, so a
/// walk or a page stopped at the cut's end while the folded row, which
/// keeps its window as a value, went on. A ROW axis has no cells to grow:
/// [endless] false keeps it inside its range.
void _jumpUsing(
  ScrollController controller,
  RevealedItem item,
  double Function(ScrollWindow window, RevealedItem item) law, {
  required bool endless,
}) {
  final position = controller.position;
  if (!scrollableIsShown(position)) {
    return;
  }
  final wanted = law((
    offset: position.pixels,
    viewport: position.viewportDimension,
  ), item);
  final target = endless
      ? math.max(position.minScrollExtent, wanted)
      : wanted.clamp(position.minScrollExtent, position.maxScrollExtent);
  if (target != position.pixels) {
    controller.jumpTo(target);
  }
}

/// [law] asked of what a view shows between the rows a freeze holds at its
/// two edges, [insets] (F-689): an item is brought between them.
double Function(ScrollWindow window, RevealedItem item) _betweenFrozen(
  double Function(ScrollWindow window, RevealedItem item) law,
  FrozenInsets insets,
) => (window, item) =>
    law((
      offset: window.offset + insets.lead,
      viewport: window.viewport - insets.lead - insets.trail,
    ), item) -
    insets.lead;

/// Jumps a FRAME axis [controller] the least it can ([revealScrollOffset])
/// so [item] is on screen with its margin of the neighbour — past the built
/// end if that is where it is — and not at all when it already is.
void jumpToReveal(ScrollController controller, RevealedItem item) =>
    _jumpUsing(controller, item, revealScrollOffset, endless: true);

/// Turns the page under a FRAME axis [controller] so [item] stands at the
/// window's start ([pageScrollOffset]) — past the built end if that is where
/// it is — and not at all when it is already inside.
void jumpToPage(ScrollController controller, RevealedItem item) =>
    _jumpUsing(controller, item, pageScrollOffset, endless: true);

/// Whether the scrollable behind [position] is laid out and not inside a
/// folded panel — see [_jumpUsing]. A zoom's re-anchoring asks it too
/// ([applyZoomAnchoredScroll]): while folded, the row on screen anchors the
/// axis on its own window.
bool scrollableIsShown(ScrollPosition position) =>
    position.hasViewportDimension &&
    !PanelCollapsedScope.isFolded(position.context.storageContext);

/// Writes where [position] stands into [kept], the host's record of the
/// axis — while it [scrollableIsShown]. Folded away, clamped to its own
/// range or pulled there by its own layout, it would hand the axis a place
/// nobody turned it to. Both axes keep theirs through this: the frames
/// ([TimelineFrameAxisFollower]) and the layers (F-267).
void keepWhereShown(ScrollPosition position, ValueNotifier<double> kept) {
  if (scrollableIsShown(position)) {
    kept.value = position.pixels;
  }
}

/// The window each kept FRAME axis was last shown in, in pixels — what a
/// panel brought forward again reveals its playhead against before it is
/// laid out (유저 2026-10-14, panels-are-built-only-while-open-Q1). Written
/// where its grid lays out on screen ([keepWindowWhereShown]); an axis no
/// grid has shown since the project opened has none.
///
/// ⚠️This device's and this run's, so never saved: the project keeps where
/// its axes stand (F-267), not how long a window showed them.
final Expando<double> keptAxisWindows = Expando<double>('kept axis window');

/// Writes the window [position] shows into [keptAxisWindows] for [kept] —
/// while it [scrollableIsShown], as [keepWhereShown] writes where it stands.
void keepWindowWhereShown(ScrollPosition position, ValueNotifier<double> kept) {
  if (scrollableIsShown(position)) {
    keptAxisWindows[kept] = position.viewportDimension;
  }
}

/// [kept] following [controller] for good — a panel's LAYER axis, the
/// project's (F-267): every scroll of its scrollable writes it
/// ([keepWhereShown]), and so does the first layout after it is built.
///
/// ⚠️The first layout is a write of its own because it says nothing: a
/// scrollable born past its content's end — the rows were folded since, or
/// fewer — is held to that end there and no scroll is notified (measured
/// 10-09: born at 1000 over a 200 range, it stands at 200 from its first
/// frame). Without it the project goes on keeping a place nobody sees.
///
/// Being born where [kept] stands is the caller's (`initialScrollOffset`).
/// The answer lets go.
///
/// A panel whose host keeps no layer axis — null [kept] — follows none, and
/// its answer lets go of nothing. Asked here, once: the timeline, the
/// x-sheet and the conte each asked it for themselves, and F-351's two-way
/// drag made the three alike enough for the clone scan to count the third.
VoidCallback followKeptAxis(
  ScrollController controller,
  ValueNotifier<double>? kept, {
  required bool Function() isMounted,
}) {
  if (kept == null) {
    return _keepsNothing;
  }
  void keep() {
    if (controller.hasClients) {
      keepWhereShown(controller.position, kept);
    }
  }

  controller.addListener(keep);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (isMounted()) {
      keep();
    }
  });
  return () => controller.removeListener(keep);
}

void _keepsNothing() {}

/// A panel's LAYER axis followed ([followKeptAxis]) — and, when the panel
/// is handed another place's ([standOn]), that one: a cut or a timeline
/// opened keeps its own scroll (H78), and the panel keeps its elements
/// (I-57 — a cut switch builds the new rows in the old ones' places).
final class KeptAxisFollow {
  KeptAxisFollow(
    this._controller,
    ValueNotifier<double>? kept, {
    required bool Function() isMounted,
  }) : _kept = kept,
       _isMounted = isMounted {
    _letGo = followKeptAxis(_controller, kept, isMounted: isMounted);
  }

  final ScrollController _controller;
  final bool Function() _isMounted;
  late VoidCallback _letGo;

  /// The axis followed now — null where the host keeps none.
  ValueNotifier<double>? get kept => _kept;
  ValueNotifier<double>? _kept;

  /// [kept] followed from here on, and the scrollable stood where it was
  /// left — at once, so no layout of the place left behind writes into it.
  void standOn(ValueNotifier<double>? kept) {
    if (identical(kept, _kept)) {
      return;
    }
    _letGo();
    _kept = kept;
    if (kept != null && _controller.hasClients) {
      final position = _controller.position;
      final target = math.max(position.minScrollExtent, kept.value);
      if (target != position.pixels) {
        _controller.jumpTo(target);
      }
    }
    _letGo = followKeptAxis(_controller, kept, isMounted: _isMounted);
  }

  void letGo() => _letGo();
}

/// One axis kept as a VALUE rather than by a scrollable — the folded row's,
/// which stands at the host's kept offset (F-143): where it stands, how
/// long its window is, how long one step is, and which step the playhead
/// stands on.
typedef KeptStep = ({
  ValueNotifier<double> offset,
  double viewport,
  double extent,
  int at,
});

/// [pageToPlayhead] for a kept axis — the same law ([pageScrollOffset]),
/// against the window the row itself shows, on the same frame
/// ([_turnAfterThisFrame]).
void pageKeptAxis(KeptStep axis) =>
    _turnAfterThisFrame(() => _moveKept(axis, pageScrollOffset));

/// [revealSelectionOnBothAxes]'s frame-axis law ([revealScrollOffset]) for
/// a kept axis.
void revealKeptAxis(KeptStep axis) => _moveKept(axis, revealScrollOffset);

/// A kept axis's one tail, as [_jumpUsing] is a scrollable's: never before
/// frame 0, and not at all when it would not move. ⚠️No upper end — a kept
/// axis has no content of its own to end at; a grid that shares it clamps
/// to its own range when it adopts the value (TimelineFrameAxisFollower).
void _moveKept(
  KeptStep axis,
  double Function(ScrollWindow window, RevealedItem item) law,
) {
  if (axis.at < 0 || axis.extent <= 0 || axis.viewport <= 0) {
    return;
  }
  final target = math.max(
    0.0,
    law(
      (offset: axis.offset.value, viewport: axis.viewport),
      _itemAt(axis.at, axis.extent),
    ),
  );
  if (target != axis.offset.value) {
    axis.offset.value = target;
  }
}

/// ⛔Only [edgeAutoPanReach] reads the band in the app: a pan that reads it
/// without the drag's update pans a still hand (H104 ❌).
@visibleForTesting
double edgeAutoPanDelta(double pos, double extent, {double edge = 24.0}) {
  if (extent <= 0) {
    return 0;
  }
  final band = math.min(edge, extent / 4);
  if (pos > extent - band) {
    return pos - (extent - band);
  }
  if (pos < band) {
    return pos - band;
  }
  return 0;
}

/// How far the hand of a drag's [update] reaches into the edge band of
/// [viewport] along [axis] — the ONE reach every drag-borne edge pan takes
/// ([edgeAutoPanApply], [edgeAutoPanApplyToFrames], the frame scrubs'
/// [edgeAutoPanOvershoot]).
///
/// 🗣️H104 ❌ (검증/서피스 2026-12-04): a hand held still in the band went
/// on panning, 1–6 cells every 2 s, until it let go — on the timeline both
/// ways, the X-sheet, the conte panel and the ruler's scrub — while the
/// system's mouse hook saw nothing but the press and the release. A drag
/// recognizer hands on every pointer move it is given, one that went
/// nowhere too, and a pan per update panned on every one of them. Where
/// those moves come from with no hand moving is not traced.
///
/// So an update whose hand did not move, as the drag itself counts the
/// move ([DragUpdateDetails.delta]), reaches nowhere: the travel and the
/// pan read the one count, and a pan with no travel is the frames flowing
/// under a still hand.
///
/// [insets] is how far in from the view's two edges they stand — past
/// rows a freeze holds there ([edgeAutoPanInsetsOf]).
double edgeAutoPanReach(
  DragUpdateDetails update,
  RenderBox viewport,
  Axis axis, {
  FrozenInsets insets = noFrozenInsets,
}) {
  if (update.delta == Offset.zero) {
    return 0;
  }
  return edgeAutoPanDelta(
    partAlong(axis, viewport.globalToLocal(update.globalPosition)) -
        insets.lead,
    extentAlong(axis, viewport.size) - insets.lead - insets.trail,
  );
}

/// The ONE apply tail every drag-borne edge pan shares (D42): find the
/// nearest [axis] scrollable above [context], ask [edgeAutoPanReach] how
/// far the hand of [update] reaches past its view's edge, clamp into the
/// scroll extent, jump, and return what was actually applied.
///
/// The caller MUST fold the returned delta back into its travel — the
/// content moving under a stationary pointer is the same thing as the
/// pointer moving over stationary content, so a travel that ignores it
/// freezes the moment the view begins to scroll.
///
/// [follow] folds it in FIRST, for a travel with an end — an edge pulled
/// to its floor or its ceiling (I-89 ③D): it is handed the pan, returns
/// how much of it the travel took, and the view pans that far and no
/// further. A pan the travel cannot take would only carry what it moves
/// off from under the hand.
///
/// Per POINTER MOVE, no timer (the row drag's convention): holding still
/// at the edge holds still ([edgeAutoPanReach]); it is the reaching that
/// scrolls. Clamped at BOTH extents — the ruler/rail scrubs that
/// deliberately overshoot to grow frames (UI-R12 #16) keep their own tails.
double edgeAutoPanApply({
  required BuildContext context,
  required DragUpdateDetails update,
  required Axis axis,
  double Function(double pan)? follow,
}) {
  final scrollable = Scrollable.maybeOf(context, axis: axis);
  final viewport = scrollable?.context.findRenderObject();
  if (scrollable == null || viewport is! RenderBox || !viewport.hasSize) {
    return 0;
  }
  final delta = edgeAutoPanReach(
    update,
    viewport,
    axis,
    insets: edgeAutoPanInsetsOf(context, axis, scrollable.position),
  );
  if (delta == 0) {
    return 0;
  }
  return _pannedWithin(scrollable.position, delta, follow);
}

/// The CLAMPED tail ([edgeAutoPanApply]'s): [position] panned by [delta]
/// held to its extent — [follow] folding it into a travel first — and how
/// far it went.
double _pannedWithin(
  ScrollPosition position,
  double delta,
  double Function(double pan)? follow,
) {
  final target = (position.pixels + delta).clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  final reach = target - position.pixels;
  final applied = reach == 0 || follow == null ? reach : follow(reach);
  if (applied == 0) {
    return 0;
  }
  position.jumpTo(position.pixels + applied);
  return applied;
}

/// A scrub's edge pan over a strip whose end does not grow — no axis behind
/// it builds cells past its last (the export list's blocks, F-688): panned
/// within its extent, as every other drag's edge pan is
/// ([edgeAutoPanApply]). ↩️The scrubs all overshot ([edgeAutoPanOvershoot])
/// while every strip they scrubbed grew a runway.
void edgeAutoPanWithin(ScrollController controller, double delta) {
  if (delta == 0 || !controller.hasClients) {
    return;
  }
  _pannedWithin(controller.position, delta, null);
}

/// The OVERSHOOTING twin of [edgeAutoPanApply]'s tail: pans [controller]
/// by [delta] with no upper clamp, so a ruler or rail scrub reaches past
/// the last built cell (UI-R12 #16) and the growth listener materializes
/// the frames the overshot view needs — while the scrollbar and the
/// scroll physics stay clamped at the built extent.
///
/// ⛔THREE SCRUBS "KEEP THEIR OWN TAIL", AND IT IS ONE TAIL. The clamped
/// apply above cannot serve them, but "floor at zero, jump only when it
/// moved" is the same sentence in the ruler, the rail and the
/// storyboard strip — and the one that lost the floor would scroll to a
/// negative offset the moment a scrub crossed the left edge.
void edgeAutoPanOvershoot(ScrollController controller, double delta) {
  if (delta == 0 || !controller.hasClients) {
    return;
  }
  _overshotBy(controller.position, delta);
}

/// The one tail ([edgeAutoPanOvershoot]): [position] panned by [delta],
/// floored at its start and held by no end — and how far it went.
double _overshotBy(ScrollPosition position, double delta) {
  final target = math.max(0.0, position.pixels + delta);
  final moved = target - position.pixels;
  if (moved != 0) {
    position.jumpTo(target);
  }
  return moved;
}

/// The edge pan of a drag of something that stands ON THE FRAMES WHEREVER
/// THEY ARE SHOWN — in the scrollable they scroll in, or on a ruler that
/// follows it from outside ([ScrollFollower]) — the grip an end line and a
/// ruler's marker are dragged by (`WholeFramesGrip`): reaching into the
/// edge band of the frames' view pans them, and what they went is returned
/// to be folded into the drag's travel, as [edgeAutoPanApply]'s is.
///
/// 🗣️H104 (유저 2026-11-30): 「엔드라인 드래그로 옮길때 타임라인이 스크롤
/// 안따라감?」 — the grip counted the hand's travel and panned nothing.
///
/// 🚨PAST THE LAST BUILT CELL, as a ruler's scrub goes ([edgeAutoPanOvershoot])
/// and not held to the built end as a block's grip is ([edgeAutoPanApply]):
/// a frame axis is endless (UI-R12 #16) — its cells are built because they
/// are shown — and an end line is pulled to where no frame is built yet.
/// 🔬The conte panel, its end line 60px short of the view's edge (11-30, a
/// test): 6px of built frames past the view, so held to them the pull
/// scrolled 6px and stopped.
///
/// 🚨NOT THE NEAREST SCROLLABLE ABOVE A RULER: a ruler stands in no
/// scrollable of its frames' axis, and the nearest above it is whatever its
/// panel stands in — a dock's list of panels, a panel's own body. What the
/// hand is over there scrolls with the one the ruler follows.
/// ⚠️[edgeAutoPanApply] itself still takes the nearest: a dock's edge counts
/// on finding none (`DockEdgeSplitter`), and none of its other drags stands
/// on a follower.
double edgeAutoPanApplyToFrames({
  required BuildContext context,
  required DragUpdateDetails update,
  required Axis axis,
}) {
  final frames = _framesScrolledUnder(context, axis);
  final viewport = frames?.viewport;
  if (frames == null || viewport is! RenderBox || !viewport.hasSize) {
    return 0;
  }
  return _overshotBy(frames.position, edgeAutoPanReach(update, viewport, axis));
}

/// The scroll the frames under [context] move by along [axis], and the box
/// of its view ([edgeAutoPanApplyToFrames]): what a [ScrollFollower] above
/// [context] follows, or the nearest scrollable above where none stands
/// nearer — null where there is neither.
({ScrollPosition position, RenderObject? viewport})? _framesScrolledUnder(
  BuildContext context,
  Axis axis,
) {
  final nearest = Scrollable.maybeOf(context, axis: axis);
  final follower = ScrollFollower.above(context, axis);
  // A scrollable inside the follower is nearer the hand than what the
  // follower follows.
  if (follower == null ||
      (nearest != null &&
          !identical(Scrollable.maybeOf(follower.at, axis: axis), nearest))) {
    return nearest == null
        ? null
        : (
            position: nearest.position,
            viewport: nearest.context.findRenderObject(),
          );
  }
  final followed = follower.controller;
  if (followed.positions.length != 1) {
    return null;
  }
  final position = followed.position;
  return (
    position: position,
    viewport: position.context.notificationContext?.findRenderObject(),
  );
}

/// One axis of a grid's reveal: the scrollable that runs it, how long one
/// step along it is, and which step the selection stands on — NEGATIVE when
/// the selection is not drawn on this axis, which is the answer
/// [indexOfDisplayRow] and every other row walk already gives.
typedef RevealedStep = ({ScrollController controller, double extent, int at});

/// The ROW axis of a grid's reveal: the scrollable that runs it, and the row
/// the selection stands on — null when it is not drawn — at its own place
/// along the rail (I-89 ③: the rows are not all one height, so a row is no
/// longer step `at` of one [RevealedStep.extent]); and how far the rows a
/// section pin freezes reach into the view from its two edges, [insets]
/// (F-689) — a row is revealed between them.
typedef RevealedRow = ({
  ScrollController controller,
  RevealedItem? item,
  FrozenInsets insets,
});

/// Row [at] of [edges] as a reveal brings it into view, with [margin] of
/// neighbour kept in sight around it — null for a row that is not drawn.
RevealedItem? revealedRowOf(TimelineRowEdges edges, int at, double margin) =>
    at < 0 || at >= edges.count
    ? null
    : (start: edges.startOf(at), extent: edges.extentOf(at), margin: margin);

/// Brings the SELECTION back into view on BOTH of a grid's axes (R5, user
/// 2026-08-09): the frame under the cursor along the frame axis, the row it
/// stands on along the rail.
///
/// One row/cell of margin, so a walk keeps a neighbour in sight and reads as
/// a walk rather than as a jump to the edge.
///
/// 🚨ONE function for both grids. The timeline runs the frames across and
/// the rows down, the X-sheet runs the frames down and the columns across,
/// and each spelled the whole thing (the audit's clone scan, round 8). An
/// axis is a [RevealedStep] or a [RevealedRow] here, so neither grid states
/// an orientation at all — it hands its two scrollables in whichever order
/// it holds them.
///
/// An axis with no clients, a non-positive extent or a selection it does
/// not draw is left where it is; the other still moves.
///
/// The two are NAMED for what they are because they no longer move alike:
/// the [frames] reach past the built end (F-225), the [rows] do not.
void revealSelectionOnBothAxes({
  required RevealedStep frames,
  required RevealedRow rows,
}) {
  if (_axisCanMove(frames)) {
    jumpToReveal(frames.controller, _itemOf(frames));
  }
  final row = rows.item;
  if (row != null && row.extent > 0 && rows.controller.hasClients) {
    _jumpUsing(
      rows.controller,
      row,
      _betweenFrozen(revealScrollOffset, rows.insets),
      endless: false,
    );
  }
}

/// Whether an axis can be moved at all: a scrollable with no clients, a
/// non-positive extent, or a step that is not drawn on this axis
/// ([RevealedStep.at] negative, which is what every row walk answers) is
/// left exactly where it is.
bool _axisCanMove(RevealedStep axis) =>
    axis.at >= 0 && axis.extent > 0 && axis.controller.hasClients;

/// Where a step stands along its axis, with ONE step of margin — the margin
/// a walk reads by and a page ignores on purpose ([pageScrollOffset]).
RevealedItem _itemOf(RevealedStep axis) => _itemAt(axis.at, axis.extent);

/// Step [at] of [extent]-long steps, as [_itemOf] reads it — a scrollable's
/// axis and a kept one ([KeptStep]) name their step the same way.
RevealedItem _itemAt(int at, double extent) =>
    (start: at * extent, extent: extent, margin: extent);

/// Turns the page under ONE axis so the playhead's frame stands at the
/// window's start, and not at all while it is already inside (F-110).
///
/// 🚨유저 2026-09-12: 「재생시에도 플레이헤드 밖 나갈때 스크롤하도록. **룰러
/// 드래그랑은 다르게 다음 페이지? 로 간다는 느낌**임. 뭐냐면 넘어가면 **룰러가
/// 왼쪽에 오도록 스크롤바 한번만 이동**」.
///
/// ⛔ONE axis, where the reveal takes two, and that is the difference and
/// not an omission: a reveal answers 「the selection moved」, which is a
/// place on both of a grid's axes at once. A playback tick moves the
/// playhead along the FRAME axis and nothing else — the rows do not move
/// while a cut plays. Handing a second axis here would mean inventing a
/// row for the tick to stand on.
///
/// Every surface that follows the playhead calls THIS — the timeline's
/// frames, the x-sheet's (which run down, not across) and the storyboard's
/// global strip — so the page law has one home, as the walk does.
///
/// And the page after the one it stands on is baked while it stands there
/// ([TimelineGridTileStore.warmTheNextPage]): the turn finds it warm — and
/// laid ahead on its grid's screen once baked
/// ([TimelineGridScreenHost.layTheNextPageAhead]): the turn finds it up.
void pageToPlayhead(RevealedStep axis) => _turnAfterThisFrame(() {
  if (_axisCanMove(axis)) {
    jumpToPage(axis.controller, _itemOf(axis));
  }
  TimelineGridTileStore.instance.warmTheNextPage();
  TimelineGridScreenHost.layTheNextPageAhead();
});

/// 🚨A PAGE TURNS ON THE FRAME AFTER THE ONE THAT CARRIED THE PLAYHEAD OUT.
/// A turn moves every row's window, and every row lays its widgets out
/// again where the window put them: 🔬profile 10-10, a turn frame painted
/// ~1,000 render objects (PAINT 9ms · SEMANTICS 7ms, against 0.6 · 0.2 on
/// the frames between) and took vsync to raster 25–60ms at the median
/// against 13–32. Turned in the frame that changed the film frame, all of
/// that stood between the new film frame and the screen. A film's frames
/// are farther apart than the screen's refreshes, and the turn takes the
/// next one, where nothing else is shown.
///
/// One home for both kinds of axis — a scrollable's ([pageToPlayhead]) and
/// a kept one's ([pageKeptAxis]).
void _turnAfterThisFrame(VoidCallback turn) {
  SchedulerBinding.instance
    ..addPostFrameCallback((_) => turn())
    ..ensureVisualUpdate();
}
