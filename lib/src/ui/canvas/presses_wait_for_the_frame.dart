import 'package:flutter/widgets.dart';

import '../input/holds_presses.dart';
import '../input/presses_on_hold.dart';
import '../playback/moves_wait_for_their_pictures.dart';
import '../session/stands_with_its_picture.dart' show StandsWithItsPicture;
import 'presses_elsewhere_go_after.dart';

/// Where a canvas whose playhead moves stands, as its presses ask.
typedef CanvasStanding = ({
  /// The moves of its playhead.
  MovesWaitForTheirPictures moves,

  /// Whether it was built standing on a frame: under a run no move waits for
  /// it.
  bool stands,

  /// Whether it was built where it stands now: a press on it draws there.
  bool Function() isLaidOut,
});

/// 🗣️11-15 ① (나) (유저, TVPaint 에서 확인: 「옮기자마자는 해당상황
/// tvp에서 확인했는데 나 였어. 그대로가자」): a press on a canvas that
/// stands, while a move of its playhead waits for the frame's pictures
/// ([StandsWithItsPicture]), is HELD — every point of it, as the OS handed
/// them — and goes to the canvas from its first point once the move
/// lands: drawn on the frame moved to, never on the one shown meanwhile.
/// The canvas under it takes no press meanwhile, whatever the tool.
/// Every press, held or not, tells the moves it came: the steps in line go
/// with it ([StandsWithItsPicture.aPressCame]).
///
/// 🚨SO IS ONE THAT COMES BEFORE THE CANVAS IS LAID OUT for where it stands
/// ([CanvasStanding.isLaidOut]) and the tool in hand ([isLaidOut]), whatever
/// moved them — a step whose picture was there, a row stood on, an undo's
/// walk, a run that stopped there, a tool's key: the canvas under this is
/// the one of the frame before till the next is built.
///
/// ↩️It was held for a move that waited alone. A move that landed at once
/// left a frame's time in which the press began on the cel left, and the
/// frame after let go of it there: a pen that touched the canvas within
/// 40 ms of the next-frame key drew nothing at all, and nothing said so
/// (🔬Galaxy Tab, 2026-12-27, three strokes of six at 8 ms; card a-stroke-
/// begun-right-behind-the-next-frame-key-is-lost). Behind a tool's key it
/// was the tool put down that drew. And as a move began to wait, a press in
/// that time was both held and begun on the cel left.
///
/// Each is handed on ([PressesOnHold]) in its turn among all that was asked
/// meanwhile ([MovesWaitForTheirPictures.aPressIsHeld]), after the frame
/// that shows the move is laid out. A press anywhere else goes after them
/// ([PressesElsewhereGoAfter]), which knows this canvas by the moves it
/// carries on its hit path.
class PressesWaitForTheFrame extends StatefulWidget {
  const PressesWaitForTheFrame({
    super.key,
    required this.standing,
    required this.isLaidOut,
    required this.child,
  });

  /// Where the canvas stands — null for one no playhead moves: a sheet's.
  final CanvasStanding? standing;

  /// Whether [child] was built for the tool in hand.
  final bool Function() isLaidOut;

  final Widget child;

  @override
  State<PressesWaitForTheFrame> createState() => _PressesWaitForTheFrameState();
}

class _PressesWaitForTheFrameState extends State<PressesWaitForTheFrame> {
  final PressesOnHold _held = PressesOnHold();

  /// The moves that wait for this canvas — the widget's while it stands,
  /// till it is gone.
  MovesWaitForTheirPictures? _moves;

  /// Whether a press held goes by here again, on its way to the canvas.
  bool _handsOn = false;

  /// The line of a canvas no playhead moves, outside the editor's window
  /// ([_line]).
  late final MovesWaitForTheirPictures _ownLine =
      MovesWaitForTheirPictures.ofNoPlayhead();

  /// The line a press that comes has its turn in: the playhead's — a sheet's
  /// canvas, which none moves, takes the one of the editor it lies in.
  MovesWaitForTheirPictures get _line =>
      widget.standing?.moves ??
      context.findAncestorWidgetOfExactType<PressesElsewhereGoAfter>()?.moves ??
      _ownLine;

  bool get _waits => _moves?.waitsFor.value != null;

  @override
  void initState() {
    super.initState();
    _hear();
  }

  @override
  void didUpdateWidget(PressesWaitForTheFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.standing?.stands != widget.standing?.stands ||
        !identical(oldWidget.standing?.moves, widget.standing?.moves)) {
      _hearNoMore();
      _hear();
    }
  }

  @override
  void dispose() {
    _hearNoMore();
    super.dispose();
  }

  void _hear() {
    if (widget.standing case (:final moves, stands: true, isLaidOut: _)) {
      _moves = moves..shownBy(this);
    }
  }

  void _hearNoMore() {
    _moves?.noLongerShownBy(this);
    _moves = null;
  }

  /// Whether a press that comes is held: while a move waits, while the
  /// canvas is not laid out for where it stands, and after what is in line
  /// already.
  bool get _holds =>
      !_handsOn && (_waits || !_isLaidOut || _line.holdsWhatComes);

  bool get _isLaidOut =>
      widget.isLaidOut() && (widget.standing?.isLaidOut() ?? true);

  /// Holds the press [pointer] is, till its turn: it goes to the canvas that
  /// stands by then.
  void _hold(int pointer) {
    final line = _line;
    line.aPressIsHeld(
      () {
        if (_held.isDown(pointer)) {
          line.aPressDrawsOn();
        }
        // Past this widget again as it goes: held no more, and taking the
        // canvas, so it is not held a second time.
        _handsOn = true;
        try {
          _held.handOn(pointer);
        } finally {
          _handsOn = false;
        }
      },
      screenIsLaidOut: () => mounted && _isLaidOut,
      onThePlace: widget.standing != null,
    );
  }

  @override
  Widget build(BuildContext context) => MetaData(
    metaData: widget.standing?.moves,
    child: Listener(
      onPointerDown: (_) {
        if (!_handsOn) {
          _moves?.aPressCame();
        }
      },
      child: HoldsPresses(
        held: _held,
        holds: (_) => _holds,
        onHeld: _hold,
        child: widget.child,
      ),
    ),
  );
}
