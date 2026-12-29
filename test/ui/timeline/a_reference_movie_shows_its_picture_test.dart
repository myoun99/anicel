// A REFERENCE MOVIE SHOWS ITS PICTURE (미디어 배치 라운드 6): the one held cel
// resolves to a movie cel per position, the hydrator decodes the frame the
// sound's clock picks into the store — where the canvas stands, and ahead of
// the playback warmer — standing where the file was placed; positions that
// show one movie frame share one decode, a movie that will not open leaves
// its span empty and says so as a cel that cannot be read does, and closing
// the session puts every movie back.
//
// A hydrate that never answers must FAIL here, not hang the suite — the
// playback warmer waits on it before every frame, so a hang is a warmer
// that stops for good. ↩️Each waited thirty seconds of the file's own
// until 2026-10-17; each waits `patiently` now, at the one ceiling (board
// `a-test-awaits-a-future-with-a-ceiling-of-its-own`).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_warning.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/movie_cel.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/native/qa_video_decoder.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show CelKeptIn, CelReadMiss, CelUnreadableNow;
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/ui/dialogs/unread_cel_window.dart'
    show unreadCelWhyWords;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/export/unread_cels_of_a_run.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:anicel/src/ui/session/unread_cels_read_again.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/fake_video_backend.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/stand_in_movie.dart';
import '../../helpers/temp_dir.dart';

/// A reader that hands every open its own token, and remembers what was put
/// back.
class _Counting extends FakeVideoBackend {
  _Counting() : super(frameCount: 24);

  final List<int> opened = [];
  final List<int> closed = [];

  @override
  Future<({int token, QaVideoInfo info})?> open(
    String path, {
    ({int offset, int length, bool framed})? span,
  }) async {
    final answer = await super.open(path, span: span);
    opened.add(opened.length + 1);
    return (token: opened.last, info: answer!.info);
  }

  @override
  Future<void> close(int token) async => closed.add(token);
}

void main() {
  late Directory tempDir;
  late String moviePath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-movie-shows');
    moviePath = '${tempDir.path}${Platform.pathSeparator}take3.mov';
    await File(moviePath).writeAsBytes(standInMovieBytes);
  });

  tearDown(() async {
    debugVideoDecodeBackend = null;
    deleteTempQuietly(tempDir);
  });

  EditorSessionManager session() => EditorSessionManager(
    initialProject: createDefaultProject(),
    audioConformStore: soundConformStore(),
  );

  Future<void> place(
    WidgetTester tester,
    EditorSessionManager s, {
    int inFrame = 0,
    MediaFitMode fit = MediaFitMode.contain,
  }) => tester.runAsync(
    () => s.importDoors.importVideoFile(
      path: moviePath,
      settings: ImportFileSettings(
        mode: ImportFileMode.reference,
        movieParts: MovieParts.picture,
        inFrame: inFrame,
        fit: fit,
      ),
    ),
  );

  /// A session with [backend]'s movie placed as a reference from [inFrame].
  ///
  /// The playback warmer is HELD, as it is while someone works — so what a
  /// test sees decoded is the canvas's asking and its own.
  Future<(EditorSessionManager, Layer)> placed(
    WidgetTester tester,
    FakeVideoBackend backend, {
    int inFrame = 0,
    MediaFitMode fit = MediaFitMode.contain,
  }) async {
    debugVideoDecodeBackend = backend;
    final s = session();
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    await place(tester, s, inFrame: inFrame, fit: fit);
    return (s, s.requireActiveCut.layers.firstWhere(isMovieReference));
  }

  BitmapSurface? pictureAt(EditorSessionManager s, Layer layer, int frame) =>
      s.renderCaches.brushSurfaceOf(
        layer,
        PictureId.first(resolveExposedFrameAt(layer, frame)!.id),
      );

  testWidgets('each position of the one held cel is its own movie cel, '
      'counted from the file\'s IN point', (tester) async {
    final (_, layer) = await placed(
      tester,
      FakeVideoBackend(frameCount: 24),
      inFrame: 4,
    );
    final held = layer.frames.single.id;

    expect(resolveExposedFrameAt(layer, 0)!.id, movieCelFrameId(held, 4));
    expect(resolveExposedFrameAt(layer, 7)!.id, movieCelFrameId(held, 11));
    await tester.pumpAndSettle();
  });

  testWidgets('positions that show one movie frame share ONE decode — asked '
      'together, or one after the other', (tester) async {
    final fake = FakeVideoBackend(frameCount: 12, fpsNumerator: 12);
    final (s, layer) = await placed(tester, fake);
    final cut = s.requireActiveCut;

    await tester.runAsync(() async {
      await patiently(
        Future.wait([
          s.movieCels.hydrate(cut, 2),
          s.movieCels.hydrate(cut, 3),
        ]),
      );
      await patiently(s.movieCels.hydrate(cut, 4));
      await patiently(s.movieCels.hydrate(cut, 5));
    });

    expect(pictureAt(s, layer, 2), isNotNull);
    expect(
      identical(pictureAt(s, layer, 2), pictureAt(s, layer, 3)),
      isTrue,
      reason: 'a 12 fps take holds each frame for two project frames',
    );
    expect(identical(pictureAt(s, layer, 4), pictureAt(s, layer, 5)), isTrue);
    expect(
      fake.asked.where((frame) => frame == 1),
      hasLength(1),
      reason: 'asked together: one decode',
    );
    expect(
      fake.asked.where((frame) => frame == 2),
      hasLength(1),
      reason: 'asked after it landed: the same picture',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('the picture sits the way the file was placed — the pose its '
      'fit started it at (I-68), not a stretch over the canvas', (
    tester,
  ) async {
    final (s, layer) = await placed(
      tester,
      FakeVideoBackend(frameCount: 24),
      fit: MediaFitMode.none,
    );

    await tester.runAsync(
      () => patiently(s.movieCels.hydrate(s.requireActiveCut, 0)),
    );

    expect(
      pictureAt(s, layer, 0)!.tiles.length,
      lessThanOrEqualTo(4),
      reason: 'a 64×36 take at its own size, centred',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('a placed movie\'s picture is asked for as it lands, at the '
      'frame the canvas stands on', (tester) async {
    final fake = FakeVideoBackend(frameCount: 24);
    await placed(tester, fake, inFrame: 4);

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );

    expect(fake.asked, [4], reason: 'frame 0 of the block, 4 into the movie');
    await tester.pumpAndSettle();
  });

  testWidgets('a scrub asks for the frame the canvas moves to — no session '
      'change needed', (tester) async {
    final fake = FakeVideoBackend(frameCount: 24);
    final (s, _) = await placed(tester, fake);

    await tester.runAsync(() async {
      s.editingFrameCursor.value = 7;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    expect(fake.asked, contains(7));
    await tester.pumpAndSettle();
  });

  // 🗣️I-132-Q23 「꺼도 맵으로 읽는다」.
  testWidgets('a movie whose eye is shut is decoded where a row reads it, '
      'and where none does it is not — nor by a picture drawn apart that '
      'reads none', (tester) async {
    final fake = FakeVideoBackend(frameCount: 24);
    final (s, movie) = await placed(tester, fake);
    final shut = movie.copyWith(isVisible: false);
    final row = Layer(
      id: const LayerId('reads'),
      name: 'reads',
      frames: [Frame(id: const FrameId('reads-1'), duration: 24)],
      timeline: {
        0: const TimelineExposure.drawing(FrameId('reads-1'), length: 24),
      },
    );
    final reading = row.copyWith(matte: TrackMatte(row: movie.id));
    Cut cutOf(List<Layer> rows) =>
        s.requireActiveCut.copyWith(layers: rows);

    await tester.runAsync(() async {
      await patiently(s.movieCels.hydrate(cutOf([shut, row]), 5));
      expect(fake.asked, isNot(contains(5)), reason: 'nothing reads it');
      await patiently(s.movieCels.hydrate(cutOf([shut, reading]), 6));
      expect(fake.asked, contains(6));

      final renderer = ExportFrameRenderer(
        session: s,
        ground: const ui.Color(0x00000000),
      );
      Future<void> drawnApart(Layer row, int frame) async {
        final shot = await patiently(
          renderer.frameOver(
            (
              cut: cutOf([shut.copyWith(mediaReference: null), row]),
              of: cutOf([movie, row]),
              space: (_) => null,
            ),
            frame,
            s.pasteboardOf(s.requireActiveCut.canvasSize).rect,
          ),
        );
        shot?.frame.free();
      }

      try {
        await drawnApart(row, 7);
        expect(fake.asked, isNot(contains(7)), reason: 'its cut shows it');
        await drawnApart(reading, 8);
        expect(fake.asked, contains(8));
      } finally {
        renderer.dispose();
      }
    });
    expect(pictureAt(s, movie, 6), isNotNull);
    await tester.pumpAndSettle();
  });

  testWidgets('the playback warmer decodes a movie frame before it composes '
      'it', (tester) async {
    final fake = FakeVideoBackend(frameCount: 24);
    final (s, layer) = await placed(tester, fake);
    final warmer = s.playbackRig.prerenderScheduler..endInputHold();

    await tester.runAsync(() async {
      warmer.requestWarmCut(
        cutId: s.requireActiveCut.id,
        aroundFrameIndex: 10,
      );
      final pictured = await pollUntil(
        () => pictureAt(s, layer, 10) != null,
        beat: const Duration(milliseconds: 20),
      );
      if (!pictured) {
        fail('the warmer composed frame 10 without its movie picture');
      }
    });

    expect(fake.asked, contains(10), reason: 'the canvas stands on 0');
    await tester.pumpAndSettle();
  });

  testWidgets('a movie that will not open leaves its span empty', (
    tester,
  ) async {
    final (s, layer) = await placed(tester, FakeVideoBackend(frameCount: 24));
    await tester.runAsync(
      () => patiently(s.movieCels.hydrate(s.requireActiveCut, 0)),
    );
    expect(
      pictureAt(s, layer, 0),
      isNotNull,
      reason: 'placed, the span shows the movie it names',
    );
    debugVideoDecodeBackend = FakeVideoBackend(
      refusal: 'could not open the container',
    );
    final gone = layer.copyWith(
      mediaReference: layer.mediaReference!.copyWith(
        assetPath: '${moviePath}_gone.mov',
      ),
    );
    s.repository.replaceLayer(layer: gone);

    await tester.runAsync(
      () => patiently(s.movieCels.hydrate(s.requireActiveCut, 0)),
    );

    expect(pictureAt(s, gone, 0), isNull);
    await tester.pumpAndSettle();
  });

  // 🚨A picture that cannot be had is said so (유저 2026-12-16 「투명하게
  // 공개하고 선택지 주는게 중요」): the row red, the canvas's warning naming
  // it, an export stopped to ask. ↩️Till 2026-12-20 a placed movie this PC
  // had no decoder of stood as white paper and was exported so, without a
  // word (a-placed-movie-that-does-not-open-leaves-a-blank-without-a-word).
  group('🚨a placed movie whose picture cannot be had says so', () {
    /// The row's movie read by [backend] from here on, and looked at where
    /// the canvas stands — at [frame].
    ///
    /// ⚠️Opened inside `runAsync`: a movie opened on the test's own clock
    /// answers whoever asks it later on that clock too, which a `runAsync`
    /// of two asks never turns.
    Future<void> lookAt(
      WidgetTester tester,
      EditorSessionManager s,
      int frame, {
      VideoDecodeBackend? backend,
    }) async {
      await tester.runAsync(() {
        if (backend != null) {
          debugVideoDecodeBackend = backend;
          s.movieCels.readAgain({
            for (final row in s.requireActiveCut.layers)
              if (isMovieReference(row)) row.mediaReference!.assetPath,
          });
        }
        return patiently(s.movieCels.hydrate(s.requireActiveCut, frame));
      });
    }

    final unread = FakeVideoBackend(refusal: 'could not open the container');

    BrushFrameKey celAt(EditorSessionManager s, Layer layer, int frame) =>
        s.brushFrameKeyForCut(
          s.requireActiveCut,
          layer.id,
          PictureId.first(resolveExposedFrameAt(layer, frame)!.id),
        );

    /// The frames of the row's first six whose block is red.
    List<int> redOf(EditorSessionManager s, Layer layer) => [
      for (var at = 0; at < 6; at += 1)
        if (s.layerStack.celCannotBeReadForLayer(layer, at)) at,
    ];

    const every = [0, 1, 2, 3, 4, 5];

    Future<CelUnreadableNow> theExportStopsAt(
      WidgetTester tester,
      EditorSessionManager s,
      int frame,
    ) async {
      final renderer = ExportFrameRenderer(
        session: s,
        ground: const ui.Color(0x00000000),
      );
      final stopped = await tester.runAsync(() async {
        try {
          final image = await renderer.renderComposite(
            ExportFrameTask(cut: s.requireActiveCut, frameIndex: frame),
            ExportSizeMode.canvas,
          );
          image.dispose();
          return null;
        } on CelUnreadableNow catch (miss) {
          return miss;
        }
      });
      expect(stopped, isNotNull, reason: 'a blank frame written unasked');
      return stopped!;
    }

    testWidgets('one this device does not read: every block of it red, the '
        'frame looked at counted, an export stopped with why', (tester) async {
      final (s, layer) = await placed(tester, FakeVideoBackend(frameCount: 24));
      await lookAt(tester, s, 0);
      expect(redOf(s, layer), isEmpty, reason: '⛔CONTROL: it reads');
      await lookAt(tester, s, 0, backend: unread);

      expect(redOf(s, layer), every);
      expect(s.layerStack.celsThatCannotBeReadAt(0), [celAt(s, layer, 0)]);
      expect(pictureAt(s, layer, 0), isNull);
      final miss = await theExportStopsAt(tester, s, 2);
      expect(
        (miss.cel, miss.keptIn, miss.why),
        (celAt(s, layer, 2), CelKeptIn.movie, CelReadMiss.busy),
      );
      expect(
        unreadCelWhyWords([miss]),
        AppText.strings.unreadCelMovieUnread,
      );
      await tester.pumpAndSettle();
    });

    testWidgets('one whose file is gone is said to be gone', (tester) async {
      final (s, placedRow) = await placed(
        tester,
        FakeVideoBackend(frameCount: 24),
      );
      final layer = placedRow.copyWith(
        mediaReference: placedRow.mediaReference!.copyWith(
          assetPath: '${moviePath}_gone.mov',
        ),
      );
      s.repository.replaceLayer(layer: layer);
      await lookAt(tester, s, 0, backend: unread);

      final miss = await theExportStopsAt(tester, s, 0);
      expect((miss.keptIn, miss.why), (CelKeptIn.movie, CelReadMiss.gone));
      expect(unreadCelWhyWords([miss]), AppText.strings.unreadCelMovieGone);
      expect(redOf(s, layer), every);
      await tester.pumpAndSettle();
    });

    testWidgets('its blocks are red where the playhead stands on none of '
        'them — and the rows are told each time that moves', (tester) async {
      final (s, placedRow) = await placed(
        tester,
        FakeVideoBackend(frameCount: 24),
      );
      // Hidden, so no picture of it is asked for and no cel of it noted:
      // what opening it said is all there is to tell the rows by.
      final layer = placedRow.copyWith(isVisible: false);
      s.repository.replaceLayer(layer: layer);
      final bumps = [0];
      void heard() => bumps[0] += 1;
      s.layerStack.celTintRevision.addListener(heard);
      addTearDown(() => s.layerStack.celTintRevision.removeListener(heard));

      await lookAt(tester, s, 0, backend: unread);
      expect(redOf(s, layer), every);
      expect(
        s.renderCaches.layerFrameImageCache.unreadable.isEmpty,
        isTrue,
        reason: '⛔premise',
      );
      expect(bumps.single, 1);

      await lookAt(tester, s, 0, backend: FakeVideoBackend(frameCount: 24));
      expect(redOf(s, layer), isEmpty);
      expect(bumps.single, 2);
      await tester.pumpAndSettle();
    });

    testWidgets('an export told to leave it out draws the frame without it', (
      tester,
    ) async {
      final (s, layer) = await placed(tester, FakeVideoBackend(frameCount: 24));
      await lookAt(tester, s, 0, backend: unread);
      final run = UnreadCelsOfARun();
      final renderer = ExportFrameRenderer(
        session: s,
        ground: const ui.Color(0x00000000),
        leaveOut: run.leftOut,
      );
      final asked = <CelUnreadableNow>[];
      await tester.runAsync(() async {
        for (final frame in [0, 1, 2]) {
          final image = await run.past(
            () => renderer.renderComposite(
              ExportFrameTask(cut: s.requireActiveCut, frameIndex: frame),
              ExportSizeMode.canvas,
            ),
            ask: (miss, ways) async {
              asked.add(miss);
              final way = ways.singleWhere(
                (way) => way.key == const ValueKey('unread-cel-leave-out'),
              );
              await way.press!();
            },
            readAgain: s.unreadPictures.readAgain,
          );
          image.dispose();
        }
      });

      expect(asked, hasLength(1), reason: 'asked once for the whole run');
      expect(run.leftOut, {for (final at in [0, 1, 2]) celAt(s, layer, at)});
      expect(run.leftOutWhy, hasLength(3), reason: '⛔premise: three frames');
      expect(
        run.leftOutSaid(s.unreadPictures),
        {
          ImportWarning.celUnreadable(
            '${s.requireActiveCut.name} · ${layer.name} · '
            '${unnamedDrawingMark.glyph} · 1',
            AppText.strings.unreadCelMovieUnread,
          ),
        },
        reason: 'the end says the movie once, not a line a frame of it',
      );
      await tester.pumpAndSettle();
    });

    testWidgets('read again by the hand, it opens — and no frame of it that '
        'was asked before stays red', (tester) async {
      final (s, layer) = await placed(tester, FakeVideoBackend(frameCount: 24));
      await lookAt(tester, s, 0, backend: unread);
      await lookAt(tester, s, 3);
      final cel = celAt(s, layer, 0);
      expect(
        await tester.runAsync(() => s.unreadPictures.readAgain(cel)),
        isFalse,
        reason: 'nothing here reads it yet',
      );
      expect(redOf(s, layer), every);

      debugVideoDecodeBackend = FakeVideoBackend(frameCount: 24);
      expect(
        await tester.runAsync(() => s.unreadPictures.readAgain(cel)),
        isTrue,
      );
      expect(redOf(s, layer), isEmpty);
      await lookAt(tester, s, 0);
      expect(pictureAt(s, layer, 0), isNotNull);
      expect(s.layerStack.celsThatCannotBeReadAt(0), isEmpty);
      expect(s.layerStack.celsThatCannotBeReadAt(3), isEmpty);
      await tester.pumpAndSettle();
    });

    testWidgets('a row pointed at a movie that opens is red nowhere', (
      tester,
    ) async {
      final (s, layer) = await placed(tester, FakeVideoBackend(frameCount: 24));
      await lookAt(tester, s, 0, backend: unread);
      await lookAt(tester, s, 3);
      expect(redOf(s, layer), every, reason: '⛔premise');

      debugVideoDecodeBackend = FakeVideoBackend(frameCount: 24);
      final other = File('${tempDir.path}${Platform.pathSeparator}other.mov')
        ..writeAsBytesSync(standInMovieBytes);
      final relinked = layer.copyWith(
        mediaReference: layer.mediaReference!.copyWith(assetPath: other.path),
      );
      s.repository.replaceLayer(layer: relinked);
      await lookAt(tester, s, 0);

      expect(redOf(s, relinked), isEmpty);
      expect(pictureAt(s, relinked, 0), isNotNull);
      await tester.pumpAndSettle();
    });

    testWidgets('a movie that opens with one frame that does not decode is '
        'red at that frame alone', (tester) async {
      final reader = FakeVideoBackend(frameCount: 24)..held.add(2);
      final (s, layer) = await placed(tester, reader);
      for (final at in every) {
        await lookAt(tester, s, at);
      }

      expect(redOf(s, layer), [2]);
      expect((await theExportStopsAt(tester, s, 2)).cel, celAt(s, layer, 2));

      reader.held.clear();
      await lookAt(tester, s, 2);
      expect(redOf(s, layer), isEmpty, reason: 'it decodes now');
      await tester.pumpAndSettle();
    });

    testWidgets('the app does not open it again every two seconds', (
      tester,
    ) async {
      final (s, _) = await placed(tester, FakeVideoBackend(frameCount: 24));
      final reader = FakeVideoBackend(refusal: 'no decoder');
      await lookAt(tester, s, 0, backend: reader);
      final opened = reader.openedAt.length;
      expect(opened, greaterThan(0), reason: '⛔premise');
      final again = UnreadCelsReadAgain(
        noted: s.renderCaches.layerFrameImageCache.unreadable,
        stores: [s.renderCaches.brushFrameStore],
        unread: s.unreadPictures,
      );
      addTearDown(again.dispose);

      expect(again.isSet, isFalse);
      for (var pass = 0; pass < 3; pass += 1) {
        await tester.pump(const Duration(seconds: 2));
      }
      await lookAt(tester, s, 0);
      expect(reader.openedAt, hasLength(opened));
      await tester.pumpAndSettle();
    });
  });

  testWidgets('closing the session puts back every movie it opened — each '
      'to the reader that opened it', (tester) async {
    final reader = _Counting();
    debugVideoDecodeBackend = reader;
    final s = session();
    s.playbackRig.prerenderScheduler.beginInputHold();
    await place(tester, s);

    await tester.runAsync(() async {
      await patiently(s.movieCels.hydrate(s.requireActiveCut, 0));
      expect(reader.opened, hasLength(2), reason: 'the import, the canvas');
      // A token is its reader's: whoever answers for movies NOW did not
      // open this one, and must not be the one asked to close it.
      debugVideoDecodeBackend = FakeVideoBackend();
      s.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    expect(reader.closed.toSet(), reader.opened.toSet());
  });
}
