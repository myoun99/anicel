import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show ClipPathLayer, ClipRectLayer, TextureLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/rgba_color.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/app_kernels_ahead.dart'
    show debugLetTheAppGo, holdTheAppForItsEngine;
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/services/bitmap_tile_rgba.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart' show FrameGhosts;
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/selection_float_overlay.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/picture_writes.dart';
import 'package:anicel/src/ui/debug/playhead_trace.dart';
import 'package:anicel/src/ui/debug/press_trace.dart';
import 'package:anicel/src/ui/debug/screen_asked.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_shown_surface.dart';
import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/settle_async.dart';

/// 🚨★★★A SCREEN'S FRAME IS PUT UP ONCE THE GPU HAS FINISHED IT — the last
/// one up standing meanwhile — and the thread that builds the app's frames
/// waits for none of it.
///
/// 🗣️a-float-in-hand-draws-the-frame-as-it-stands-Q2 (유저 2026-11-12):
/// 「z로 직선 그을때나 같은 규칙. ui로서는 바로 작동하지만 정확함을 요구하는
/// 그림은 끝나는대로 준비함 … 어긋나는거 ok」 — the shape tool's law
/// (`LaidWhole`, I-69-Q4ⓒ), on a screen. ↩️Every frame waited for the GPU on
/// that thread: 🔬on the Surface Pro 11 ≈19 ms of a frame's 22, a float
/// dragged over the whole of S5 cut 352.
void main() {
  opensTheEnginesScreens();

  group('a screen\'s frames', () {
    const before = 3;
    const after = 4;
    final reportTo = FlutterError.onError;
    final reported = <FlutterErrorDetails>[];
    late GpuSurface surface;

    setUp(() {
      reported.clear();
      FlutterError.onError = reported.add;
      surface = shownSurfaceOf(4, 4);
    });
    tearDown(() {
      FlutterError.onError = reportTo;
      surface.free();
    });

    /// A screen on [surface] whose frames the GPU finishes as the test says
    /// — each frame's [gates] in order — and how it told it put one up.
    ({ScreenTexture screen, List<Completer<GpuWaited?>> gates, List<bool> told})
    aScreen() {
      final gates = <Completer<GpuWaited?>>[];
      final told = <bool>[];
      final screen = ScreenTexture.debugOnSurface(
        surface,
        id: before,
        nextId: after,
        done: () {
          final gate = Completer<GpuWaited?>();
          gates.add(gate);
          return gate.future;
        },
      )..putUp = ({required behind}) => told.add(behind);
      return (screen: screen, gates: gates, told: told);
    }

    test('a frame drawn is not shown till the GPU has finished it', () async {
      final (:screen, :gates, :told) = aScreen();
      var drawn = 0;

      screen.present((_) => drawn++);

      expect(drawn, 1);
      expect(screen.textureId.value, before, reason: 'the one before stands');
      expect(screen.showsAFrame, isFalse);
      expect(told, isEmpty);

      gates.single.complete();
      await pumpEventQueue();

      expect(screen.textureId.value, after);
      expect(screen.showsAFrame, isTrue);
      expect(told, [false], reason: 'nothing was asked for meanwhile');
    });

    test('🔬a frame put up is counted — one the GPU could not finish is '
        'not', () async {
      final (:screen, :gates, :told) = aScreen();
      final counted = ScreenTexture.upsCounted;
      final behind = ScreenTexture.upsBehindCounted;
      // Told to the inspector's presses as it is counted (F-748).
      var toThePresses = 0;
      PressTrace.pictureSink = () => toThePresses += 1;
      addTearDown(() => PressTrace.pictureSink = null);

      screen.present((_) {});
      expect(ScreenTexture.upsCounted, counted, reason: 'not up yet');
      gates.single.complete();
      await pumpEventQueue();

      expect(ScreenTexture.upsCounted, counted + 1);
      expect(told, [false], reason: '⛔premise: nothing asked for meanwhile');
      expect(ScreenTexture.upsBehindCounted, behind);

      screen.present((_) {});
      gates.last.completeError(GpuRefused('the GPU did not finish'));
      await pumpEventQueue();

      expect(ScreenTexture.upsCounted, counted + 1);
      expect(toThePresses, 1);
      expect(reported, hasLength(1));
    });

    // Each part loaded alone, and read against the two that were not: a
    // part that took another's time in with its own reads as long as it.
    group('🔬a frame put up is timed part by part', () {
      /// Keeps this thread, as a wait inside a call does.
      void held() {
        final since = Stopwatch()..start();
        while (since.elapsedMilliseconds < 60) {}
      }

      test('its draw is what the draw kept this thread for', () async {
        final (:screen, :gates, told: _) = aScreen();

        screen.present((_) => held());
        gates.single.complete();
        await pumpEventQueue();

        final up = ScreenTexture.upMicros.last;
        expect(up.draw, greaterThanOrEqualTo(60000));
        expect(up.finish, lessThan(up.draw));
        expect(up.show, lessThan(up.draw));
      });

      test('its finish is from its draw handed over to the GPU told '
          'done', () async {
        final (:screen, :gates, told: _) = aScreen();

        screen.present((_) {});
        await Future<void>.delayed(const Duration(milliseconds: 60));
        gates.single.complete();
        await pumpEventQueue();

        final up = ScreenTexture.upMicros.last;
        expect(up.finish, greaterThanOrEqualTo(40000));
        expect(up.draw, lessThan(up.finish));
        expect(up.show, lessThan(up.finish));
      });

      // 🔬Its finish told apart (🗣️관제 2026-11-24, card the-galaxy-tab-
      // canvas-went-slow-on-build-1095: 「FINISH 넷으로」): what the engine
      // said its wait stood in turn and in the driver, what was left till
      // this isolate heard, and the wait for the canvas's other pictures —
      // the four the whole of it.
      test('its finish is what its wait stood in turn and in the driver, '
          'what was left till it was heard, and the wait for the others — '
          'the four the whole of it', () async {
        final (:screen, :gates, told: _) = aScreen();

        screen.present((_) {});
        await Future<void>.delayed(const Duration(milliseconds: 60));
        gates.single.complete((queuedMicros: 7000, polledMicros: 20000));
        await pumpEventQueue();

        final up = ScreenTexture.upMicros.last;
        final went = up.went!;
        expect((went.queued, went.polled), (7000, 20000));
        expect(went.heard, greaterThanOrEqualTo(60000 - 27000 - 1000));
        expect(went.together, greaterThanOrEqualTo(0));
        expect(
          went.queued + went.polled + went.heard + went.together,
          up.finish,
        );
      });

      test('where the engine kept no word of its wait, its finish is told '
          'apart into none', () async {
        final (:screen, :gates, told: _) = aScreen();

        screen.present((_) {});
        gates.single.complete();
        await pumpEventQueue();

        expect(ScreenTexture.upMicros.last.went, isNull);
      });

      test('its show is what the hand to Flutter kept this thread '
          'for', () async {
        final (:screen, :gates, told: _) = aScreen();
        screen.textureId.addListener(held);

        screen.present((_) {});
        gates.single.complete();
        await pumpEventQueue();

        final up = ScreenTexture.upMicros.last;
        expect(up.show, greaterThanOrEqualTo(60000));
        expect(up.draw, lessThan(up.show));
        expect(up.finish, lessThan(up.show));
      });
    });

    test('🚨asked for while one is on the GPU, nothing is drawn — once that '
        'one is up the asker is told it is behind, and draws the newest '
        'where it presents again', () async {
      final (:screen, :gates, :told) = aScreen();
      final drawn = <String>[];
      final behind = ScreenTexture.upsBehindCounted;

      screen.present((_) => drawn.add('first'), drawnFor: 'first');
      screen.present((_) => drawn.add('second'), drawnFor: 'second');
      screen.present((_) => drawn.add('third'), drawnFor: 'third');

      expect(drawn, ['first'], reason: 'one frame on the GPU at a time');
      gates.single.complete();
      await pumpEventQueue();

      expect(told, [true]);
      expect(
        ScreenTexture.upsBehindCounted,
        behind + 1,
        reason: '🔬counted, for the frame statistics',
      );
      expect(screen.shownFor, 'first', reason: 'what is up is what was drawn');
      screen.present((_) => drawn.add('newest'), drawnFor: 'newest');
      expect(drawn, ['first', 'newest']);
    });

    test('a frame the GPU could not finish leaves the one before it up, by '
        'name — and the next asked for is drawn', () async {
      final (:screen, :gates, :told) = aScreen();
      var drawn = 0;
      final failure = GpuRefused('the GPU did not finish within 30s');

      screen.present((_) => drawn++);
      gates.single.completeError(failure);
      await pumpEventQueue();

      expect(screen.textureId.value, before);
      expect(reported.map((details) => details.exception), [failure]);
      expect(told, [false]);
      screen.present((_) => drawn++);
      expect(drawn, 2);
    });

    test('a frame the GPU could not finish, another asked for meanwhile, '
        'tells the asker it is behind', () async {
      final (:screen, :gates, :told) = aScreen();
      screen.present((_) {});
      screen.present((_) {});

      gates.single.completeError(GpuRefused('the graphics device is gone'));
      await pumpEventQueue();

      expect(told, [true]);
    });

    test('freed while a frame is on the GPU, it is put up nowhere', () async {
      final (:screen, :gates, :told) = aScreen();
      screen.present((_) {});

      unawaited(screen.free());
      gates.single.complete();
      await pumpEventQueue();

      expect(told, isEmpty);
    });

    test('freed while a frame is on the GPU that it cannot finish, nothing '
        'is told of it — but the failure is reported by name', () async {
      final (:screen, :gates, :told) = aScreen();
      final failure = GpuRefused('the graphics device is gone');
      screen.present((_) {});

      unawaited(screen.free());
      gates.single.completeError(failure);
      await pumpEventQueue();

      expect(told, isEmpty);
      expect(reported.map((details) => details.exception), [failure]);
    });

    // A show is handed to the engine unwaited (`GpuScreen.showStack`), and
    // what refused it is told to the first done its thread asks after it:
    // the screen asks its own in the turn it drew (the-ui-thread-never-
    // enters-the-driver B1-a, 2026-11-15).
    test('🚨a frame whose show the engine refused is reported by the '
        'screen that drew it — not by who asks the engine next', () async {
      final screen = ScreenTexture.debugOnSurface(
        surface,
        done: appGpuEngine.done,
      );
      // Shown before anything is composed on it: refused by name.
      final shown = GpuScreen(appGpuComposite, (0, 0, 4, 4));
      addTearDown(shown.free);
      Future<void>? next;

      screen.present((target) {
        GpuScreen.showStack(appGpuComposite, target, [
          GpuShowScreen(
            shown,
            inverse: const [1, 0, 0, 1, 0, 0],
            sampling: GpuSampling.nearest,
          ),
        ], rects: [(0, 0, 4, 4)]);
        // Who asks the engine next: in this turn, once the screen's is.
        scheduleMicrotask(() => next = appGpuEngine.done());
      });
      await pumpEventQueue();

      await expectLater(next, completes);
      expect(
        reported.map((details) => '${details.exception}'),
        [contains('shown before anything is composed')],
      );
      expect(screen.showsAFrame, isFalse, reason: 'nothing put up');
    });
  });

  // On an engine of the test's own: a device that is gone is gone for its
  // process, and the app has one.
  group('the engine says when the GPU is done', () {
    late GpuEngine engine;
    setUp(() => engine = GpuEngine.onFirstAdapter());
    tearDown(() => engine.close());

    test('with no wait for it here', () async {
      final waits = debugWaitsHere;

      await engine.done();

      expect(debugWaitsHere, waits);
    });

    // 🔬With how its wait went (`GpuWaited`): what it stood in turn on
    // the engine's thread behind what was handed there before it — what a
    // screen's finish says apart from the driver's poll (`ScreenFinish`).
    test("with how its wait went: the turn it stood behind on the engine's "
        'thread', () async {
      final stand = engine.debugStandHold();
      final waiting = engine.done();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(stand.letGo(), isTrue, reason: '⛔premise: it stood till let go');

      final waited = await waiting;

      expect(waited, isNotNull, reason: 'the engine keeps word of its wait');
      expect(waited!.queuedMicros, greaterThanOrEqualTo(250000));
      expect(waited.polledMicros, lessThan(waited.queuedMicros));
    });

    test('a device gone is told by name', () async {
      engine.debugLose();

      await expectLater(
        engine.done(),
        throwsA(
          isA<GpuRefused>().having(
            (refused) => refused.message,
            'message',
            contains('gone'),
          ),
        ),
      );
    });
  });

  test('🚨a wait on an engine closed meanwhile is told so by name, reading '
      'nothing of the engine gone', () async {
    final engine = GpuEngine.onFirstAdapter()..debugLose();
    await expectLater(
      engine.done(),
      throwsA(isA<GpuRefused>()),
      reason: '⛔premise: the device is gone, and a wait says so',
    );
    // Told after the engine has closed, whenever its thread tells it: the
    // isolate goes on to the close before it reads a word it was told.
    final ending = engine.done();
    engine.close();

    await expectLater(
      ending,
      throwsA(
        isA<GpuRefused>().having(
          (refused) => refused.message,
          'message',
          contains('closed'),
        ),
      ),
    );
  });

  group('a canvas', () {
    const canvasSize = CanvasSize(
      width: defaultCelTileSize,
      height: defaultCelTileSize,
    );
    const viewSize = Size(defaultCelTileSize * 1.0, defaultCelTileSize * 1.0);
    final red = RgbaColor(r: 255, g: 0, b: 0, a: 255);
    final blue = RgbaColor(r: 0, g: 0, b: 255, a: 255);
    final screen = GlobalKey();
    const key = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('c'),
      layerId: LayerId('l'),
      pictureId: PictureId.first(FrameId('f')),
    );
    final picture = (
      cut: Cut(
        id: key.cutId,
        name: 'c',
        duration: 1,
        canvasSize: canvasSize,
        layers: const [],
      ),
      frameIndex: 0,
      paintPaper: false,
      ghosts: FrameGhosts.none,
    );
    final nodes = [
      const CompositeLeaf<CanvasStackRow>(
        CanvasActiveLayerRow(opacity: 1, frameKey: key),
      ),
    ];

    BitmapSurface solid(RgbaColor color) => BitmapSurface(
      canvasSize: canvasSize,
      tileSize: defaultCelTileSize,
      tiles: {
        TileCoord(x: 0, y: 0): writeRgbaColorToBitmapTile(
          tile: BitmapTile.blank(size: defaultCelTileSize),
          x: 0,
          y: 0,
          color: color,
        ),
      },
    );

    BitmapSurfacePainter painterOf(BitmapSurface surface) =>
        BitmapSurfacePainter(
          surface: surface,
          showTransparentBackground: false,
        );

    /// The canvas standing on [nodes] — the cel [key] keeps blue at the
    /// corner, or [cel] — over [float], in a box of [size], once its
    /// picture is made: answers how the same canvas is seen through another
    /// view.
    ///
    /// On a [canvas] — its clock and what its pictures go up together by —
    /// where one is named: the frame carrying its overlays where it
    /// [carries] them, and a second picture of it beside where [beside].
    /// Seen through a camera's view under the panel's own where a step
    /// names one (`camera`).
    Future<
      Future<void> Function(
        CanvasViewport view, {
        bool? carry,
        CanvasViewport? camera,
      })
    >
    standOver(
      WidgetTester tester,
      SelectionFloatOverlay float, {
      Size size = viewSize,
      ({PictureUpView view, PicturesUpTogether together})? canvas,
      bool carries = true,
      bool beside = false,
      CanvasSize? cutAtCanvas,
      BitmapSurface? cel,
    }) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final held = cel ?? solid(blue);
      final cels = BrushFrameStore();
      keepInAFile(cels, {key: held});
      final images = LayerFrameImageCache(frameStore: cels);
      addTearDown(images.dispose);
      final store = aStoreOfPictures();
      addTearDown(store.dispose);
      final run = runOver(
        images,
        store,
        canvasSize: canvasSize,
        stackOf: (_) => nodes,
      );
      final LiveRows live = (
        activeSurfacePainter: painterOf(held),
        floatOverlay: float,
        liftedRows: const {},
      );
      Widget onTheCanvas(Widget pictures) => canvas == null
          ? pictures
          : PictureUpViewScope(
              view: canvas.view,
              together: canvas.together,
              child: pictures,
            );
      Widget seenThrough(
        CanvasViewport view, {
        bool? carry,
        CanvasViewport? camera,
      }) {
        final frame = standingOn(
          run,
          key: const ValueKey<String>('frame'),
          picture: picture,
          nodes: nodes,
          viewport: camera ?? view,
          live: live,
          cutAtCanvas: cutAtCanvas,
          carriesTheOverlays: carry ?? carries,
          panelsView: camera == null ? null : view,
        );
        return onAScreen(
          screen,
          size: size,
          under: const Color(0xFF00FF00),
          view: onTheCanvas(
            beside
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      frame,
                      FramePictureView(
                        key: const ValueKey<String>('beside'),
                        run: run,
                        picture: picture,
                        nodes: nodes,
                        viewport: view,
                        landing: PictureLanding.fitted,
                        laysWhatItMisses: true,
                        wholeFrames: false,
                      ),
                    ],
                  )
                : frame,
          ),
        );
      }

      await tester.pumpWidget(seenThrough(CanvasViewport()));
      final shown = run.pictures.keyOfStack(nodes, picture);
      expect(
        await settleAsync(tester, () => store.bytesOf(shown) != null),
        isTrue,
        reason: 'LIVENESS: the frame\'s picture is made',
      );
      await lendBothClocks(tester, rounds: 2);
      return (view, {carry, camera}) =>
          tester.pumpWidget(seenThrough(view, carry: carry, camera: camera));
    }

    SelectionFloatPaint redAt(double at) => SelectionFloatPaint(
      surface: painterOf(solid(red)),
      surfaceOffset: CanvasPoint(x: at, y: at),
    );

    bool redOn(Shot shot, int at) => shot.rgba[(at * shot.width + at) * 4] > 200;

    /// Every screen the canvas opens is on a surface of its own, each frame
    /// drawn on it put up once [done] has ended — as the app's are.
    void screensFinishedBy(Future<GpuWaited?> Function() done) {
      final opener = debugOpenEngineScreen;
      addTearDown(() => debugOpenEngineScreen = opener);
      debugOpenEngineScreen = (_, width, height) async {
        final surface = shownSurfaceOf(width, height);
        final id = shownScreens.length + 1;
        shownScreens[id] = surface;
        return ScreenTexture.debugOnSurface(surface, id: id, done: done);
      };
    }

    /// Every screen the canvas opens draws its frames on three surfaces
    /// in turn, each shown by an id of its own — as the app's are
    /// (`ScreenTurns`).
    void screensOnThreeInTurn() {
      final opener = debugOpenEngineScreen;
      addTearDown(() => debugOpenEngineScreen = opener);
      debugOpenEngineScreen = (_, width, height) async {
        final surfaces = <int, GpuSurface>{};
        for (var turn = 0; turn < 3; turn++) {
          final id = shownScreens.length + 1;
          surfaces[id] = shownScreens[id] = shownSurfaceOf(width, height);
        }
        return ScreenTexture.debugInTurn(surfaces);
      };
    }

    /// Where each layer a screen is shown by from here on was laid, in
    /// the order they were — shown as the app shows them, read back by
    /// none.
    List<Rect> layersLaid() {
      final laid = <Rect>[];
      final shows = debugLayerOfScreen;
      addTearDown(() => debugLayerOfScreen = shows);
      debugLayerOfScreen =
          ({required rect, required textureId, required filterQuality}) {
            laid.add(rect);
            return TextureLayer(
              rect: rect,
              textureId: textureId,
              filterQuality: filterQuality,
            );
          };
      return laid;
    }

    /// The GPU finishing each frame at once till [hold] is called, then
    /// as the test opens each frame's gate, in order.
    ({List<Completer<GpuWaited?>> gates, void Function() hold}) aGpuHeld() {
      var holding = false;
      final gates = <Completer<GpuWaited?>>[];
      screensFinishedBy(() {
        if (!holding) {
          return Future.value();
        }
        gates.add(Completer<GpuWaited?>());
        return gates.last.future;
      });
      return (gates: gates, hold: () => holding = true);
    }

    // 🗣️유저 2026-11-22 (card the-first-stroke-after-a-file-opens-comes-
    // late): 「스트로크 첫부분 항상멈칫」. A zoom leaves each of the three
    // surfaces holding a frame through a camera of its own; at rest, two
    // of them hold frames through cameras gone, and the two frames after —
    // a hand's first — are drawn on those. ↩️Each drew all the view holds
    // (🔬Surface Pro 11, 2026-12-01: 2992 × 1998 texels for a stroke's
    // first step after a notch of zoom, 491 × 288 for the next stroke's).
    testWidgets('🚨the frames after a zoom, each on a surface that holds a '
        'frame through a camera gone, take the frame drawn last and draw '
        'what moved alone', (tester) async {
      screensOnThreeInTurn();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      // A cel with ink a tile past the page's far corner: the world its
      // frame holds reaches past where the float is carried, and stays as
      // it is at each step — a float carried past it makes the screen
      // again, all of it (`EngineStackScreen._screenOver`).
      final past = solid(blue);
      final reaching = past.copyWith(
        tiles: {
          ...past.tiles,
          TileCoord(x: 1, y: 1): past.tiles[TileCoord(x: 0, y: 0)]!,
        },
      );
      final seenThrough = await standOver(tester, float, cel: reaching);
      // A frame a zoom, each through a camera of its own: one on each of
      // the three.
      var view = (columns: 0, rows: 0);
      for (final zoom in [1.25, 1.5, 2.0]) {
        ScreenAsked.forget();
        await seenThrough(CanvasViewport(zoom: zoom));
        final whole = ScreenAsked.last;
        view = (columns: whole?.columns ?? 0, rows: whole?.rows ?? 0);
        expect(
          (whole?.moved, whole?.texels),
          (null, view.columns * view.rows),
          reason: '⛔premise: the frame of the zoom to $zoom draws all the '
              'view holds',
        );
      }
      ScreenAsked.forget();
      await tester.pump();
      expect(
        ScreenAsked.last,
        isNull,
        reason: '⛔premise: at rest, no frame — two of the three hold '
            'frames through cameras gone',
      );
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      MeasurementMode.debugWindow.value = true;
      final before = PictureWrites.counted.inPlace;

      // At rest, a hand: a float taken up and carried, a frame a step —
      // one float, so each step tells where it moved (a new one each step
      // is known nowhere, and the frame drawn as it stands).
      final carried = painterOf(solid(red));
      final moved = <(int, int)?>[];
      for (final at in [0.0, 1.0, 2.0]) {
        ScreenAsked.forget();
        float.value = SelectionFloatPaint(
          surface: carried,
          surfaceOffset: CanvasPoint(x: at, y: at),
        );
        await tester.pump();
        final asked = ScreenAsked.last;
        expect(asked, isNotNull, reason: 'a frame, the float at $at');
        moved.add(asked!.moved);
        expect(
          asked.columns <= view.columns && asked.rows <= view.rows,
          isTrue,
          reason: 'the step at $at drew past what the view holds — the '
              'rest the zooms left',
        );
      }

      expect(
        PictureWrites.counted.inPlace - before,
        3,
        reason: '⛔premise: each step went into the picture where it moved',
      );
      expect(
        moved,
        [(0, 0), (0, 0), null],
        reason: 'two taken from the frame before, by nothing — the third '
            'holds its own',
      );
      final shot = await shotOf(tester, screen);
      expect(
        [redOn(shot, 0), redOn(shot, 4)],
        [false, true],
        reason: 'the frame up is the last step\'s: the float at 2, twice '
            'the size',
      );
    });

    // 🗣️유저 2026-11-15 (card a-pan-moves-the-overlays-before-the-canvas):
    // 「캔버스 화면 팬으로 움직일때 카메라 오버레이? 위젯이랑 캔버스랑
    // 어긋나거든? … 이런 캔버스에 보이는건 동일하게 했으면좋겟는데」 — what
    // Flutter draws over the picture is drawn for the view as it stands,
    // every frame; the frame up is laid where it was drawn for, a pan away.
    testWidgets('🚨a pan moves the frame up with the view, drawing nothing '
        'while the frame drawn last serves it — and past that, the frame '
        'that comes up stands where it was drawn for', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final seenThrough = await standOver(tester, float);
      final laid = layersLaid();
      await seenThrough(CanvasViewport());
      await tester.pump();
      // Its pan's first step draws the rest of its texture (the pin after
      // this one): from that frame on, the frame drawn last serves.
      await seenThrough(CanvasViewport(panX: 1));
      await tester.pump();
      // Where a frame drawn for the view as it stands is laid.
      final home = laid.last;
      expect(
        home.left < 0 && home.top < 0,
        isTrue,
        reason: '⛔premise: the screen holds room before the box — $home',
      );
      expect(
        home.right > viewSize.width && home.bottom > viewSize.height,
        isTrue,
        reason: '⛔premise: and past it — $home',
      );
      hold();

      // Within what the screen spares of its box.
      await seenThrough(CanvasViewport(panX: 11, panY: 6));
      expect(gates, isEmpty, reason: 'a pan the frame up serves drew one');
      expect(
        laid.last,
        home.shift(const Offset(10, 6)),
        reason: 'the frame up did not move with the view',
      );

      // Past it — as far as the frame up still holds the box's corner.
      final far = -home.left;
      await seenThrough(CanvasViewport(panX: 1 + far, panY: 6));
      expect(gates, hasLength(1), reason: 'the next frame is asked for');
      expect(
        laid.last,
        home.shift(Offset(far, 6)),
        reason: 'what is up moves on with the view meanwhile',
      );

      await seenThrough(CanvasViewport(panX: 1 + far + 20, panY: 6));
      expect(gates, hasLength(1), reason: 'the frame on the GPU serves it');
      expect(laid.last, home.shift(Offset(far + 20, 6)));

      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(gates, hasLength(1), reason: 'a frame up that serves drew one');
      expect(
        laid.last,
        home.shift(const Offset(20, 0)),
        reason: 'the frame drawn a step back stands a step from the view',
      );
    });

    // card the-playhead-cell-draws-a-frame-or-two-behind-the-camera-view-
    // in-playback (관제 12-15): what a screen shows is the frame up on it,
    // which is the one asked for only once the GPU has finished it — the
    // playhead trace hears both at each paint, and nothing while the debug
    // window is down.
    testWidgets('🔬the playhead trace hears each paint\'s frame asked and the '
        'one up — behind it till the GPU has finished it', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      PlayheadTrace.debugReset();
      addTearDown(PlayheadTrace.debugReset);
      MeasurementMode.debugWindow.value = false;
      final seenThrough = await standOver(tester, float);
      expect(PlayheadTrace.debugScreensPainted, isEmpty, reason: '⛔down');

      MeasurementMode.debugWindow.value = true;
      (int, int) lastPaint() {
        final [..., asked, up] = PlayheadTrace.debugScreensPainted.last
            .split(':');
        return (int.parse(asked), int.parse(up));
      }

      hold();
      await seenThrough(CanvasViewport(zoom: 0.5));
      expect(gates, hasLength(1), reason: '⛔premise: a frame was asked');
      final (asked, up) = lastPaint();
      expect(up, lessThan(asked), reason: 'the frame before stands');

      // A run plays: what goes up is written as it goes (`U`), on the
      // screen the paints name.
      PlayheadNow playing() =>
          (playing: true, dragged: false, head: 0, cutFrame: 0, whole: true, dropped: 0);
      PlayheadTrace.follow(playing);
      addTearDown(() => PlayheadTrace.unfollow(playing));
      final screen = PlayheadTrace.debugScreensPainted.last.split(':').first;
      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(lastPaint(), (asked, asked), reason: 'up once it is finished');
      final ups = [
        for (final line in PlayheadTrace.debugGathered.split('\n'))
          if (line.split('\t') case ['U', _, final on, final number, ...]
              when on == screen)
            int.parse(number),
      ];
      expect(ups, [asked], reason: 'its number, on the screen painted');
    });

    // 검증/메인PC 12-16: the window's half of what holds a frame going up
    // back had no run to see it — a gate asking the run alone wrote a `U`
    // line each frame up into a buffer nothing empties with the window
    // down, for as long as the run played.
    testWidgets('⛔with the window down, a run playing writes nothing of a '
        'frame going up', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      PlayheadTrace.debugReset();
      addTearDown(PlayheadTrace.debugReset);
      MeasurementMode.debugWindow.value = false;
      PlayheadNow playing() =>
          (playing: true, dragged: false, head: 0, cutFrame: 0, whole: true, dropped: 0);
      PlayheadTrace.follow(playing);
      addTearDown(() => PlayheadTrace.unfollow(playing));
      final seenThrough = await standOver(tester, float);

      hold();
      await seenThrough(CanvasViewport(zoom: 0.5));
      expect(gates, hasLength(1), reason: '⛔premise: a frame was asked');
      gates.last.complete();
      await tester.pump();
      await tester.pump();

      expect(PlayheadTrace.debugGathered, isEmpty);
    });

    testWidgets('🔬…and a frame goes up written by the number it was asked '
        'by, with a newer one asked meanwhile', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      PlayheadTrace.debugReset();
      addTearDown(PlayheadTrace.debugReset);
      MeasurementMode.debugWindow.value = true;
      PlayheadNow playing() =>
          (playing: true, dragged: false, head: 0, cutFrame: 0, whole: true, dropped: 0);
      PlayheadTrace.follow(playing);
      addTearDown(() => PlayheadTrace.unfollow(playing));
      final seenThrough = await standOver(tester, float);
      int lastAsked() {
        final [..., asked, _] = PlayheadTrace.debugScreensPainted.last
            .split(':');
        return int.parse(asked);
      }

      hold();
      await seenThrough(CanvasViewport(zoom: 0.5));
      final first = lastAsked();
      await seenThrough(CanvasViewport(zoom: 0.25));
      expect(lastAsked(), greaterThan(first), reason: '⛔premise: a newer');
      PlayheadTrace.debugReset();
      gates.first.complete();
      await tester.pump();
      await tester.pump();

      final ups = [
        for (final line in PlayheadTrace.debugGathered.split('\n'))
          if (line.split('\t') case ['U', _, _, final number, ...])
            int.parse(number),
      ];
      expect(ups, isNotEmpty, reason: '⛔premise: one went up');
      expect(ups.first, first, reason: 'the one finished, not the newest');
      for (final gate in gates.skip(1)) {
        gate.complete();
      }
      await tester.pump();
      await tester.pump();
    });

    // 🚨camera-view-playback-flashes-the-previous-frame (검증/서피스
    // 2026-12-12): a run through the camera pans the camera's view and not
    // the panel's, and what a frame is laid with on its texture — the
    // camera's frame, the tags riding the shot — is laid through the
    // panel's. Moved by the camera's pan till the next frame was up, the
    // frame and the tags stood a camera's step off for that refresh.
    testWidgets('🚨a frame seen through a camera stands where it was drawn '
        'while the camera moves, till the next is up — and moves with a pan '
        'of the panel\'s, the camera with it', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final seenThrough = await standOver(tester, float);
      final laid = layersLaid();
      final panel = CanvasViewport();
      await seenThrough(panel, camera: CanvasViewport());
      await tester.pump();
      await seenThrough(panel, camera: CanvasViewport(panX: 1));
      await tester.pump();
      // Where a frame drawn for the camera's view as it stands is laid.
      final home = laid.last;
      hold();

      await seenThrough(panel, camera: CanvasViewport(panX: 11, panY: 6));
      expect(
        gates,
        hasLength(1),
        reason: '⛔premise: a move of the camera\'s is served by no frame '
            'drawn before it — the next is asked for',
      );
      expect(
        laid.last,
        home,
        reason: 'the frame up moved with the camera — and what is laid '
            'with it through the panel\'s view a camera\'s step off',
      );

      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(
        laid.last,
        home,
        reason: 'the frame drawn for the camera\'s view stands where that '
            'view lays it',
      );

      await seenThrough(
        CanvasViewport(panX: 5),
        camera: CanvasViewport(panX: 16, panY: 6),
      );
      expect(
        gates,
        hasLength(1),
        reason: 'a pan of the panel\'s the frame up serves drew one',
      );
      expect(
        laid.last,
        home.shift(const Offset(5, 0)),
        reason: 'the frame up moves with the panel\'s pan',
      );
    });

    // 🚨A FRAME THROUGH ANOTHER CAMERA DRAWS WHAT THE BOX HOLDS ALONE — the
    // box and the margin a pan spares on every side
    // (`EngineStackScreen.show`'s `holding`) —, so the frame drawn last
    // serves no pan of it: the pan's first step asks for the frame that
    // draws the rest, what is up moving on with the view within that
    // margin meanwhile, and from that frame on the frame drawn last serves.
    // 🔬A zoom's frame drew all of the Galaxy Tab's 3584 × 2560 texels for
    // a view of 2960 × 1848 (card the-galaxy-tab-canvas-went-slow-on-
    // build-1095).
    testWidgets('a frame through another camera draws what the box holds '
        'alone: the first step of a pan after it draws the rest, and the '
        'frame drawn last serves the pan from that one on', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      addTearDown(ScreenAsked.forget);
      final seenThrough = await standOver(tester, float);
      final laid = layersLaid();
      ScreenAsked.forget();
      await seenThrough(CanvasViewport(zoom: 0.5));
      await tester.pump();
      final home = laid.last;
      final (width, height) = (viewSize.width.ceil(), viewSize.height.ceil());
      expect(
        (ScreenAsked.last?.columns, ScreenAsked.last?.rows),
        (width + 2 * 128, height + 2 * 128),
        reason: 'the box and the margin a pan spares on every side alone',
      );
      hold();

      await seenThrough(CanvasViewport(zoom: 0.5, panX: 10, panY: 6));
      expect(gates, hasLength(1), reason: 'the rest is asked for');
      expect(
        laid.last,
        home.shift(const Offset(10, 6)),
        reason: 'what is up moves on with the view meanwhile',
      );
      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(laid.last, home, reason: 'the frame that came up');

      await seenThrough(CanvasViewport(zoom: 0.5, panX: 30, panY: 6));
      expect(gates, hasLength(1), reason: 'the frame drawn last serves it');
      expect(laid.last, home.shift(const Offset(20, 0)));
    });

    // 🗣️유저 2026-12-04 (card the-start-of-every-stroke-stalls-on-the-
    // galaxy-tab): 「갤탭 1106 아직도 스트로크 첫부분 멈칫해서 느린거
    // 아직도해결안됫는데」. 🔬Build 1106 (검증/메인PC, 12-03): the first step
    // of the first stroke after the app opened drew 3.1M texels every
    // time, 36–76 ms of the Galaxy Tab's GPU — the rest a fit's frame left.
    testWidgets('🚨the steps after a frame through another camera draw what '
        'they changed alone — the rest waits for a pan, whose first step '
        'draws it', (tester) async {
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      addTearDown(ScreenAsked.forget);
      // Ink a tile past the page's far corner, as above: the float carried
      // within the world the frame holds makes none of it again.
      final past = solid(blue);
      final seenThrough = await standOver(
        tester,
        float,
        cel: past.copyWith(
          tiles: {
            ...past.tiles,
            TileCoord(x: 1, y: 1): past.tiles[TileCoord(x: 0, y: 0)]!,
          },
        ),
      );
      ScreenAsked.forget();
      await seenThrough(CanvasViewport(zoom: 0.5));
      await tester.pump();
      final view = ScreenAsked.last!;
      expect(
        view.texels,
        view.columns * view.rows,
        reason: '⛔premise: the zoom\'s frame drew what the view holds',
      );

      // A hand at work: one float carried, each step written into the
      // picture where it moved.
      final carried = painterOf(solid(red));
      for (final at in [0.0, 1.0, 2.0]) {
        ScreenAsked.forget();
        float.value = SelectionFloatPaint(
          surface: carried,
          surfaceOffset: CanvasPoint(x: at, y: at),
        );
        await tester.pump();
        final step = ScreenAsked.last;
        expect(step, isNotNull, reason: '⛔premise: a frame, the float at $at');
        expect(
          step!.columns <= view.columns && step.rows <= view.rows,
          isTrue,
          reason: 'the step at $at drew the rest the zoom\'s frame left',
        );
        expect(
          step.texels,
          lessThan(view.texels),
          reason: '⛔premise: the step at $at changed less than the view',
        );
      }

      ScreenAsked.forget();
      await seenThrough(CanvasViewport(zoom: 0.5, panX: 10, panY: 6));
      await tester.pump();
      await tester.pump();
      final pan = ScreenAsked.last;
      expect(pan, isNotNull, reason: 'the pan\'s first step drew none');
      expect(
        pan!.columns * pan.rows,
        greaterThan(view.columns * view.rows),
        reason: 'and drew no rest',
      );
    });

    // And what changed past the box and its margin waits for that pan with
    // the rest: a step there draws nothing — no rect, an empty one least.
    testWidgets('a step that changed nothing the box holds draws nothing',
        (tester) async {
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      addTearDown(ScreenAsked.forget);
      final past = solid(blue);
      // A box small within its texture: the rest a zoom's frame leaves
      // reaches past its margin.
      final seenThrough = await standOver(
        tester,
        float,
        size: const Size(16, 16),
        cel: past.copyWith(
          tiles: {
            ...past.tiles,
            TileCoord(x: 1, y: 1): past.tiles[TileCoord(x: 0, y: 0)]!,
          },
        ),
      );
      await seenThrough(CanvasViewport(zoom: 0.5));
      await tester.pump();

      final carried = painterOf(solid(red));
      Future<ScreenAsk?> carriedTo(double x, double y) async {
        float.value = null;
        await tester.pump();
        ScreenAsked.forget();
        float.value = SelectionFloatPaint(
          surface: carried,
          surfaceOffset: CanvasPoint(x: x, y: y),
        );
        await tester.pump();
        return ScreenAsked.last;
      }

      for (final (x, y) in [(500.0, 0.0), (0.0, 500.0)]) {
        expect(
          await carriedTo(x, y),
          isNull,
          reason: 'the step at ($x, $y) drew what the box holds none of',
        );
      }
      expect(
        await carriedTo(0, 0),
        isNotNull,
        reason: '⛔premise: a step that changed what the box holds draws',
      );
    });

    testWidgets('a view turned draws every step of a pan: it pans by parts '
        'of a pixel, and a frame moved by whole ones would stand off what '
        'is drawn over it', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final seenThrough = await standOver(tester, float);
      await seenThrough(CanvasViewport(rotationDegrees: 30));
      await tester.pump();
      hold();

      await seenThrough(
        CanvasViewport(rotationDegrees: 30, panX: 10.4, panY: 6),
      );

      expect(gates, hasLength(1));
    });

    // A texture's sides are rounded up a step (`EngineScreenTexture`):
    // a box of 128 has room on one of 512 whether it asks for any or not.
    testWidgets('the screen holds room about a box whose sides are a whole '
        'step of its texture\'s', (tester) async {
      const box = Size(512, 512);
      final laid = layersLaid();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);

      await standOver(tester, float, size: box);
      await tester.pump();

      final home = laid.last;
      expect(home.left < 0 && home.top < 0, isTrue, reason: '$home');
      expect(
        home.right > box.width && home.bottom > box.height,
        isTrue,
        reason: '$home',
      );
    });

    testWidgets('a zoom since the frame up was drawn moves it nowhere: it '
        'stands as drawn till the next is up', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final seenThrough = await standOver(tester, float);
      final laid = layersLaid();
      await seenThrough(CanvasViewport());
      await tester.pump();
      final home = laid.last;
      hold();

      await seenThrough(CanvasViewport(zoom: 2, panX: 10, panY: 6));

      expect(gates, hasLength(1), reason: '⛔premise: the step is on the GPU');
      expect(laid.last, home);
    });

    testWidgets('what a pan shows is the picture through the view, the '
        'screen\'s room past the box shown nowhere', (tester) async {
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final seenThrough = await standOver(tester, float);
      bool blueAt(Shot shot, int x, int y) {
        final at = (y * shot.width + x) * 4;
        return shot.rgba[at + 2] > 200 && shot.rgba[at + 1] < 50;
      }

      final stood = await shotOf(tester, screen);
      expect(
        blueAt(stood, 0, 0) && !blueAt(stood, 1, 1),
        isTrue,
        reason: 'drawn with room about it, the view\'s corner is the box\'s',
      );

      await seenThrough(CanvasViewport(panX: 10, panY: 6));
      await tester.pump();

      final shot = await shotOf(tester, screen);
      expect(blueAt(shot, 10, 6), isTrue, reason: 'the cel\'s corner, panned');
      expect(blueAt(shot, 0, 0), isFalse, reason: 'it stood where it was');
      expect(blueAt(shot, 11, 7), isFalse, reason: 'one pixel of it alone');
    });

    /// A canvas's clock and what its pictures go up together by, and how
    /// many times the clock has told what is drawn over it.
    ({
      ({PictureUpView view, PicturesUpTogether together}) canvas,
      int Function() told,
    })
    aCanvas() {
      final view = PictureUpView();
      addTearDown(view.dispose);
      var told = 0;
      view.addListener(() => told++);
      return (
        canvas: (view: view, together: PicturesUpTogether()),
        told: () => told,
      );
    }

    // 🗣️a-pan-moves-the-overlays-before-the-canvas-Q1 (유저 2026-11-15):
    // 「(다) 오버레이를 그림에 맞춰 늦춘다」 — what is drawn over the canvas is
    // drawn through the view its frame up stands at ([PictureUpView]).
    testWidgets('🚨through a zoom what is drawn over the canvas stands at the '
        'view the frame up was drawn for — and moves on with the frame that '
        'comes up, told as it does', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final (:canvas, :told) = aCanvas();
      final seenThrough = await standOver(tester, float, canvas: canvas);
      final home = CanvasViewport();
      await seenThrough(home);
      await tester.pump();
      expect(canvas.view.standing(home), home, reason: '⛔premise');
      hold();
      final toldBefore = told();

      final zoomed = CanvasViewport(zoom: 2, panX: 10, panY: 6);
      await seenThrough(zoomed);
      expect(gates, hasLength(1), reason: '⛔premise: the step is on the GPU');
      expect(canvas.view.standing(zoomed), home);
      expect(told(), toldBefore, reason: 'nothing came up');

      gates.last.complete();
      await tester.pump();
      expect(canvas.view.standing(zoomed), zoomed);
      expect(told(), toldBefore + 1, reason: 'the frame that came up');
    });

    testWidgets('a pan the frame up serves moves what is drawn over the '
        'canvas at once, by the whole pixels it moves the frame by', (
      tester,
    ) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final (:canvas, told: _) = aCanvas();
      final seenThrough = await standOver(tester, float, canvas: canvas);
      final laid = layersLaid();
      await seenThrough(CanvasViewport());
      await tester.pump();
      // On the frame its pan's first step drew, which holds all of its
      // texture (`EngineStackScreen.show`'s `holding`).
      await seenThrough(CanvasViewport(panX: 1));
      await tester.pump();
      final home = laid.last;
      hold();

      final panned = CanvasViewport(panX: 11.4, panY: 6);
      await seenThrough(panned);

      expect(gates, isEmpty, reason: '⛔premise: the frame up serves it');
      expect(canvas.view.standing(panned), CanvasViewport(panX: 11, panY: 6));
      expect(laid.last, home.shift(const Offset(10, 6)));
    });

    // 🗣️F-601 (유저 2026-11-16): 「팬으로 한번 이동한 다음 확대/축소시 캔버스
    // 화면이 1프레임 다른곳으로 이동했다가 돌아옴. 줌 상관없이」.
    testWidgets('🚨a zoom after a pan the frame up served moves it no '
        'further: it stands where the pan left it — and what is drawn over '
        'the canvas with it — till the next is up', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final (:canvas, told: _) = aCanvas();
      final seenThrough = await standOver(tester, float, canvas: canvas);
      final laid = layersLaid();
      await seenThrough(CanvasViewport());
      await tester.pump();
      // On the frame its pan's first step drew, which holds all of its
      // texture (`EngineStackScreen.show`'s `holding`).
      await seenThrough(CanvasViewport(panX: 1));
      await tester.pump();
      final home = laid.last;
      hold();

      final panned = CanvasViewport(panX: 11, panY: 6);
      await seenThrough(panned);
      expect(gates, isEmpty, reason: '⛔premise: the frame up serves the pan');
      expect(laid.last, home.shift(const Offset(10, 6)), reason: '⛔premise');

      final zoomed = CanvasViewport(zoom: 2, panX: 30, panY: 12);
      await seenThrough(zoomed);
      expect(gates, hasLength(1), reason: '⛔premise: the zoom is on the GPU');
      expect(
        laid.last,
        home.shift(const Offset(10, 6)),
        reason: 'the frame up went back to where the pan began',
      );
      expect(
        canvas.view.standing(zoomed),
        panned,
        reason: 'what is drawn over the canvas left where the pan left it',
      );

      gates.last.complete();
      await tester.pump();
      expect(canvas.view.standing(zoomed), zoomed, reason: 'up, the zoom\'s');
    });

    // 🗣️F-673 (유저 2026-12-09): 「타임시트용지패널이나 콘티용지패널이나
    // 컷봉투패널등 캔버스 베이스패널에 그린 잉크가 패널 줌 조작할때마다
    // 위치가 크게 흔들림」.
    group('a cel\'s window on a panel\'s paper', () {
      /// The box of a window at [corner] on the paper, seen through [view].
      Rect boxAt(CanvasViewport view, Offset corner) => Rect.fromLTWH(
        view.panX + corner.dx * view.zoom,
        view.panY + corner.dy * view.zoom,
        canvasSize.width * view.zoom,
        canvasSize.height * view.zoom,
      );

      /// The [index]th window, its screen in [box] of the paper seen
      /// through [view].
      Widget window(
        int index,
        Rect box,
        CanvasViewport view,
        BitmapSurfacePainter painter,
      ) => Positioned.fromRect(
        key: ValueKey<int>(index),
        rect: box,
        child: LiveCelScreen(
          cel: key,
          painter: painter,
          viewport: view.translated(dx: -box.left, dy: -box.top),
          panel: (-box.topLeft) & viewSize,
        ),
      );

      /// The cel's windows on a paper seen through [view] — at each of [at]
      /// on the paper, the cel's pixels at the view's zoom, its corner
      /// where the view puts it, shown by [painter] — and the views the
      /// paper hands what is drawn on it, in [seen].
      Widget paperOver(
        CanvasViewport view,
        BitmapSurfacePainter painter,
        List<PaperViews> seen, {
        List<Offset> at = const [Offset.zero],
      }) => onAScreen(
        screen,
        size: viewSize,
        under: const Color(0xFF00FF00),
        view: PaperWithItsPictures(
          view: view,
          builder: (context, views) {
            seen.add(views);
            return Stack(
              children: [
                for (final (index, corner) in at.indexed)
                  window(index, boxAt(view, corner), view, painter),
              ],
            );
          },
        ),
      );

      /// The window over [drawn], its frame up: where it was laid.
      Future<Rect> upOver(
        WidgetTester tester,
        CanvasViewport drawn,
        BitmapSurfacePainter painter,
        List<PaperViews> seen,
        List<Rect> laid,
      ) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(paperOver(drawn, painter, seen));
        expect(
          await settleAsync(tester, () => laid.isNotEmpty),
          isTrue,
          reason: 'LIVENESS: the window\'s frame is up',
        );
        await tester.pump();
        return laid.last;
      }

      testWidgets('🚨through a zoom its frame up stands where it was drawn on '
          'the paper — and what is drawn on the paper stands with it — '
          'till the zoom\'s is up', (tester) async {
        final (:gates, :hold) = aGpuHeld();
        final painter = painterOf(solid(blue));
        final laid = layersLaid();
        final seen = <PaperViews>[];
        final drawn = CanvasViewport(zoom: 0.5, panX: 40, panY: 20);
        final home = await upOver(tester, drawn, painter, seen, laid);
        hold();

        // The window's corner from (40, 20) to (60, 40), its box halved.
        final zoomed = CanvasViewport(zoom: 0.25, panX: 60, panY: 40);
        await tester.pumpWidget(paperOver(zoomed, painter, seen));
        expect(gates, hasLength(1), reason: '⛔premise: the zoom is on the GPU');
        expect(
          laid.last,
          home.shift(const Offset(-20, -20)),
          reason: 'the frame up went with its box — its ink shrunk about '
              'the window\'s corner, off the paper drawn with it',
        );
        await tester.pump();
        expect(
          seen.last.shown,
          drawn,
          reason: 'what is drawn on the paper went before the ink',
        );
        expect(
          tester.layers.whereType<ClipRectLayer>().map(
            (layer) => layer.clipRect,
          ),
          contains(
            Rect.fromLTWH(
              -20,
              -20,
              canvasSize.width * drawn.zoom,
              canvasSize.height * drawn.zoom,
            ),
          ),
          reason: 'cut at the box it was drawn in, where it stands — not at '
              'the box laid since, which cuts a frame of a zoom out',
        );

        gates.last.complete();
        await tester.pump();
        await tester.pump();
        expect(seen.last.shown, zoomed, reason: 'up, the zoom\'s');
        expect(
          laid.last,
          isNot(home.shift(const Offset(-20, -20))),
          reason: 'the zoom\'s frame stands at its box\'s corner',
        );
      });

      testWidgets('a pan moves its frame up with its box, drawing nothing — '
          'and what is drawn on the paper with them', (tester) async {
        final (:gates, :hold) = aGpuHeld();
        final painter = painterOf(solid(blue));
        final laid = layersLaid();
        final seen = <PaperViews>[];
        final drawn = CanvasViewport(zoom: 0.5, panX: 40, panY: 20);
        final home = await upOver(tester, drawn, painter, seen, laid);
        hold();

        final panned = CanvasViewport(zoom: 0.5, panX: 48, panY: 24);
        await tester.pumpWidget(paperOver(panned, painter, seen));
        await tester.pump();

        expect(gates, isEmpty, reason: '⛔premise: the frame up serves it');
        expect(laid.last, home, reason: 'in its box, the box moved');
        expect(seen.last.shown, panned);
      });

      testWidgets('🚨the windows of a paper go up together: one finished '
          'stands where it was drawn till the other is up too', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetDevicePixelRatio);
        final (:gates, :hold) = aGpuHeld();
        final painter = painterOf(solid(blue));
        // Where each screen's layer was laid last, by its texture.
        final laid = <int, Rect>{};
        final shows = debugLayerOfScreen;
        addTearDown(() => debugLayerOfScreen = shows);
        debugLayerOfScreen =
            ({required rect, required textureId, required filterQuality}) {
              laid[textureId] = rect;
              return TextureLayer(
                rect: rect,
                textureId: textureId,
                filterQuality: filterQuality,
              );
            };
        final seen = <PaperViews>[];
        // Two windows, the second a cel's width on.
        final at = [Offset.zero, Offset(canvasSize.width * 1.0, 0)];
        final drawn = CanvasViewport(zoom: 0.5);
        await tester.pumpWidget(paperOver(drawn, painter, seen, at: at));
        expect(
          await settleAsync(tester, () => laid.length == 2),
          isTrue,
          reason: 'LIVENESS: both windows\' frames are up',
        );
        await tester.pump();
        // The first window's screen: opened first, its texture named first.
        final first = laid.keys.reduce(math.min);
        final home = laid[first]!;
        hold();

        final zoomed = CanvasViewport(zoom: 0.25, panX: 20, panY: 20);
        await tester.pumpWidget(paperOver(zoomed, painter, seen, at: at));
        expect(gates, hasLength(2), reason: '⛔premise: both are on the GPU');
        // Its corner from (0, 0) to (20, 20).
        final stood = home.shift(const Offset(-20, -20));
        expect(laid[first], stood, reason: '⛔premise: it stands back');

        gates.first.complete();
        await tester.pump();
        await tester.pump();
        expect(
          laid[first],
          stood,
          reason: 'the first went up alone, a frame before the other',
        );
        expect(seen.last.shown, drawn);

        gates.last.complete();
        await tester.pump();
        await tester.pump();
        expect(laid[first], isNot(stood), reason: 'both up');
        expect(seen.last.shown, zoomed);
      });
    });

    testWidgets('a frame that comes up through a zoom stands as it was drawn '
        '— not moved by the pan the frame before it stood at', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final seenThrough = await standOver(tester, float);
      final laid = layersLaid();
      await seenThrough(CanvasViewport());
      await tester.pump();
      final home = laid.last;
      hold();

      await seenThrough(CanvasViewport(panX: 10, panY: 6));
      await seenThrough(CanvasViewport(zoom: 2, panX: 30, panY: 12));
      expect(gates, hasLength(1), reason: '⛔premise: the zoom is on the GPU');
      // Zoomed on again before the zoom's frame is up.
      await seenThrough(CanvasViewport(zoom: 3, panX: 40, panY: 12));

      gates.first.complete();
      await tester.pump();
      await tester.pump();
      expect(laid.last, home, reason: 'the frame up of the zoom stood moved');
    });

    testWidgets('⛔a frame up of the view what is drawn over the canvas '
        'stands at already tells it nothing — a stroke puts one up a frame', (
      tester,
    ) async {
      var drawn = 0;
      screensFinishedBy(() {
        drawn++;
        return Future.value();
      });
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final (:canvas, :told) = aCanvas();
      await standOver(tester, float, canvas: canvas);
      final (toldBefore, drawnBefore) = (told(), drawn);

      for (final at in [0.0, 1.0, 2.0]) {
        float.value = redAt(at);
        await tester.pump();
        await tester.pump();
      }

      expect(drawn - drawnBefore, 3, reason: '⛔premise: each step was drawn');
      expect(told(), toldBefore);
    });

    testWidgets('a picture that carries no overlays keeps no clock: what is '
        'drawn over the canvas follows the view', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final (:canvas, told: _) = aCanvas();
      final seenThrough = await standOver(
        tester,
        float,
        canvas: canvas,
        carries: false,
      );
      await seenThrough(CanvasViewport());
      await tester.pump();
      hold();

      final zoomed = CanvasViewport(zoom: 2, panX: 10, panY: 6);
      await seenThrough(zoomed);

      expect(gates, hasLength(1), reason: '⛔premise: the step is on the GPU');
      expect(canvas.view.standing(zoomed), zoomed);
    });

    testWidgets('a picture drawing nothing — the app held for its engine — '
        'keeps no clock: what is drawn over the canvas follows the view', (
      tester,
    ) async {
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final (:canvas, told: _) = aCanvas();
      await standOver(tester, float, canvas: canvas);
      final zoomed = CanvasViewport(zoom: 2, panX: 10, panY: 6);
      expect(
        canvas.view.standing(zoomed),
        isNot(zoomed),
        reason: '⛔premise: it stands at the view of its frame up',
      );

      holdTheAppForItsEngine();
      addTearDown(debugLetTheAppGo);

      expect(canvas.view.standing(zoomed), zoomed);
    });

    testWidgets('a picture made to carry the overlays carries them from then '
        'on — and gone with its box, carries them no more: told the '
        'overlays each time, once its frame is done', (tester) async {
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final (:canvas, :told) = aCanvas();
      final seenThrough = await standOver(
        tester,
        float,
        canvas: canvas,
        carries: false,
      );
      expect(canvas.view.debugCarrier, isNull, reason: '⛔premise');
      final before = told();

      await seenThrough(CanvasViewport(), carry: true);
      expect(canvas.view.debugCarrier, isNotNull);
      expect(told(), greaterThan(before), reason: 'told as it came');
      final carried = told();

      await tester.pumpWidget(const SizedBox());
      expect(canvas.view.debugCarrier, isNull);
      expect(told(), greaterThan(carried), reason: 'told as it went');
    });

    testWidgets("the frame's cut stands where the frame does: through a zoom, "
        'as it was drawn', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final seenThrough = await standOver(
        tester,
        float,
        cutAtCanvas: canvasSize,
      );
      // ⚠️Read off the layer, not the pixels: a test's screen is one
      // surface (ScreenTexture.debugOnSurface), drawn on as the next frame
      // is asked for — what it shows is not what is up.
      Rect cut() => tester.layers.whereType<ClipPathLayer>().last.clipPath!
          .getBounds();
      await seenThrough(CanvasViewport());
      await tester.pump();
      final home = cut();
      expect(home.topLeft, Offset.zero, reason: '⛔premise');
      hold();

      await seenThrough(CanvasViewport(zoom: 2, panX: 10, panY: 6));
      expect(gates, hasLength(1), reason: '⛔premise: the step is on the GPU');

      expect(cut(), home, reason: "cut by the view's outline as it is");

      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(cut().topLeft, const Offset(10, 6), reason: 'and the next is up');
    });

    // 🗣️관제 2026-11-16 (a-pan-moves-the-overlays-before-the-canvas (ㄱ)):
    // 「덮는 어니언 = 묶는다」 ([PicturesUpTogether]).
    testWidgets('🚨the pictures of a canvas go up together: a frame finished '
        'waits for the other drawn beside it — and one drawn alone goes up '
        'as it finishes', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final (:canvas, told: _) = aCanvas();
      final seenThrough = await standOver(
        tester,
        float,
        canvas: canvas,
        beside: true,
      );
      final home = CanvasViewport();
      await seenThrough(home);
      await tester.pump();
      hold();

      final zoomed = CanvasViewport(zoom: 2, panX: 10, panY: 6);
      await seenThrough(zoomed);
      expect(gates, hasLength(2), reason: '⛔premise: both are on the GPU');

      const waited = (queuedMicros: 0, polledMicros: 0);
      gates.first.complete(waited);
      await tester.pump();
      expect(
        canvas.view.standing(zoomed),
        home,
        reason: 'the frame went up before the picture beside it',
      );

      gates.last.complete(waited);
      await tester.pump();
      expect(canvas.view.standing(zoomed), zoomed);
      // Its finish says the wait for the other (`ScreenFinish.together`).
      expect(
        [
          for (final up in ScreenTexture.upMicros.reversed.take(2))
            up.went!.together,
        ].any((together) => together > 0),
        isTrue,
        reason: 'the frame finished first waited for the one beside it',
      );

      // Up, a frame drawn while it was on the GPU is drawn: what tells.
      float.value = redAt(0);
      await tester.pump();
      expect(gates, hasLength(3), reason: '⛔premise: the frame alone drew');
      float.value = redAt(2);
      await tester.pump();
      expect(gates, hasLength(3), reason: '⛔premise: one on the GPU at a time');

      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(gates, hasLength(4), reason: 'the frame drawn alone waited');
    });

    testWidgets('🚨a float dragged over it waits for no GPU on the thread '
        'that paints it', (tester) async {
      var drawn = 0;
      screensFinishedBy(() {
        drawn++;
        return Future.value();
      });
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      await standOver(tester, float);
      // The test's own layer reads a screen back to show it, and a read
      // waits for the GPU: none is read while the drag is counted.
      final shows = debugLayerOfScreen;
      addTearDown(() => debugLayerOfScreen = shows);
      debugLayerOfScreen = TextureLayer.new;

      final (waits, drawnBefore) = (debugWaitsHere, drawn);
      for (final at in [0.0, 1.0, 2.0]) {
        float.value = redAt(at);
        await tester.pump();
      }

      expect(debugWaitsHere, waits, reason: 'a step of the drag waited here');
      expect(drawn - drawnBefore, 3, reason: '⛔premise: each step was drawn');
    });

    testWidgets('🚨a step of the drag while a frame is on the GPU is drawn '
        'once that one is up — and a frame up with nothing newer draws '
        'nothing more', (tester) async {
      // The GPU finishes at once, till the test holds it.
      var holding = false;
      final gates = <Completer<GpuWaited?>>[];
      screensFinishedBy(() {
        if (!holding) {
          return Future.value();
        }
        gates.add(Completer<GpuWaited?>());
        return gates.last.future;
      });
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      await standOver(tester, float);
      holding = true;

      float.value = redAt(0);
      await tester.pump();
      expect(gates, hasLength(1), reason: 'the step is on the GPU');
      float.value = redAt(2);
      await tester.pump();
      expect(gates, hasLength(1), reason: 'one frame on the GPU at a time');

      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(gates, hasLength(2), reason: 'the newest step, drawn once up');

      gates.last.complete();
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump();
      }
      expect(gates, hasLength(2), reason: 'a frame put up drew another');
      final last = await shotOf(tester, screen);
      expect(redOn(last, 2) && !redOn(last, 0), isTrue, reason: 'the newest');
    });

    // 🗣️유저 2026-11-20 (card a-transform-drag-over-folder-rows-draws-a-
    // frame-in-a-third-of-a-second): 「첫프레임이멈추는걸 고치려면 이게아니라
    // 근본적으로 안무겁게 작동하게 하는게 맞지않을까?」. 🔬Surface Pro 11
    // (검증/서피스 2026-11-30, a box over 29 rows of S5_BA cut 352): one
    // frame of the drag waited 6.2 s for 87 lays of the canvas the paints
    // before it had asked, each a pass of 54 ms on that GPU.
    testWidgets('🚨the steps of a drag while a frame is on the GPU are laid '
        'on nothing — what they moved goes into the picture once, by the '
        'paint that draws the next frame', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final seenThrough = await standOver(tester, float);
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      MeasurementMode.debugWindow.value = true;
      int written() {
        final (:inPlace, :copied, :whole) = PictureWrites.counted;
        return inPlace + copied + whole;
      }

      hold();
      float.value = redAt(0);
      await tester.pump();
      expect(gates, hasLength(1), reason: '⛔premise: a frame is on the GPU');
      final before = written();
      expect(before, greaterThan(0), reason: '⛔premise: its step was laid');

      for (final at in [1.0, 2.0, 3.0]) {
        float.value = redAt(at);
        await tester.pump();
      }
      expect(gates, hasLength(1), reason: '⛔premise: still that frame');
      expect(
        written() - before,
        0,
        reason: 'a step was laid while the frame before it was on the GPU',
      );

      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(gates, hasLength(2), reason: '⛔premise: the next frame is drawn');
      expect(written() - before, 1, reason: 'the three steps, laid as one');

      gates.last.complete();
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump();
      }
      final last = await shotOf(tester, screen);
      expect(
        redOn(last, 3) && ![0, 1, 2].any((at) => redOn(last, at)),
        isTrue,
        reason: 'the picture holds the float where it is, and nowhere it was',
      );

      // Laid once: a frame drawn for another reason lays none of it again.
      await seenThrough(CanvasViewport(zoom: 2));
      expect(gates, hasLength(3), reason: '⛔premise: the zoom drew a frame');
      expect(written() - before, 1, reason: 'a step laid was laid again');
      gates.last.complete();
      await tester.pump();
    });

    testWidgets('a step into a picture another screen shows is in the frame '
        'its paint draws: written before the picture to show is read, '
        'which the step moved to a copy', (tester) async {
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      await standOver(tester, float, beside: true);
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      MeasurementMode.debugWindow.value = true;
      final before = PictureWrites.counted.copied;

      float.value = redAt(0);
      await tester.pump();

      expect(
        PictureWrites.counted.copied - before,
        1,
        reason: '⛔premise: the step went into a copy of the picture',
      );
      final shot = await shotOfBox(
        tester,
        tester.renderObject<RenderBox>(
          theFrameScreenIn(find.byKey(const ValueKey<String>('frame'))),
        ),
      );
      expect(
        redOn(shot, 0),
        isTrue,
        reason: 'the frame drawn showed the picture without its step',
      );
    });

    testWidgets('🚨a step that leaves the picture the frame\'s — a float put '
        'down — goes in at the paint that finds it, a frame on the GPU or '
        'not: every screen of that frame reads that picture as it is', (
      tester,
    ) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      await standOver(tester, float);
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      MeasurementMode.debugWindow.value = true;
      int written() {
        final (:inPlace, :copied, :whole) = PictureWrites.counted;
        return inPlace + copied + whole;
      }

      float.value = redAt(0);
      await tester.pump();
      hold();
      float.value = redAt(1);
      await tester.pump();
      expect(gates, hasLength(1), reason: '⛔premise: a frame is on the GPU');
      // A step that waits for its frame, never written.
      float.value = redAt(2);
      await tester.pump();
      final before = written();

      float.value = null;
      await tester.pump();

      expect(gates, hasLength(1), reason: '⛔premise: still that frame');
      expect(
        written() - before,
        1,
        reason: 'the picture of the frame\'s key waited for a frame',
      );
      gates.last.complete();
      await tester.pump();
      await tester.pump();
      for (final gate in gates) {
        if (!gate.isCompleted) {
          gate.complete();
        }
      }
      await tester.pump();
      final last = await shotOf(tester, screen);
      expect(
        [0, 1, 2].any((at) => redOn(last, at)),
        isFalse,
        reason: 'the picture holds a float put down',
      );
    });

    testWidgets('a float moved and moved back while a frame is on the GPU '
        'lays nothing: the paint that draws the next frame finds what '
        'moved since the picture was written, not what a paint before it '
        'found', (tester) async {
      final (:gates, :hold) = aGpuHeld();
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      await standOver(tester, float);
      final counted = MeasurementMode.debugWindow.value;
      addTearDown(() => MeasurementMode.debugWindow.value = counted);
      MeasurementMode.debugWindow.value = true;
      int written() {
        final (:inPlace, :copied, :whole) = PictureWrites.counted;
        return inPlace + copied + whole;
      }

      float.value = redAt(0);
      await tester.pump();
      hold();
      // A step the frame drawn for it holds, on the GPU.
      final there = redAt(1);
      float.value = there;
      await tester.pump();
      expect(gates, hasLength(1), reason: '⛔premise: a frame is on the GPU');
      final before = written();

      float.value = redAt(2);
      await tester.pump();
      float.value = there;
      await tester.pump();
      gates.last.complete();
      await tester.pump();
      await tester.pump();

      expect(written() - before, 0, reason: 'a step no longer there was laid');
      for (final gate in gates) {
        if (!gate.isCompleted) {
          gate.complete();
        }
      }
      await tester.pump();
      final last = await shotOf(tester, screen);
      expect(redOn(last, 1) && !redOn(last, 2), isTrue);
    });
  });
}
