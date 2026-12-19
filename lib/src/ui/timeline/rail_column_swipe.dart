import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show DragGestureRecognizer, DragStartBehavior, PointerDownEvent;
import 'package:flutter/material.dart';
import '../../services/history_manager.dart';
import '../input/control_press_claim.dart' show PressFireWatch;
import '../input/value_control_pointers.dart'
    show forgetPointerDragStep, markPointerDragStepped;
import 'layer_label_controls.dart'
    show RailSwipeColumn, RailSwipeColumnPointer, railSwipeColumnPressedBy;
import '../widgets/axis_bar_gesture.dart' show OwningPanGestureRecognizer;
import 'axis_turn.dart' show partAlong;
import 'timeline_row_edges.dart';
import 'timeline_row_freeze.dart' show RowFreeze;
import 'timeline_visible_range.dart';

/// A column a rail can SWIPE: which one it is, what value a row shows
/// there, and how to flip that row.
///
/// 🚨WHICH ONE, NOT WHERE: the button a press lands on says what column it
/// stands in ([RailSwipeColumnPointer.column]), and the swipe paints by that
/// IDENTITY once it has latched — one drag crosses rows whose buttons stand
/// at different places (a button at the end of a NAME stands where that
/// row's name ends, I-89 Q1) without ever leaving its column. ↩️Each column
/// was a band of the row the rail worked out from the layout's own sums;
/// see the pointer for what that cost.
///
/// [valueOf] returns null for a row that HAS NO control in this column (an
/// attach row's sheet slot holds an arrow, a laneless row has no twirl).
/// Null is skipped: a swipe cannot paint what a tap could not.
typedef RailToggleColumn<TRow> = ({
  Object column,
  bool? Function(TRow row) valueOf,
  void Function(TRow row) toggle,
});

/// A row the swipe landed on: the subject, the identity the sweep dedupes
/// by so one drag paints each row once, and where its own extent runs along
/// the rail as the rail stands.
typedef RailSwipeRow<TRow> = ({TRow row, Object id, double start, double end});

/// [RailColumnSwipe.rowsIn] for a strip whose rows sit at [edges]: the rows
/// a segment covers ([TimelineRowEdges.rowsIn] — every row from the one
/// holding one end to the one holding the other, ends included), among the
/// ones the window [built]: a row not built is not on screen to paint.
/// Room between rows covers none.
///
/// 🚨★★★BOTH TIMELINE GRIDS ARE THAT STRIP, AND WRITING IT TWICE IS A COPY
/// WHATEVER THE TEXT (유저: 「사본 남으면 진짜 용서안할게」). The rail's rows
/// and the x-sheet's columns are the same rail turned on its side, so they
/// had the same division in point form all along; splitting the point into
/// a segment (F-66) is only what made the clone long enough to see, and the
/// architecture ratchet named the pair the moment it did.
///
/// ↩️It divided by one row pitch until a header graph (I-89 ③) stood
/// taller than its lanes; the edges are where the window cut the rows.
///
/// ⛔The STORYBOARD rail walks its own layout: it stacks a transition row,
/// S rows and a V row at three heights with lane groups between them, and
/// builds each track's slots only as far as the walk reaches.
///
/// [rowAt] is the ONLY thing left that differs between the two grids: what
/// a row at an index IS, and what identity it carries.
List<RailSwipeRow<TRow>> railRowsAlong<TRow>({
  required double from,
  required double to,
  required TimelineRowEdges edges,
  required TimelineVisibleRange built,
  required ({TRow row, Object id}) Function(int index) rowAt,
}) {
  final covered = edges.rowsIn(from, to);
  if (covered == null) {
    return const [];
  }
  final first = math.max(covered.first, built.startIndex);
  final last = math.min(covered.last, built.endIndexExclusive - 1);
  return [
    for (var index = first; index <= last; index += 1)
      if (rowAt(index) case (:final row, :final id))
        (
          row: row,
          id: id,
          start: edges.startOf(index),
          end: edges.endOf(index),
        ),
  ];
}

/// The rows a swipe covers along a segment from [from] to [to] of the rail
/// ([RailColumnSwipe.rowsIn]).
typedef RailRowsIn<TRow> =
    List<RailSwipeRow<TRow>> Function(double from, double to);

/// [RailColumnSwipe.rowsIn] where a section pin [freeze]s rows at an edge
/// of the view, scrolled as [view] says (F-689): the rows SHOWN along a
/// segment — counted along the rail as the swipe counts it, the rows as
/// the scroll stands them. Where it crosses a band they are the frozen
/// rows, at the places they show ([frozen]); between the bands, the rows
/// the scroll carries ([carried]). A row a band covers is shown nowhere,
/// so no swipe reaches it. A [view] not laid out yet is the rows as they
/// stand.
RailRowsIn<TRow> railRowsShownAlong<TRow>({
  required RowFreeze freeze,
  required ScrollMetrics? view,
  required RailRowsIn<TRow> frozen,
  required RailRowsIn<TRow> carried,
}) => (from, to) {
  if (view == null ||
      !view.hasPixels ||
      !view.hasContentDimensions ||
      !view.hasViewportDimension) {
    return carried(from, to);
  }
  final pixels = view.pixels;
  final low = math.min(from, to);
  final high = math.max(from, to);
  final leadEnd = freeze.holdsLead(view)
      ? pixels + freeze.lead
      : double.negativeInfinity;
  final trailFrom = freeze.holdsTrail(view)
      ? pixels + view.viewportDimension - freeze.trail
      : double.infinity;
  // Where a frozen row stands on the rail, from where it is in the rows.
  final trailShift = pixels - view.maxScrollExtent;
  List<RailSwipeRow<TRow>> shifted(List<RailSwipeRow<TRow>> rows, double by) =>
      [
        for (final row in rows)
          (row: row.row, id: row.id, start: row.start + by, end: row.end + by),
      ];
  final carriedFrom = math.max(low, leadEnd);
  // Half a pixel short of the trailing band: the last carried row in sight.
  final carriedTo = math.min(high, trailFrom - 0.5);
  return [
    if (low < leadEnd)
      ...shifted(
        frozen(low - pixels, math.min(high, leadEnd) - pixels),
        pixels,
      ),
    if (carriedFrom <= carriedTo) ...carried(carriedFrom, carriedTo),
    if (high >= trailFrom)
      ...shifted(
        frozen(math.max(low, trailFrom) - trailShift, high - trailShift),
        trailShift,
      ),
  ];
};

/// The history a sweep writes into, provided by the hosts that wire rails
/// to a session.
///
/// 🚨ONE SWEEP IS ONE UNDO (swipe-is-one-undo, 유저 08-28: 「일괄로 버튼
/// 조작하고 언두하면 바꼈던 레이어들 다 한번에 언두되야하는데 안됨」 — the
/// 「일괄조작」 of I-1 is this swipe). A press opens ONE line before its
/// button writes, the sweep after it writes into the same line, and the
/// line goes up as one entry when the sweep lets go
/// ([HistoryGestures.open]). Measured before: three rows swept, three
/// steps, and one Ctrl+Z took back one row.
///
/// It also takes back what a sweep painted when the cursor draws back over
/// it (F-182) — exactly, by taking the row's own steps back out of the
/// line ([HistoryLine.takeBack]).
///
/// Absent — a rail mounted on its own — a sweep writes row by row, and a
/// row it draws back from is pressed again.
class RailSweepHistory extends InheritedWidget {
  const RailSweepHistory({
    super.key,
    required this.history,
    required this.changed,
    required super.child,
  });

  final HistoryGestures history;

  /// Tells the host a take-back moved the document. The forward writes
  /// notify through their own verbs; a take-back has no verb of its own.
  final VoidCallback changed;

  /// Read at a press, a move and a release, not while building — so no
  /// dependency.
  static RailSweepHistory? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RailSweepHistory>();

  /// Runs [body] — ONE press that writes many rows, the legend's twirl-all
  /// over a rail whose twirls are the rows' (F-360) — as ONE undo step, the
  /// same 「다 한번에 언두」 as a sweep's ([HistoryGestures.runAsOneStep]).
  /// Absent, [body] writes row by row, as a sweep does.
  static void asOneStep(
    BuildContext context,
    String description,
    VoidCallback body,
  ) {
    final history = maybeOf(context)?.history;
    if (history == null) {
      body();
      return;
    }
    history.runAsOneStep(description, body);
  }

  @override
  bool updateShouldNotify(RailSweepHistory oldWidget) =>
      history != oldWidget.history;
}

/// One row a sweep painted: whether it pressed the row's control, how many
/// history steps that press wrote — what taking it back has to undo — and
/// whether a cursor at a place along the rail still holds it.
typedef _Stroke<TRow> = ({
  Object id,
  TRow row,
  bool pressed,
  int steps,
  bool Function(double along) holds,
});

/// Turns a vertical drag that STARTS on a rail row's button into a
/// Krita-style paint-swipe down the rows.
///
/// 🚨I-1 (유저 2026-08-24): 「레이어의 버튼 조작하는거 **일괄조작** 넣고싶음
/// … 탭 다운 한 채로 아래로 드래그하면 **해당 다른 레이어들도 같은 버튼조작**
/// 되도록」.
///
/// ⛔It used to be the EYE and nothing else, with the eye's band typed in as
/// a constructor argument. The swipe was never about the eye — it is about a
/// COLUMN — so the column is the argument and the host lists the ones it has.
///
/// 🚨★★★AND IT IS NOT ABOUT THE TIMELINE EITHER. This lived inside the layer
/// grid's private state until 2026-08-29, which is why the storyboard rail —
/// the same buttons, laid out by the same `layerRailTrailingCells` — had no
/// swipe at all. 유저: 「타임라인이랑 왜 통일안한거지?」. Anything that lays
/// rows in a column can wear it now; what a host supplies is its columns and
/// a way to name the rows a stretch of rail holds.
class RailColumnSwipe<TRow> extends StatefulWidget {
  const RailColumnSwipe({
    super.key,
    required this.axis,
    required this.columns,
    required this.rowsIn,
    required this.child,
  });

  /// The axis the ROWS run along: down for a rail, across for the x-sheet
  /// (which is the same rail transposed — layers are columns there).
  final Axis axis;

  /// The swipeable columns, in any order — a press picks the one its button
  /// stands in.
  final List<RailToggleColumn<TRow>> columns;

  /// The rows a SEGMENT of the rail covers, in layout order — every row
  /// whose extent meets the stretch between [from] and [to], either way
  /// round, spacers left out. A segment of no length is the row under a
  /// point, so it answers with exactly that one row (or none).
  ///
  /// 🚨★★★A SEGMENT, NOT A POINT, AND THAT IS F-66 (유저 2026-09-10):
  ///
  /// > 「레이어라벨의 fx나 비지블버튼의 **드래그 일괄조작**이 이상함. 해당
  /// > 위치에 커서가 가면 off로 구현한거같은데, 이 경우 **렉걸리는** 상태에서
  /// > 아래로 끌면 **중간에 조작이 안 걸리는 레이어가 생긴다**」
  ///
  /// It WAS a point — `rowAt(along)`, asked once per pointer move — and a
  /// pointer move is not a promise to visit every row on the way. Drop a
  /// frame and the cursor arrives five rows down having reported nothing in
  /// between, so five rows were never painted. 유저 named the fix in the
  /// same message: 「**마지막으로 위치한 커서 사이 레이어들** 조작시키는게
  /// 렉걸려도 문제없이 조작될듯」.
  ///
  /// ⛔A DROPPED FRAME MUST MAKE THE SEGMENT LONGER, NEVER SPARSER, which is
  /// why the host answers for a stretch rather than the widget sampling one.
  /// A sampler needs a step, a step needs to be shorter than the shortest
  /// row, and the storyboard rail alone stacks three row heights — the host
  /// is the only one that knows its own layout, and it walks it exactly.
  final RailRowsIn<TRow> rowsIn;

  final Widget child;

  @override
  State<RailColumnSwipe<TRow>> createState() => _RailColumnSwipeState<TRow>();
}

class _RailColumnSwipeState<TRow> extends State<RailColumnSwipe<TRow>> {
  RailToggleColumn<TRow>? _column;
  bool? _targetValue;

  /// The rows this sweep holds, in the order it reached them: the pressed
  /// row first, then outward. A cursor drawing back takes them off the top
  /// — the newest are always the farthest out.
  final List<_Stroke<TRow>> _strokes = <_Stroke<TRow>>[];
  final Set<Object> _held = <Object>{};

  /// The sweep's drag — offered a press only when it landed on a column's
  /// button ([_offer]), and taken on that press's first movement, any way
  /// it goes.
  ///
  /// 🚨★★★F-475 (유저 2026-10-26): 「버튼에서 시작한 조작은 스크롤을
  /// 발동시키지않음 … 법 하나로 통일」. A column's button stands its press
  /// down for this drag (the strong claim — [RailSwipeColumnPointer]), so
  /// THIS is what holds the press against the scrollers, and it is the law
  /// every drag verb on a control keeps: taken on the first movement
  /// ([OwningPanGestureRecognizer]). ↩️It was a one-axis drag that waited
  /// for the device's slop along the rail, and a pull ACROSS the rail never
  /// reached it — the sheet's two-way drag (F-351) took it and scrolled the
  /// rows: 「비지블이나 어니언은 좌우로하면 위아래 스크롤이 발동」.
  ///
  /// ★The twin with NO axis: a move is read for where the pointer IS along
  /// the rail ([_along]), never for how far it went along it, so one drag
  /// serves the rail and the x-sheet that is the rail on its side — and a
  /// pull across the rail holds the press and stays on its row.
  ///
  /// ⛔EVERY DEVICE. ↩️A finger was left out (F-8: the rail had to scroll
  /// under a finger, and a sweep that took every press on the rail killed
  /// that), so a finger pulled from a column's button scrolled the rows —
  /// 유저 2026-08-29: 「터치 좌표가 버튼인데 거기서 움직였다고 스크롤이
  /// 발생하는게 심각한 버그야」. The sweep is offered a column's presses
  /// alone now, so a finger off the buttons still scrolls the rail.
  late final DragGestureRecognizer _drag = _sweepDrag();

  /// The column the press the drag holds landed on.
  int _pressedColumn = -1;

  /// The pointer of that press — what the sweep says it has changed
  /// something on ([_sweepTo]).
  int? _pressedPointer;

  /// The press's line, opened just before a column's button fired on it
  /// ([PressFireWatch]) — the button writes its step before the sweep can
  /// hear the down, and the sweep writes after it ([RailSweepHistory]).
  HistoryLine? _line;

  void _openLine() {
    _closeLine();
    _line = RailSweepHistory.maybeOf(
      context,
    )?.history.open('Sweep a rail column');
  }

  void _closeLine() {
    _line?.close();
    _line = null;
  }

  /// The row the press came down on, as the rail stood then — one end of
  /// the stretch the sweep holds; the cursor is the other.
  ///
  /// 🔬A FOLD MOVES THE ROWS UNDER ITS OWN PRESS (11-01, 서피스 검증: 어태치
  /// 묶음 둘에서 A 의 접기 버튼을 끌어 B 까지 가도 A 만 접혔다). Folding a
  /// base takes its riders out above it, so by the first movement the place
  /// pressed named the next group's rider, or no row at all, and the sweep
  /// never latched. ⛔So it is read on the DOWN ([_offer]): the button has
  /// written by then, and nothing has been built.
  ///
  /// 🚨★★★THE SWEEP IS CONTINUOUS AND THE POINTER IS NOT. Every update
  /// holds the whole stretch from the press to where the cursor lands, so
  /// the rows an unreported move flew over are painted by the move that
  /// arrives (F-66).
  RailSwipeRow<TRow>? _pressedRow;

  /// Where the stretch begins: the pressed row where it stands NOW, which a
  /// fold above it has moved ([_pressedRowNow]).
  double _stretchStart = 0;

  /// Paints [row] to the target: pressed only if it DISAGREES — a swipe
  /// sets a value, it does not flip each row it passes, and on a tri-state
  /// column that is what keeps the third state out of the sweep's way.
  ///
  /// A row with NO control in this column reads null and is held without
  /// a press: not that it agrees, but that there is nothing there to
  /// disagree — a sheet swipe crossing an attach row leaves the arrow alone.
  _Stroke<TRow> _paint(
    RailSwipeRow<TRow> row,
    bool Function(double along) holds,
  ) {
    final column = _column!;
    final value = column.valueOf(row.row);
    if (value == null || value == _targetValue) {
      return (
        id: row.id,
        row: row.row,
        pressed: false,
        steps: 0,
        holds: holds,
      );
    }
    final before = _line?.written ?? 0;
    column.toggle(row.row);
    return (
      id: row.id,
      row: row.row,
      pressed: true,
      steps: (_line?.written ?? 0) - before,
      holds: holds,
    );
  }

  /// Puts [stroke]'s row back as it was before the sweep reached it.
  ///
  /// 🚨F-182 (유저 2026-09-25): 「레이어 라벨 버튼 드래그 일괄조작, 원래
  /// 위치로 돌아가면 원복하도록」. ⛔NOT by pressing it again when the press
  /// wrote a step: a tri-state row the sweep turned off would come back
  /// ON, not mixed. Its own step is RETRACTED — undone exactly, and never
  /// offered to redo. A control with no history (the onion, a solo, the
  /// camera's view) has two states, so pressing again is exact there.
  void _takeBack(_Stroke<TRow> stroke) {
    if (!stroke.pressed) {
      return;
    }
    final scope = RailSweepHistory.maybeOf(context);
    final line = _line;
    if (stroke.steps > 0 && scope != null && line != null) {
      line.takeBack(stroke.steps);
      scope.changed();
      return;
    }
    _column!.toggle(stroke.row);
  }

  /// The coordinate that runs ALONG the rail — down the layer rail, ACROSS
  /// the x-sheet's layer columns. It names the row.
  ///
  /// 🚨The whole axis story. Everything else here — the latch, the held
  /// stretch, the "only rows that disagree" rule — is written along the
  /// rail and does not know which way it points; the column is the
  /// button's to name.
  double _along(Offset local) => partAlong(widget.axis, local);

  /// The row under a POINT — the segment of no length, asked of the one
  /// resolver the host implements.
  ///
  /// ⛔The host is NOT asked twice, once for points and once for stretches.
  /// Two questions that must agree about where a row begins are two answers
  /// that will one day disagree ([[no-copy-to-share]]); a point is a segment
  /// whose ends meet.
  RailSwipeRow<TRow>? _rowAt(double along) {
    final rows = widget.rowsIn(along, along);
    return rows.isEmpty ? null : rows.first;
  }

  /// Holds exactly the stretch from the press to [along]: rows the cursor
  /// has drawn back from are taken back, newest first, and rows it has
  /// reached are painted, outward from the press.
  ///
  /// 🚨★★★A ROW IS LET GO WHERE IT WAS REACHED, NOT WHERE IT STANDS NOW. A
  /// fold it paints lifts the rows after it, and asking the rail as it
  /// stands whether the cursor still reaches the row says no, the take-back
  /// drops the rows back, and the next move folds it again. Each stroke
  /// keeps the edge the sweep came in by ([_Stroke.holds]), and over rows
  /// that hold still that edge is the row's own, so nothing changes there.
  ///
  /// ⛔And while the cursor stands where it pressed, it is on the press,
  /// whatever a fold has slid under it: a pen's tremble on a twirl is not a
  /// sweep of the row that came up, and that is also where F-182's 「원래
  /// 위치로 돌아가면 원복」 is. It is the row's place, not a distance.
  void _sweepTo(double along) {
    final pressed = _pressedRow;
    if (_column == null || pressed == null) {
      return;
    }
    final home = along >= pressed.start && along < pressed.end;
    // The pressed row stays whatever happens: it is the press's, not the
    // sweep's.
    while (_strokes.length > 1 && (home || !_strokes.last.holds(along))) {
      final stroke = _strokes.removeLast();
      _held.remove(stroke.id);
      _takeBack(stroke);
    }
    if (home) {
      return;
    }
    // Past the press's place the press is the sweep's — a drag that changes
    // rows, however short its travel — and a long press waiting on it gives
    // way (card a-control-that-takes-the-drag-cancels-its-tooltips-hold).
    // A tremble at home is not this: it sweeps nothing (above).
    if (_pressedPointer case final pointer?) {
      markPointerDragStepped(pointer, by: this);
    }
    final forward = along >= _stretchStart;
    final stretch = widget.rowsIn(_stretchStart, along);
    for (final row in forward ? stretch : stretch.reversed) {
      if (_held.add(row.id)) {
        final edge = forward ? row.start : row.end;
        _strokes.add(
          _paint(row, (at) => forward ? at >= edge : at < edge),
        );
      }
    }
  }

  /// Offers the sweep [event]'s press — when a column's BUTTON took it, and
  /// only then.
  ///
  /// 🚨★★★WHAT WAS PRESSED DECIDES (유저 2026-08-30: 「클릭이 버튼이면
  /// 스크롤 절대 발생안하게한다」). A column's button takes the strong claim
  /// on its own down and says which column it stands in
  /// ([RailSwipeColumnPointer]), deeper than this, so by now it has said so.
  /// A press anywhere else on the rail — the name, a slot with no button,
  /// the slider — is not the sweep's: it scrolls, drags the row or is the
  /// slider's, as it would with no sweep here at all.
  ///
  /// A column this rail does not sweep is held all the same: its button
  /// stood its own claim down for the strong one, so nothing else would
  /// hold the press, and a drag from a button is the button's (F-475).
  void _offer(PointerDownEvent event) {
    final pressed = railSwipeColumnPressedBy(event);
    if (pressed == null) {
      return;
    }
    _pressedColumn = widget.columns.indexWhere(
      (column) => column.column == pressed,
    );
    _pressedRow = _rowAt(_along(event.localPosition));
    _pressedPointer = event.pointer;
    _drag.addPointer(event);
  }

  DragGestureRecognizer _sweepDrag() =>
      OwningPanGestureRecognizer(debugOwner: this)
        // 🚨I-1, measured: with the default `DragStartBehavior.start` a
        // swipe MISSES A ROW. The recogniser reports its start where it WON
        // the arena and drops the movement that won as a delta, so no update
        // ever names the row in between. `down` fixes both halves: the start
        // reports the press, and the first movement arrives as an update.
        // The reason the default exists — content must not jump by the slop
        // when the drag begins — does not apply to a gesture that moves
        // nothing and only paints the rows it passes.
        ..dragStartBehavior = DragStartBehavior.down
        ..onStart = ((_) => _start(_pressedColumn))
        ..onUpdate = ((details) => _sweepTo(_along(details.localPosition)))
        ..onEnd = ((_) => _end())
        ..onCancel = _end;

  /// Latches the sweep on [columnIndex], from the row the press came down
  /// on ([_pressedRow]).
  ///
  /// 🚨★★★ITS BUTTON HAS ALREADY DONE THIS ROW. 유저 2026-08-30: 「버튼은
  /// 기본적으로 **누른순간 작동**하고 **누른채로 드래그시 일괄조작** 작동」.
  /// The press fired the button during the pointer-down — [_offer] takes
  /// only a press a column's button took — so the row already holds what was
  /// asked for, and the sweep spreads THAT. Painting it again toggles it
  /// straight back (measured: the row appeared twice in the toggle log).
  ///
  /// ⚠️So every column must read LIVE — a `valueOf` closing over a captured
  /// model object still reports the last frame and sweeps backwards (that is
  /// why `isLayerOnTimesheet` exists).
  ///
  /// ↩️A press BESIDE a button started a sweep too: a column's band was
  /// padded 4px past its slot either side 「so a thin band is easy to hit
  /// with a pen」 (the eye's first swipe, 2026-07-15 — nobody asked for it),
  /// and that press, which fired nothing, painted its own row first. The
  /// slots stand edge to edge, so the pad was the next button's: pressing
  /// the onion near the eye and pulling down swept the EYE column (F-475).
  ///
  /// A press on a column this rail does not sweep ([columnIndex] -1) holds
  /// its drag and latches nothing.
  void _start(int columnIndex) {
    final pressed = _pressedRow;
    if (columnIndex < 0 || pressed == null) {
      return;
    }
    // ⚠️The rail's row, not the one read on the down: that is the row from
    // before the button wrote, and a column that reads its row reads what
    // the press changed there. ↩️Read off the press alone, a sweep latched
    // the value the row had and painted nothing past the press.
    final row = _pressedRowNow(pressed.id) ?? pressed;
    final column = widget.columns[columnIndex];
    // A row carrying no control in this column has no value to latch —
    // pressing an attach row's arrow must not begin painting the sheet
    // column it stands in.
    final value = column.valueOf(row.row);
    if (value == null) {
      return;
    }
    _column = column;
    _targetValue = value;
    _strokes
      ..clear()
      ..add((
        id: row.id,
        row: row.row,
        pressed: false,
        steps: 0,
        holds: (_) => true,
      ));
    _held
      ..clear()
      ..add(row.id);
    // The button's own step is the sweep's first: it is in the line already.
    _stretchStart = row.start;
  }

  /// The pressed row as the rail holds it now. Past the fold of a row that
  /// held it there is none, and the stretch begins where it last stood.
  RailSwipeRow<TRow>? _pressedRowNow(Object? id) => widget
      .rowsIn(0, double.maxFinite)
      .where((row) => row.id == id)
      .firstOrNull;

  void _end() {
    _closeLine();
    _column = null;
    _targetValue = null;
    _strokes.clear();
    _held.clear();
    _pressedRow = null;
    _forgetPressedPointer();
  }

  /// Lets the press's step go with the sweep — its recogniser lets the
  /// pointer go after the boxes on its path heard the lift, so a tap asked
  /// on the release still reads it, as an edit drag's
  /// ([forgetPointerDragStep]).
  void _forgetPressedPointer() {
    if (_pressedPointer case final pointer?) {
      forgetPointerDragStep(pointer, by: this);
    }
    _pressedPointer = null;
  }

  @override
  void didUpdateWidget(RailColumnSwipe<TRow> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Here and not at a move: a row moves only with a build, and a pointer
    // move asks the rail once.
    if (_column != null) {
      if (_pressedRowNow(_pressedRow?.id) case final row?) {
        _stretchStart = row.start;
      }
    }
  }

  @override
  void dispose() {
    _closeLine();
    _forgetPressedPointer();
    _drag.dispose();
    super.dispose();
  }

  /// A press that latched no sweep lets its line go up as it lifts; a sweep
  /// lets it go as it ends ([_end]). ⛔On every way out: a line left open
  /// takes every step written after it.
  void _pressLifted(PointerEvent event) {
    if (_column == null) {
      _closeLine();
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _offer,
    onPointerUp: _pressLifted,
    onPointerCancel: _pressLifted,
    child: PressFireWatch(beforeFire: _openLine, child: widget.child),
  );
}

/// What a rail can do with ONE toggle column on ONE row: read it, flip it.
///
/// Null [valueOf] on a row means that row has no control in this column —
/// see [RailToggleColumn].
typedef RailToggle<TRow> = ({
  bool? Function(TRow row) valueOf,
  void Function(TRow row) toggle,
});

/// 🚨★★★EVERY TOGGLE BUTTON A RAIL MOUNTS IS SWIPEABLE, AND THE LIST OF
/// WHICH IS NOT A PER-RAIL DECISION.
///
/// 유저 2026-08-29: 「그건 **버튼이면 다 가능**하도록」 · 「**로직적으로 다른
/// 규칙 두지말고 통일**」.
///
/// Before this, each rail hand-wrote its own column list, and the two lists
/// disagreed: the storyboard's rail mounted a timesheet toggle and a lane
/// twirl that no swipe could reach, while the layer rail swiped both. That
/// is the drift a maintained list always ends in, and the widget that wears
/// the claim already carried a note begging the two be kept in step.
///
/// ⇒ There is ONE construction. A rail passes what it can toggle; WHICH
/// columns exist is answered here for every rail at once, and which one a
/// press is in by the button pressed ([RailSwipeColumnPointer.column]). A
/// column a rail cannot toggle is absent because its argument is null,
/// never because a list forgot it.
///
/// ⛔The controls left out are left out by KIND, not by rail: the mark chip,
/// the type button, the blend picker and the mute button all open flyouts
/// (the mute button is named a toggle and is not one — it opens the mixer),
/// the name's buttons open windows (link, reference, camera path), a group's
/// reset and the key navigator's arrows act rather than switch, and the
/// opacity field is a slider. None has a value a sweep could paint. The
/// SCALE CHAIN is a switch, and ONE for every row it stands on (the
/// transform tool's 「배율 연동」, `transform-fx-scale-x-y-Q1`): a sweep
/// would find each row it crosses showing what the press already set. If
/// one ever gains a value of its row's own, it gains a parameter here and
/// both rails get it in the same commit.
///
/// 🗣️F-475 (유저 2026-10-26): 「클리핑버튼도 위아래 드래그로 여러 버튼
/// 동시조작 가능하게 … 다른버튼도 조사」. ↩️The clip toggle (I-92) came after
/// this list and never joined it — not left out, forgotten; and the two
/// folds, a group's at the end of a row's name and a lane group's twirl,
/// had no band to be found by. So were a lane's ◆ and a flag lane's ring:
/// each a switch of its row's own, at the frame the row stands on.
List<RailToggleColumn<TRow>> railSwipeColumns<TRow>({
  RailToggle<TRow>? visibility,
  RailToggle<TRow>? onion,
  RailToggle<TRow>? fx,
  RailToggle<TRow>? clip,
  RailToggle<TRow>? timesheet,
  RailToggle<TRow>? bigRow,
  RailToggle<TRow>? laneToggle,
  RailToggle<TRow>? graph,
  RailToggle<TRow>? lanePin,
  RailToggle<TRow>? groupFold,
  RailToggle<TRow>? groupFoldAbove,
  RailToggle<TRow>? groupFoldBelow,
  RailToggle<TRow>? laneGroupToggle,
  RailToggle<TRow>? laneKey,
  RailToggle<TRow>? laneFlag,
}) => [
  for (final (column, toggle) in [
    (RailSwipeColumn.visibility, visibility),
    (RailSwipeColumn.onion, onion),
    (RailSwipeColumn.fx, fx),
    (RailSwipeColumn.clip, clip),
    (RailSwipeColumn.timesheet, timesheet),
    (RailSwipeColumn.bigRow, bigRow),
    (RailSwipeColumn.laneToggle, laneToggle),
    (RailSwipeColumn.graph, graph),
    (RailSwipeColumn.lanePin, lanePin),
    (RailSwipeColumn.groupFold, groupFold),
    (RailSwipeColumn.groupFoldAbove, groupFoldAbove),
    (RailSwipeColumn.groupFoldBelow, groupFoldBelow),
    (RailSwipeColumn.laneGroupToggle, laneGroupToggle),
    (RailSwipeColumn.laneKey, laneKey),
    (RailSwipeColumn.laneFlag, laneFlag),
  ])
    if (toggle != null)
      (column: column, valueOf: toggle.valueOf, toggle: toggle.toggle),
];
