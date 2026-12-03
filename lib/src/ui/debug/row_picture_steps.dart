import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/the_newest_kept.dart';
import 'measurement_mode.dart';

/// What came of a big row's pictures since a row last stood big: how many
/// landed, when the newest did, and how long their making took in all —
/// the rest of that time they waited (one goes at a time, and the next
/// waits for the surface to ask again — `ShownRasters.want`).
typedef RowPicturesSinceBig = ({int landed, int lastMicros, int makingMicros});

/// 🔬HOW LONG A BIG ROW'S PICTURES TAKE TO COME, counted
/// (`StoryboardCutThumbnailStore.celPictureFor`): each cel's picture from
/// its ask to its landing, and what came of them since a row last stood
/// big ([sinceBig]). The frame statistics read these (`FrameStats`, the
/// debug window), and nothing is counted while the window is shut.
///
/// 🗣️F-639 ① (유저 2026-12-03): 「처음 펼칠 때 그림이 늦게 따라옴」 —
/// whether it can be solved asks first what the wait is made of: the
/// pictures' making, or the waits between them.
abstract final class RowPictureSteps {
  /// How many pictures' times [madeMicros] keeps.
  static const int picturesKept = 120;

  static final Stopwatch _clock = Stopwatch()..start();

  /// The clock the pictures are timed by, in microseconds — a test's own
  /// where it says one.
  @visibleForTesting
  static int Function()? debugMicros;

  /// Now, on that clock.
  static int get nowMicros => debugMicros?.call() ?? _clock.elapsedMicroseconds;

  /// The pictures counted in all.
  static int get picturesCounted => _picturesCounted;
  static int _picturesCounted = 0;

  /// How long each of the newest pictures took, from the ask to its
  /// landing, in microseconds, oldest first.
  static List<int> get madeMicros => List.unmodifiable(_made);
  static final List<int> _made = [];

  /// When a row last stood big, on [nowMicros]'s clock — null till one did
  /// while the window was up.
  static int? _bigAt;

  /// What came of the pictures since a row last stood big — null till one
  /// did, or none landed since.
  static RowPicturesSinceBig? get sinceBig => _sinceBig;
  static RowPicturesSinceBig? _sinceBig;

  /// A row stood big now.
  static void stoodBig() {
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    _bigAt = nowMicros;
    _sinceBig = null;
  }

  /// A picture landed now, asked for at [askedAt] ([nowMicros]).
  static void landed(int askedAt) {
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    final now = nowMicros;
    final made = now - askedAt;
    _picturesCounted += 1;
    keepTheNewest(_made, made, picturesKept);
    final bigAt = _bigAt;
    if (bigAt == null || askedAt < bigAt) {
      return;
    }
    final before = _sinceBig;
    _sinceBig = (
      landed: (before?.landed ?? 0) + 1,
      lastMicros: now - bigAt,
      makingMicros: (before?.makingMicros ?? 0) + made,
    );
  }

  /// No picture counted yet: what was counted while the statistics were
  /// last up says nothing of now.
  static void forget() {
    _picturesCounted = 0;
    _made.clear();
    _bigAt = null;
    _sinceBig = null;
  }
}
