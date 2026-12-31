// A MOVIE LANDS (미디어 배치 라운드 6): as cels when it bakes — one per movie
// frame on the SOUND's clock, a frame the clock shows twice held — or as ONE
// reference cel over its span when it does not; on a picture row's frames it
// always bakes; and its sound lands on the SE rows with it, same start, same
// span, one undo for the pair — or alone, through a sound's own door, when
// the 「소리」 answer is the sound alone (what an SE row's cell takes).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/import/import_layer_spot.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';

import '../../helpers/fake_video_backend.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/stand_in_movie.dart';
import '../../helpers/temp_dir.dart';

void main() {
  late Directory tempDir;
  late String moviePath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-movie-lands');
    moviePath = '${tempDir.path}${Platform.pathSeparator}take3.mov';
    await File(moviePath).writeAsBytes(standInMovieBytes);
  });

  tearDown(() async {
    debugVideoDecodeBackend = null;
    deleteTempQuietly(tempDir);
  });

  /// A session whose conform answers every file as a second of sound — the
  /// movie's soundtrack, without the isolate a widget test cannot run.
  EditorSessionManager session({List<double> reads = const []}) {
    final s = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: soundConformStore(reads: reads),
    );
    addTearDown(s.dispose);
    return s;
  }

  // The row a placement makes is named without the file's extension
  // (pool-name-without-extension).
  Layer movieRow(EditorSessionManager s) => s.requireActiveCut.layers
      .firstWhere((layer) => layer.name == 'take3');

  Future<bool> place(
    WidgetTester tester,
    EditorSessionManager s, {
    bool rasterize = false,
    MovieParts parts = MovieParts.picture,
    int inFrame = 0,
    int? outFrame,
    ImportLayerSpot? spot,
    void Function(double fraction)? onReading,
  }) async => (await tester.runAsync(
    () => s.importDoors.importVideoFile(
      path: moviePath,
      settings: ImportFileSettings(
        mode: ImportFileMode.reference,
        bake: rasterize,
        movieParts: parts,
        inFrame: inFrame,
        outFrame: outFrame,
      ),
      spot: spot,
      onReading: onReading,
    ),
  ))!;

  testWidgets('baked: a cel per movie frame on the sound\'s clock — a 12 fps '
      'take in a 24 fps project holds each frame for two', (tester) async {
    final fake = FakeVideoBackend(frameCount: 12, fpsNumerator: 12);
    debugVideoDecodeBackend = fake;
    final s = session();

    expect(await place(tester, s, rasterize: true), isTrue);

    final layer = movieRow(s);
    expect(layer.mediaReference, isNull, reason: 'baked means drawn cels');
    expect(layer.frames, hasLength(12));
    expect([for (final exposure in layer.timeline.values) exposure.length], [
      for (var i = 0; i < 12; i += 1) 2,
    ]);
    expect(s.layerStack.celHasContentForLayer(layer, 0), isTrue);
    expect(fake.asked, [
      for (var i = 0; i < 12; i += 1) i,
    ], reason: 'each movie frame read once, in order');
    expect(
      s.mediaPool.mediaAssets,
      isEmpty,
      reason: 'baked, its file stays out of the pool (F-282-Q6, 유저 '
          '2026-10-09: 「구우면 풀에 안 남긴다」)',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('baked WITH its sound, the sound still reads the file — so the '
      'pool keeps the movie\'s one entry (F-282-Q6)', (tester) async {
    debugVideoDecodeBackend = FakeVideoBackend(
      frameCount: 12,
      fpsNumerator: 12,
    );
    final s = session();

    expect(
      await place(
        tester,
        s,
        rasterize: true,
        parts: MovieParts.pictureAndSound,
      ),
      isTrue,
    );

    expect(movieRow(s).mediaReference, isNull, reason: 'CONTROL: baked');
    expect(
      [for (final layer in s.activeTrack.seLayers) ...layer.audioClips],
      isNotEmpty,
      reason: 'CONTROL: its sound came with it',
    );
    expect(
      s.mediaPool.mediaAssets.single.kind,
      MediaAssetKind.video,
      reason: 'what the SE row plays is the file — so its entry stays',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('kept as a reference: ONE cel over its span, pointing at the '
      'file from the IN point — with no pixels of its own', (
    tester,
  ) async {
    final fake = FakeVideoBackend(frameCount: 24);
    debugVideoDecodeBackend = fake;
    final s = session();

    expect(await place(tester, s, inFrame: 4, outFrame: 9), isTrue);

    final layer = movieRow(s);
    expect(layer.kind, LayerKind.animation);
    expect(layer.frames, hasLength(1));
    expect(layer.timeline.keys, [0]);
    expect(layer.timeline[0]!.length, 6, reason: 'IN 4 through OUT 9');
    expect(layer.mediaReference?.assetPath, normalizedMediaPath(moviePath));
    expect(layer.mediaReference?.frameOffset, 4);
    final asset = s.mediaPool.mediaAssets.single;
    expect((asset.kind, asset.frameCount), (MediaAssetKind.video, 24));
    expect(
      s.renderCaches.brushSurfaceOf(
        layer,
        PictureId.first(layer.frames.single.id),
      ),
      isNull,
      reason:
          'a reference keeps no pixels — its pictures are decoded where '
          'they are shown',
    );
    expect(
      fake.asked.every((frame) => frame >= 4 && frame <= 9),
      isTrue,
      reason: 'whatever is shown or warmed lies inside IN 4 … OUT 9',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('let go on a picture row\'s frames it always bakes, from the '
      'cell it was let go on — the row stays a drawing row', (tester) async {
    final fake = FakeVideoBackend(frameCount: 3);
    debugVideoDecodeBackend = fake;
    final s = session();
    final row = s.requireActiveCut.layers.firstWhere(
      (layer) => s.acceptsPlacedFrames(layer.id),
    );

    expect(
      await place(
        tester,
        s,
        spot: RowFramesSpot(layerId: row.id, frameIndex: 2),
      ),
      isTrue,
    );

    final after = s.requireActiveCut.layers.firstWhere((l) => l.id == row.id);
    expect(after.mediaReference, isNull);
    expect(after.timeline.keys, containsAll(<int>[2, 3, 4]));
    expect(fake.asked, [0, 1, 2]);
    await tester.pumpAndSettle();
  });

  testWidgets('its sound lands with it — same start, same span, the file\'s '
      'name without its extension as the dialogue — and ONE undo takes '
      'both', (tester) async {
    debugVideoDecodeBackend = FakeVideoBackend(frameCount: 24);
    final s = session();
    final start = s.activeCutGlobalStartFrame;
    final layersBefore = s.requireActiveCut.layers.length;

    expect(
      await place(tester, s, parts: MovieParts.pictureAndSound, inFrame: 3),
      isTrue,
    );

    expect(movieRow(s).timeline[0]!.length, 21);
    final se = s.activeTrack.seLayers.firstWhere(
      (layer) => layer.timeline[start] != null,
    );
    final block = se.timeline[start]!;
    expect(block.length, 21, reason: 'the picture\'s span');
    final frame = se.frameById(block.frameId!)!;
    expect((frame.name, frame.seName), ('take3', 'SE'));
    final clip = se.audioClips.single;
    expect(clip.filePath, normalizedMediaPath(moviePath));
    expect(clip.offsetFrames, 3, reason: 'the sound starts at IN too');
    expect(
      s.mediaPool.mediaAssets,
      hasLength(1),
      reason: 'one entry for the pair',
    );

    s.undo();
    expect(s.requireActiveCut.layers, hasLength(layersBefore));
    expect(
      s.activeTrack.seLayers.every((layer) => layer.timeline[start] == null),
      isTrue,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('BAKED with its sound, ONE undo takes both too — the step is '
      'made on the row it seats the user on, so the first undo does not walk '
      'to the row before', (tester) async {
    debugVideoDecodeBackend = FakeVideoBackend(frameCount: 24);
    final s = session();
    final start = s.activeCutGlobalStartFrame;
    final layersBefore = s.requireActiveCut.layers.length;

    expect(
      await place(
        tester,
        s,
        rasterize: true,
        parts: MovieParts.pictureAndSound,
      ),
      isTrue,
    );
    expect(s.activeLayerId, movieRow(s).id, reason: 'premise: seated on it');

    s.undo();

    expect(s.requireActiveCut.layers, hasLength(layersBefore));
    expect(
      s.activeTrack.seLayers.every((layer) => layer.timeline[start] == null),
      isTrue,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('its sound ALONE goes through a sound\'s own door — let go on '
      'an SE row\'s cell, that row from that cell — and the pool keeps ONE '
      'entry, the movie, not a sound', (tester) async {
    final s = session();
    final seRow = s.activeTrack.seLayers.first.id;
    final start = s.activeCutGlobalStartFrame;

    expect(
      await place(
        tester,
        s,
        parts: MovieParts.sound,
        spot: SeCellSpot(layerId: seRow, trackFrame: start, shownCell: 0),
      ),
      isTrue,
    );

    final row = s.activeTrack.seLayers.firstWhere(
      (layer) => layer.id == seRow,
    );
    expect(row.timeline[start], isNotNull, reason: 'the cell it was let go on');
    expect(row.audioClips.single.filePath, normalizedMediaPath(moviePath));
    expect(s.mediaPool.mediaAssets.single.kind, MediaAssetKind.video);
    expect(
      s.requireActiveCut.layers.where((layer) => layer.name == 'take3'),
      isEmpty,
      reason: 'an SE row holds sound only — no picture came with it',
    );
    await tester.pumpAndSettle();
  });

  testWidgets("🗣️decoder-reads-skip-the-percent-Q2: a movie's sound tells "
      'how far its conform has read the movie — with the picture, and alone '
      '(「디코더가 읽은 바이트를 센다」)', (tester) async {
    for (final parts in [MovieParts.pictureAndSound, MovieParts.sound]) {
      debugVideoDecodeBackend = FakeVideoBackend(frameCount: 24);
      final s = session(reads: [0.25, 0.5, 1]);
      final heard = <double>[];

      expect(
        await place(tester, s, parts: parts, onReading: heard.add),
        isTrue,
      );

      // The conform began before the door waited on it: the door hears the
      // last word at once (AudioConformStore.ensurePeaksFor).
      expect(heard, isNotEmpty, reason: '$parts');
      expect(heard.last, 1, reason: '$parts');
    }
    await tester.pumpAndSettle();
  });
}
