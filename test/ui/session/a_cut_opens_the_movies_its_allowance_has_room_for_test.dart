import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/movie_cel.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/persistence/app_memory_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:anicel/src/ui/session/movie_allowance.dart';

import '../../helpers/carried_media_fixture.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️유저 12-10 (a-session-opens-at-most-eight-movies-Q2 = 1 「넘는 것은
/// 비표시 + 경고, 래스터라이즈는 유저가」): the cut looked at opens the
/// movies the memory allowance has room for — the rows shown first, top of
/// the rail first — and the rest stand as blank paper, warned, till the
/// allowance has room or they are rasterized. A movie refused for want of
/// room is not one that would not open: room come back, it opens.
void main() {
  late Directory directory;
  late ClosingVideoBackend movies;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-allowance');
    debugVideoDecodeBackend = movies = ClosingVideoBackend();
  });

  tearDown(() {
    debugVideoDecodeBackend = null;
    AppMemory.settings.value = const AppMemorySettings();
    deleteTempQuietly(directory);
  });

  /// How many times [path] is open right now.
  int openNow(String path) =>
      movies.events.where((event) => event == 'open $path').length -
      movies.events.where((event) => event == 'close $path').length;

  Future<String> aMovie(String name) async => (await written(directory, name, [
    ...movieMagic.codeUnits,
    ...noise(4096),
  ])).replaceAll(r'\', '/');

  /// The allowance moved so the open movies have room for [count] of the
  /// size measured, and some to spare short of one more.
  void roomFor(EditorSessionManager session, int count) {
    final laws = session.deviceCacheBudgets;
    final by = (count + 0.5) * movieOpenBytes / laws.movies;
    expect(
      laws.scaledBy(by).movies ~/ movieOpenBytes,
      count,
      reason: '⛔fixture: room for $count',
    );
    AppMemory.settings.value = AppMemorySettings(
      allowanceBytes: (laws.total * by).round(),
    );
  }

  /// A session standing on a cut of three movies placed one over another,
  /// all three open; and their paths from the top of the rail down.
  Future<(EditorSessionManager, List<String>)> threeMovies(
    WidgetTester tester,
  ) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: soundConformStore(),
    );
    addTearDown(session.dispose);
    session.playbackRig.prerenderScheduler.beginInputHold();
    await tester.runAsync(() async {
      for (final name in ['a.mp4', 'b.mp4', 'c.mp4']) {
        await session.importDoors.importVideoFile(
          path: await aMovie(name),
          settings: const ImportFileSettings(
            mode: ImportFileMode.reference,
            movieParts: MovieParts.picture,
          ),
        );
      }
    });
    final top = [
      for (final layer in session.requireActiveCut.layers.reversed)
        if (isMovieReference(layer)) layer.mediaReference!.assetPath,
    ];
    expect(top, hasLength(3));
    await tester.runAsync(
      () => pollUntil(() => top.every((path) => openNow(path) == 1)),
    );
    return (session, top);
  }

  /// Every movie let go — the canvas letting go of its cut — before the
  /// folder they lie in goes.
  Future<void> letGoOfAll(
    WidgetTester tester,
    EditorSessionManager session,
    List<String> top,
  ) => tester.runAsync(() async {
    session.movieCels.letGo(session);
    await pollUntil(() => top.every((path) => openNow(path) == 0));
  });

  Layer rowOf(EditorSessionManager session, String path) => session
      .requireActiveCut
      .layers
      .singleWhere((layer) => layer.mediaReference?.assetPath == path);

  bool hasPicture(EditorSessionManager session, String path) {
    final layer = rowOf(session, path);
    return session.renderCaches.brushSurfaceForLayerFrame(
          layer,
          resolveExposedFrameAt(layer, 0)!,
        ) !=
        null;
  }

  testWidgets('the movies past the room are let go and stand blank and '
      'warned — the top of the rail keeps its own', (tester) async {
    final (session, top) = await threeMovies(tester);
    await tester.runAsync(
      () => pollUntil(() => top.every((path) => hasPicture(session, path))),
    );
    expect(
      [for (final path in top) session.movieCels.isPastAllowance(path)],
      [false, false, false],
    );

    roomFor(session, 2);
    await tester.runAsync(() => pollUntil(() => openNow(top[2]) == 0));
    expect([for (final path in top) openNow(path)], [1, 1, 0]);
    expect(
      [for (final path in top) session.movieCels.isPastAllowance(path)],
      [false, false, true],
    );
    expect(
      [for (final path in top) hasPicture(session, path)],
      [true, true, false],
      reason: 'the picture decoded while it had room goes with it',
    );
    await letGoOfAll(tester, session, top);
  });

  testWidgets('room come back, the movie past it opens and its warning goes '
      '— it was never one that would not open', (tester) async {
    final (session, top) = await threeMovies(tester);
    roomFor(session, 2);
    await tester.runAsync(() => pollUntil(() => openNow(top[2]) == 0));

    roomFor(session, 3);
    await tester.runAsync(() => pollUntil(() => openNow(top[2]) == 1));
    expect([for (final path in top) openNow(path)], [1, 1, 1]);
    expect(session.movieCels.isPastAllowance(top[2]), isFalse);
    await tester.runAsync(
      () => pollUntil(() => hasPicture(session, top[2])),
    );
    await letGoOfAll(tester, session, top);
  });

  testWidgets('a hidden row takes the room last', (tester) async {
    final (session, top) = await threeMovies(tester);
    session.layerSwitches.toggleLayerVisibility(rowOf(session, top[0]).id);
    expect(rowOf(session, top[0]).isVisible, isFalse);

    roomFor(session, 2);
    await tester.runAsync(() => pollUntil(() => openNow(top[0]) == 0));
    expect([for (final path in top) openNow(path)], [0, 1, 1]);
    expect(
      [for (final path in top) session.movieCels.isPastAllowance(path)],
      [true, false, false],
    );
    await letGoOfAll(tester, session, top);
  });
}
