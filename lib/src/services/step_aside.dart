import 'package:flutter/foundation.dart' show visibleForTesting;

import 'flutter_test_run.dart';

/// A STEP ASIDE between two pieces of work done over turns: a turn of the
/// event loop — a zero timer — so that a frame, a key or a pen goes between
/// them; or, where [stepsAsideToTheEventLoop] is false, a microtask.
///
/// 🚨Written once, when the third appeared (3의 규칙, 2026-12-18). A stroke
/// laid with no pen (`strokeLandedOverTurns`) stepped aside by hand. The
/// ready bar's learning of a cut's structure (`PlaybackCacheBudget`) was
/// about to be the second copy. Playback's warmer steps aside too, but on
/// timers it keeps so that it can cancel them as it goes
/// (`PlaybackPrerenderScheduler._wait`) — another answer, so its step stays
/// its own.
Future<void> stepAside() => stepsAsideToTheEventLoop
    ? Future<void>.delayed(Duration.zero)
    : Future<void>.microtask(() {});

/// Whether [stepAside] takes a turn of the event loop.
///
/// ⛔False by itself under a test, as playback's warmer is
/// (`PlaybackPrerenderScheduler.yieldsToTheEventLoop` —
/// a_warmer_handed_the_real_clock_ends_with_the_test_test has why). A
/// brush's swatch bakes as a panel mounts, and the zero timer it took on a
/// widget test's fake clock stood pending once the tree was gone (seven
/// panel tests, 2026-12-17). A test of the turns sets it.
@visibleForTesting
bool stepsAsideToTheEventLoop = !underFlutterTest;
