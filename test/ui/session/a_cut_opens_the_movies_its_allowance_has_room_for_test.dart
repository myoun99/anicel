import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/movie_cel.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/persistence/app_memory_settings.dart';
import 'package:anicel/src/ui/diagnostics/memory_census.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:anicel/src/ui/session/cache_budgets.dart';
import 'package:anicel/src/ui/session/movie_allowance.dart';

import '../../helpers/carried_media_fixture.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/timeline_host.dart';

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

  bool hasPicture(EditorSessionManager session, String path, {int frame = 0}) {
    final layer = rowOf(session, path);
    return session.renderCaches.brushSurfaceOf(
      layer,
      PictureId.first(resolveExposedFrameAt(layer, frame)!.id),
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

  testWidgets('a keeper let go — an export of another cut — leaves no movie '
      'past the room behind, nor itself held', (tester) async {
    final (session, top) = await threeMovies(tester);
    final one = session.requireActiveCut.id;
    session.cutVerbs.createCut();
    final d = await tester.runAsync(() async {
      final path = await aMovie('d.mp4');
      await session.importDoors.importVideoFile(
        path: path,
        settings: const ImportFileSettings(
          mode: ImportFileMode.reference,
          movieParts: MovieParts.picture,
        ),
      );
      // Open first: one still on its way is closed by the count below
      // before it ever opened.
      await pollUntil(() => openNow(path) == 1);
      return path;
    });
    final two = session.requireActiveCut;
    session.selectCut(one);
    await tester.runAsync(() => pollUntil(() => openNow(d!) == 0));
    roomFor(session, 3);

    final export = Object();
    await tester.runAsync(
      () => session.movieCels.hydrate(two, 0, keeps: export),
    );
    expect(session.movieCels.isPastAllowance(d!), isTrue);
    session.movieCels.letGo(export);
    expect(session.movieCels.isPastAllowance(d), isFalse);
    await letGoOfAll(tester, session, top);
  });

  testWidgets('the memory census counts the open movies as the allowance '
      'does — the line a ceiling it shows', (tester) async {
    final (session, top) = await threeMovies(tester);
    int decoders() => collectMemoryCensus([session]).items
        .singleWhere((item) => item.id == 'movieDecoders')
        .bytes;
    expect(CacheBudgetLine.movies.censusIds, {'movieDecoders'});
    expect(decoders(), 3 * movieOpenBytes);

    roomFor(session, 2);
    await tester.runAsync(() => pollUntil(() => openNow(top[2]) == 0));
    expect(decoders(), 2 * movieOpenBytes);
    await letGoOfAll(tester, session, top);
    expect(decoders(), 0);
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

  testWidgets('the rail is told: the row past the room lights its warning, '
      'the others keep theirs unlit', (tester) async {
    final (session, top) = await threeMovies(tester);
    await pumpTimelineHostOn(tester, session);
    Color? inkOf(String path) => tester
        .widget<Icon>(
          find.byKey(
            ValueKey<String>(
              'layer-past-allowance-${rowOf(session, path).id.value}',
            ),
          ),
        )
        .color;
    expect([for (final path in top) inkOf(path)], [
      Colors.transparent,
      Colors.transparent,
      Colors.transparent,
    ]);

    roomFor(session, 2);
    await tester.runAsync(() => pollUntil(() => openNow(top[2]) == 0));
    await tester.pump();
    final error = Theme.of(tester.element(find.byType(Icon).first))
        .colorScheme
        .error;
    expect([for (final path in top) inkOf(path)], [
      Colors.transparent,
      Colors.transparent,
      error,
    ]);
    await letGoOfAll(tester, session, top);
  });

  testWidgets('a picture decoding when its movie went past the room is not '
      'shown', (tester) async {
    final held = _HeldFrames();
    debugVideoDecodeBackend = movies = held;
    final (session, top) = await threeMovies(tester);
    await tester.runAsync(
      () => pollUntil(() => top.every((path) => hasPicture(session, path))),
    );
    // The next frame is every movie's next picture: the canvas's ask for
    // it waits on the decoder while the room shrinks.
    held.frameGate = Completer<void>();
    session.selectFrameIndex(1);
    roomFor(session, 2);
    expect(
      session.movieCels.isPastAllowance(top[2]),
      isTrue,
      reason: 'the canvas\'s own ask still decoding is no other keeper\'s',
    );
    held.frameGate!.complete();
    held.frameGate = null;
    await tester.runAsync(() => pollUntil(() => openNow(top[2]) == 0));
    await tester.runAsync(
      () => pollUntil(() => hasPicture(session, top[0], frame: 1)),
    );
    expect(
      [for (final path in top) hasPicture(session, path, frame: 1)],
      [true, true, false],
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

/// A decoder whose every frame, while [frameGate] is set, waits for it —
/// a decode asked and not answered yet.
class _HeldFrames extends ClosingVideoBackend {
  Completer<void>? frameGate;

  @override
  Future<Uint8List?> frame(int token, int index) async {
    await frameGate?.future;
    return super.frame(token, index);
  }
}
