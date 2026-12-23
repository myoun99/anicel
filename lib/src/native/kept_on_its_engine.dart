import 'package:gpu_engine/gpu_engine.dart';

/// One thing its owner makes on the engine that asks for it, kept for every
/// ask of that engine's from then on — and, another engine asking, let go
/// of and made again on that one.
///
/// 🚨Written once. It was written by hand three times — what a view's
/// frames are drawn from (`ScreenTexture.sheetsOn`), the chains a frame's
/// pictures hold (`EngineChainHolds.heldOf`) and, the third, the screen
/// beneath the app's window (`BeneathTheWindow`, 2026-12-23).
///
/// ⛔NOT `KeptOnTheAppsEngine`: that keeps what is made on the engine the
/// APP has now, and leaves with an engine let go what was made there — what
/// else was made on it may read through it still. What is kept here is its
/// owner's alone, on whichever engine the owner draws by, and is freed
/// before the next is made: a window has room beneath it for one screen.
final class KeptOnItsEngine<E extends GpuEngine?, T> {
  KeptOnItsEngine(this._make, this._letGo);

  final T Function(E engine) _make;
  final void Function(T made) _letGo;

  ({E on, T made})? _kept;

  /// Whether one is kept — a [T] that says there is none among them.
  bool get isMade => _kept != null;

  /// The one kept; null where none is.
  T? get orNull => _kept?.made;

  /// The one of [engine]'s.
  T of(E engine) {
    if (_kept case (:final on, :final made) when identical(on, engine)) {
      return made;
    }
    free();
    final made = _make(engine);
    _kept = (on: engine, made: made);
    return made;
  }

  /// Lets go of the one kept; the next ask makes another.
  void free() {
    if (_kept case (on: _, :final made)) {
      _letGo(made);
    }
    _kept = null;
  }
}
