import 'dart:io';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show CelUnreadableNow;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cels_parked_cold.dart';

/// Every cel of [s]'s project parked cold as it is, and the park of [row]'s
/// first cel in cut [of] — its open cut where none is named — away a
/// moment, a volume that blinked: its picture would not read until [back],
/// which the test's tear-down calls too. Answers the cel's key.
///
/// ⚠️Every cut's cels, not [of]'s alone: the store takes the parked set
/// whole, as an open does (`parkCold`), and a cut left out of it is left
/// with no picture — ↩️a split read again then took cut 11 out bare, and
/// its pin could not tell (검증/메인PC, 12-18).
///
/// ⚠️What draws ahead on its own — the walk that warms a run's frames —
/// may meet the cel while it is away, and says so to the framework
/// (`reportPictureFailure`: a cel gone is reported still). That one is this
/// fixture's own doing and reddens no test ([_expectsItAway]); whether the
/// walk came by first was the machine's pace (저장/서피스 12-20: red once
/// under load, green on the same input).
({BrushFrameKey key, void Function() back}) aCelAwayAMoment(
  EditorSessionManager s,
  LayerId row, {
  CutId? of,
}) {
  final store = s.renderCaches.brushFrameStore;
  final cut = of == null ? s.requireActiveCut : s.cutById(of)!;
  final parked = <BrushFrameKey, BitmapSurface>{};
  for (final timeline in s.repository.requireProject().timelines) {
    for (final track in timeline.tracks) {
      for (final each in track.cuts) {
        for (final layer in each.layers) {
          for (final frame in layer.frames) {
            final key = s.brushFrameKeyForCut(
              each,
              layer.id,
              PictureId.first(frame.id),
            );
            if (store.bakedSurfaceOrNull(key) case final surface?) {
              parked[key] = surface;
            }
          }
        }
      }
    }
  }
  final key = s.brushFrameKeyForCut(
    cut,
    row,
    PictureId.first(
      cut.layers.firstWhere((layer) => layer.id == row).frames.first.id,
    ),
  );
  expect(parked, contains(key), reason: '⛔premise: the row holds a cel');
  parkCold(store, parked);
  final path = store.bakedSnapshotForSave().cold[key]!.filePath;
  final gone = File(path).renameSync('$path.away');
  void back() {
    if (gone.existsSync()) {
      gone.renameSync(path);
    }
  }

  addTearDown(back);
  _expectsItAway(key);
  return (key: key, back: back);
}

/// Hears the framework's errors till the test ends, and lets go of the one
/// that says [cel] would not read: every other goes on to whoever heard
/// them.
///
/// Not given back by the cel's own `back`: a picture that met it away may
/// say so after.
void _expectsItAway(BrushFrameKey cel) {
  final heard = FlutterError.onError;
  void hears(FlutterErrorDetails details) {
    if (details.exception case CelUnreadableNow(cel: final gone)
        when gone == cel) {
      return;
    }
    heard?.call(details);
  }

  FlutterError.onError = hears;
  // ⚠️A widget test's binding has put its own back by then.
  addTearDown(() {
    if (identical(FlutterError.onError, hears)) {
      FlutterError.onError = heard;
    }
  });
}
