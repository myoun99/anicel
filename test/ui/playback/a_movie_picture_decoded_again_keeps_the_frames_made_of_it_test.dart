import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart' show MediaFitMode;
import 'package:anicel/src/models/movie_cel.dart' show isMovieReference;
import 'package:anicel/src/models/playback_mode.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show DemandedPicture, FrameGhosts;
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_video_backend.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/stand_in_movie.dart';
import '../../helpers/temp_dir.dart';

/// Card a-movie-row-plays-slower-after-twenty-seconds-on-the-galaxy-tab: a
/// movie loop longer than the pictures the budget holds lets each cel go and
/// decodes it again as the playhead comes round — the same picture of the
/// same movie — and the frames made ahead of it are made of it still.
void main() {
  // As long as a new cut: a movie frame at every frame of it.
  const movieFrames = 24;
  late Directory directory;
  late String movie;

  /// What the file shows in the blue of its frames: its picture, changed
  /// by whoever saves the file again.
  late int blue;

  /// What the decoder waits for before it answers a frame — null while
  /// none waits.
  late Future<void>? Function(int index)? waited;

  late _WaitedOn decoder;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('anicel-again');
    movie = '${directory.path}${Platform.pathSeparator}loop.mov';
    await File(movie).writeAsBytes(standInMovieBytes);
    blue = 255;
    waited = null;
    debugVideoDecodeBackend = decoder = _WaitedOn(
      (index) => waited?.call(index),
      frameCount: movieFrames,
      // Each frame of its own, of two colours: a picture of one colour
      // weighs nothing.
      paint: (index) => Uint8List.fromList([
        for (var i = 0; i < 64 * 36; i += 1) ...[
          index * 8,
          i & 0xff,
          blue - index * 8,
          255,
        ],
      ]),
    );
  });

  tearDown(() {
    debugVideoDecodeBackend = null;
    deleteTempQuietly(directory);
  });

  /// A session with the movie placed as a reference — its warmer held from
  /// before it, where [held].
  ///
  /// At its own size, on a tile or four of the canvas: every machine's line
  /// for the frames' pictures holds the movie's frames whole, and a test
  /// that wants a line that does not sets one. 🔬Fitted to the canvas, 36
  /// times its size, a frame's picture weighed 129 MB — the first test held
  /// them all on the main PC (48 GB) and 18 of 24 on CI's runner (16 GB),
  /// red there alone (2026-12-19).
  Future<EditorSessionManager> withItsMovie(
    WidgetTester tester, {
    bool held = false,
  }) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: soundConformStore(),
    );
    addTearDown(session.dispose);
    if (held) {
      session.playbackRig.prerenderScheduler.beginInputHold();
    }
    await tester.runAsync(
      () => session.importDoors.importVideoFile(
        path: movie,
        settings: const ImportFileSettings(
          mode: ImportFileMode.reference,
          movieParts: MovieParts.picture,
          fit: MediaFitMode.none,
        ),
      ),
    );
    return session;
  }

  DemandedPicture frame(EditorSessionManager session, int index) => (
    cut: session.requireActiveCut,
    frameIndex: index,
    paintPaper: true,
    ghosts: FrameGhosts.none,
  );

  testWidgets('🚨frames made of a movie stand once its pictures are let go '
      'and decoded again', (tester) async {
    final session = await withItsMovie(tester);
    final pictures = session.playbackRig.framePictures;
    final store = session.renderCaches.brushFrameStore;
    final scheduler = session.playbackRig.prerenderScheduler;
    final has = <String>[];
    await tester.runAsync(() async {
      await patiently(scheduler.idle);
      scheduler.beginInputHold();
      for (var f = 0; f < movieFrames; f += 1) {
        has.add('$f made ${pictures.has(frame(session, f))}');
      }
      store.respondToMemoryPressure();
      has.add('let go ${store.movieCelBytes == 0}');
      for (var f = 0; f < movieFrames; f += 1) {
        await patiently(
          session.movieCels.hydrate(session.requireActiveCut, f),
        );
        has.add('$f stands ${pictures.has(frame(session, f))}');
      }
    });
    expect(has, [
      for (var f = 0; f < movieFrames; f += 1) '$f made true',
      'let go true',
      for (var f = 0; f < movieFrames; f += 1) '$f stands true',
    ]);
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a frame made without its movie\'s picture, let go of '
      'meanwhile, is made again once the picture is back', (tester) async {
    final session = await withItsMovie(tester, held: true);
    final pictures = session.playbackRig.framePictures;
    final store = session.renderCaches.brushFrameStore;
    final said = <bool>[];
    await tester.runAsync(() async {
      final cut = session.requireActiveCut;
      await patiently(session.movieCels.hydrate(cut, 2));
      store.respondToMemoryPressure();
      await patiently(
        pictures.make(
          frame(session, 2),
          shouldAbort: () => false,
          due: () => true,
        ),
      );
      said.add(pictures.has(frame(session, 2)));
      await patiently(session.movieCels.hydrate(cut, 2));
      said.add(pictures.has(frame(session, 2)));
      await patiently(
        pictures.make(
          frame(session, 2),
          shouldAbort: () => false,
          due: () => true,
        ),
      );
      said.add(pictures.has(frame(session, 2)));
    });
    expect(
      said,
      [true, false, true],
      reason: 'made without the movie; back, its picture is asked for with '
          'it; and made',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a file read again is another picture: the frames made of '
      'what it showed are made again', (tester) async {
    final session = await withItsMovie(tester);
    final pictures = session.playbackRig.framePictures;
    final scheduler = session.playbackRig.prerenderScheduler;
    final said = <bool>[];
    await tester.runAsync(() async {
      await patiently(scheduler.idle);
      scheduler.beginInputHold();
      said.add(pictures.has(frame(session, 2)));
      blue = 200;
      session.movieCels.readAgain({
        session.requireActiveCut.layers
            .firstWhere(isMovieReference)
            .mediaReference!
            .assetPath,
      });
      await patiently(
        session.movieCels.hydrate(session.requireActiveCut, 2),
      );
      said.add(pictures.has(frame(session, 2)));
    });
    expect(said, [true, false], reason: 'made; then of a file changed');
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a run round more frames than the pictures and the cels '
      'their lines hold makes each once a lap, of its movie, and has it '
      'before the playhead', (tester) async {
    final session = await withItsMovie(tester);
    final cut = session.requireActiveCut;
    final rig = session.playbackRig;
    final scheduler = rig.prerenderScheduler;
    final cels = session.renderCaches.brushFrameStore;
    const frames = movieFrames;
    expect(cut.duration, frames, reason: 'fixture');
    final laps = <String>[];
    await tester.runAsync(() async {
      await patiently(scheduler.idle);
      final store = session.renderCaches.framePictureStore;
      final line = store.madeBytes ~/ 2;
      final decoded = cels.movieCelBytes;
      cels.respondToMemoryPressure();
      cels.hotCelByteBudget = decoded ~/ 2;
      // The line lends the cels' tile pages nothing: they are made by the
      // page, and a small machine's tile line is short of one.
      rig.playbackCache
        ..debugSetTilesPastTheirLine(() => 0)
        ..playbackCacheByteBudget = line
        ..enforcePlaybackCacheBudget();
      var landed = 0;
      void one() => landed += 1;
      scheduler.landings.addListener(one);
      rig.playback.play(scope: PlaybackScope.activeCut);
      for (var lap = 0; lap < 3; lap += 1) {
        final before = landed;
        var there = 0;
        for (var f = 0; f < frames; f += 1) {
          rig.playback.seekToGlobalFrame(f);
          if (rig.framePictures.has(frame(session, f))) {
            there += 1;
          }
          // As the canvas under the playhead asks.
          await patiently(session.movieCels.hydrate(cut, f, keeps: session));
          await patiently(scheduler.idle);
        }
        laps.add(
          '${landed - before} made, $there there of $frames, the line '
          '${store.madeBytes > line * 3 / 4 ? 'full' : 'not full'}',
        );
      }
      scheduler.landings.removeListener(one);
      rig.playback.stop();
      await patiently(scheduler.idle);
    });
    expect(
      laps.skip(1),
      everyElement(
        '$frames made, $frames there of $frames, the line full',
      ),
      reason: 'the laps after the first: $laps',
    );
    await tester.pumpAndSettle();
  });

  // Cels filled, not frames decoded: a picture let go of and not collected
  // yet is handed back without its decoder (`_decoded`), as no app's is.
  testWidgets('🚨a run of frames whose pictures are there fills none of '
      'their movie\'s, and the frame it stops on is filled', (tester) async {
    final session = await withItsMovie(tester);
    final rig = session.playbackRig;
    final scheduler = rig.prerenderScheduler;
    final cels = session.renderCaches.brushFrameStore;
    final filled = <int>[];
    late final int each;
    await tester.runAsync(() async {
      await patiently(scheduler.idle);
      each = cels.movieCelBytes ~/ movieFrames;
      cels.respondToMemoryPressure();
      rig.playback.play(scope: PlaybackScope.activeCut);
      for (var f = 1; f < movieFrames; f += 1) {
        rig.playback.seekToGlobalFrame(f);
        // As the canvas the run plays on moves its playhead.
        session.frameScrub.followTheRun(f);
        await patiently(scheduler.idle);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        filled.add(cels.movieCelBytes);
      }
      rig.playback.stop();
      await pollUntil(() => cels.movieCelBytes > 0);
    });
    expect(filled, everyElement(0), reason: 'while it ran');
    expect(session.editingFrameCursor.value, movieFrames - 1);
    expect(cels.movieCelBytes, each, reason: 'the one it stands on');
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a run on a frame whose picture is not there fills its '
      'movie\'s by itself', (tester) async {
    final session = await withItsMovie(tester, held: true);
    final rig = session.playbackRig;
    final cels = session.renderCaches.brushFrameStore;
    late final bool ahead;
    late final bool? there;
    final asked = <int>[];
    await tester.runAsync(() async {
      cels.respondToMemoryPressure();
      final go = Completer<void>();
      waited = (index) => switch (index) {
        1 => Future.delayed(const Duration(milliseconds: 400)),
        5 => null,
        _ => go.future,
      };
      // Where the clock waits for no picture, the warmer starts as far
      // ahead of the playhead as a picture takes to make: it comes to the
      // frame under it last.
      rig
        ..setPlaybackMode(PlaybackMode.skipFrames)
        ..playback.play(scope: PlaybackScope.activeCut);
      ahead = await pollUntil(
        () =>
            rig.prerenderScheduler.composeTime >
            const Duration(milliseconds: 84),
      );
      rig.playback.seekToGlobalFrame(5);
      there = rig.pictureIsThere(5);
      session.frameScrub.followTheRun(5);
      await pollUntil(() => decoder.asked.contains(5));
      asked.addAll(decoder.asked);
      go.complete();
      rig.playback.stop();
    });
    expect(ahead, isTrue, reason: 'fixture: two frames to make one');
    expect(there, isFalse, reason: 'fixture');
    expect(asked, contains(5), reason: 'while it ran');
    await tester.pumpAndSettle();
  });
}

/// A movie whose frames wait for what [_waited] answers of each, if
/// anything.
class _WaitedOn extends FakeVideoBackend {
  _WaitedOn(this._waited, {super.frameCount, super.paint});

  final Future<void>? Function(int index) _waited;

  @override
  Future<Uint8List?> frame(int token, int index) async {
    await _waited(index);
    return super.frame(token, index);
  }
}
