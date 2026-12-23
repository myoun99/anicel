import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cels_kept_in_a_file.dart';
import 'shells_with_no_bytes.dart';

/// [ink] as a picture whose bytes no file keeps any more: the tiles of a
/// cel of a project closed since, the engine's slots of them let go — what
/// a cel pasted of it stood on (검증/서피스 12-23, card
/// a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
/// closes). No read of it reads: each says so (`CelUnreadableNow`).
///
/// ⛔Not through the copying door (`BrushFrameStore.surfaceForACopy`): what
/// that takes keeps its bytes past its project's close.
BitmapSurface aPictureKeptNowhere(BitmapSurface ink) {
  const cel = BrushFrameKey(
    projectId: ProjectId('closed'),
    trackId: TrackId('closed'),
    cutId: CutId('closed'),
    layerId: LayerId('closed'),
    frameId: FrameId('closed'),
  );
  final engine = ShellsWithNoBytes();
  final closed = BrushFrameStore(shells: engine);
  keepInAFile(closed, {cel: ink});
  expect(closed.bakedSurfaceOrNull(cel), isNotNull, reason: '⛔premise');
  closed.letGoOfBytesTheEngineHolds();
  final picture = closed.hotBakedSurfaceOrNull(cel)!;
  expect(picture.keptTileBytes, 0, reason: '⛔premise: a shell');
  closed.dispose();
  engine
    ..slots = false
    ..whole = false;
  return picture;
}
