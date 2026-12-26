import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../input/holds_presses.dart';
import '../input/presses_on_hold.dart';
import '../playback/moves_wait_for_their_pictures.dart';
import 'presses_wait_for_the_frame.dart';

/// 🚨WHAT CAME FIRST GOES FIRST, a press's half (card a-save-leaves-out-
/// strokes-still-held-and-says-nothing, 2026-12-26): while the canvas under
/// this holds a press for the frame a move waits for
/// ([PressesWaitForTheFrame]), a press anywhere else is held too — and goes
/// where it was going once the canvas's are drawn
/// ([MovesWaitForTheirPictures.afterWhatCameFirst]), which waits for no
/// picture: a frame later, not whenever one comes. What is no press goes
/// through as it comes ([HoldsPresses]).
///
/// ↩️It went at once, past the strokes the hand had already drawn: an eye
/// hid the row they were for and they were never drawn, and a row, a tool, a
/// colour or a project's tab took them where they were not meant to go.
///
/// Mounted once, over the whole editor, as `PlaybackActuationGate` is and
/// for its reason: a surface that had to ask would forget to.
class PressesElsewhereGoAfter extends StatefulWidget {
  const PressesElsewhereGoAfter({
    super.key,
    required this.moves,
    required this.child,
  });

  /// The moves the canvas on screen holds its presses for.
  final MovesWaitForTheirPictures moves;
  final Widget child;

  @override
  State<PressesElsewhereGoAfter> createState() =>
      _PressesElsewhereGoAfterState();
}

class _PressesElsewhereGoAfterState extends State<PressesElsewhereGoAfter> {
  final PressesOnHold _held = PressesOnHold();

  /// Whether [entry] is the canvas that holds its presses for the moves.
  bool _isTheCanvas(HitTestEntry entry) => switch (entry.target) {
    RenderMetaData(:final metaData) => identical(metaData, widget.moves),
    _ => false,
  };

  @override
  Widget build(BuildContext context) => HoldsPresses(
    held: _held,
    holds: (under) =>
        widget.moves.holdsPresses && !under().path.any(_isTheCanvas),
    onHeld: () => widget.moves.afterWhatCameFirst(_held.handOn),
    child: widget.child,
  );
}
