import 'package:flutter/widgets.dart';

import '../../models/canvas_viewport.dart';
import '../brush/canvas_book.dart';
import '../editor_session_manager.dart';
import '../repaint_props.dart';
import '../sheet_painting.dart' show enterSheetPaperSpace;

/// THE PLAYHEAD ON A SHEET — the place it stands, washed over everything the
/// sheet shows (its ink included), and the page a book turns to as it moves:
/// the timesheet's row and the conte paper's cell, one code.
///
/// 🗣️conte-paper-follows-the-active-cut-and-the-playhead (유저 2026-12-14,
/// 관제 전달): Q1 = 3 「쪽 단위로만 — 타임시트와 같은 코드」 · Q2 = 「타임시트
/// 처럼 위에 반투명으로 덮는다」 (타임시트 현재 줄과 같은 층 · 같은 코드).

/// The wash over the playhead's place on a sheet.
const Color sheetPlayheadTint = Color(0x334FA8A0);

/// The playhead's place on a sheet as its own repaint-only layer (R13-2:
/// the cursor-layer discipline). Every cursor move, committed seek and
/// playback tick repaints its rects through [CustomPainter.repaint]; the
/// sheet under it never hears of the playhead.
///
/// ↩️It was the timesheet's own (`TimesheetPlayheadPainter`): the playhead
/// used to be a parameter of the sheet's painter, so each move re-recorded
/// the whole B4 sheet — the biggest share of the frame-flip hitch.
class SheetPlayheadPainter extends CustomPainter with RepaintOnProps {
  SheetPlayheadPainter({
    required this.placeOf,
    required this.paper,
    required this.facts,
    this.viewport,
    this.effectiveRatio = 1.0,
    super.repaint,
  });

  /// The place the playhead stands now, in the sheet's paper units — the
  /// timesheet's one row, the conte cell's two ends — or none where it
  /// stands on none of this sheet. Read at paint time (the repaint
  /// listenable drives when that happens).
  final List<Rect> Function() placeOf;

  /// The sheet's paper, for a view of none ([enterSheetPaperSpace]).
  final Size paper;

  /// What [placeOf] reads besides the playhead — the sheet it measures —
  /// compared for a repaint.
  final Object facts;

  final CanvasViewport? viewport;

  /// 🚨THE SAME RATIO THE SHEET'S PAINTER GETS. This layer sits ON what
  /// that painter drew; a different snap grid puts it a sub-pixel off.
  final double effectiveRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final place = placeOf();
    if (place.isEmpty) {
      return;
    }
    // 🚨THE SAME WAY IN THE SHEET TOOK, from the same host-snapped view.
    canvas.save();
    enterSheetPaperSpace(canvas, size, (
      viewport: viewport,
      devicePixelRatio: effectiveRatio,
      paper: paper,
    ));
    final wash = Paint()..color = sheetPlayheadTint;
    for (final rect in place) {
      canvas.drawRect(rect, wash);
    }
    canvas.restore();
  }

  @override
  Object get props => (facts, viewport, effectiveRatio, paper);
}

/// The playhead's moves as a sheet hears them: the frame it is drawn on,
/// the cut under it, a committed seek, a gap's parking and playback's
/// ticks.
///
/// ↩️The cut was missing: the cursor is a frame index alone, so a stand
/// on another cut at the same frame told nothing and the conte paper
/// stayed on the page it had left.
Listenable sheetPlayheadMoves(EditorSessionManager session) =>
    Listenable.merge([
      session.playheadCursors.cutFrame,
      session.cutUnderPlayhead.listenable,
      session.frameSeekCommitted,
      session.editingSession.gapParkingListenable,
      session.playbackRig.playback.globalFrameIndexListenable,
    ]);

/// Where the playhead stands in a sheet's book: its page, and its place on
/// it in the book's units — none where the page prints no such frame.
typedef SheetPlayheadStand = ({int page, Rect? place});

/// A book that turns to the playhead's page — once, as the playhead comes
/// onto another page or another cut or playback starts or stops, and only
/// where the reader is on another: a reader who moved the view keeps it
/// until the playhead moves on. And while it plays, a book whose window goes
/// with the place the playhead stands ([BookPlaceFollowed], F-779).
///
/// A playing run moves no paper under a hand: one on the sheet — panning it,
/// pinching it, drawing on it — has it, and the run takes it up again with
/// the next place it comes to once the hand is off.
///
/// 🗣️conte-paper-follows-the-active-cut-and-the-playhead (관제 2026-12-14,
/// 유저에게 알림 · 되돌릴 수 있음): the timesheet and the conte paper
/// follow alike — playing or not. ↩️The timesheet turned only while
/// playing (e3f383117, 07-09 — no user's word for it), and on every build
/// while the page differed, so a reader who scrolled during playback was
/// turned back at once.
class SheetPlayheadFollow extends StatefulWidget {
  const SheetPlayheadFollow({
    super.key,
    required this.session,
    required this.book,
    required this.standOf,
    required this.builder,
  });

  final EditorSessionManager session;

  /// The book to turn.
  final CanvasBook book;

  /// Where the playhead stands, or null where it stands on no page.
  final SheetPlayheadStand? Function() standOf;

  /// The panel the book is read in — handed the book to read, its window
  /// kept on the playhead.
  final Widget Function(CanvasBook book) builder;

  @override
  State<SheetPlayheadFollow> createState() => _SheetPlayheadFollowState();
}

class _SheetPlayheadFollowState extends State<SheetPlayheadFollow> {
  /// 🚨Taken at MOUNT. A lazy one took the first signal's state as the one
  /// it was compared against — equal by construction, and swallowed:
  /// playback started on another sheet turned nothing until the playhead
  /// crossed a page.
  late Object _token;

  late Listenable _moves;

  /// The place the playing run last came to — none while nothing plays.
  Rect? _place;

  final BookPlaceFollowed _followed = BookPlaceFollowed();

  /// The hands on the sheet: the pointers down on it, and a trackpad's.
  final Set<int> _hands = {};

  bool get _plays =>
      widget.session.playbackRig.playback.globalFrameIndexListenable.value !=
      null;

  Object _derive(SheetPlayheadStand? stand) => (
    stand?.page,
    widget.session.cutUnderPlayhead.listenable.value,
    _plays,
  );

  void _onMove() {
    final stand = widget.standOf();
    final next = _derive(stand);
    final place = _plays ? stand?.place : null;
    final turns = next != _token;
    if (!turns && place == _place) {
      return;
    }
    _token = next;
    _place = place;
    // Out of the signal: a turn writes the page the panel's build reads.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !(_plays && _hands.isNotEmpty)) {
        _follow(turns: turns);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _follow({required bool turns}) {
    final book = widget.book;
    final stand = widget.standOf();
    if (stand == null) {
      return;
    }
    if (turns && stand.page != book.page) {
      book.turnTo(stand.page);
    }
    if (stand.place case final place? when _plays) {
      final page = book.pages.pageRect(stand.page);
      _followed.cameTo((
        page: stand.page,
        part: Rect.fromLTRB(
          (place.left - page.left) / page.width,
          (place.top - page.top) / page.height,
          (place.right - page.left) / page.width,
          (place.bottom - page.top) / page.height,
        ),
      ));
    }
  }

  @override
  void initState() {
    super.initState();
    _token = _derive(widget.standOf());
    _moves = sheetPlayheadMoves(widget.session)..addListener(_onMove);
  }

  @override
  void didUpdateWidget(SheetPlayheadFollow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      _moves.removeListener(_onMove);
      _moves = sheetPlayheadMoves(widget.session)..addListener(_onMove);
      _token = _derive(widget.standOf());
    }
  }

  @override
  void dispose() {
    _moves.removeListener(_onMove);
    _followed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) => _hands.add(event.pointer),
    onPointerUp: (event) => _hands.remove(event.pointer),
    onPointerCancel: (event) => _hands.remove(event.pointer),
    onPointerPanZoomStart: (event) => _hands.add(event.pointer),
    onPointerPanZoomEnd: (event) => _hands.remove(event.pointer),
    child: widget.builder(widget.book.following(_followed)),
  );
}
