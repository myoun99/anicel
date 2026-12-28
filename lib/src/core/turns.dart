import 'dart:async';
import 'dart:collection';

/// Work that runs at most [atOnce] at a time: the rest wait their turn, in
/// the order they asked.
///
/// ⚠️A turn that ends passes STRAIGHT to the next in line, never put down
/// and picked up again — one that asks in between would take it first.
final class Turns {
  Turns(this.atOnce) : assert(atOnce > 0);

  final int atOnce;

  int _running = 0;
  final Queue<Completer<void>> _waiting = Queue();

  /// How many hold a turn right now.
  int get running => _running;

  /// [work] in its turn — what it answers, or what it throws. Begun before
  /// this returns where a turn is free.
  Future<T> run<T>(Future<T> Function() work) async {
    if (_inLine() case final turn?) {
      await turn;
    }
    try {
      return await work();
    } finally {
      _passOn();
    }
  }

  /// [meanwhile], with the turn of a work that waits for it handed to the
  /// next in line: taken again, in line, before this answers — or throws.
  ///
  /// ⚠️Asked by a work that holds a turn, one at a time.
  Future<T> lend<T>(Future<T> Function() meanwhile) async {
    _passOn();
    try {
      return await meanwhile();
    } finally {
      if (_inLine() case final turn?) {
        await turn;
      }
    }
  }

  /// A turn taken — or, where none is free, when it comes.
  Future<void>? _inLine() {
    if (_running < atOnce) {
      _running += 1;
      return null;
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    return turn.future;
  }

  void _passOn() {
    if (_waiting.isEmpty) {
      _running -= 1;
    } else {
      _waiting.removeFirst().complete();
    }
  }
}
