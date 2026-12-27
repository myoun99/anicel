import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../input/holds_presses.dart';
import '../input/presses_on_hold.dart';
import '../playback/moves_wait_for_their_pictures.dart';

/// 🚨WHAT CAME FIRST GOES FIRST, a press's half (card a-save-leaves-out-
/// strokes-still-held-and-says-nothing, 2026-12-26): while a press on the
/// canvas under this is held for the frame a move waits for
/// (`PressesWaitForTheFrame`), or anything else that stays is in line
/// ([MovesWaitForTheirPictures.holdsWhatComes]), a press anywhere else is
/// held too — and goes where it was going in its turn, which waits for no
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
        widget.moves.holdsWhatComes && !under().path.any(_isTheCanvas),
    onHeld: (pointer) =>
        widget.moves.aPressIsHeld(() => _held.handOn(pointer)),
    child: widget.child,
  );
}
