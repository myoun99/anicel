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

/// [color] as the playhead's place shows it, under [sheetPlayheadTint] —
/// what a field laid over that place types in and on, so that opening it
/// changes no pixel but its caret's (opening_a_text_edit_moves_nothing):
/// the wash is a blend, and a blend of a blend is the blend of the two.
Color underThePlayhead(Color color) =>
    Color.alphaBlend(sheetPlayheadTint, color);

/// The playhead's place on a sheet as its own repaint-only layer (R13-2:
/// the cursor-layer discipline). Every cursor move, committed seek and
/// playback tick repaints one rect through [CustomPainter.repaint]; the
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

  /// The place the playhead stands now, in the sheet's paper units — or
  /// null where it stands on none of this sheet. Read at paint time (the
  /// repaint listenable drives when that happens).
  final Rect? Function() placeOf;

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
    if (place == null) {
      return;
    }
    // 🚨THE SAME WAY IN THE SHEET TOOK, from the same host-snapped view.
    canvas.save();
    enterSheetPaperSpace(canvas, size, (
      viewport: viewport,
      devicePixelRatio: effectiveRatio,
      paper: paper,
    ));
    canvas.drawRect(place, Paint()..color = sheetPlayheadTint);
    canvas.restore();
  }

  @override
  Object get props => (facts, viewport, effectiveRatio, paper);
}

/// The playhead's moves as a sheet hears them: the cursor, the cut under
/// it, a committed seek, a gap's parking and playback's ticks.
///
/// ↩️The cut was missing: the cursor is a frame index alone, so a stand
/// on another cut at the same frame told nothing and the conte paper
/// stayed on the page it had left.
Listenable sheetPlayheadMoves(EditorSessionManager session) =>
    Listenable.merge([
      session.editingFrameCursor,
      session.cutUnderPlayhead.listenable,
      session.frameSeekCommitted,
      session.editingSession.gapParkingListenable,
      session.playbackRig.playback.globalFrameIndexListenable,
    ]);

/// A book that turns to the playhead's page — once, as the playhead comes
/// onto another page or another cut or playback starts or stops, and only
/// where the reader is on another: a reader who moved the view keeps it
/// until the playhead moves on.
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
    required this.pageOf,
    required this.child,
  });

  final EditorSessionManager session;

  /// The book to turn.
  final CanvasBook book;

  /// The page the playhead stands on, or null where it stands on none.
  final int? Function() pageOf;

  final Widget child;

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

  Object _derive() {
    final session = widget.session;
    return (
      widget.pageOf(),
      session.cutUnderPlayhead.listenable.value,
      session.playbackRig.playback.globalFrameIndexListenable.value != null,
    );
  }

  void _onMove() {
    final next = _derive();
    if (next == _token) {
      return;
    }
    _token = next;
    // Out of the signal: a turn writes the page the panel's build reads.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final book = widget.book;
      if (widget.pageOf() case final page? when page != book.page) {
        book.turnTo(page);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void initState() {
    super.initState();
    _token = _derive();
    _moves = sheetPlayheadMoves(widget.session)..addListener(_onMove);
  }

  @override
  void didUpdateWidget(SheetPlayheadFollow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      _moves.removeListener(_onMove);
      _moves = sheetPlayheadMoves(widget.session)..addListener(_onMove);
      _token = _derive();
    }
  }

  @override
  void dispose() {
    _moves.removeListener(_onMove);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
