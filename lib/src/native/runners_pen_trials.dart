import 'package:flutter/services.dart';

import '../models/pen_trials.dart';

/// What is tried of the pen that is the app's RUNNER's to ask of its
/// platform, told to it as each turns.
///
/// One channel for them all, each told by its own name with whether it is on:
/// the runner that has it asks its platform (`MainActivity.kt`,
/// `PenTrialsWire` in `AppDelegate.swift`), and no other is told
/// ([PenTrial.here]). The names are spelled again there;
/// `a_runner_turns_its_pen_trials_test.dart` reads both.
abstract final class RunnersPenTrials {
  static const channel = MethodChannel('anicel/pen_trials');

  static const trials = [
    PenTrial.hoverAtOnce,
    PenTrial.pencilWithinTheFrame,
    PenTrial.pictureSooner,
  ];

  static final Set<PenTrial> _on = {};

  /// Tells the runner which of [thrown] go now: each as it turns, and not
  /// again.
  static void turn(PenTrials thrown) {
    for (final trial in trials) {
      final on = thrown.goes(trial);
      if (on == _on.contains(trial)) {
        continue;
      }
      on ? _on.add(trial) : _on.remove(trial);
      channel.invokeMethod<void>(trial.name, on).ignore();
    }
  }
}
