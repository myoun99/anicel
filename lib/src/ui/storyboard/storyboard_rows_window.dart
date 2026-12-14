part of '../storyboard_panel.dart';

/// THE ROWS' WINDOW — the rail's rows and the strips' built only where the
/// rows' view stands, cut by the timeline's own window
/// ([TimelineRowEdges.window]) over the rail's one table
/// ([_StoryboardRailRows.windowTable]).
///
/// 🚨Card frame-panels-build-in-one-frame ② (관제 2026-10-28: the same
/// window code, never a storyboard window of its own). ↩️Every row of every
/// track was built, scrolled out of sight or not: on S5_BA's cut 352 with
/// every row shown, 671 of the panel's 2,375 elements stood in rows nobody
/// could see.
///
/// 🚨A collaborator of `_StoryboardPanelState`.
/// It reaches the State through `_state`.
class _StoryboardRowsWindow {
  _StoryboardRowsWindow(this._state);

  final _StoryboardPanelState _state;

  /// Moves when the scroll carries the rows into another window: the rail
  /// and every track's strips rebuild on it, and nothing else does.
  final ValueNotifier<int> bucket = ValueNotifier<int>(0);

  /// The row a pointer holds, built wherever the window stands: the State
  /// a gesture lives in goes with its row, and a row the window let go of
  /// mid-drag would drop the drag ([HeldRowPin], the timeline's A5).
  final HeldRowPin held = HeldRowPin();

  /// The window the rows are laid in, walked to where the scroll stands
  /// ([TimelineRowWindowWalk]) — the timeline's rows' law.
  late final TimelineRowWindowWalk _walk = TimelineRowWindowWalk(
    view: _view,
    relay: () => bucket.value += 1,
  );

  /// What the rail keeps of its rows while only the window moves.
  final WindowMoveKeep railKeep = WindowMoveKeep();

  /// What each track's strips keep of theirs, by track.
  final Map<int, WindowMoveKeep> _stripKeeps = {};

  /// What the track-global strips — a track's transition row and its S
  /// rows — keep across the panel's builds, each a pass of its own
  /// ([WindowMoveKeep.pass]): built outside the strips' lays (R10-③), they
  /// are handed in as they were while what each is built from holds.
  final WindowMoveKeep globalStripKeep = WindowMoveKeep();

  /// What track [trackIndex]'s strips keep while only the window moves.
  WindowMoveKeep stripKeepOf(int trackIndex) =>
      _stripKeeps.putIfAbsent(trackIndex, WindowMoveKeep.new);

  /// What each frozen rows' band keeps of the rows each keep keeps where
  /// the scroll carries them (F-689) — its own, so no column lets go of
  /// another's rows: the band at the top's and the foot's (I-219).
  final Map<(WindowMoveKeep, FrozenEdge), WindowMoveKeep> _bandKeeps = {};

  /// The cut stood in as each keep last laid its rows in.
  final Map<WindowMoveKeep, CutId?> _stoodLaid = Map.identity();

  void dispose() {
    _walk.dispose();
    bucket.dispose();
  }

  /// [rows] in a column the window lays again when it moves — this call's
  /// pass, kept by [keep] across the moves ([WindowMoveKeep]); [newPass]
  /// wraps the first lay of a pass.
  ///
  /// On a frozen rows' band ([frozenBandOf]) it lays that band's frozen
  /// rows alone, kept by a keep of the band's own; elsewhere it lays none
  /// of them (F-689) — at the top or at the foot (I-219).
  Widget laidColumn(
    WindowMoveKeep keep,
    _LaidRows rows, {
    List<Widget> Function(List<Widget> Function() laid)? newPass,
  }) {
    final pass = Object();
    return ListenableBuilder(
      // The cut stood in lays the rows anew in the pass: a projection row,
      // which stands for the layer of the cut come to, is asked again what
      // it shows, and every other row is handed back (F-657). ↩️It laid
      // another pass, and every row the window held was asked: 🔬the rows
      // that read no cut were a sixth of the rail's lay of a crossing and
      // a fifth of a strip's (the test VM, 12-11).
      listenable: Listenable.merge([bucket, _state._stoodCut]),
      builder: (context, _) {
        final band = frozenBandOf(context);
        final kept = band == null
            ? keep
            : _bandKeeps.putIfAbsent((keep, band), WindowMoveKeep.new);
        final stood = _state._stoodIn;
        final moved = _stoodLaid[kept] != stood;
        _stoodLaid[kept] = stood;
        List<Widget> laid() => rows(
          (trackIndex) =>
              rowsOf(trackIndex, kept, band: band, stoodMoved: moved),
        );
        final fresh = kept.lay(pass);
        List<Widget> lay() =>
            fresh && newPass != null ? newPass(laid) : laid();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: band == null ? lay() : _state._rows.onTheBand(band, lay),
        );
      },
    );
  }

  /// The scroll moved: the rows are laid again in this frame where a row
  /// the view shows is not laid, else walked there after it
  /// ([TimelineRowWindowWalk.moved]).
  ///
  /// ⚠️Asked of the window last LAID, not of the last one heard: a pass
  /// that lays other rows moves the windows under a scroll that stands
  /// still.
  void handleScroll() {
    if (_walk.moved()) {
      bucket.value += 1;
    }
  }

  /// Track [trackIndex]'s rows as this lay lays them, kept by [keep] — on
  /// a frozen rows' [band], that band's frozen ones alone; its projection
  /// rows asked again where the cut stood in moved since [keep] last laid
  /// them ([stoodMoved]).
  _WindowedRows rowsOf(
    int trackIndex,
    WindowMoveKeep keep, {
    FrozenEdge? band,
    bool stoodMoved = false,
  }) {
    final table = _state._railRows.windowTable;
    final freeze = _state._freeze;
    return _WindowedRows(
      table,
      (
        window: _walk.laid(),
        frozen: freeze.count,
        trailFrom: table.slots.length - freeze.trailCount,
        band: band,
        stoodMoved: stoodMoved,
      ),
      held,
      keep,
      table.firstSlots[trackIndex],
    );
  }

  /// Where the rows' view stands now, or null while it has no extent —
  /// before the panel is laid out, when every row is built.
  ///
  /// ↩️The view is the one this pass lays ([_StoryboardPanelState.
  /// _middleViewportHeight]), as the timeline's is (its rows' extent off the
  /// constraints it lays them in). It was the scroll position's, which a
  /// build reads from the LAST layout: a window resized under rows that
  /// stood still cut them to the old view, and with no scroll to move the
  /// window again, a grown view's new rows stayed unbuilt until the next
  /// resize (검증/서피스 11-08 01:23, card
  /// the-conte-panel-builds-the-rows-its-window-reaches).
  TimelineRowView? _view() {
    final edges = _state._railRows.windowTable.edges;
    final controller = _state._verticalController;
    final position = controller.hasClients ? controller.position : null;
    final viewport = _state._middleViewportHeight;
    if (viewport <= 0) {
      return null;
    }
    final scrolled = position != null && position.hasPixels
        ? position.pixels
        : _state._keptRows.kept?.value ?? 0;
    return (
      edges: edges,
      scrollOffset: scrolled
          .clamp(0.0, math.max(0.0, edges.total - viewport))
          .toDouble(),
      viewportExtent: viewport,
    );
  }
}

/// The rows of the conte panel a keep holds that are a [KeptPiece] in a
/// wrapper — the rail's rows and the strips' alike.
extension _KeptPieceRows on WindowMoveKeep {
  /// [piece] in the wrapper [wrap] puts on it, kept as its row [key] while
  /// the piece's facts and [inputs] — what [wrap] builds the wrapper from
  /// beside the piece — hold, as a piece keeps its own insides.
  Widget keptPiece(
    Object key,
    KeptPiece piece,
    Object? inputs,
    Widget Function(KeptPiece piece) wrap,
  ) => row(
    key,
    () => (inputs, piece.runtimeType, piece.facts),
    (_) => wrap(piece),
  );
}

/// The rail's rows as the window cuts them: [edges] over every track's
/// [slots], a head row joined with the lanes twirled under it, and where
/// each track's rows begin among them.
typedef _RowsWindowTable = ({
  TimelineRowEdges edges,
  List<_StoryboardRailSlot> slots,
  List<int> firstSlots,
});

/// Which of the table's rows a lay builds: the ones [window] reaches —
/// every one while the view has no extent — less the first [frozen] and
/// those from [trailFrom] on, which the frozen rows' bands hold; on a
/// [band], its own alone (F-689 · I-219) — none, the rows the scroll
/// carries. Where the cut stood in moved
/// since the keep last laid ([stoodMoved]), the projection rows among them
/// are asked again what they show.
typedef _RowsCut = ({
  TimelineVisibleRange? window,
  int frozen,
  int trailFrom,
  FrozenEdge? band,
  bool stoodMoved,
});

/// What one unit of rows builds — a head row and the lanes twirled under
/// it — called only when the window builds it.
typedef _RowUnit = List<Widget> Function();

/// A column's rows, laid off each track's windowed rows ([_WindowedRows]).
typedef _LaidRows =
    List<Widget> Function(_WindowedRows Function(int trackIndex) rowsOf);

/// One track's rows as the window lays them, section after section in the
/// order the table lays them.
final class _WindowedRows {
  _WindowedRows(this._table, this._cut, this._held, this._keep, this._slot);

  final _RowsWindowTable _table;
  final _RowsCut _cut;
  final HeldRowPin _held;
  final WindowMoveKeep _keep;
  int _slot;

  /// [units] where they stand: each built while a row of it stands in the
  /// window or a pointer holds it — as [_cut] cuts the frozen rows — and a
  /// run of the others one spacer as tall as they lie.
  ///
  /// Units all another column's ([_othersAt]) are one gap of their own
  /// ([_OthersGap]): what a section's zone stands over in that column
  /// alone ([othersAlone]).
  List<Widget> lay(List<_RowUnit> units) {
    final laid = <Widget>[];
    var gap = 0.0;
    var own = false;
    for (final unit in units) {
      final first = _slot;
      final last = _table.edges.unitOf(first).last;
      _slot = last + 1;
      own = own || !_othersAt(first);
      final head = _headOf(first);
      if (_builds(first, last) || _holds(first, head)) {
        if (gap > 0) {
          laid.add(SizedBox(height: gap));
          gap = 0;
        }
        // Kept across passes while the unit lays the very rows it laid —
        // each kept by what it is built from — under the same head, as the
        // timeline's window keeps a row around its kept insides.
        // ↩️Built from the pass alone until card
        // the-conte-rail-row-holders-are-new-each-pass (11-19): a rail head
        // stood in a new [RailEyes] and a strip in no memo at every pass,
        // so no facts of theirs held (🔬every holder new at every eye
        // toggle, card an-eye-toggle-holds-the-ui-thread).
        Widget row() => _keep.row(
          first,
          () => (head: head, rows: ByList(unit())),
          (unit) => _holdable(unit.head, first, unit.rows.value),
        );
        laid.add(
          _cut.stoodMoved && isTrackProjectionRow(head)
              ? _keep.askedAgain(row)
              : row(),
        );
      } else {
        gap += _table.edges.startOf(last + 1) - _table.edges.startOf(first);
      }
    }
    if (gap > 0) {
      laid.add(own ? SizedBox(height: gap) : _OthersGap(gap));
    }
    return laid;
  }

  /// Whether [laid] — a lay of this one's — is rows another column lays
  /// alone ([lay]): a section's zone over them stands in that column, and
  /// none here (I-219: the foot's band, always laid, would lay every zone
  /// again over nothing it shows).
  static bool othersAlone(List<Widget> laid) =>
      laid.isNotEmpty && laid.every((row) => row is _OthersGap);

  /// [build]'s widget, kept as the rows are while only the window moves —
  /// what stands beside the rows off the pass alone (a section's zone, ④).
  Widget kept(Object key, Widget Function() build) =>
      _keep.ofThePass(key, build);

  /// [piece] — a strip's row [key] — in the wrapper [wrap] puts on it,
  /// kept across passes while it and [inputs] hold.
  Widget piece(
    Object key,
    KeptPiece piece, {
    Object? inputs,
    Widget Function(KeptPiece piece)? wrap,
  }) => _keep.keptPiece(key, piece, inputs, wrap ?? (piece) => piece);

  bool _builds(int first, int last) {
    if (_othersAt(first)) {
      return false;
    }
    return switch (_cut.window) {
      _ when _cut.band != null => true,
      null => true,
      final window =>
        first < window.endIndexExclusive && last >= window.startIndex,
    };
  }

  /// Whether the unit at [first] is another column's to lay: a band's,
  /// where the scroll carries the rows; the scroll's or the other band's,
  /// on a band (F-689 · I-219).
  bool _othersAt(int first) {
    final own = _paneSlots(
      _cut.band,
      frozen: _cut.frozen,
      trailFrom: _cut.trailFrom,
      count: _table.slots.length,
    );
    return first < own.first || first >= own.end;
  }

  /// Whether a pointer holds the unit at [first], stood on as [head],
  /// where the scroll carries it — a band builds every row it holds.
  bool _holds(int first, TimelineRowAddress? head) =>
      head != null &&
      _held.held == head &&
      _cut.band == null &&
      !_othersAt(first);

  /// The address a unit's head row is stood on by, or null for a row nobody
  /// stands on (an S slot with no layer).
  TimelineRowAddress? _headOf(int first) {
    final slot = _table.slots[first];
    return _standingAddressOf(slot) ?? slot.display?.address;
  }

  /// [rows] in one column, held while a pointer is down on them
  /// ([_StoryboardRowsWindow.held]) and keyed by their head, so a spacer
  /// coming and going above them leaves each row its own element.
  Widget _holdable(TimelineRowAddress? head, int first, List<Widget> rows) {
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: rows,
    );
    if (head == null) {
      return KeyedSubtree(key: ValueKey<int>(first), child: column);
    }
    return Listener(
      key: ValueKey<TimelineRowAddress>(head),
      onPointerDown: (_) => _held.take(head),
      onPointerUp: (_) => _held.release(head),
      onPointerCancel: (_) => _held.release(head),
      child: column,
    );
  }
}

/// The gap a lay leaves where every unit it was handed is another column's
/// ([_WindowedRows.othersAlone]).
/// The slots of [count] that [pane] lays: a frozen band's own — the first
/// [frozen] at the top, from [trailFrom] on at the foot — or, where the
/// scroll carries the rows, those between (F-689 · I-219).
({int first, int end}) _paneSlots(
  FrozenEdge? pane, {
  required int frozen,
  required int trailFrom,
  required int count,
}) => switch (pane) {
  FrozenEdge.lead => (first: 0, end: frozen),
  FrozenEdge.trail => (first: trailFrom, end: count),
  null => (first: frozen, end: trailFrom),
};

final class _OthersGap extends SizedBox {
  const _OthersGap(double height) : super(height: height);
}
