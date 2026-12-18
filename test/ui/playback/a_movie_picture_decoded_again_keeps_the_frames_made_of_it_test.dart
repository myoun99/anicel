import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart' show MediaFitMode;
import 'package:anicel/src/models/movie_cel.dart' show isMovieReference;
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show DemandedPicture, FrameGhosts;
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
  const movieFrames = 6;
  late Directory directory;
  late String movie;

  /// What the file shows in the blue of its frames: its picture, changed
  /// by whoever saves the file again.
  late int blue;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('anicel-again');
    movie = '${directory.path}${Platform.pathSeparator}loop.mov';
    await File(movie).writeAsBytes(standInMovieBytes);
    blue = 255;
    debugVideoDecodeBackend = FakeVideoBackend(
      frameCount: movieFrames,
      // Each frame of its own, of two colours: a picture of one colour
      // weighs nothing.
      paint: (index) => Uint8List.fromList([
        for (var i = 0; i < 64 * 36; i += 1) ...[
          index * 40,
          i & 0xff,
          blue - index * 40,
          255,
        ],
      ]),
    );
  });

  tearDown(() {
    debugVideoDecodeBackend = null;
    deleteTempQuietly(directory);
  });

  Future<EditorSessionManager> withItsMovie(WidgetTester tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: soundConformStore(),
    );
    addTearDown(session.dispose);
    await tester.runAsync(
      () => session.importDoors.importVideoFile(
        path: movie,
        settings: const ImportFileSettings(
          mode: ImportFileMode.reference,
          movieParts: MovieParts.picture,
          fit: MediaFitMode.contain,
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
    final session = await withItsMovie(tester);
    final pictures = session.playbackRig.framePictures;
    final store = session.renderCaches.brushFrameStore;
    session.playbackRig.prerenderScheduler.beginInputHold();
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
}
