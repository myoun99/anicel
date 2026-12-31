import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../native/windows_input_waits.dart';

/// The screen's turn between two stretches of work on the UI isolate:
/// whatever it has waiting — a frame to draw, a wait window's spinner its
/// next step, a press on Cancel — before the work takes the next stretch.
///
/// ⚠️A work whose stretches await nothing lets nothing else in: the
/// isolate goes from one to the next in the same turn, and the screen
/// stands still for the length of them all (F-304 · F-615).
///
/// ONE turn for every walk that takes the UI isolate a piece at a time —
/// a save's cels in RAM, an export's frames, a pixel verb's cels, the
/// floats of a box's round (`BoxResamples`).
///
/// Inside a [WalkToLetGo], the walk's to withdraw.
Future<void> theScreensTurn() {
  final walk = WalkToLetGo._current;
  if (walk == null) {
    return aScreensTurnToWithdraw().turn;
  }
  return walk._turn();
}

/// Takes [steps] one after another, a [stretch] of them at a time, the
/// screen taking its turn between two ([theScreensTurn]) — for a walk of
/// many short steps that wait for nothing.
Future<void> aStretchAtATime(
  Iterable<void> steps, {
  Duration stretch = const Duration(milliseconds: 8),
}) async {
  final clock = Stopwatch()..start();
  for (final _ in steps) {
    if (clock.elapsed >= stretch) {
      await theScreensTurn();
      clock.reset();
    }
  }
}

/// A walk that is let go of as it goes: every screen's turn it takes
/// ([theScreensTurn]) is withdrawn once it is ([letGo]), and so is every
/// one it takes after — it takes no next stretch, and leaves nothing
/// waiting. A step on one block taken where it stands lets go of what it
/// was working out ahead (`StepUnderWay`): the step worked out itself what
/// it lacked.
final class WalkToLetGo {
  static final Object _key = Object();

  static WalkToLetGo? get _current => Zone.current[_key] as WalkToLetGo?;

  final Set<void Function()> _withdraws = {};
  bool _letGo = false;

  /// Runs [walk] as this one: the turns it takes, however deep, are this
  /// one's to withdraw.
  R run<R>(R Function() walk) => runZoned(walk, zoneValues: {_key: this});

  /// Lets go of the walk: the turn it waits on, and every one after.
  void letGo() {
    _letGo = true;
    for (final withdraw in _withdraws) {
      withdraw();
    }
    _withdraws.clear();
  }

  Future<void> _turn() {
    if (_letGo) {
      return Completer<void>().future;
    }
    final (:turn, :withdraw) = aScreensTurnToWithdraw();
    _withdraws.add(withdraw);
    return turn.whenComplete(() => _withdraws.remove(withdraw));
  }
}

/// [theScreensTurn] that [withdraw] takes back — for a walk no one awaits,
/// which leaves nothing behind when it is let go of: the walk waiting on a
/// withdrawn turn never takes its next stretch.
///
/// 🚨On Windows a turn of no length lets no press in. The engine wakes
/// itself for it with a message it posts to its own window, and Windows
/// hands a thread what is posted to it before any input: a walk whose every
/// turn posts the next keeps the queue full, the frames go on, and the press
/// waits for the walk to end (card cancel-goes-unheard-while-an-export-
/// repeats-one-picture: four exports of 1000 frames alike, not one
/// cancelled, the button under the mouse never lit). So where input waits
/// the turn has a length, and the queue is the input's for it.
({Future<void> turn, void Function() withdraw}) aScreensTurnToWithdraw() {
  final turn = Completer<void>();
  final timer = Timer(
    inputWaits() ? _forTheInput : Duration.zero,
    turn.complete,
  );
  return (turn: turn.future, withdraw: timer.cancel);
}

/// Whether something the hand did waits to be heard: known on Windows alone,
/// where what the app posts to itself goes ahead of it
/// ([aScreensTurnToWithdraw]).
bool inputWaits() => (debugInputWaits ?? windowsInputWaits)();

/// [inputWaits], of a key or a button alone: a mouse on the move or a pen in
/// range says something every millisecond, and what waited for that to end
/// would wait for the hand to lie still.
bool aKeyOrButtonWaits() =>
    (debugKeyOrButtonWaits ?? debugInputWaits ?? windowsKeyOrButtonWaits)();

/// The shortest length a turn can have (a Dart timer counts in these).
const Duration _forTheInput = Duration(milliseconds: 1);

/// What a test says of the input that waits, in place of the machine's own.
@visibleForTesting
bool Function()? debugInputWaits;

/// What a test says of the keys and the buttons that wait, where the moves
/// that do are not to count ([debugInputWaits] answers for both unless it is
/// set).
@visibleForTesting
bool Function()? debugKeyOrButtonWaits;
