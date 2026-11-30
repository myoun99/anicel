import 'package:flutter/foundation.dart';

import '../timeline/timeline_row_span_resolver.dart'
    show resolveSelectionSpanOverAddresses, resolveSelectionSweepFrom;

/// The rows a select drag sweeps, from the row it was pressed on to the row
/// it has reached, held as a list a surface draws its selection from.
///
/// 🗣️H91 (유저 2026-11-26): 「고르기는 레이어 패널의 선택 로직을 그대로」 —
/// the import window's file rows are swept by the rail's own code. ⛔No
/// second span: the layer rail's selection holds one of these
/// ([RowSelection]), and the import window holds the other.
class RowSpanSelection<T> {
  RowSpanSelection(this.rows);

  /// What is selected, in the order the rows are drawn.
  final ValueNotifier<List<T>> rows;

  /// Where the live drag's span starts, and the row its hand pressed —
  /// one row but for a Shift press's ([beginFrom]); null between drags. A
  /// record, so a row type that can be null still has an answer for 「no
  /// drag」.
  ({T row, T pressed})? _anchor;

  /// A press OUTSIDE the selection starts a fresh one at [anchor].
  void begin(T anchor) {
    _anchor = (row: anchor, pressed: anchor);
    rows.value = [anchor];
  }

  /// A SHIFT press on [pressed] (🗣️I-182: 「현재랑 대상이랑 범위선택」): the
  /// span runs from [standing] — the row you stand on — and the hand's
  /// travel is still counted from the row it pressed. What it selects is
  /// [over]'s to say, the next ask.
  void beginFrom(T standing, T pressed) =>
      _anchor = (row: standing, pressed: pressed);

  /// Grows the live selection to [rowDelta] rows from the row pressed, over
  /// the rows the surface [drawn] ([resolveSelectionSpanOverAddresses]),
  /// from its anchor — the row pressed itself where the anchor is not
  /// drawn ([resolveSelectionSweepFrom]).
  void over(List<T> drawn, int rowDelta) {
    final anchor = _anchor;
    if (anchor == null) {
      return;
    }
    final (anchor: _, :span) = resolveSelectionSweepFrom(
      rows: drawn,
      from: anchor.row,
      pressed: anchor.pressed,
      rowDelta: rowDelta,
    );
    // A move inside a row spans what it spanned: a new list of the same
    // rows would tell every listener the selection moved.
    if (span.isNotEmpty && !listEquals(span, rows.value)) {
      rows.value = span;
    }
  }

  /// The release: the span stays, and the next press decides afresh
  /// whether it is inside.
  void end() => _anchor = null;

  void clear() {
    _anchor = null;
    if (rows.value.isNotEmpty) {
      rows.value = <T>[];
    }
  }
}

/// The rows a press on [pressed] acts on: all of [selected] when the
/// pressed row is one of them, [pressed] alone when it is not.
///
/// 🚨THE DEFAULT FOR EVERY SELECTION-BOUND ACTION (유저 2026-09-11 — the
/// words are on `RowSelection.rowsActedOnBy`, which asks this). The import
/// window's cells ask it too (H91), where they had a copy of their own.
Set<T> rowsActedOnWithin<T>(Iterable<T> selected, T pressed) {
  final rows = selected.toSet();
  return rows.contains(pressed) ? rows : {pressed};
}
