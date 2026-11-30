import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';

/// An append's refs to verify — every clean cel's, named as the writer
/// asks its entry — are listed a stretch at a time, the screen's turn
/// between: 187,673 refs at 1500 cuts stood the screen still 0.63 s of
/// every unchanged save in one stretch (F-534, 11-30).
void main() {
  const here = 'C:/films/a.anicel';

  BrushFrameKey keyOf(int i) => BrushFrameKey(
    projectId: const ProjectId('project'),
    trackId: const TrackId('track'),
    cutId: CutId('cut-${i ~/ 10}'),
    layerId: const LayerId('layer'),
    frameId: FrameId('frame-$i'),
  );

  AnicelCelFileRef refOf(int i, {String file = here}) => AnicelCelFileRef(
    filePath: file,
    dataOffset: 1000 + i * 64,
    length: 40 + i,
    canvasSize: const CanvasSize(width: 8, height: 8),
    tileSize: 256,
    photoPaths: const [],
    showsSomething: true,
  );

  final refs = {for (var i = 0; i < 30; i += 1) keyOf(i): refOf(i)};

  test('🎯it lets the screen in while it walks, not after', () async {
    var listed = false;
    bool? listedWhenTheScreenTurned;
    Timer.run(() => listedWhenTheScreenTurned = listed);

    final clean = await cleanRefsLeftInPlace(
      refs,
      dirty: const {},
      into: here,
      stretch: Duration.zero,
    );
    listed = true;

    expect(clean, isNotNull);
    expect(
      listedWhenTheScreenTurned,
      isFalse,
      reason: 'the event loop ran before the last ref was listed',
    );
  });

  test('every clean ref, named as the writer asks — a dirty one is left to '
      'the write', () async {
    final dirty = {keyOf(3), keyOf(17)};

    final clean = (await cleanRefsLeftInPlace(
      refs,
      dirty: dirty,
      into: here,
    ))!;

    final kept = [
      for (var i = 0; i < 30; i += 1)
        if (!dirty.contains(keyOf(i))) i,
    ];
    expect(clean.names, [for (final i in kept) anicelCelEntryName(keyOf(i))]);
    expect(clean.dataOffsets, [for (final i in kept) refOf(i).dataOffset]);
    expect(clean.lengths, [for (final i in kept) refOf(i).length]);
  });

  test('a clean cel read from another file: no append is sound', () async {
    final elsewhere = {...refs, keyOf(99): refOf(99, file: 'C:/b.anicel')};

    expect(
      await cleanRefsLeftInPlace(elsewhere, dirty: const {}, into: here),
      isNull,
    );
    expect(
      await cleanRefsLeftInPlace(elsewhere, dirty: {keyOf(99)}, into: here),
      isNotNull,
      reason: 'a dirty cel is written, wherever it read',
    );
  });
}
