import 'dart:io';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cels_parked_cold.dart';

/// Every cel of [s]'s cut [of] — its open cut where none is named — parked
/// cold as it is, and [row]'s first cel's park away a moment — a volume
/// that blinked: its picture would not read until [back], which the test's
/// tear-down calls too. Answers the cel's key.
({BrushFrameKey key, void Function() back}) aCelAwayAMoment(
  EditorSessionManager s,
  LayerId row, {
  CutId? of,
}) {
  final store = s.renderCaches.brushFrameStore;
  final cut = of == null ? s.requireActiveCut : s.cutById(of)!;
  final parked = <BrushFrameKey, BitmapSurface>{};
  for (final layer in cut.layers) {
    for (final frame in layer.frames) {
      final key = s.brushFrameKeyForCut(cut, layer.id, frame.id);
      if (store.bakedSurfaceOrNull(key) case final surface?) {
        parked[key] = surface;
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
