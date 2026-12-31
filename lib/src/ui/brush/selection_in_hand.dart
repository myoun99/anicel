import 'package:flutter/foundation.dart';

import '../../core/once_a_microtask.dart';
import 'canvas_selection_commands.dart';

/// THE SELECTION THE APP'S VERBS REACH: the canvas's, or a sheet's once a
/// press of a selecting tool was on it — each keeps a channel of its own
/// ([CanvasSelectionCommands]), for a region means its own canvas's pixels.
///
/// The last one pressed is in hand ([now]), as the last text taken up is
/// (`CelTextCommands.takeUp`): 확정, ↶, Escape and the tool settings act on
/// it. What another held is landed as it is let go of, so one alone is ever
/// open.
class SelectionInHand extends ChangeNotifier {
  SelectionInHand(this.canvas) {
    join(canvas);
  }

  /// The main canvas's, in hand while no sheet's is.
  final CanvasSelectionCommands canvas;

  /// Every channel up, the one pressed last at the end.
  final List<CanvasSelectionCommands> _hands = [];

  Iterable<CanvasSelectionCommands> get all => _hands;

  CanvasSelectionCommands get now => _hands.last;

  /// [now], told only as it is another — not at every step a hand takes on
  /// it, which is this one's own to tell.
  ValueListenable<CanvasSelectionCommands> get channel => _channel;
  late final ValueNotifier<CanvasSelectionCommands> _channel = ValueNotifier(
    canvas,
  );

  /// The one whose selection a deselect lets go of and an inverse turns
  /// about: the last pressed that has one — what is seen selected goes,
  /// whatever was pressed since.
  CanvasSelectionCommands get selected =>
      _hands.lastWhere((hand) => hand.hasRegion, orElse: () => now);

  /// [hand] is up: in hand from its first press on.
  void join(CanvasSelectionCommands hand) {
    _hands.insert(0, hand);
    hand
      ..whenPressed = (() => _takeUp(hand))
      ..addListener(notifyListeners);
  }

  /// [hand] is gone, and the one before it in hand again.
  void leave(CanvasSelectionCommands hand) {
    hand
      ..whenPressed = null
      ..removeListener(notifyListeners);
    _hands.remove(hand);
    _told.ask();
  }

  void _takeUp(CanvasSelectionCommands hand) {
    if (identical(now, hand)) {
      return;
    }
    now.confirmPendingMove();
    _hands
      ..remove(hand)
      ..add(hand);
    _told.ask();
  }

  bool _disposed = false;

  /// Told once the turn is over: a sheet goes in the middle of a build.
  late final OnceAMicrotask _told = OnceAMicrotask(() {
    if (!_disposed) {
      _channel.value = now;
      notifyListeners();
    }
  });

  /// Whether anything is open that a landing ends
  /// ([CanvasSelectionCommands.isOpen]).
  bool get isOpen => _hands.any((hand) => hand.isOpen);

  /// Lands what is open, at once
  /// ([CanvasSelectionCommands.confirmPendingMove]).
  void confirmPendingMove() {
    for (final hand in [..._hands]) {
      hand.confirmPendingMove();
    }
  }

  /// Lands what is open and then [then]
  /// ([CanvasSelectionCommands.landPendingMoveThen]).
  void landPendingMoveThen(VoidCallback then) => _hands
      .firstWhere((hand) => hand.isOpen, orElse: () => now)
      .landPendingMoveThen(then);

  @override
  void dispose() {
    _disposed = true;
    for (final hand in _hands) {
      hand
        ..whenPressed = null
        ..removeListener(notifyListeners);
    }
    _channel.dispose();
    super.dispose();
  }
}
