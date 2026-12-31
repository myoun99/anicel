import 'dart:async';
import 'dart:collection';

/// Pieces made ready beside each other and landed one after another, in the
/// order they came: a run's files pressed side by side and written in the
/// run's order (`PngSequenceExportService`), a layered file's rows packed
/// side by side and laid bottom-up (`LayeredPsd`).
///
/// Whoever makes the pieces makes the next while those in line are pressed,
/// as far as there is room for it ([roomFor]).
final class LandingLine {
  LandingLine({required this.atOnce, required this.mostHeld});

  /// How many pieces may stand in line at once.
  final int atOnce;

  /// How many bytes the pieces in line may hold between them: past that a
  /// piece waits for the ones before it, however few they are.
  final int mostHeld;

  final Queue<({Future<void> landed, int held})> _line = Queue();
  int _held = 0;
  Future<void> _last = Future.value();

  /// Ends once another piece, of [held] bytes till it lands, may stand beside
  /// those in line. Throws what stopped one of them.
  Future<void> roomFor(int held) async {
    while (_line.isNotEmpty &&
        (_line.length >= atOnce || _held + held > mostHeld)) {
      await _first();
    }
  }

  /// [land], run once every piece before this one is in — and not at all
  /// where one of them failed.
  void add(int held, Future<void> Function() land) {
    _line.add((landed: _next(land), held: held));
    _held += held;
  }

  /// [step], run in its place among the pieces: after those in line and
  /// before the next. It holds nothing, and takes no room.
  void between(void Function() step) => _next(step);

  Future<void> _next(FutureOr<void> Function() land) {
    // Told to whoever asks it ([_first], [allIn]), whenever that is.
    final landed = _last.then((_) => land())..ignore();
    return _last = landed;
  }

  /// Ends once nothing is in line. Throws what stopped the run.
  Future<void> allIn() async {
    while (_line.isNotEmpty) {
      await _first();
    }
    await _last;
  }

  Future<void> _first() async {
    final (:landed, :held) = _line.removeFirst();
    await landed;
    _held -= held;
  }
}
