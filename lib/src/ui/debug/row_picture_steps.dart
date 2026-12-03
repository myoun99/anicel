import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/the_newest_kept.dart';
import 'measurement_mode.dart';

/// What a picture's making went to, in microseconds: all of it, the wait
/// for the hand before it (`PlaybackPrerenderScheduler.untilHandUp`),
/// and its movie's picture decoded (`MovieCels.hydrate`) — the rest is the
/// engine's.
typedef RowPictureMade = ({
  int makingMicros,
  int waitedMicros,
  int hydratedMicros,
});

/// What came of a big row's pictures since a row last stood big: how many
/// landed, when the newest did, and how long their making took in all —
/// the rest of that time they waited (one goes at a time, and the next
/// waits for the surface to ask again — `ShownRasters.want`) —, how much
/// of the making was the wait for the hand's quiet, and the first's.
typedef RowPicturesSinceBig = ({
  int landed,
  int lastMicros,
  int makingMicros,
  int waitedMicros,
  RowPictureMade first,
});

/// 🔬HOW LONG A BIG ROW'S PICTURES TAKE TO COME, counted
/// (`StoryboardCutThumbnailStore.celPictureFor`): each cel's picture from
/// its ask to its landing, and what came of them since a row last stood
/// big ([sinceBig]). The frame statistics read these (`FrameStats`, the
/// debug window), and nothing is counted while the window is shut.
///
/// 🗣️F-639 ① (유저 2026-12-03): 「처음 펼칠 때 그림이 늦게 따라옴」 —
/// whether it can be solved asks first what the wait is made of: the
/// pictures' making, or the waits between them.
///
/// 🔬Surface Pro 11, S5_BA cut 352 (검증/서피스 12-03): one picture of
/// each first big row took 1.2–1.3 s, the rest 40–50 ms — and a picture
/// waited for the hand's quiet first (F-533), the press that stood the row
/// big a hand. So each picture tells what of its making was that wait and
/// what its movie's decode ([waited], [hydrated]), and the first since big
/// is told apart. ↩️That wait is the hand alone since (card
/// a-row-picture-waits-for-the-bake-after-pen-up, `PanelPictures.cel`).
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

  /// The wait for the hand's quiet and the decode told of the picture
  /// being made — one is made at a time (`ShownRasters`), each waits and
  /// decodes once, so they are the next to land's, and a picture that
  /// failed leaves none of its own to the next.
  static int _waited = 0;
  static int _hydrated = 0;

  /// The picture being made waited [micros] for the hand.
  static void waited(int micros) {
    if (MeasurementMode.debugWindow.value) {
      _waited = micros;
    }
  }

  /// The picture being made took [micros] to decode its movie's picture.
  static void hydrated(int micros) {
    if (MeasurementMode.debugWindow.value) {
      _hydrated = micros;
    }
  }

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
    final made = (
      makingMicros: now - askedAt,
      waitedMicros: _waited,
      hydratedMicros: _hydrated,
    );
    _waited = 0;
    _hydrated = 0;
    _picturesCounted += 1;
    keepTheNewest(_made, made.makingMicros, picturesKept);
    final bigAt = _bigAt;
    if (bigAt == null || askedAt < bigAt) {
      return;
    }
    final before = _sinceBig;
    _sinceBig = (
      landed: (before?.landed ?? 0) + 1,
      lastMicros: now - bigAt,
      makingMicros: (before?.makingMicros ?? 0) + made.makingMicros,
      waitedMicros: (before?.waitedMicros ?? 0) + made.waitedMicros,
      first: before?.first ?? made,
    );
  }

  /// No picture counted yet: what was counted while the statistics were
  /// last up says nothing of now.
  static void forget() {
    _picturesCounted = 0;
    _made.clear();
    _bigAt = null;
    _sinceBig = null;
    _waited = 0;
    _hydrated = 0;
  }
}
