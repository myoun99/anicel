// A MOVIE RASTERIZES INTO CELS (미디어 배치 라운드 6, the video spec the user
// approved on 2026-09-11): every position of the block becomes a cel — one
// per movie frame the sound's clock shows there, consecutive duplicates
// folded into held exposure — counted from the file's IN point and standing
// where the block stood. The reference is let go of, the pool entry stays
// (「구워도 풀에 남음」), and one undo puts the held cel and its file back.
import 'dart:collection';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/movie_cel.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/fake_video_backend.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/stand_in_movie.dart';
import '../../helpers/temp_dir.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late String moviePath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-movie-bakes');
    moviePath = '${tempDir.path}${Platform.pathSeparator}take3.mov';
    await File(moviePath).writeAsBytes(standInMovieBytes);
  });

  tearDown(() async {
    debugVideoDecodeBackend = null;
    deleteTempQuietly(tempDir);
  });

  Layer rowOf(EditorSessionManager s, Layer layer) =>
      s.requireActiveCut.layers.firstWhere(
        (candidate) => candidate.id == layer.id,
      );

  /// A session holding [frameCount] frames of an [fps] take as a reference,
  /// kept from [inFrame]. The playback warmer is held — what the decoder is
  /// asked for afterwards is the rasterize's own asking.
  Future<(EditorSessionManager, Layer)> placed({
    int frameCount = 24,
    int fps = 24,
    int inFrame = 0,
  }) async {
    debugVideoDecodeBackend = FakeVideoBackend(
      frameCount: frameCount,
      fpsNumerator: fps,
    );
    final s = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: soundConformStore(),
    );
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    await s.importDoors.importVideoFile(
      path: moviePath,
      settings: ImportFileSettings(
        mode: ImportFileMode.reference,
        movieParts: MovieParts.picture,
        inFrame: inFrame,
      ),
    );
    return (s, s.requireActiveCut.layers.firstWhere(isMovieReference));
  }

  test('a 12 fps take becomes ONE cel per movie frame, each held for two — '
      'and the pool entry stays', () async {
    final (s, layer) = await placed(frameCount: 12, fps: 12);

    expect(
      await s.importDoors.rasterizeReferenceFrames(
        cutId: s.requireActiveCut.id,
        layerId: layer.id,
      ),
      isTrue,
    );

    final after = rowOf(s, layer);
    expect(after.mediaReference, isNull, reason: 'the file is let go of');
    expect(after.frames, hasLength(12));
    expect(after.timeline.keys, [for (var i = 0; i < 12; i += 1) i * 2]);
    expect([
      for (final exposure in after.timeline.values) exposure.length,
    ], [for (var i = 0; i < 12; i += 1) 2]);
    expect(
      s.renderCaches.brushSurfaceOf(
        after,
        PictureId.first(after.frames.first.id),
      ),
      isNotNull,
      reason: 'the pixels are the row\'s own now',
    );
    expect(s.mediaPool.mediaAssets, hasLength(1), reason: '구워도 풀에 남음');
  });

  for (final fromTheLinkedCut in [false, true]) {
    test('🎯of a cut made 겸용 of, whose row shows nothing yet: rasterized '
        'from ${fromTheLinkedCut ? 'that one' : 'the first'}, the movie is '
        'its cels in both', () async {
      final (s, layer) = await placed(frameCount: 12, fps: 12);
      final first = s.requireActiveCut.id;
      s.cutVerbs.createLinkedCutFromActiveCut();
      final second = s.requireActiveCut.id;
      Layer there() {
        final project = s.repository.requireProject();
        return requireLayer(
          project,
          cutId: second,
          layerId: project.linkRegistry.counterpartIn(
            cutId: first,
            layerId: layer.id,
            targetCutId: second,
          )!,
        );
      }

      Layer here() => requireLayer(
        s.repository.requireProject(),
        cutId: first,
        layerId: layer.id,
      );

      expect(there().timeline, isEmpty, reason: '⛔premise');
      expect(there().mediaReference, isNotNull, reason: '⛔premise');

      expect(
        await s.importDoors.rasterizeReferenceFrames(
          cutId: fromTheLinkedCut ? second : first,
          layerId: fromTheLinkedCut ? there().id : layer.id,
        ),
        isTrue,
      );

      expect(here().timeline, hasLength(12));
      expect(there().timeline, isEmpty);
      for (final row in [here(), there()]) {
        expect(row.mediaReference, isNull);
        expect(row.frames, hasLength(12));
      }
      final cut = s.repository.requireProject().tracks.first.cuts.first;
      for (final cel in here().frames) {
        expect(
          s.renderCaches.celSurfaceIn(cut, here().id, PictureId.first(cel.id)),
          isNotNull,
        );
      }
      s.undo();
      for (final row in [here(), there()]) {
        expect(row.mediaReference, isNotNull);
        expect(row.frames, hasLength(1));
      }
    });
  }

  for (final (how, :linked, :parted, :cels) in [
    ('the same cel again', linked: true, parted: false, cels: 12),
    ('a cel of its own', linked: false, parted: false, cels: 24),
    ('the same cel, unlinked since', linked: true, parted: true, cels: 24),
  ]) {
    test('🎯shown in a second block — $how: each block is the movie\'s cels, '
        'the movie from its start', () async {
      final (s, layer) = await placed(frameCount: 12, fps: 12);
      s
        ..selectLayer(layer.id)
        ..frameVerbs.duplicateActiveBlock(linked: linked);
      if (parted) {
        s.cells.unlinkCells();
      }
      expect(
        [
          for (final block in drawingBlocks(rowOf(s, layer).timeline))
            (block.startIndex, block.length),
        ],
        [(0, 24), (24, 24)],
        reason: '⛔premise',
      );
      final reader = FakeVideoBackend(frameCount: 12, fpsNumerator: 12);
      debugVideoDecodeBackend = reader;

      expect(
        await s.importDoors.rasterizeReferenceFrames(
          cutId: s.requireActiveCut.id,
          layerId: layer.id,
        ),
        isTrue,
      );

      final after = rowOf(s, layer);
      expect(after.mediaReference, isNull);
      expect(after.frames, hasLength(cels));
      expect(after.timeline.keys, [for (var i = 0; i < 24; i += 1) i * 2]);
      expect({for (final block in after.timeline.values) block.length}, {2});
      expect(
        reader.asked,
        [
          for (var again = 0; again < cels; again += 12)
            for (var frame = 0; frame < 12; frame += 1) frame,
        ],
        reason: 'the movie from its start, a picture of one cel read once',
      );
      for (final cel in after.frames) {
        expect(
          s.renderCaches.brushSurfaceOf(after, PictureId.first(cel.id)),
          isNotNull,
        );
      }
      if (cels == 12) {
        for (var at = 0; at < 24; at += 2) {
          expect(
            after.timeline[24 + at]!.frameId,
            after.timeline[at]!.frameId,
          );
        }
      }
      s.undo();
      expect(rowOf(s, layer).mediaReference, isNotNull);
    });
  }

  for (final syncFirst in [true, false]) {
    test('🚨of a cut in two timelines and linked with another, '
        '${syncFirst ? 'sync first' : '겸용 first'}: every use shows the '
        'movie\'s cels, and the held one is in no bank', () async {
      final (s, layer) = await placed(frameCount: 12, fps: 12);
      final first = s.requireActiveCut.id;
      final held = layer.timeline[0]!;
      void links() {
        s
          ..selectCut(first)
          ..cutVerbs.createLinkedCutFromActiveCut();
        final there = s.repository.requireProject().linkRegistry.counterpartIn(
          cutId: first,
          layerId: layer.id,
          targetCutId: s.requireActiveCut.id,
        )!;
        s.repository.replaceLayer(
          layer: s.layerById(there)!.copyWith(timeline: {0: held}),
        );
      }

      void syncs() {
        s
          ..selectCut(first)
          ..selectTrackRow(s.activeTrack.id);
        StoryboardToolbarPanelContext(s).copyFrame();
        s.timelineVerbs.addTimeline();
        StoryboardToolbarPanelContext(s).pasteLinkedFrame();
        s.timelineVerbs.openTimeline(
          s.repository.requireProject().timelines.first.id,
        );
      }

      for (final make in syncFirst ? [syncs, links] : [links, syncs]) {
        make();
      }
      s
        ..clearFrameRangeSelection()
        ..selectCut(first);
      List<Layer> uses() {
        final project = s.repository.requireProject();
        return [
          for (final use in project.linkRegistry
              .groupOf(cutId: first, layerId: layer.id)!
              .members)
            requireLayer(project, cutId: use.cutId, layerId: use.layerId),
        ];
      }

      expect(
        [for (final use in uses()) use.timeline[0]?.frameId],
        [held.frameId, held.frameId, held.frameId],
        reason: '⛔premise',
      );

      expect(
        await s.importDoors.rasterizeReferenceFrames(
          cutId: first,
          layerId: layer.id,
        ),
        isTrue,
      );

      for (final use in uses()) {
        final bank = {for (final cel in use.frames) cel.id};
        expect(bank, hasLength(12));
        expect(bank, isNot(contains(held.frameId)));
        expect({for (final block in use.timeline.values) ?block.frameId}, bank);
      }
    });
  }

  test('the cels stand where the block stood, counted from the file\'s IN '
      'point', () async {
    final (s, placedRow) = await placed(inFrame: 4);
    // The block moved to 5 before the bake: 20 frames of it, 4 into the
    // file.
    s.repository.replaceLayer(
      layer: placedRow.copyWith(
        timeline: SplayTreeMap<int, TimelineExposure>()
          ..[5] = placedRow.timeline[0]!,
      ),
    );
    final reader = FakeVideoBackend(frameCount: 24);
    debugVideoDecodeBackend = reader;

    expect(
      await s.importDoors.rasterizeReferenceFrames(
        cutId: s.requireActiveCut.id,
        layerId: placedRow.id,
      ),
      isTrue,
    );

    final after = rowOf(s, placedRow);
    expect(after.timeline.keys, [for (var i = 5; i < 25; i += 1) i]);
    expect(after.frames, hasLength(20));
    expect(
      reader.asked,
      [for (var frame = 4; frame < 24; frame += 1) frame],
      reason: 'frames 4 through 23 of the file, in order',
    );
  });

  test('one undo puts the held cel and its file back', () async {
    final (s, layer) = await placed(frameCount: 12, fps: 12);
    await s.importDoors.rasterizeReferenceFrames(
      cutId: s.requireActiveCut.id,
      layerId: layer.id,
    );

    s.historyManager.undo();

    final back = rowOf(s, layer);
    expect(back.frames, hasLength(1));
    expect(back.timeline.keys, [0]);
    expect(isMovieReference(back), isTrue);
  });

  test('the keyed rasterize leaves a movie to this verb — its one cel '
      'holds no pixels to keep', () async {
    final (s, layer) = await placed();

    s.editingCanvas.rasterizeLayerReferences([layer.id]);

    expect(rowOf(s, layer), layer);
  });

  test('a row that points at no movie is not this verb\'s', () async {
    final (s, layer) = await placed();
    await s.importDoors.rasterizeReferenceFrames(
      cutId: s.requireActiveCut.id,
      layerId: layer.id,
    );

    expect(
      await s.importDoors.rasterizeReferenceFrames(
        cutId: s.requireActiveCut.id,
        layerId: layer.id,
      ),
      isFalse,
      reason: 'already cels',
    );
  });

  test('a STILL reference its fx stands still is not this verb\'s either — '
      'its one cel IS its pixels (I-120-Q5: only one the fx moves is)',
      () async {
    final (s, layer) = await placed();
    // The movie's own row pointed at a picture instead, no fx on it.
    final png = await writeSolidPng(tempDir, 'bg.png');
    final still = layer.copyWith(
      mediaReference: layer.mediaReference!.copyWith(assetPath: png),
    );
    s.repository.replaceLayer(layer: still);

    expect(
      await s.importDoors.rasterizeReferenceFrames(
        cutId: s.requireActiveCut.id,
        layerId: still.id,
      ),
      isFalse,
      reason: 'nothing here to decode — the plain rasterize command\'s',
    );
  });
}
