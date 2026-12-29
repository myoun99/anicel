import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cels_kept_in_a_file.dart';
import 'shells_with_no_bytes.dart';

/// [ink] as a picture whose bytes no file keeps any more: the tiles of a
/// cel of a project closed since, the engine's slots of them let go — what
/// a cel pasted of it stood on (검증/서피스 12-23, card
/// a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
/// closes). No read of it reads: each says so (`CelUnreadableNow`).
///
/// ⛔Not through the copying door (`BrushFrameStore.pictureForACopy`): what
/// that takes keeps its bytes past its project's close.
BitmapSurface aPictureKeptNowhere(BitmapSurface ink) {
  const cel = BrushFrameKey(
    projectId: ProjectId('closed'),
    trackId: TrackId('closed'),
    cutId: CutId('closed'),
    layerId: LayerId('closed'),
    pictureId: PictureId.first(FrameId('closed')),
  );
  final engine = ShellsWithNoBytes();
  final closed = BrushFrameStore(shells: engine);
  keepInAFile(closed, {cel: ink});
  expect(closed.bakedSurfaceOrNull(cel), isNotNull, reason: '⛔premise');
  closed.letGoOfBytesTheEngineHolds();
  final picture = closed.hotBakedSurfaceOrNull(cel)!;
  expect(
    picture.tiles.values.any((tile) => tile.hasItsBytesHere),
    isFalse,
    reason: '⛔premise: a shell — and no tile of one colour, which is its '
        'own picture with no bytes kept (aCelOfManyColours)',
  );
  closed.dispose();
  engine
    ..slots = false
    ..whole = false;
  return picture;
}

/// What the read of such a picture throws.
final Matcher throwsKeptNowhere = throwsA(
  isA<CelUnreadableNow>().having((miss) => miss.why, 'why', CelReadMiss.gone),
);

/// [body] run with what the app reports collected: a picture that would not
/// read is the pictures' to report ([CelUnreadableNow]) — anything else
/// reported fails, and so does one that came out of a paint: the framework
/// caught that, and the box it was painting stayed unpainted.
Future<void> nothingElseThrows(Future<void> Function() body) async {
  final told = <FlutterErrorDetails>[];
  final reported = FlutterError.onError;
  FlutterError.onError = told.add;
  try {
    await body();
  } finally {
    FlutterError.onError = reported;
  }
  expect([
    for (final FlutterErrorDetails(:exception, :library) in told)
      if (exception is! CelUnreadableNow || library == 'rendering library')
        '$library: $exception',
  ], isEmpty, reason: 'nothing else is reported');
}
