import 'package:flutter/foundation.dart';

/// THE STOPWATCH's time (🗣️I-195, 유저 2026-12-05: 「스톱워치 패널? 콘티
/// 작업용? 최대한 심플하면서 프로툴 방식 참고해서」): run and stopped, the
/// time it has run, and the times its laps were pressed at — what its panel
/// shows ([StopwatchPanel]), kept with the window so a panel docked
/// elsewhere, or closed and opened again, shows the same run.
///
/// Read off a monotonic clock, never the wall's: a clock set while it runs
/// moves nothing.
class StopwatchClock extends ChangeNotifier {
  StopwatchClock({Duration Function()? now}) : _now = now ?? _monotonic;

  final Duration Function() _now;

  static final Stopwatch _since = Stopwatch()..start();

  static Duration _monotonic() => _since.elapsed;

  /// The time run before the last start.
  Duration _banked = Duration.zero;

  /// When the run going now started — null while stopped.
  Duration? _startedAt;

  final List<Duration> _laps = [];

  bool get running => _startedAt != null;

  /// The time it has run, the run going now's included.
  Duration get elapsed => switch (_startedAt) {
    final startedAt? => _banked + (_now() - startedAt),
    null => _banked,
  };

  /// The times its laps were pressed at, oldest first — each the time run
  /// when it was.
  List<Duration> get laps => List.unmodifiable(_laps);

  /// A press of its one run button: stopped, it runs on from where it
  /// stood; running, it stops there.
  void startOrStop() {
    final startedAt = _startedAt;
    if (startedAt == null) {
      _startedAt = _now();
    } else {
      _banked += _now() - startedAt;
      _startedAt = null;
    }
    notifyListeners();
  }

  /// A lap where it runs now — none while it is stopped, where nothing has
  /// run since the last.
  void lap() {
    if (!running) {
      return;
    }
    _laps.add(elapsed);
    notifyListeners();
  }

  /// Back to nothing run, stopped, its laps gone.
  void reset() {
    _banked = Duration.zero;
    _startedAt = null;
    _laps.clear();
    notifyListeners();
  }
}
