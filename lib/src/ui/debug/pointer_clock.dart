import 'dart:developer' show Timeline;

import '../../core/the_longest.dart';
import '../../core/the_newest_kept.dart';
import '../../native/screen_texture.dart' show ScreenTexture;

/// 🔬What the pointer packets the platform hands over cost the thread that
/// builds the app's frames: how many came, how many points they held, and
/// how long each took to be dealt with — the hit test and every handler of
/// every point in it, a stroke's step and a view's move among them
/// (`UiScaleViewConfiguration`, where they come in and are timed). None of
/// it is in a frame's build: a packet is dealt with between frames. The
/// frame statistics read these (`FrameStats`, Settings ▸ Debug), and
/// nothing is timed while they are off.
///
/// 🗣️유저 2026-11-21, on a Galaxy Tab out of this machine's reach (card
/// the-galaxy-tab-canvas-went-slow-on-build-1095): 「팬이랑 스트로크나 줌
/// 이런거만 느리네. 혹시 화면 클릭 점을 많이받아서 그거 비효율적인구조있어서
/// 그런다던가」 — and nothing the app showed could say yes or no.
abstract final class PointerClock {
  /// How long the newest packets took to be dealt with, in microseconds,
  /// oldest first, [packetsKept] of them at the most.
  static List<int> get packetMicros => List.unmodifiable(_packetMicros);
  static final List<int> _packetMicros = [];

  /// How many packets [packetMicros] keeps: a second or two of them, at a
  /// pen's rate.
  static const int packetsKept = 240;

  /// The packets dealt with in all, the points they held, and the
  /// microseconds they took.
  static int get packetsCounted => _packetsCounted;
  static int _packetsCounted = 0;

  static int get pointsCounted => _pointsCounted;
  static int _pointsCounted = 0;

  static int get microsCounted => _microsCounted;
  static int _microsCounted = 0;

  /// A packet of [points] points was dealt with in [micros].
  static void handled({required int points, required int micros}) {
    _packetsCounted += 1;
    _pointsCounted += points;
    _microsCounted += micros;
    keepTheNewest(_packetMicros, micros, packetsKept);
  }

  /// 🔬The packets that waited the longest since the longest were last
  /// forgotten (`FrameStats.forgetTheLongest`), the longest first: how long
  /// each stood between the platform stamping its first point and this
  /// thread beginning to deal with it, and when it was stamped, in
  /// microseconds since 1970. Kept of every packet, the debug window shown
  /// or not, as the longest frames are. A wait is this thread held by
  /// whatever ran ahead of the packet — an event before it, a frame, what
  /// ran once a frame was done (its post-frame callbacks), a collection —
  /// and no frame's build or raster says that.
  ///
  /// 🔬브러시/렌더링 2026-12-08 (card F-656, 유저 「언두하고 다음 스트로크가
  /// 멈칫」): a Surface run on a copy of the user's file read a key's frame
  /// at 10–13 ms of build, which holds no stroke back — what runs between
  /// frames was the one place nothing read.
  static final TheLongest<({int atMicros})> longestWaits = TheLongest(
    ScreenTexture.longestKept,
  );

  /// The longest wait [cameIn] believes: past it, a stamp is on another
  /// clock than the frames'.
  static const int believableWaitMicros = 60 * Duration.microsecondsPerSecond;

  /// A packet whose first point the platform stamped at [stampMicros] is
  /// being dealt with now. The engine stamps a pointer on the clock it
  /// stamps its frames on, which [Timeline.now] reads (the resampling of
  /// `GestureBinding` reads the two against each other). A stamp on any
  /// other clock — a test's, which starts at nothing — reads as before it
  /// or past [believableWaitMicros], and tells nothing.
  static void cameIn(int stampMicros) {
    final waited = Timeline.now - stampMicros;
    if (waited < 0 || waited > believableWaitMicros) {
      return;
    }
    longestWaits.tell(
      waited,
      () => (atMicros: DateTime.now().microsecondsSinceEpoch - waited),
    );
  }

  /// No packet timed yet: what was timed while the statistics were last up
  /// says nothing of now.
  static void forget() {
    _packetMicros.clear();
    _packetsCounted = 0;
    _pointsCounted = 0;
    _microsCounted = 0;
  }
}
