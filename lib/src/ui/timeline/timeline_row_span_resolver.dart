import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart';
import 'lane_span_in_order.dart';
import 'property_lane_model.dart';

/// The layer whose row sits [rowDelta] display rows away from [source] —
/// the row the drag was pressed on, whose rows the gesture counted — the
/// block-move drop target. Lane rows resolve to their owning layer;
/// out-of-range deltas clamp to the ends. Null when the list is empty or
/// the source row is not on screen.
///
/// 🚨H20: a band pressed on a LANE row counts its rows from that lane.
/// ↩️The walk started at the lane's layer's cells row, so a band carried by
/// its Position lane onto the row above it overshot by as many rows as
/// the lane sat from its layer.
///
/// ↩️A select drag had a resolver of its own beside this one, for the lane
/// its head could stop on (R27 #14's lane tail). One band (유저 2026-10-25)
/// left that drag nothing to read but the rows it swept
/// ([resolveSelectionSpanOverAddresses]), so it went.
LayerId? resolveBlockMoveTargetLayer({
  required List<TimelineDisplayRow> rows,
  required TimelineRowAddress source,
  required int rowDelta,
}) {
  if (rows.isEmpty) {
    return null;
  }
  final sourceIndex = rows.indexWhere((row) => row.address == source);
  if (sourceIndex < 0) {
    return null;
  }
  return rows[(sourceIndex + rowDelta).clamp(0, rows.length - 1)].layer.id;
}

/// 🚨★★★ THE SELECTION SPAN — every row a select drag has swept, in the
/// order they are DRAWN, addresses and all.
///
/// 유저 확정 (2026-08-12): 「프레임셀은 다 똑같은 규칙으로 여러개 선택가능하도록.
/// 헤더니까 뭐 다르게한다거나 제발좀 절대로좀 그만좀하자.」
///
/// ★**THE LAW: the span is the DISPLAY row list, sliced. Nothing rebuilds a
/// row list of its own.**
///
/// The rule used to be stated as a per-kind eligibility test, and the test
/// was not even the thing that failed — a predicate wrote "EVERY row selects
/// now" while the list it filtered was assembled fresh out of the model
/// (`cut.layers + track.seLayers`). Three kinds of row are on screen and not
/// in that model walk: the track-owned TRANSITION clone the rail inserts,
/// every LANE row, and their group HEADERS. Anchor on one and the lookup
/// missed, so the span collapsed to the single row you started on; cross one
/// and it was silently stepped over rather than swept. Each new row kind
/// bought another hand-written exception, which is why the same complaint
/// came back round after round.
///
/// Slicing what is drawn makes "if you can see it, you can select it" true
/// by construction, and a row kind decides only what an edit DOES to it —
/// never whether it may be in the range.
///
/// Returns the inclusive run from [anchor] to the row [rowDelta] away,
/// always in display order (a drag upward returns top-to-bottom too). Empty
/// when the anchor is not on screen, which is the one honest "no span".
///
/// Over the rows a surface draws, named by their addresses: a grid's display
/// rows, and the storyboard's — a camera row, S rows, a V row, conte rows,
/// their lanes, no one stack's display rows (F-322).
///
/// Any list of names: 🗣️H91 (유저 2026-11-26) put the import window's file
/// rows on the same span — 「고르기는 레이어 패널의 선택 로직을 그대로」 —
/// and a path names its row as an address does ([RowSpanSelection]).
List<T> resolveSelectionSpanOverAddresses<T>({
  required List<T> rows,
  required T anchor,
  required int rowDelta,
}) {
  final anchorIndex = rows.indexOf(anchor);
  if (anchorIndex < 0) {
    return <T>[];
  }
  final headIndex = (anchorIndex + rowDelta).clamp(0, rows.length - 1);
  final low = anchorIndex < headIndex ? anchorIndex : headIndex;
  final high = anchorIndex < headIndex ? headIndex : anchorIndex;
  // A row of two lines is in the span once.
  return {...rows.sublist(low, high + 1)}.toList();
}

/// A sweep that runs FROM a row other than the one pressed: a Shift
/// press's, from the row the surface stands on (🗣️I-182, 유저 2026-11-30:
/// 「현재랑 대상이랑 범위선택」) — [resolveSelectionSpanOverAddresses] from
/// [from], the hand's travel still counted from the row it pressed
/// ([pressed], [rowDelta] rows on). Where either is not drawn, the sweep is
/// [pressed]'s own, as every sweep is.
///
/// [anchor] is the row the span ran from: what the selection names as its
/// anchor, one decision with the span it heads.
({T anchor, List<T> span}) resolveSelectionSweepFrom<T>({
  required List<T> rows,
  required T from,
  required T pressed,
  required int rowDelta,
}) {
  final (:anchor, rowDelta: reach) = resolveSweepFrom(
    rows: rows,
    from: from,
    pressed: pressed,
    rowDelta: rowDelta,
  );
  return (
    anchor: anchor,
    span: resolveSelectionSpanOverAddresses(
      rows: rows,
      anchor: anchor,
      rowDelta: reach,
    ),
  );
}

/// Where [resolveSelectionSweepFrom]'s sweep runs from, and how many rows
/// on from it the hand has reached — the form a lane's sweep takes, whose
/// anchor says which lane group the span may stay inside.
({T anchor, int rowDelta}) resolveSweepFrom<T>({
  required List<T> rows,
  required T from,
  required T pressed,
  required int rowDelta,
}) {
  final fromIndex = rows.indexOf(from);
  final pressedIndex = rows.indexOf(pressed);
  return fromIndex >= 0 && pressedIndex >= 0
      ? (anchor: from, rowDelta: rowDelta + pressedIndex - fromIndex)
      : (anchor: pressed, rowDelta: rowDelta);
}

/// 🚨B4-④ (2026-08-17) — where a LANE-anchored select drag has reached,
/// once it leaves the anchor layer's own lane group.
///
/// 유저 (다섯 번째): 「선택범위는 어떤 레이어를 건너든 자유롭게, 규칙 두지
/// 말 것」. A drag anchored on a CELLS row could always sweep into an fx
/// group (R27 #14's lane tail), but one anchored ON an fx header/member
/// stopped dead at the group's edge — [resolveLaneSpanHead] slices only the
/// anchor layer's lane list, so the group's boundary was an invisible wall
/// in exactly one direction.
///
/// ★The law is the cells' own, restated for a lane anchor: **the rows the
/// rail draws are the rows a span may end on.** While the head row is still
/// a lane of the anchor's own layer this answers null and the lane-span law
/// keeps the drag (per-lane key selection); the moment the head crosses out
/// — any other layer's row, any other layer's lane, the anchor layer's own
/// cells row — the drag JOINS the cells law, carrying the same
/// display-row slice ([resolveSelectionSpanOverAddresses]) every cells drag
/// reports.
///
/// Null also when the anchor is not on screen or the delta is zero — both
/// mean "the lane law owns the step", never "refuse".
({LayerId headLayerId, List<TimelineRowAddress> spanRows})?
resolveLaneSpanEscalation({
  required List<TimelineDisplayRow> rows,
  required LayerId layerId,
  required String laneId,
  required int rowDelta,
}) {
  final escalation = resolveLaneSpanEscalationOverAddresses(
    rows: [for (final row in rows) row.address],
    layerId: layerId,
    laneId: laneId,
    rowDelta: rowDelta,
  );
  if (escalation == null) {
    return null;
  }
  return switch (escalation.head) {
    LayerRowAddress(:final layerId) || LaneRowAddress(:final layerId) => (
      headLayerId: layerId,
      spanRows: escalation.spanRows,
    ),
    // A track row never appears on the grids that call this form.
    TrackRowAddress() => null,
  };
}

/// The lane row a still-IN-GROUP lane drag has reached, or null for the
/// anchor lane / off-screen — the in-group half of the escalation law,
/// resolved off the SAME drawn rows (C②: the hosts used to keep their own
/// lane lists for this, and the storyboard's drifted from what the panel
/// draws — a member-anchored vertical drag selected one lane only).
String? resolveInGroupHeadLane({
  required List<TimelineRowAddress?> rows,
  required LayerId layerId,
  required String laneId,
  required int rowDelta,
}) {
  final walk = _laneDragHeadIndex(rows, layerId, laneId, rowDelta);
  final head = walk == null ? null : rows[walk.headIndex];
  return head is LaneRowAddress && head.layerId == layerId ? head.laneId : null;
}

/// The walk BOTH halves of the escalation law make before they answer:
/// the anchor lane's index and the index of the row [rowDelta] away,
/// clamped to the ends and stepped back toward the anchor over
/// address-less rows (the storyboard's audio strip takes space but cannot
/// be a head — the rail's `_sweptOver` rule). Null when the delta is
/// zero, the list is empty, or the anchor lane is not drawn.
({int anchorIndex, int headIndex})? _laneDragHeadIndex(
  List<TimelineRowAddress?> rows,
  LayerId layerId,
  String laneId,
  int rowDelta,
) {
  if (rowDelta == 0 || rows.isEmpty) {
    return null;
  }
  final anchor = LaneRowAddress(layerId, laneId);
  final anchorIndex = rows.indexWhere((row) => row == anchor);
  if (anchorIndex < 0) {
    return null;
  }
  var headIndex = (anchorIndex + rowDelta).clamp(0, rows.length - 1);
  while (headIndex != anchorIndex && rows[headIndex] == null) {
    headIndex += headIndex > anchorIndex ? -1 : 1;
  }
  return (anchorIndex: anchorIndex, headIndex: headIndex);
}

/// The lanes of [rows] in its first one's layer — a header graph's box
/// (I-3 ⑤): all of them where every row is that layer's, and the lane
/// selection keeps the pick; where fewer, the box reached another layer's
/// lanes and the pick JOINS the cells law with [rows] as its span, as a
/// lane drag does the moment it leaves its group
/// ([resolveLaneSpanEscalation]).
///
/// 🗣️I-3-Q4 (유저 2026-10-22): 「레인 행을 끌 때와 똑같이」.
List<String> laneBoxLanesOf(List<LaneRowAddress> rows) => [
  for (final row in rows)
    if (row.layerId == rows.first.layerId) row.laneId,
];

/// [resolveLaneSpanEscalation] stated in the ADDRESS vocabulary — the ONE
/// escalation law, now consumable by surfaces whose rows are not
/// [TimelineDisplayRow]s: the storyboard rail holds a TRACK row (no Layer
/// to wrap) and an address-less audio strip (null — it takes space but
/// cannot be a head; the walk steps back toward the anchor over it, the
/// rail's `_sweptOver` rule).
({TimelineRowAddress head, List<TimelineRowAddress> spanRows})?
resolveLaneSpanEscalationOverAddresses({
  required List<TimelineRowAddress?> rows,
  required LayerId layerId,
  required String laneId,
  required int rowDelta,
}) {
  final walk = _laneDragHeadIndex(rows, layerId, laneId, rowDelta);
  if (walk == null) {
    return null;
  }
  final (:anchorIndex, :headIndex) = walk;
  final head = rows[headIndex];
  if (head == null) {
    return null;
  }
  if (head is LaneRowAddress && head.layerId == layerId) {
    // Still inside the anchor layer's own lane group (a layer's lanes are
    // contiguous in display order) — the lane span law owns the drag.
    return null;
  }
  final low = anchorIndex < headIndex ? anchorIndex : headIndex;
  final high = anchorIndex < headIndex ? headIndex : anchorIndex;
  return (
    head: head,
    spanRows: [for (var i = low; i <= high; i += 1) ?rows[i]],
  );
}

/// The lane ids a drag from [laneId] to [headLaneId] covers, sliced out of
/// the rows the rail ACTUALLY DREW.
///
/// 🚨★★★行의 종류로 막지 않는다 — 절대명령 2 (유저, 반복): 「**선택범위는
/// 레이어 불문 자유롭게**」.
///
/// ⛔This replaces three per-family walks (`effectLaneSpan`,
/// `seNameTagLaneSpan`, `transformLaneSpan`) that a `??` chain tried in
/// turn. Each one knew only its own order list, so a drag whose endpoints
/// sat in DIFFERENT groups matched none of them and collapsed to the anchor
/// alone — the selection stopped at a boundary the user never drew. The
/// three were also the same code three times: get an order, index both ends,
/// slice ([[no-copy-to-share]]).
///
/// ⚠️THE ROWS ARE THE ORDER, and that is the point: a collapsed group draws
/// no members, so they cannot be swept, and a group opened between two
/// others joins the span without anything here learning its name. The rail
/// already resolves the head lane off these same rows
/// ([resolveInGroupHeadLane]) — this is the other half of that.
///
/// R9 #20: a group HEADER is one of those rows — dragged from it to the
/// second lane covers the header and the lane between, what the drag
/// drew. ↩️The header sat outside the transform order behind a branch and
/// that drag took all five lanes.
List<String> laneSpanOverDrawnRows({
  required List<TimelineRowAddress?> rows,
  required LayerId layerId,
  required String laneId,
  required String headLaneId,
}) {
  final run = inclusiveRunBetween(
    rows,
    LaneRowAddress(layerId, laneId),
    LaneRowAddress(layerId, headLaneId),
  );
  if (run == null) {
    // One end is not on screen — a span cannot be honestly named, so the
    // press keeps only itself. (The same answer the family walks gave when
    // an id was missing from their order.)
    return [laneId];
  }
  return [
    for (final row in run)
      // ⚠️THE OWNER IS CHECKED. A rail can draw two layers at once, and a
      // lane id is only unique WITHIN a layer — without this, another
      // layer's `scale` between the two ends joined the span as a second
      // `scale` and the selection carried a row nobody swept (measured).
      if (row case LaneRowAddress(
        :final laneId,
        layerId: final owner,
      ) when owner == layerId)
        laneId,
  ];
}
