import 'dart:io';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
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
            final key = s.brushFrameKeyForCut(each, layer.id, frame.id);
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
    cut.layers.firstWhere((layer) => layer.id == row).frames.first.id,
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
  return (key: key, back: back);
}
