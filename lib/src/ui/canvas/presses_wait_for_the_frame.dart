import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart';

import '../input/presses_on_hold.dart';
import '../playback/moves_wait_for_their_pictures.dart';
import '../session/stands_with_its_picture.dart' show StandsWithItsPicture;

/// 🗣️11-15 ① (나) (유저, TVPaint 에서 확인: 「옮기자마자는 해당상황
/// tvp에서 확인했는데 나 였어. 그대로가자」): a press on a canvas that
/// stands, while a move of its playhead waits for the frame's pictures
/// ([StandsWithItsPicture]), is HELD — every point of it, as the OS handed
/// them — and goes to the canvas from its first point once the move
/// lands: drawn on the frame moved to, never on the one shown meanwhile.
/// The canvas under it takes no press meanwhile, whatever the tool.
/// Every press, held or not, tells [moves] it came: the steps in line go
/// with it ([StandsWithItsPicture.aPressCame]).
///
/// They are handed on ([PressesOnHold]) after the frame that shows the move
/// is laid out. A press anywhere else meanwhile goes after them
/// (`PressesElsewhereGoAfter`), which knows this canvas by the [moves] it
/// carries on its hit path.
///
/// [moves] is null where the canvas does not stand — a run plays: nothing
/// waits, nothing is held.
class PressesWaitForTheFrame extends StatefulWidget {
  const PressesWaitForTheFrame({
    super.key,
    required this.moves,
    required this.child,
  });

  final MovesWaitForTheirPictures? moves;
  final Widget child;

  @override
  State<PressesWaitForTheFrame> createState() => _PressesWaitForTheFrameState();
}

class _PressesWaitForTheFrameState extends State<PressesWaitForTheFrame> {
  final PressesOnHold _held = PressesOnHold();

  /// Whether the canvas takes no press: a move waits.
  bool _waits = false;

  /// Whether a press that comes is held: while a move waits, and on till the
  /// frame it lands in is laid out — the canvas takes none before that.
  bool _holds = false;

  /// Whether the presses held go by here again, on their way to the canvas.
  bool _handsOn = false;

  /// The moves the presses are held for — told when they are handed on,
  /// whichever the canvas stands by then.
  MovesWaitForTheirPictures? _heldFor;

  @override
  void initState() {
    super.initState();
    _hear(widget.moves);
  }

  @override
  void didUpdateWidget(PressesWaitForTheFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.moves, widget.moves)) {
      _hearNoMore(oldWidget.moves);
      _hear(widget.moves);
    }
  }

  @override
  void dispose() {
    _hearNoMore(widget.moves);
    super.dispose();
  }

  void _hear(MovesWaitForTheirPictures? moves) {
    moves?.shownBy(this);
    moves?.waitsFor.addListener(_waitsMoved);
    _waits = moves?.waitsFor.value != null;
    _holds = _holds || _waits;
  }

  void _hearNoMore(MovesWaitForTheirPictures? moves) {
    moves?.waitsFor.removeListener(_waitsMoved);
    moves?.noLongerShownBy(this);
    if (_waits) {
      _waits = false;
      _handOnAfterTheFrame();
    }
  }

  void _waitsMoved() {
    final waits = widget.moves?.waitsFor.value != null;
    if (waits == _waits) {
      return;
    }
    setState(() => _waits = waits);
    if (waits) {
      _holds = true;
    } else {
      _handOnAfterTheFrame();
    }
  }

  /// Hands the held presses on once the frame the move lands on is built:
  /// they go to the canvas that stands on it.
  void _handOnAfterTheFrame() {
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => _handOn())
      ..ensureVisualUpdate();
  }

  void _handOn() {
    if (_waits) {
      // Another move waits by now: its landing hands them on.
      return;
    }
    // Past this widget again as they go: held no more, and taking the
    // canvas, so none of them is held a second time.
    _holds = false;
    if (_held.isEmpty) {
      return;
    }
    if (_held.anyDown) {
      // The pen draws on from here: no step asked under it walks on.
      _heldFor?.aPressCame();
    }
    _handsOn = true;
    try {
      _held.handOn();
    } finally {
      // Held for no longer, however they went: no move goes under a press
      // that is held, and none would again.
      _handsOn = false;
      _heldFor?.holdsAPress(held: false);
      _heldFor = null;
    }
  }

  void _pointer(PointerEvent event) {
    if (event is PointerDownEvent && !_handsOn) {
      widget.moves?.aPressCame();
    }
    if (_held.takes(event)) {
      return;
    }
    if (event is PointerDownEvent && _holds) {
      _held.hold(event);
      _heldFor = widget.moves?..holdsAPress(held: true);
    }
  }

  @override
  Widget build(BuildContext context) => MetaData(
    metaData: widget.moves,
    child: Listener(
      behavior: _waits ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
      onPointerDown: _pointer,
      onPointerMove: _pointer,
      onPointerUp: _pointer,
      onPointerCancel: _pointer,
      child: IgnorePointer(ignoring: _waits, child: widget.child),
    ),
  );
}
