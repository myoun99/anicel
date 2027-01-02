import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PictureLayer, TextureLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/stroke_times.dart';
import 'package:anicel/src/models/app_gpu_settings.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/rgba_color.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/beneath_the_window.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/native/screen_turns.dart';
import 'package:anicel/src/services/bitmap_tile_rgba.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/playback/frame_demand.dart' show FrameGhosts;
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/ants_strip.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/fill_range_mark.dart';
import 'package:anicel/src/ui/canvas/frame_on_canvas.dart';
import 'package:anicel/src/ui/canvas/ants_line.dart';
import 'package:anicel/src/ui/canvas/paper_background.dart'
    show absentPlaneCell, absentPlaneDark, absentPlaneLight;
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/selection_float_overlay.dart';
import 'package:anicel/src/ui/canvas/stage_planes_painter.dart';
import 'package:anicel/src/ui/debug/screen_asked.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_shown_surface.dart';
import '../helpers/an_unseen_app_window.dart';
import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/poll_until.dart';
import '../helpers/settle_async.dart';

/// A picture seen beneath the window: which surface's, where, and its pixels
/// as it was shown.
typedef _Seen = ({GpuSurface picture, PlaceBeneath place, Uint8List pixels});

/// A texture Flutter shows by [id], read as soon as it is.
class _ATexture implements SharedTexture {
  _ATexture(this.id);

  @override
  final int id;

  @override
  int unread = 0;

  @override
  int? firstReadIn;

  /// Whether it is out of Flutter's hands.
  bool gone = false;

  @override
  bool show(int slot) => true;

  @override
  Future<void> unregister() async => gone = true;
}

/// The floor what these tests show lies on.
const _floor = Color(0xFF00FF00);

PlaceBeneath _placeAt(int x, int y) => (x: x, y: y);

/// A pen down on a cel, its line gone on a dab at a time: what each move of
/// the pen tells the canvas ([ActiveStrokeOverlayModel.updateRegion]).
class _Stroke {
  _Stroke.on(BitmapSurface cel)
    : overlay = ActiveStrokeOverlayModel(tileSize: cel.tileSize)
        ..blendMode = BrushBlendMode.color
        ..preBlendBase = cel,
      _laid = BrushLiveStrokeRasterizer(
        pasteboard: cel.canvasSize.pasteboardAt(PasteboardReach.whole),
        tileSize: cel.tileSize,
      );

  final ActiveStrokeOverlayModel overlay;
  final BrushLiveStrokeRasterizer _laid;
  final List<BrushDab> _dabs = [];

  /// A dab of [red] at [at] along the cel's diagonal.
  void to(double at, {int red = 255}) {
    _dabs.add(
      BrushDab(
        center: CanvasPoint(x: at * 8, y: at * 8),
        color: 0xFF000000 | red << 16,
        size: 12,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: _dabs.length,
      ),
    );
    overlay.dabs.add(_dabs.last);
    overlay.updateRegion(
      source: _laid,
      region: _laid.blendFrom(_dabs, from: _dabs.length - 1)!,
    );
  }
}

/// 🚨★★★A STEP OF THE STROKE IN HAND IS SEEN BENEATH THE WINDOW, IN NO
/// FRAME OF THE APP'S ([BeneathTheWindow]): drawn where it moved, seen from
/// the compositor's next frame on, through a hole in what Flutter draws —
/// whatever else changes waits for the canvas's paint, and whatever moves
/// the view goes up in the app's own frames.
///
/// 🗣️유저 2026-12-21 (card a-stroke-trails-three-times-tvpaints): 「일단
/// 최우선항목은 선이 펜을 늦게 따라오는점이야」. The picture is the same one,
/// pixel for pixel: 「결과 똑같고 그게 개선이 된다면 전혀문제없어」.
void main() {
  opensTheEnginesScreens();

  /// The app at rest, whatever it waits for between two frames gone by: a
  /// canvas come to rest among it, which leaves the app alone before each
  /// frame it asks for.
  Future<void> atRest(WidgetTester tester) async {
    for (var frame = 0; frame < 16; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
  }

  /// Frames of the app's that come of themselves, as many as take the hole
  /// of a screen that left the window off the glass.
  Future<void> theHoleIsGone(WidgetTester tester) async {
    for (var frame = 0; frame < 4; frame += 1) {
      tester.binding.scheduleFrame();
      await tester.pump();
    }
  }

  final seen = <_Seen>[];
  var opened = 0;

  // The spots read, where the frames with one marked were put, how often it
  // was looked, and what each look finds — seen, where it says none.
  final spots = <(int, int)>[];
  final markedAt = <PlaceBeneath>[];
  var looked = 0;
  final looks = <Future<bool>>[];

  // Whether a spot is read off a picture at all.
  var isRead = true;

  void throwIt({required bool on}) =>
      AppGpu.settings.value = AppGpuSettings(beneathTheWindow: on);

  setUp(() {
    seen.clear();
    spots.clear();
    markedAt.clear();
    looks.clear();
    (opened, looked) = (0, 0);
    isRead = true;
    throwIt(on: true);
    BeneathTheWindow.debugOpen = (_) {
      opened += 1;
      return (
        show: (picture, place, {required marked}) => marked
            ? markedAt.add(place)
            : seen.add(
                (picture: picture, place: place, pixels: picture.read()),
              ),
        reads: (_, spot) async {
          spots.add(spot);
          return isRead;
        },
        look: () {
          looked += 1;
          return looks.isEmpty ? Future.value(true) : looks.removeAt(0);
        },
        over: () => null,
        free: () {},
      );
    };
  });
  tearDown(() {
    BeneathTheWindow.debugForget();
    AppGpu.debugReset();
  });

  test('where no runner of the app\'s is there to tell, as here, Flutter\'s '
      'frames are told of none', () {
    expect(FluttersFrames.told, isFalse);
    expect(FluttersFrames.drawn, 0);
  });

  group('a screen', () {
    const shownFirst = 10;
    final reportTo = FlutterError.onError;
    final reported = <Object>[];
    final surfaces = <GpuSurface>[];

    setUp(() {
      BeneathTheWindow.debugFind(null);
      // Its GPU through with all it draws.
      FluttersFrames.debugFrames = (drawn: () => 0, through: () => 0);
      reported.clear();
      FlutterError.onError = (details) => reported.add(details.exception);
      surfaces
        ..clear()
        ..addAll([for (var i = 0; i < 3; i += 1) shownSurfaceOf(4, 4)]);
    });
    tearDown(() {
      FlutterError.onError = reportTo;
      FluttersFrames.debugFrames = null;
      for (final surface in surfaces) {
        surface.free();
      }
    });

    /// A screen of three surfaces, shown by ids 10, 11 and 12.
    ScreenTexture aScreen({
      Future<GpuWaited?> Function()? done,
      bool Function(Duration bound)? doneWithin,
      GpuEngine? engine,
    }) => ScreenTexture.debugInTurn(
      {
        for (var i = 0; i < surfaces.length; i += 1)
          shownFirst + i: surfaces[i],
      },
      done: done,
      doneWithin: doneWithin,
      engine: engine,
    );

    /// The surface a frame [screen] presents [beneath] is drawn on.
    GpuSurface drawnBy(ScreenTexture screen, {PlaceBeneath? beneath}) {
      late GpuSurface drawnOn;
      screen.present((next) => drawnOn = next, beneath: beneath);
      return drawnOn;
    }

    testWidgets('🎯draws each frame seen beneath on another surface than the '
        'one before it, Flutter told of none — and risen, the one up is '
        'Flutter\'s, on the surface it is on', (tester) async {
      final screen = aScreen();
      final drawnOn = [drawnBy(screen)];
      final shownBy = screen.textureId.value;

      for (final x in const [5, 6, 7]) {
        final beneath = drawnBy(screen, beneath: _placeAt(x, 7));
        expect(beneath, isNot(same(drawnOn.last)), reason: 'that one stands');
        drawnOn.add(beneath);
        expect(screen.shownBeneath, _placeAt(x, 7));
        expect(screen.textureId.value, shownBy);
      }
      expect(
        [for (final one in seen) (one.picture, one.place)],
        [
          for (final (at, x) in const [5, 6, 7].indexed)
            (drawnOn[at + 1], _placeAt(x, 7)),
        ],
      );

      screen.risesFromBeneath();
      expect(screen.shownBeneath, isNull);
      expect(surfaces[screen.textureId.value - shownFirst], same(drawnOn.last));
      expect(drawnBy(screen), isNot(same(drawnOn.last)));
      expect(seen, hasLength(3));
      await screen.free();
      await tester.pumpAndSettle();
    });

    testWidgets('🚨risen while the next is being drawn, it is the one up that '
        'Flutter shows, whole', (tester) async {
      final gates = <Completer<GpuWaited?>>[];
      final screen = aScreen(
        done: () => (gates..add(Completer<GpuWaited?>())).last.future,
      );
      drawnBy(screen);
      gates.last.complete();
      await tester.idle();
      final up = drawnBy(screen, beneath: _placeAt(0, 0));
      gates.last.complete();
      await tester.idle();
      final next = drawnBy(screen, beneath: _placeAt(1, 0));
      expect(next, isNot(same(up)), reason: '⛔premise');

      screen.risesFromBeneath();
      expect(surfaces[screen.textureId.value - shownFirst], same(up));
      gates.last.complete();
      await tester.idle();
      expect(screen.shownBeneath, _placeAt(1, 0), reason: 'the next is up');
      await screen.free();
      await tester.pumpAndSettle();
    });

    // 🗣️유저 2026-12-25 (card the-line-stands-within-ten-ms-of-the-pen).
    group('whose GPU keeps up with it', () {
      const keptUp = (queuedMicros: 0, polledMicros: 0);
      const behind = (queuedMicros: 0, polledMicros: 1 << 40);
      late List<Completer<GpuWaited?>> gates;
      late List<Future<void>> ahead;
      late List<Duration> waited;
      late List<bool> told;
      late ScreenTexture screen;

      /// A frame up beneath the window at (0, 0), heard done as [last] says.
      Future<void> stands({GpuWaited? last = keptUp}) async {
        (gates, ahead, waited, told) = ([], [], [], []);
        screen = aScreen(
          done: () => (gates..add(Completer<GpuWaited?>())).last.future,
          doneWithin: (bound) {
            waited.add(bound);
            return true;
          },
        )..putUp = ({required behind}) => told.add(behind);
        screen.present((_) {});
        gates.last.complete(keptUp);
        await pumpEventQueue();
        screen.present(
          (_) {},
          beneath: _placeAt(0, 0),
          goesAhead: ahead.add,
        );
        expect(screen.shownBeneath, isNull, reason: 'none stands there yet');
        gates.last.complete(last);
        await pumpEventQueue();
        expect(screen.shownBeneath, _placeAt(0, 0), reason: '⛔premise');
        expect(ahead, isEmpty);
        told.clear();
      }

      GpuSurface step({
        PlaceBeneath? beneath,
        void Function(Future<void> through)? goesAhead,
      }) {
        late GpuSurface drawnOn;
        screen.present(
          (next) => drawnOn = next,
          beneath: beneath ?? _placeAt(0, 0),
          goesAhead: goesAhead,
        );
        return drawnOn;
      }

      test('🎯has each step up as it goes, the next drawn meanwhile on '
          'another surface — and tells of each once the GPU is through with '
          'it', () async {
        await stands();
        final ups = ScreenTexture.upsCounted;
        final first = step(goesAhead: ahead.add);
        expect(screen.comesUp, isFalse, reason: 'up as it went');
        final second = step(goesAhead: ahead.add);
        expect(second, isNot(same(first)));
        expect(ahead, hasLength(2));
        expect(seen.map((one) => one.picture).skip(1), [first, second]);
        expect(ScreenTexture.upsCounted, ups, reason: 'seen by nobody yet');

        gates[gates.length - 2].complete(keptUp);
        await pumpEventQueue();
        expect(ScreenTexture.upsCounted, ups + 1);
        gates.last.complete((queuedMicros: 3, polledMicros: 5));
        await pumpEventQueue();
        expect(ScreenTexture.upsCounted, ups + 2);
        final went = ScreenTexture.upMicros.last.went!;
        expect((went.queued, went.polled, went.together), (3, 5, 0));
        expect(told, isEmpty, reason: 'the app has nothing to show of them');
        await screen.free();
      });

      for (final (said, last, beneath, isTold) in [
        ('the GPU was behind with the last', behind, null, true),
        ('nothing was said of the last', null, null, true),
        ('it goes to another place', keptUp, _placeAt(1, 0), true),
        ('nobody holds the next back', keptUp, null, false),
      ]) {
        test('🚨has it up once the GPU is through with it, where '
            '$said', () async {
          await stands(last: last);
          step(beneath: beneath, goesAhead: isTold ? ahead.add : null);
          expect(ahead, isEmpty);
          expect(screen.comesUp, isTrue);
          gates.last.complete(keptUp);
          await pumpEventQueue();
          expect(screen.comesUp, isFalse);
          expect(told, [false]);
          await screen.free();
        });
      }

      // 🗣️유저 2026-12-26 (card a-real-pens-line-trails-more-than-a-mouses).
      test('tells a stroke\'s step when the GPU was through with it, up as '
          'it goes or once it is through', () async {
        var now = 0;
        StrokeTimes.debugMicros = () => now;
        addTearDown(() {
          StrokeTimes.debugMicros = null;
          StrokeTimes.debugForget();
        });
        StrokeTimes.watch(
          () => (
            screen: 0,
            screenEvery: 16949,
            composed: 0,
            composedEvery: 6944,
          ),
        );
        StrokeTimes.pressed(by: 'stylus', size: 5, at: Duration.zero);
        void goesOut() {
          StrokeTimes.sampled(Duration(microseconds: now));
          StrokeTimes.queued();
          StrokeTimes.stepped();
        }

        await stands();
        goesOut();
        screen.present((_) {}, goesAhead: ahead.add);
        gates.last.complete(keptUp);
        await pumpEventQueue();
        screen.present(
          (_) {},
          beneath: _placeAt(0, 0),
          goesAhead: ahead.add,
        );
        gates.last.complete(keptUp);
        await pumpEventQueue();
        expect(ahead, isEmpty, reason: '⛔premise: once the GPU was through');
        now = 100000;
        goesOut();
        now = 101000;
        step(goesAhead: ahead.add);
        expect(ahead, hasLength(1), reason: '⛔premise: up as it goes');
        now = 900000;
        gates.last.complete((queuedMicros: 2000, polledMicros: 3000));
        await pumpEventQueue();
        // The first up as it was asked for; the second 6 ms from its step —
        // whenever this isolate came to hear of it.
        expect(
          StrokeTimes.told().last,
          contains(', 2 steps (0 unseen, 0 not beneath): 2 pictures, '),
        );

        now = 200000;
        StrokeTimes.pressed(by: 'stylus', size: 5, at: Duration.zero);
        goesOut();
        now = 201000;
        step(goesAhead: ahead.add);
        now = 900000;
        gates.last.complete((queuedMicros: 2000, polledMicros: 3000));
        await pumpEventQueue();
        expect(StrokeTimes.told().last, contains('0.0/1 → 0.0/1 → 6.0/7 → '));
        await screen.free();
      });

      test('🚨goes back to one at a time as the GPU falls behind, and to two '
          'as it keeps up again: weighed at every step, by its own '
          'wait', () async {
        await stands();
        step(goesAhead: ahead.add);
        gates.last.complete(behind);
        await pumpEventQueue();
        expect(ahead, hasLength(1), reason: '⛔premise: up as it went');

        step(goesAhead: ahead.add);
        expect(ahead, hasLength(1), reason: 'the GPU was behind');
        expect(screen.comesUp, isTrue);
        gates.last.complete(keptUp);
        await pumpEventQueue();

        step(goesAhead: ahead.add);
        expect(ahead, hasLength(2), reason: 'it keeps up again');
        gates.last.complete(keptUp);
        await screen.free();
      });

      test('🚨waits for the GPU, bounded, before Flutter shows one it is not '
          'through with', () async {
        await stands();
        step(goesAhead: ahead.add);
        final up = step(goesAhead: ahead.add);
        // The one before it is through, and it is not.
        gates[gates.length - 2].complete(keptUp);
        await pumpEventQueue();
        expect(waited, isEmpty);
        screen.risesFromBeneath();
        expect(waited, hasLength(1));
        expect(waited.single, lessThan(const Duration(seconds: 1)));
        expect(surfaces[screen.textureId.value - shownFirst], same(up));
        gates.last.complete(keptUp);
        await screen.free();
      });

      test('waits for nothing before Flutter shows one the GPU is through '
          'with', () async {
        await stands();
        step(goesAhead: ahead.add);
        gates.last.complete(keptUp);
        await pumpEventQueue();
        screen.risesFromBeneath();
        expect(waited, isEmpty, reason: 'through with it');
        await screen.free();
      });

      test('🚨has it drawn again by the app, whole, where the GPU did not '
          'finish it — by name, and puts none there again', () async {
        await stands();
        final up = step(goesAhead: ahead.add)..kept = 'the step';
        final failure = StateError('the GPU past its limit');
        gates.last.completeError(failure);
        await pumpEventQueue();

        expect(reported, [failure]);
        expect(up.kept, isNull, reason: 'what is on it is not known');
        expect(told, [true]);
        expect(BeneathTheWindow.takes(screen, null), isFalse);
        await screen.free();
      });
    });

    /// The app's own screen on [own], its first frame up in the app's: what
    /// it draws on besides made by [more] and [oneMore].
    Future<ScreenTexture> anAppsScreen(
      WidgetTester tester,
      ScreenSurfaces own, {
      Future<ScreenSurfaces> Function()? more,
      Future<ScreenSurfaces> Function()? oneMore,
    }) async {
      final (:surfaces, :textures) = own;
      final screen = ScreenTexture.debugAlternated(
        surfaces,
        textures,
        appGpuEngine,
        more: more,
        oneMore: oneMore,
      );
      BeneathTheWindow.debugFind(appGpuEngine);
      drawnBy(screen);
      expect(await settleAsync(tester, () => screen.showsAFrame), isTrue);
      return screen;
    }

    /// As many surfaces of their own, shown by the ids from [first] on.
    ScreenSurfaces madeFor(int many, {int first = shownFirst}) => (
      surfaces: [for (var i = 0; i < many; i += 1) shownSurfaceOf(4, 4)],
      textures: [for (var i = 0; i < many; i += 1) _ATexture(first + i)],
    );

    /// The frame drawn last is up on [screen], [beneath] — and past the
    /// frames that may still show the surface let go of.
    Future<void> goesUp(
      WidgetTester tester,
      ScreenTexture screen,
      PlaceBeneath? beneath,
    ) async {
      expect(
        await settleAsync(
          tester,
          () => !screen.comesUp && screen.shownBeneath == beneath,
        ),
        isTrue,
      );
      for (var n = 0; n < ScreenTurns.framesTillSubmitted; n += 1) {
        tester.binding.scheduleFrame();
        await tester.pump();
      }
    }

    testWidgets('🚨and so on the app\'s own textures', (tester) async {
      final own = madeFor(3);
      final screen = await anAppsScreen(tester, own);
      await goesUp(tester, screen, null);
      final up = drawnBy(screen, beneath: _placeAt(0, 0));
      await goesUp(tester, screen, _placeAt(0, 0));
      final next = drawnBy(screen, beneath: _placeAt(1, 0));
      expect(next, isNot(same(up)), reason: '⛔premise');

      screen.risesFromBeneath();
      expect(own.surfaces[screen.textureId.value - shownFirst], same(up));
      await goesUp(tester, screen, _placeAt(1, 0));
      // Freed once the frame it is let go in has ended.
      unawaited(screen.free());
      await tester.pumpAndSettle();
    });

    testWidgets('and lacking no read, but frames of the app\'s alone, it makes '
        'no more', (tester) async {
      final made = <ScreenSurfaces>[];
      final screen = await anAppsScreen(
        tester,
        madeFor(3),
        oneMore: () async => (made..add(madeFor(1, first: 20))).last,
      );
      await goesUp(tester, screen, null);
      Future<void> upInNoFrame() async {
        drawnBy(screen);
        final up = await tester.runAsync(
          () => pollUntil(() {
            turnThePumpedClock(tester);
            return !screen.comesUp;
          }),
        );
        expect(up, isTrue);
      }

      await upInNoFrame();
      await upInNoFrame();
      GpuSurface? drawnOn;
      screen.present((next) => drawnOn = next);
      expect(drawnOn, isNull, reason: 'a tree may show the two let go of yet');
      expect(made, isEmpty);

      unawaited(screen.free());
      await tester.pumpAndSettle();
    });

    // Card a-fast-scrub-shows-pictures-of-frames-ahead: submitted is not
    // read, and a surface drawn over then showed a picture some frames later.
    testWidgets('🎯draws on no surface a frame Flutter\'s GPU has still to draw '
        'may read — and lacking a read alone, on one more from then on, made '
        'once', (tester) async {
      var (drawn, through) = (0, 0);
      FluttersFrames.debugFrames = (
        // One for each of the app's.
        drawn: () => drawn += 1,
        through: () => through,
      );
      final own = madeFor(3);
      final made = <ScreenSurfaces>[];
      final screen = await anAppsScreen(
        tester,
        own,
        oneMore: () async => (made..add(madeFor(1, first: 20))).last,
      );

      /// The surface a frame more is drawn on, up and past the frames that may
      /// show the one before it: null where it is turned back.
      Future<GpuSurface?> another() async {
        GpuSurface? on;
        screen.present((next) => on = next);
        final drawnOn = on;
        expect(
          await settleAsync(tester, () => drawnOn == null || !screen.comesUp),
          isTrue,
        );
        for (var n = 0; n < ScreenTurns.framesTillSubmitted; n += 1) {
          tester.binding.scheduleFrame();
          await tester.pump();
        }
        return drawnOn;
      }

      expect(await another(), same(own.surfaces[2]), reason: 'never up');
      expect(made, isEmpty);
      expect(await another(), isNull, reason: 'the two let go of are read yet');
      expect(made, hasLength(1));
      expect(await another(), same(made.single.surfaces.single));
      expect(await another(), isNull);
      expect(made, hasLength(1), reason: 'once');
      through = drawn;
      expect(await another(), same(own.surfaces[0]), reason: 'let go of first');

      unawaited(screen.free());
      await tester.pumpAndSettle();
      expect((made.single.textures.single as _ATexture).gone, isTrue);
    });

    testWidgets('🎯says that no frame of Flutter\'s before the one up is shown '
        'any more once its GPU has read that one — or it is seen beneath', (
      tester,
    ) async {
      var through = 0;
      FluttersFrames.debugFrames = (drawn: () => 9, through: () => through);
      final own = madeFor(3);
      final screen = await anAppsScreen(tester, own);
      _ATexture up() => own.textures.cast<_ATexture>().singleWhere(
        (texture) => texture.id == screen.textureId.value,
      );
      expect(screen.isShownByNow, isFalse, reason: 'none has read it');
      up().firstReadIn = 5;
      through = 4;
      expect(screen.isShownByNow, isFalse, reason: 'it is drawn yet');
      through = 5;
      expect(screen.isShownByNow, isTrue);

      through = 9;
      await goesUp(tester, screen, null);
      drawnBy(screen);
      expect(screen.isShownByNow, isTrue, reason: 'the next is not up');
      await goesUp(tester, screen, null);
      expect(screen.isShownByNow, isFalse, reason: 'of the one before');
      drawnBy(screen, beneath: _placeAt(0, 0));
      await goesUp(tester, screen, _placeAt(0, 0));
      expect(screen.isShownByNow, isTrue);
      screen.risesFromBeneath();
      expect(screen.isShownByNow, up().firstReadIn != null);

      unawaited(screen.free());
      await tester.pumpAndSettle();
    });

    testWidgets('🎯where the compositor holds surfaces too, draws on more '
        'from its first frame beneath on — none made for one whose frames '
        'never go there', (tester) async {
      final own = madeFor(3);
      final made = <ScreenSurfaces>[];
      final screen = await anAppsScreen(
        tester,
        own,
        more: () async => (made..add(madeFor(1, first: 20))).last,
      );
      final held = ScreenTexture.liveBytes;
      await goesUp(tester, screen, null);
      drawnBy(screen);
      await goesUp(tester, screen, null);
      expect(made, isEmpty);

      drawnBy(screen, beneath: _placeAt(0, 0));
      await goesUp(tester, screen, _placeAt(0, 0));
      expect(ScreenTexture.liveBytes - held, 4 * 4 * 4);

      void ownUnread(int reads) {
        for (final texture in own.textures.take(3)) {
          (texture as _ATexture).unread = reads;
        }
      }

      ownUnread(1);
      final fourth = drawnBy(screen, beneath: _placeAt(1, 0));
      expect(fourth, same(made.single.surfaces.single));
      await goesUp(tester, screen, _placeAt(1, 0));
      screen.risesFromBeneath();
      expect(screen.textureId.value, 20, reason: 'Flutter\'s to show as any');

      ownUnread(0);
      drawnBy(screen, beneath: _placeAt(2, 0));
      await goesUp(tester, screen, _placeAt(2, 0));
      expect(made, hasLength(1), reason: 'once');

      final before = ScreenTexture.liveBytes;
      unawaited(screen.free());
      await tester.pumpAndSettle();
      expect(before - ScreenTexture.liveBytes, 4 * 4 * 4 * 4);
      expect((made.single.textures.single as _ATexture).gone, isTrue);
    });

    // 🔬Galaxy Tab 2026-12-30, 21 strokes with a cursor over the canvas: each
    // step turned back asked for a frame of the app's — 178 that drew nothing
    // new, on the GPU the next steps waited for.
    testWidgets('🎯a step that waits for the compositor alone asks for no '
        'frame of the app\'s, and is drawn as soon as a surface is let go of — '
        'one that waits for Flutter asks for them', (tester) async {
      final own = madeFor(3);
      final screen = await anAppsScreen(tester, own);
      final asked = <bool>[];
      screen.putUp = ({required behind}) => asked.add(behind);
      final up = drawnBy(screen, beneath: _placeAt(0, 0));
      expect(screen.isDrawnToBeBeneath, isFalse, reason: 'none is up yet');
      expect(screen.wasLastDrawnToBeBeneath, isTrue, reason: 'on its way');
      await goesUp(tester, screen, _placeAt(0, 0));
      expect(screen.isDrawnToBeBeneath, isTrue);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');
      asked.clear();

      final read = {...own.surfaces};
      addTearDown(() => GpuSurface.debugUnreadBeneath = null);
      GpuSurface.debugUnreadBeneath = (surface) =>
          read.contains(surface) ? 1 : 0;
      GpuSurface? drawnOn;
      void step() => screen.present(
        (next) => drawnOn = next,
        beneath: _placeAt(1, 0),
      );
      step();
      expect(drawnOn, isNull, reason: '⛔premise: turned back');
      // The clock goes on, and no frame with it.
      Future<void> goesOn() => tester.binding.delayed(
        const Duration(milliseconds: 5),
      );
      await goesOn();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(asked, isEmpty);
      final letGoOf = own.surfaces.lastWhere((one) => !identical(one, up));
      read.remove(letGoOf);
      await goesOn();
      expect(asked, [true], reason: 'told once');
      expect(tester.binding.hasScheduledFrame, isFalse);
      step();
      expect(drawnOn, same(letGoOf));
      await goesUp(tester, screen, _placeAt(1, 0));
      await tester.pumpAndSettle();

      // Flutter's to read yet, a frame may bring that.
      for (final texture in own.textures) {
        (texture as _ATexture).unread = 1;
      }
      read.clear();
      drawnOn = null;
      step();
      expect(drawnOn, isNull, reason: '⛔premise: turned back');
      expect(tester.binding.hasScheduledFrame, isTrue);
      for (final texture in own.textures) {
        (texture as _ATexture).unread = 0;
      }
      asked.clear();
      await tester.pump();
      expect(asked, [true]);

      // Behind another app it looks no more till it is back.
      read.addAll(own.surfaces);
      drawnOn = null;
      step();
      expect(drawnOn, isNull, reason: '⛔premise: turned back');
      asked.clear();
      void turned(List<AppLifecycleState> states) =>
          states.forEach(tester.binding.handleAppLifecycleStateChanged);
      turned([AppLifecycleState.inactive, AppLifecycleState.hidden]);
      read.clear();
      await goesOn();
      expect(asked, isEmpty, reason: 'no look while no frame is drawn');
      turned([AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await tester.pump();
      expect(asked, [true]);

      // Let go of while it waits, it looks no more: the binding refuses a
      // test that ends with a look still to come.
      read.addAll(own.surfaces);
      drawnOn = null;
      step();
      expect(drawnOn, isNull, reason: '⛔premise: turned back');
      unawaited(screen.free());
      await tester.pump();
    });

    testWidgets('one more that is made once the screen is let go of goes '
        'too, and one refused leaves the screen with those it has', (
      tester,
    ) async {
      final late = Completer<ScreenSurfaces>();
      final gone = await anAppsScreen(
        tester,
        madeFor(3),
        more: () => late.future,
      );
      drawnBy(gone, beneath: _placeAt(0, 0));
      await goesUp(tester, gone, _placeAt(0, 0));
      unawaited(gone.free());
      await tester.pumpAndSettle();
      await theHoleIsGone(tester);
      final held = ScreenTexture.liveBytes;
      final more = madeFor(1, first: 20);
      late.complete(more);
      await tester.pumpAndSettle();
      expect((more.textures.single as _ATexture).gone, isTrue);
      expect(() => more.surfaces.single.laidSaid, throwsA(isA<GpuRefused>()));
      expect(ScreenTexture.liveBytes, held);

      final screen = await anAppsScreen(
        tester,
        madeFor(3),
        more: () async => throw GpuRefused('no memory for one more'),
      );
      for (final x in const [0, 1, 2]) {
        drawnBy(screen, beneath: _placeAt(x, 0));
        await goesUp(tester, screen, _placeAt(x, 0));
      }
      expect(reported, isEmpty);
      unawaited(screen.free());
      await tester.pumpAndSettle();
    });

    testWidgets('🚨keeps the place beneath the window where it comes back to '
        'it before Flutter has shown it gone', (tester) async {
      final (screen, other) = (aScreen(), aScreen());
      drawnBy(screen);
      drawnBy(screen, beneath: _placeAt(0, 0));
      drawnBy(screen);
      drawnBy(screen, beneath: _placeAt(0, 0));
      for (var frame = 0; frame < 6; frame += 1) {
        tester.binding.scheduleFrame();
        await tester.pump();
      }
      expect(BeneathTheWindow.takes(other, null), isFalse);
      await screen.free();
      await other.free();
      await tester.pumpAndSettle();
    });

    testWidgets('🚨takes the place beneath the window till it has left it: '
        'no other screen\'s frame goes there', (tester) async {
      final (screen, other) = (aScreen(), aScreen());
      expect(BeneathTheWindow.takes(other, null), isTrue);
      drawnBy(screen);
      drawnBy(screen, beneath: _placeAt(0, 0));
      expect(BeneathTheWindow.takes(screen, null), isTrue);
      expect(BeneathTheWindow.takes(other, null), isFalse);

      await screen.free();
      expect(BeneathTheWindow.takes(other, null), isFalse);
      expect(
        tester.binding.hasScheduledFrame,
        isFalse,
        reason: 'nobody waits for the place: no frame is asked for',
      );
      await theHoleIsGone(tester);
      expect(BeneathTheWindow.takes(other, null), isTrue);
      await other.free();
    });

    testWidgets('🚨left, asks the app for its frames once somebody waits for '
        'the place, and tells them', (tester) async {
      final screen = aScreen();
      drawnBy(screen);
      drawnBy(screen, beneath: _placeAt(0, 0));
      await screen.free();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');

      var told = 0;
      BeneathTheWindow.onceFree(() => told += 1);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle();
      expect(told, 1);
    });

    testWidgets('of another engine is looked through anew: the screen beneath '
        'is another', (tester) async {
      expect(opened, 1);
      final screen = aScreen(engine: appGpuEngine);
      drawnBy(screen);
      expect(screen.goesBeneath, isFalse);
      expect(screen.isToBeLookedThrough, isTrue);
      screen.looksThrough(
        place: _placeAt(3, 4),
        spot: (0, 0),
        layAgain: () {},
      );
      await tester.pumpAndSettle();
      expect((opened, looked), (2, 1));
      expect(markedAt, [_placeAt(3, 4)]);
      expect(screen.goesBeneath, isTrue);
      await screen.free();
      await tester.pumpAndSettle();
    });

    testWidgets('leaves the place beneath to a frame drawn ahead that goes '
        'up', (tester) async {
      final (screen, other) = (aScreen(), aScreen());
      drawnBy(screen);
      drawnBy(screen, beneath: _placeAt(0, 0));
      expect(screen.drawAhead((_) {}, drawnFor: 'there'), isTrue);
      expect(screen.putUpAhead(), isTrue);
      expect(screen.shownBeneath, isNull);
      await theHoleIsGone(tester);
      expect(BeneathTheWindow.takes(other, null), isTrue);
      await screen.free();
      await other.free();
    });

    test('🚨whose frame beneath the window failed shows the one before, by '
        'name, and puts none there again', () async {
      final gates = <Completer<GpuWaited?>>[];
      final screen = aScreen(
        done: () => (gates..add(Completer<GpuWaited?>())).last.future,
      );
      drawnBy(screen);
      gates.last.complete();
      await pumpEventQueue();
      drawnBy(screen, beneath: _placeAt(0, 0));
      expect(
        BeneathTheWindow.takes(screen, null),
        isTrue,
        reason: '⛔premise: nothing failed yet',
      );

      final failure = StateError('no picture to draw on');
      gates.last.completeError(failure);
      await pumpEventQueue();

      expect(reported, [failure]);
      expect(screen.shownBeneath, isNull);
      expect(BeneathTheWindow.takes(screen, null), isFalse);
      await screen.free();
    });
  });

  group('a canvas', () {
    const side = defaultCelTileSize;
    const canvasSize = CanvasSize(width: side, height: side);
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
      paintPaper: true,
      ghosts: FrameGhosts.none,
    );
    const beside = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('c'),
      layerId: LayerId('beside'),
      pictureId: PictureId.first(FrameId('f')),
    );

    /// A cel with a slanting line of [color], no two rows of it alike.
    BitmapSurface lineOf(RgbaColor color) {
      var tile = BitmapTile.blank(size: side);
      for (var y = 0; y < side; y += 1) {
        tile = writeRgbaColorToBitmapTile(
          tile: tile,
          x: (y * 3 ~/ 4) % side,
          y: y,
          color: color,
        );
      }
      return BitmapSurface(
        canvasSize: canvasSize,
        tileSize: side,
        tiles: {TileCoord(x: 0, y: 0): tile},
      );
    }

    BitmapSurfacePainter painterOf(
      BitmapSurface surface, {
      ActiveStrokeOverlayModel? overlay,
    }) => BitmapSurfacePainter(
      surface: surface,
      showTransparentBackground: false,
      overlayModel: overlay,
    );

    SelectionFloatPaint floatAt(double at) => SelectionFloatPaint(
      surface: painterOf(lineOf(RgbaColor(r: 255, g: 0, b: 0, a: 255))),
      surfaceOffset: CanvasPoint(x: at, y: at),
    );

    Widget onFloor(StagePlane? floor, Widget canvas) =>
        floor == null ? canvas : StageFloor(backdrop: floor, child: canvas);

    /// How far the canvas and all round it are moved, nothing of them built
    /// or painted for it.
    final slid = ValueNotifier(Offset.zero);
    setUp(() => slid.value = Offset.zero);

    /// The canvas's own picture carrying its overlays, a pen down on it,
    /// seen through [home] with its corner [at] the window's — and
    /// [lookedThrough] by now, or still to be: the clock of what is drawn
    /// over it, what the canvas's pictures go up together by, the stroke in
    /// hand, a box floating over it, and how the same canvas is seen
    /// otherwise.
    Future<
      ({
        PictureUpView clock,
        PicturesUpTogether together,
        _Stroke stroke,
        SelectionFloatOverlay float,
        Future<void> Function(
          CanvasViewport view, {
          Offset at,
          bool lifts,
          StagePlane? floor,
          bool carried,
          bool stands,
        })
        seenThrough,
      })
    >
    aCanvas(
      WidgetTester tester, {
      required CanvasViewport home,
      SelectionFloatOverlay? lifted,
      Offset at = Offset.zero,
      StagePlane? floor = (color: _floor, none: false),
      bool lookedThrough = true,
    }) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final held = lineOf(RgbaColor(r: 0, g: 0, b: 255, a: 255));
      final liftedCel = lineOf(RgbaColor(r: 0, g: 255, b: 0, a: 255));
      final nodes = <CompositeLeaf<CanvasStackRow>>[
        const CompositeLeaf(CanvasActiveLayerRow(opacity: 1, frameKey: key)),
        if (lifted != null)
          const CompositeLeaf(
            CanvasLayerImageRequest(frameKey: beside, opacity: 1),
          ),
      ];
      final cels = BrushFrameStore();
      keepInAFile(cels, {key: held});
      if (lifted != null) {
        // In hand, as the cel a lift took its row's pixels from is.
        cels.storeBakedSurface(beside, liftedCel);
      }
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
      final float = SelectionFloatOverlay(null);
      addTearDown(float.dispose);
      final stroke = _Stroke.on(held);
      addTearDown(stroke.overlay.dispose);
      final LiveRows live = (
        activeSurfacePainter: painterOf(held, overlay: stroke.overlay),
        floatOverlay: float,
        liftedRows: const {},
      );
      final LiveRows liveBesideALift = (
        activeSurfacePainter: live.activeSurfacePainter,
        floatOverlay: float,
        liftedRows: {beside: (surface: liftedCel, float: lifted)},
      );
      final view = PictureUpView();
      addTearDown(view.dispose);
      final shownOn = FrameOnCanvas();
      addTearDown(shownOn.dispose);
      final together = PicturesUpTogether();
      final stand = Object();
      Future<void> seenThrough(
        CanvasViewport viewport, {
        Offset at = Offset.zero,
        bool lifts = false,
        StagePlane? floor = (color: _floor, none: false),
        bool carried = false,
        bool stands = true,
      }) => tester.pumpWidget(
        ValueListenableBuilder(
          valueListenable: slid,
          builder: (_, by, canvas) =>
              Transform.translate(offset: by, child: canvas),
          child: Padding(
            padding: EdgeInsets.only(left: at.dx, top: at.dy),
            child: onAScreen(
              screen,
              size: const Size(side * 1.0, side * 1.0),
              under: _floor,
              view: !stands ? const SizedBox() : PictureUpViewScope(
                view: view,
                together: together,
                child: onFloor(
                  floor,
                  standingOn(
                    run,
                    key: const ValueKey<String>('frame'),
                    picture: picture,
                    nodes: nodes,
                    viewport: viewport,
                    live: lifts ? liveBesideALift : live,
                    carriesTheOverlays: true,
                    stood: (canvas: shownOn, stand: stand, carried: carried),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await seenThrough(home, at: at, floor: floor);
      final shown = run.pictures.keyOfStack(nodes, picture);
      expect(
        await settleAsync(tester, () => store.bytesOf(shown) != null),
        isTrue,
        reason: 'LIVENESS: the frame\'s picture is made',
      );
      await theFrameIsShown(tester);
      if (lookedThrough) {
        // At rest it is looked through, once — and goes there.
        await atRest(tester);
        seen.clear();
      }
      return (
        clock: view,
        together: together,
        stroke: stroke,
        float: float,
        seenThrough: seenThrough,
      );
    }

    /// The canvas's box asked to draw its frame again, nothing of it moved.
    Future<void> seenAnew(WidgetTester tester) async {
      tester
          .renderObject(theFrameScreenIn(theFramesPicture()))
          .markNeedsPaint();
      await tester.pump();
      await tester.pump();
    }

    /// The textures the last frame laid — and how many, and where it laid a
    /// hole.
    Iterable<TextureLayer> texturesIn(WidgetTester tester) => tester.layers
        .map((layer) => layer is SeenThroughAHole ? layer.laid : layer)
        .whereType();
    int texturesLaid(WidgetTester tester) => texturesIn(tester).length;
    Rect holeLaid(WidgetTester tester) =>
        (tester.layers.whereType<SeenThroughAHole>().single.laid!
                as PictureLayer)
            .canvasBounds;

    setUp(() {
      final shows = debugLayerOfScreen;
      addTearDown(() => debugLayerOfScreen = shows);
      debugLayerOfScreen = TextureLayer.new;
    });

    /// Every screen the canvas opens draws on three surfaces in turn, as the
    /// app's do, each frame up once the GPU has finished it — at once till
    /// [hold] is called, then as the test opens each frame's gate, in order,
    /// and let go of, all of them. Of each it says that it was [waited] for so.
    /// Flutter has shown the frame up where [readByFlutter] says so.
    ({List<Completer<GpuWaited?>> gates, void Function({bool on}) hold})
    aGpu({GpuWaited? waited, bool Function()? readByFlutter}) {
      final gates = <Completer<GpuWaited?>>[];
      var holding = false;
      final opener = debugOpenEngineScreen;
      addTearDown(() => debugOpenEngineScreen = opener);
      debugOpenEngineScreen = (_, width, height) async {
        final surfaces = <int, GpuSurface>{};
        for (var turn = 0; turn < 3; turn += 1) {
          final id = shownScreens.length + 1;
          surfaces[id] = shownScreens[id] = shownSurfaceOf(width, height);
        }
        return ScreenTexture.debugInTurn(
          surfaces,
          done: () => holding
              ? (gates..add(Completer<GpuWaited?>())).last.future
              : Future.value(waited),
          readByFlutter: readByFlutter,
        );
      };
      void hold({bool on = true}) {
        holding = on;
        for (final gate in gates) {
          if (!on && !gate.isCompleted) {
            gate.complete();
          }
        }
      }

      return (gates: gates, hold: hold);
    }

    testWidgets('🎯a step is seen beneath the window through a hole, and '
        'each after it in no frame of the app\'s', (tester) async {
      aGpu();
      final (clock: _, :together, :stroke, float: _, seenThrough: _) =
          await aCanvas(
            tester,
            home: CanvasViewport(),
            at: const Offset(30, 20),
          );
      expect(texturesLaid(tester), 0, reason: 'a hole over it, at rest');
      expect(together.seenBeneath, isTrue);

      stroke.to(2);
      await tester.pump();
      expect(seen, hasLength(1), reason: 'the first step, in a paint');
      expect(texturesLaid(tester), 0);

      for (final (step, at) in const [3.0, 4.0, 5.0].indexed) {
        stroke.to(at);
        await tester.idle();
        expect(seen, hasLength(step + 2), reason: 'drawn with no frame');
        expect(tester.binding.hasScheduledFrame, isFalse);
      }
      final shown = tester.renderObject<RenderBox>(
        theFrameScreenIn(theFramesPicture()),
      );
      final texture = seen.last.picture;
      // The corner of what the box holds, half of what the texture spares
      // about it.
      expect(
        (seen.last.place.x, seen.last.place.y),
        (
          30 - (texture.width - shown.size.width) ~/ 2,
          20 - (texture.height - shown.size.height) ~/ 2,
        ),
      );
    });

    // 🗣️유저 2026-12-31 (card an-outline-drawn-by-hand-keeps-up-with-the-
    // cursor): 「이건 거의 커서랑 동일한곳에 있을수준으로 빨라야할거같은데」.
    group('a line under the hand', () {
      /// A line from the canvas's corner to ([at], [at]).
      AntsLine to(double at) => AntsLine(
        AntsStrip([CanvasPoint(x: 0, y: 0), CanvasPoint(x: at, y: at)]),
        length: 2,
      );

      /// How many texels of [one] the pictures seen last and before it show
      /// otherwise.
      int apart(Uint8List one, Uint8List other) {
        var apart = 0;
        for (var at = 0; at < one.length; at += 4) {
          if (one[at] != other[at] || one[at + 2] != other[at + 2]) {
            apart += 1;
          }
        }
        return apart;
      }

      testWidgets('🎯is seen beneath the window as a step is, each move of it '
          'in no frame of the app\'s — and gone, the picture is the one '
          'before it', (tester) async {
        aGpu();
        final (
          :clock,
          together: _,
          :stroke,
          float: _,
          seenThrough: _,
        ) = await aCanvas(tester, home: CanvasViewport());
        expect(clock.holdsTheAnts, isTrue, reason: 'at rest, beneath');
        // A step first, for a picture without the line to go back to.
        stroke.to(2);
        await tester.pump();
        final before = seen.last.pixels;

        for (final (nth, at) in const [40.0, 60.0, 90.0].indexed) {
          clock.ants.areNow(clock, [to(at)]);
          await tester.idle();
          expect(seen, hasLength(nth + 2), reason: 'drawn with no frame');
          expect(tester.binding.hasScheduledFrame, isFalse);
          final drawn = apart(before, seen.last.pixels);
          expect(drawn, greaterThan(at ~/ 2));
          expect(drawn, lessThan(at * 4));
        }

        clock.ants.marchTo(4);
        await tester.idle();
        expect(seen, hasLength(4), reason: 'told of the hand meanwhile');
        final still = seen.last.pixels;
        clock.ants.marchTo(6);
        await tester.idle();
        expect(seen, hasLength(5), reason: 'it marches on while the hand rests');
        expect(apart(still, seen.last.pixels), greaterThan(0));

        clock.ants.areNow(clock, const []);
        await tester.idle();
        expect(seen, hasLength(6));
        expect(apart(before, seen.last.pixels), 0);
        expect(tester.binding.hasScheduledFrame, isFalse);
      });

      testWidgets('🚨is in no picture the app shows itself, and in the first '
          'seen beneath the window again', (tester) async {
        aGpu();
        final (
          :clock,
          together: _,
          :stroke,
          float: _,
          :seenThrough,
        ) = await aCanvas(tester, home: CanvasViewport());
        stroke.to(2);
        await tester.pump();
        var told = 0;
        clock.addListener(() => told += 1);
        clock.ants.areNow(clock, [to(90)]);
        await tester.idle();
        final lined = seen.length;

        Uint8List theApps() =>
            shownScreens[texturesIn(tester).single.textureId]!.read();
        await seenThrough(CanvasViewport(zoom: 1.5));
        await tester.pump();
        expect(clock.holdsTheAnts, isFalse, reason: 'the app draws it now');
        expect(told, greaterThan(0), reason: 'and is told so');
        final itself = theApps();
        ScreenAsked.forget();
        clock.ants.areNow(clock, [to(70)]);
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.idle();
        await tester.pump();
        expect(seen, hasLength(lined), reason: 'nothing goes there');
        expect(ScreenAsked.last, isNull, reason: 'nor is anything drawn');
        clock.ants.areNow(clock, const []);
        await seenAnew(tester);
        expect(apart(itself, theApps()), 0, reason: 'it was in no picture');
        clock.ants.areNow(clock, [to(70)]);

        await seenThrough(CanvasViewport());
        await atRest(tester);
        expect(clock.holdsTheAnts, isTrue);
        expect(seen.length, greaterThan(lined));
        final withIt = seen.last.pixels;
        clock.ants.areNow(clock, const []);
        await tester.idle();
        expect(apart(withIt, seen.last.pixels), greaterThan(35));
      });

      testWidgets('🚨goes to the app where the picture does, the view and all '
          'over it as they were', (tester) async {
        aGpu();
        final (
          :clock,
          together: _,
          stroke: _,
          float: _,
          seenThrough: _,
        ) = await aCanvas(tester, home: CanvasViewport());
        clock.ants.areNow(clock, [to(90)]);
        await tester.idle();
        var told = 0;
        clock.addListener(() => told += 1);
        // Moved in the window, the app lays the picture it has: the line is
        // in that one, and in none it draws itself.
        slid.value = const Offset(5, 0);
        await tester.pump();
        expect(clock.holdsTheAnts, isTrue);
        expect(told, 0);
        clock.ants.areNow(clock, [to(70)]);
        await tester.pump();
        await tester.pump();
        expect(clock.holdsTheAnts, isFalse);
        expect(told, greaterThan(0));
      });

      testWidgets('is heard by no box that is gone', (tester) async {
        aGpu();
        final (
          :clock,
          together: _,
          stroke: _,
          float: _,
          :seenThrough,
        ) = await aCanvas(tester, home: CanvasViewport());
        // ignore: invalid_use_of_protected_member
        expect(clock.ants.hasListeners, isTrue, reason: '⛔premise');
        await seenThrough(CanvasViewport(), stands: false);
        // ignore: invalid_use_of_protected_member
        expect(clock.ants.hasListeners, isFalse);
      });

      testWidgets('🚨that moves between the picture\'s going beneath and the '
          'frame that lays the hole over it is in the next', (tester) async {
        aGpu();
        final (
          :clock,
          together: _,
          stroke: _,
          float: _,
          seenThrough: _,
        ) = await aCanvas(tester, home: CanvasViewport(), lookedThrough: false);
        // Till the picture up is one drawn to be there, its hole or none.
        for (var frame = 0; frame < 40 && !clock.holdsTheAnts; frame += 1) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(clock.holdsTheAnts, isTrue, reason: '⛔premise');
        final bare = seen.last.pixels;
        clock.ants.areNow(clock, [to(90)]);
        await tester.idle();
        await tester.pump();
        expect(apart(bare, seen.last.pixels), greaterThan(45));
      });
    });

    // 검증/서피스 2026-12-27 (card a-stroke-a-tenth-of-a-second-behind-the-
    // frame-key-shows-late): a stroke's first step seen there is seen 45 to
    // 60 ms later than each after it.
    group('come to rest is seen beneath the window before any stroke', () {
      /// Seen as it is [seenThrough] next, a frame of the app's each [every]
      /// — and in how many of those it was not seen beneath yet.
      Future<int> framesTillBeneath(
        WidgetTester tester,
        Duration every,
      ) async {
        var frames = 0;
        while (seen.isEmpty && frames < 100) {
          await tester.pump(every);
          frames += 1;
        }
        return frames;
      }

      testWidgets('🎯the very picture the app\'s frames showed, drawn once '
          'more, and the app asked for nothing from then on', (tester) async {
        final (clock: _, :together, stroke: _, float: _, :seenThrough) =
            await aCanvas(tester, home: CanvasViewport());
        await seenThrough(CanvasViewport(zoom: 2));
        await tester.pump();
        expect(together.seenBeneath, isFalse, reason: '⛔premise');
        expect(together.mayLayAHole, isFalse);
        final shown = shownScreens[texturesIn(tester).single.textureId]!
            .read();
        expect(seen, isEmpty);

        await atRest(tester);
        expect(together.mayLayAHole, isTrue);
        expect(seen.single.pixels, shown);
        expect(texturesLaid(tester), 0, reason: 'a hole over it');
        expect(together.seenBeneath, isTrue);
        await tester.pump(const Duration(seconds: 1));
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(seen, hasLength(1));
      });

      // The frame a view moved in, its picture up in it, and those of the
      // rest: each of three the first past 20 ms from the one before.
      for (final (hertz, frames) in const [(30, 3), (60, 6), (144, 9)]) {
        testWidgets('🚨no sooner than Flutter may show a hole of before, nor '
            'than a key held down steps on ($hertz Hz)', (tester) async {
          final every = Duration(microseconds: 1000000 ~/ hertz);
          final (clock: _, together: _, stroke: _, float: _, :seenThrough) =
              await aCanvas(tester, home: CanvasViewport());
          for (var step = 1; step <= 6; step += 1) {
            await seenThrough(CanvasViewport(zoom: 1 + step / 8));
            for (var n = 1; n < frames; n += 1) {
              await tester.pump(every);
            }
            expect(seen, isEmpty, reason: 'it moved on, after step $step');
          }
          expect(await framesTillBeneath(tester, every), 1);
        });
      }

      testWidgets('🎯a breath after it stood where Flutter has shown it by then, '
          'the app asked for no frame but the one that lays the hole', (
        tester,
      ) async {
        var shown = false;
        final (gates: _, :hold) = aGpu(readByFlutter: () => shown);
        final (clock: _, :together, stroke: _, float: _, :seenThrough) =
            await aCanvas(tester, home: CanvasViewport());
        Future<void> goesBy(int ms) =>
            tester.binding.delayed(Duration(milliseconds: ms));
        Future<void> stands(double zoom) async {
          await seenThrough(CanvasViewport(zoom: zoom));
          await tester.pump();
          expect(together.seenBeneath, isFalse, reason: '⛔premise');
          expect(tester.binding.hasScheduledFrame, isFalse);
        }

        shown = true;
        await stands(2);
        await goesBy(19);
        expect(seen, isEmpty);
        expect(tester.binding.hasScheduledFrame, isFalse);
        await goesBy(2);
        expect(seen, hasLength(1));
        await tester.pump();
        expect(texturesLaid(tester), 0, reason: 'a hole over it');
        expect(together.seenBeneath, isTrue);
        await goesBy(1000);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(seen, hasLength(1));

        // And where it has not yet, a breath after the next of the app's.
        shown = false;
        await stands(3);
        await goesBy(21);
        expect(seen, hasLength(1));
        expect(tester.binding.hasScheduledFrame, isTrue);
        await tester.pump();
        shown = true;
        await goesBy(21);
        expect(seen, hasLength(2));

        // The frame that lays the hole, once it is up and not before.
        await tester.pump();
        await stands(4);
        hold();
        await goesBy(21);
        expect(seen, hasLength(3));
        expect(tester.binding.hasScheduledFrame, isFalse);
        hold(on: false);
        await tester.idle();
        expect(tester.binding.hasScheduledFrame, isTrue);
        await tester.pump();
        expect(together.seenBeneath, isTrue);

        // ⛔But none of those a key held down steps through (33 ms each).
        seen.clear();
        for (var step = 1; step <= 6; step += 1) {
          await seenThrough(CanvasViewport(zoom: 3 + step / 8));
          await goesBy(16);
          await tester.pump();
          await goesBy(17);
        }
        expect(seen, isEmpty);
      });

      testWidgets('🚨not while its frame is on its way up: the app is asked '
          'for none till it is', (tester) async {
        final (gates: _, :hold) = aGpu();
        final (clock: _, :together, stroke: _, float: _, :seenThrough) =
            await aCanvas(tester, home: CanvasViewport());
        hold();
        await seenThrough(CanvasViewport(zoom: 2));
        await tester.pump();
        await tester.binding.delayed(const Duration(milliseconds: 21));
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(seen, isEmpty);

        hold(on: false);
        await atRest(tester);
        expect(seen, hasLength(1));
        expect(together.seenBeneath, isTrue);
      });

      for (final (said, moves) in [
        (
          'it and all round it moved, painted for it',
          (int step) => (at: Offset(step * 1.0, 0), pan: 0.0, by: Offset.zero),
        ),
        (
          'it and all round it moved, not painted',
          (int step) => (at: Offset.zero, pan: 0.0, by: Offset(step * 1.0, 0)),
        ),
        (
          'its view panned, the frame up serving it',
          (int step) => (at: Offset.zero, pan: step * 1.0, by: Offset.zero),
        ),
      ]) {
        testWidgets('🚨not while it is moved in the window ($said) — and once '
            'it stands, where it stands', (tester) async {
          final (clock: _, :together, stroke: _, float: _, :seenThrough) =
              await aCanvas(tester, home: CanvasViewport());
          expect(together.seenBeneath, isTrue, reason: '⛔premise');
          const every = Duration(microseconds: 1000000 ~/ 60);
          Future<void> move(int step) async {
            final (:at, :pan, :by) = moves(step);
            slid.value = by;
            if (by == Offset.zero) {
              await seenThrough(CanvasViewport(panX: pan), at: at);
            }
          }

          for (var step = 1; step <= 12; step += 1) {
            await move(step);
            await tester.pump(every);
            await tester.pump(every);
            expect(seen, isEmpty, reason: 'it moved on, after step $step');
          }
          await atRest(tester);
          expect(seen, hasLength(1));
          expect(together.seenBeneath, isTrue);

          // And once alone, from where it is seen there.
          await move(13);
          await atRest(tester);
          expect(seen, hasLength(2));
          expect(together.seenBeneath, isTrue);
        });
      }

      testWidgets('🚨its rest is its own: one begun before is over, though the '
          'app was asked for that one\'s frame', (tester) async {
        const every = Duration(microseconds: 1000000 ~/ 60);
        final (clock: _, together: _, stroke: _, float: _, :seenThrough) =
            await aCanvas(tester, home: CanvasViewport());
        await seenThrough(CanvasViewport(zoom: 2));
        await tester.pump();
        await tester.binding.delayed(const Duration(milliseconds: 21));
        expect(tester.binding.hasScheduledFrame, isTrue, reason: '⛔premise');

        await seenThrough(CanvasViewport(zoom: 3));
        for (var n = 1; n < 6; n += 1) {
          await tester.pump(every);
        }
        expect(seen, isEmpty);
        expect(await framesTillBeneath(tester, every), 1);
      });

      testWidgets('🚨and the app is asked for no frame of a rest that is over: '
          'the canvas moved on, or gone', (tester) async {
        final (clock: _, together: _, stroke: _, float: _, :seenThrough) =
            await aCanvas(tester, home: CanvasViewport());
        Future<bool> asksForAFrame() async {
          await tester.binding.delayed(const Duration(milliseconds: 21));
          return tester.binding.hasScheduledFrame;
        }

        await seenThrough(CanvasViewport(zoom: 2));
        await tester.pump();
        expect(await asksForAFrame(), isTrue, reason: '⛔premise');
        await tester.pump();
        await seenThrough(CanvasViewport(zoom: 3), carried: true);
        await tester.pump();
        expect(await asksForAFrame(), isFalse);

        await seenThrough(CanvasViewport(zoom: 2));
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        // Those its screen is let go of in, no time gone by.
        for (var n = 0; n < 8 && tester.binding.hasScheduledFrame; n += 1) {
          await tester.pump();
        }
        expect(await asksForAFrame(), isFalse);
      });

      testWidgets('🚨not while the playhead is carried along, however long it '
          'stands — and once it is let go of', (tester) async {
        final (clock: _, :together, stroke: _, float: _, :seenThrough) =
            await aCanvas(tester, home: CanvasViewport());
        final view = CanvasViewport(zoom: 2);
        await seenThrough(view, carried: true);
        await atRest(tester);
        expect(seen, isEmpty);
        expect(together.seenBeneath, isFalse);

        await seenThrough(view);
        await atRest(tester);
        expect(seen, hasLength(1));
        expect(together.seenBeneath, isTrue);
      });

      testWidgets('🚨only once no other screen\'s frame is seen there, and '
          'meanwhile it asks for no frame', (tester) async {
        throwIt(on: false);
        final (clock: _, :together, stroke: _, float: _, seenThrough: _) =
            await aCanvas(tester, home: CanvasViewport());
        throwIt(on: true);
        BeneathTheWindow.debugFind(null);
        final other = ScreenTexture.debugInTurn({1000: shownSurfaceOf(4, 4)})
          ..present((_) {})
          ..present((_) {}, beneath: _placeAt(0, 0));
        expect(seen, hasLength(1), reason: '⛔premise: the other\'s');

        await seenAnew(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(seen, hasLength(1));
        expect(together.seenBeneath, isFalse);

        unawaited(other.free());
        await atRest(tester);
        expect(seen, hasLength(2));
        expect(together.seenBeneath, isTrue);
      });

      testWidgets('🚨where nothing is seen beneath, a canvas at rest asks for '
          'no frame and is drawn no more', (tester) async {
        throwIt(on: false);
        final (clock: _, together: _, stroke: _, float: _, :seenThrough) =
            await aCanvas(tester, home: CanvasViewport());
        await seenThrough(CanvasViewport(zoom: 2));
        await tester.pump();
        final drawn = texturesIn(tester).single.textureId;
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.pump(const Duration(seconds: 1));
        expect(texturesIn(tester).single.textureId, drawn);
        expect(seen, isEmpty);
        expect(opened, 0);
      });
    });

    testWidgets('🚨a step goes while the one before is on its way, and one '
        'more waits for the first of them — each picture the one it is one '
        'at a time', (tester) async {
      final gpu = aGpu(waited: (queuedMicros: 0, polledMicros: 0));
      final (clock: _, :together, :stroke, float: _, seenThrough: _) =
          await aCanvas(tester, home: CanvasViewport());
      stroke.to(2);
      await atRest(tester);
      expect(together.seenBeneath, isTrue, reason: '⛔premise');
      expect(together.aStepWaitsFor, isNull);

      gpu.hold();
      seen.clear();
      stroke.to(3);
      await tester.idle();
      expect(together.aStepWaitsFor, isNull, reason: 'one more may go');
      stroke.to(4);
      await tester.idle();
      final waitsFor = together.aStepWaitsFor;
      expect(waitsFor, isNotNull, reason: 'two are on their way');
      expect(seen, hasLength(2));
      var goes = false;
      unawaited(waitsFor!.then((_) => goes = together.aStepWaitsFor == null));
      gpu.gates.first.complete();
      await tester.idle();
      expect(goes, isTrue, reason: 'the first of them is through');
      gpu.hold(on: false);
      await tester.idle();
      final atOnce = [for (final one in seen) one.pixels];

      // The same steps, each once the one before was through.
      stroke.overlay.reset();
      await atRest(tester);
      final (clock: _, together: _, stroke: again, float: _, seenThrough: _) =
          await aCanvas(tester, home: CanvasViewport());
      again.to(2);
      await atRest(tester);
      seen.clear();
      for (final at in const [3.0, 4.0]) {
        again.to(at);
        await atRest(tester);
      }
      expect(atOnce, [for (final one in seen) one.pixels]);
      expect(atOnce.first, isNot(atOnce.last), reason: 'LIVENESS');
    });

    for (final (said, change) in <(
      String,
      void Function(_Stroke stroke, SelectionFloatOverlay float),
    )>[
      ('the stroke let go of', (stroke, _) => stroke.overlay.reset()),
      (
        'the range of a held fill',
        (stroke, _) => stroke.overlay.showFillRange(
          FillRangeMark(
            FillRange.over(
              FloodFillRegion(
                left: 3,
                top: 5,
                width: 9,
                height: 4,
                mask: Uint8List(9 * 4)..fillRange(0, 9 * 4, 255),
              ),
            ).coveredWithin(null),
          ),
        ),
      ),
      ('a box floated over it', (_, float) => float.value = floatAt(1)),
    ]) {
      testWidgets('🚨$said is seen from the canvas\'s paint on, and so is a '
          'step that came after it: what was in the hand goes in the call that '
          'commits it, and the cel comes with the next build — between the two '
          'nothing is drawn (유저 2026-12-23 「펜업시 간헐적으로 1프레임 선이 '
          '사라졌다가 다시 생겨」)', (tester) async {
        final (clock: _, together: _, :stroke, :float, seenThrough: _) =
            await aCanvas(tester, home: CanvasViewport());
        stroke.to(2);
        await atRest(tester);
        stroke.to(3);
        await tester.idle();
        expect(seen, hasLength(2), reason: '⛔premise: a step, in no frame');
        expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');

        // In one turn with a step, as a pen's last move and its lift come.
        stroke.to(4);
        change(stroke, float);
        await tester.idle();
        expect(seen, hasLength(2));
        expect(tester.binding.hasScheduledFrame, isTrue, reason: 'it asks');
        stroke.to(5);
        await tester.idle();
        expect(seen, hasLength(2));

        await tester.pump();
        expect(seen, hasLength(3), reason: 'the paint draws it all, once');
        stroke.to(6);
        await tester.idle();
        expect(seen, hasLength(4), reason: 'a step again, in no frame');
      });
    }

    // 🗣️F-783 (유저 2027-01-02): 「변형이나 직선도형같은것도」. Each laying of
    // a shape dragged is whole, and stands till it lands or is let go of.
    // ↩️Drawn by the app's next frame, as what lands is.
    testWidgets('🚨each laying of a shape in the hand is seen in no frame of '
        'the app\'s, as a stroke\'s step is — and let go of, from the '
        'canvas\'s paint on', (tester) async {
      final (clock: _, together: _, :stroke, float: _, seenThrough: _) =
          await aCanvas(tester, home: CanvasViewport());
      await atRest(tester);
      void laid(int red) => stroke.overlay.showResult(
        base: lineOf(RgbaColor(r: 0, g: 0, b: 0, a: 0)),
        blend: BrushBlendMode.color,
        tiles: [
          PromotedStrokeTile(
            TileCoord(x: 0, y: 0),
            lineOf(RgbaColor(r: red, g: 0, b: 0, a: 255)).tiles.values.single,
            1,
          ),
        ],
      );
      laid(9);
      await atRest(tester);
      seen.clear();
      for (final red in const [90, 250]) {
        laid(red);
        await tester.idle();
      }
      expect(seen, hasLength(2));
      expect(seen.first.pixels, isNot(seen.last.pixels), reason: 'LIVENESS');
      expect(tester.binding.hasScheduledFrame, isFalse);

      bool holdsTheLast() {
        final pixels = seen.last.pixels;
        return [
          for (var at = 0; at < pixels.length; at += 4)
            (pixels[at], pixels[at + 1], pixels[at + 2]),
        ].any((texel) => texel == (250, 0, 0) || texel == (0, 0, 250));
      }

      expect(holdsTheLast(), isTrue, reason: 'LIVENESS');
      stroke.overlay.reset();
      await tester.idle();
      expect(seen, hasLength(2));
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'it asks');
      await tester.pump();
      expect(seen, hasLength(3));
      expect(holdsTheLast(), isFalse, reason: 'nothing of it is left up');
    });

    testWidgets('🚨a box floated over a row lifted beside the live one is seen '
        'from the canvas\'s paint on as well', (tester) async {
      final lifted = SelectionFloatOverlay(null);
      addTearDown(lifted.dispose);
      final (clock: _, together: _, :stroke, float: _, :seenThrough) =
          await aCanvas(tester, home: CanvasViewport(), lifted: lifted);
      stroke.to(2);
      await atRest(tester);
      await seenThrough(CanvasViewport(), lifts: true);
      await atRest(tester);
      expect(texturesLaid(tester), 0, reason: '⛔premise');
      final steps = seen.length;

      lifted.value = floatAt(1);
      await tester.idle();
      expect(seen, hasLength(steps));
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'it asks');
      await tester.pump();
      expect(seen, hasLength(steps + 1));
    });

    testWidgets('a stroke taken up on a canvas at rest is seen from its first '
        'step on in no frame of the app\'s', (tester) async {
      final (clock: _, together: _, :stroke, float: _, seenThrough: _) =
          await aCanvas(tester, home: CanvasViewport());
      stroke.to(2);
      await tester.pump();
      stroke.overlay.reset();
      await atRest(tester);
      final steps = seen.length;

      // As a pen comes down: the overlay cleared for it, though it is clear.
      stroke.overlay.reset();
      stroke.to(3);
      await tester.idle();
      expect(seen, hasLength(steps + 1));
    });

    // 관제 2026-12-23: 「한 화면이 떠나는 조건은 센 프레임 수가 아니라, 다른
    // 화면이 같은 잉크를 담고 실제로 섰다는 사실이어야 합니다」 · 「창을
    // 옮기거나 패널을 열 때」.
    for (final (said, view, at, by) in [
      (
        'its view panned',
        CanvasViewport(panX: 9, panY: 4),
        Offset.zero,
        const Offset(9, 4),
      ),
      for (final by in const [Offset(9, 4), Offset(1, 0), Offset(0, 1)])
        ('it and all round it moved by $by', CanvasViewport(), by, by),
    ]) {
      testWidgets('🚨a canvas moved in the window ($said) has Flutter show the '
          'very picture seen beneath, moved, in the frame it moved in — and '
          'the next step at rest is seen beneath, where it stands now', (
        tester,
      ) async {
        final (gates: _, :hold) = aGpu();
        final (clock: _, :together, :stroke, float: _, :seenThrough) =
            await aCanvas(tester, home: CanvasViewport());
        stroke.to(2);
        await atRest(tester);
        final (before, hole) = (seen.last, holeLaid(tester));
        expect(together.seenBeneath, isTrue, reason: '⛔premise');

        // Whatever is drawn for where it is now is not up yet.
        hold();
        await seenThrough(view, at: at);
        final shown = texturesIn(tester).single;
        expect(shownScreens[shown.textureId], same(before.picture));
        expect(
          tester.renderObject<RenderBox>(find.byKey(screen)).localToGlobal(
            shown.rect.topLeft,
          ),
          hole.topLeft + by,
        );
        expect(together.seenBeneath, isFalse);
        expect(seen, hasLength(1));

        hold(on: false);
        await atRest(tester);
        for (final to in const [3.0, 4.0]) {
          stroke.to(to);
          await atRest(tester);
        }
        expect(texturesLaid(tester), 0);
        expect(
          (
            seen.last.place.x - before.place.x,
            seen.last.place.y - before.place.y,
          ),
          (at.dx, at.dy),
          reason: 'the texture\'s corner: a pan moves what is on it',
        );
      });
    }

    testWidgets('🚨till a zoomed view\'s frame is up the picture beneath, its '
        'hole and what is drawn over the canvas stand where they stood', (
      tester,
    ) async {
      final (:gates, :hold) = aGpu();
      final home = CanvasViewport();
      final (:clock, :together, :stroke, float: _, :seenThrough) =
          await aCanvas(tester, home: home);
      stroke.to(2);
      await atRest(tester);
      final (steps, hole) = (seen.length, holeLaid(tester));
      hold();

      final zoomed = CanvasViewport(zoom: 2);
      await seenThrough(zoomed);
      expect(gates, hasLength(1), reason: 'drawn for the view it moved to');
      expect(texturesLaid(tester), 0);
      expect(holeLaid(tester), hole);
      expect(clock.standing(zoomed), home);

      gates.last.complete();
      await tester.idle();
      stroke.to(3);
      await tester.idle();
      expect(seen, hasLength(steps), reason: 'the hole is not laid there yet');
      await tester.pump();
      expect(texturesLaid(tester), 1);
      expect(clock.standing(zoomed), zoomed);
      hold(on: false);
      await atRest(tester);
      expect(together.seenBeneath, isTrue, reason: 'the step after the zoom');
    });

    // 유저 2026-12-23 (card the-backdrop-is-black-while-the-canvas-is-seen-
    // beneath-the-window): 「줌인/아웃하면 페이스트보드 밖? 배경쪽이
    // 밝아졋다가 선 그리기 시작하면 다시 정상적으로 돌아와」.
    testWidgets('🚨what is seen beneath lies on the floor the app lays under '
        'the canvas: its colour, or the checker of an absent one from the '
        'box\'s corner on — and once that is another, on that', (tester) async {
      // Moved down, for the floor to be seen past the canvas's top.
      final home = CanvasViewport(panY: 40);
      final (clock: _, together: _, :stroke, float: _, :seenThrough) =
          await aCanvas(tester, home: home);
      // The box's first row off the picture seen last: the floor alone.
      Uint32List firstRow() {
        final box = tester.renderObject<RenderBox>(
          theFrameScreenIn(theFramesPicture()),
        );
        final (:picture, place: _, :pixels) = seen.last;
        final left = (picture.width - box.size.width) ~/ 2;
        final top = (picture.height - box.size.height) ~/ 2;
        final row = (top * picture.width + left) * 4;
        return Uint32List.fromList(
          pixels.buffer.asUint32List(
            pixels.offsetInBytes + row,
            box.size.width.toInt(),
          ),
        );
      }

      stroke.to(2);
      await atRest(tester);
      expect(firstRow().toSet(), {gpuColourOf(_floor.toARGB32())});
      expect(texturesLaid(tester), 0, reason: '⛔premise');

      const absent = (color: _floor, none: true);
      await seenThrough(home, floor: absent);
      await atRest(tester);
      expect(texturesLaid(tester), 0);
      final row = firstRow();
      expect(row.length, greaterThan(absentPlaneCell * 2), reason: 'LIVENESS');
      expect(row, [
        for (var x = 0; x < row.length; x += 1)
          gpuColourOf(
            (x ~/ absentPlaneCell).isEven ? absentPlaneLight : absentPlaneDark,
          ),
      ]);
    });

    testWidgets('a floor that is another is told to what lies on it, which '
        'nothing else builds again', (tester) async {
      final told = <StagePlane?>[];
      final lies = Builder(
        builder: (context) {
          told.add(StageFloor.under(context));
          return const SizedBox();
        },
      );
      const floors = [
        (color: _floor, none: false),
        (color: _floor, none: true),
      ];
      for (final floor in floors) {
        await tester.pumpWidget(StageFloor(backdrop: floor, child: lies));
      }
      expect(told, floors);
    });

    for (final (said, floor) in const <(String, StagePlane?)>[
      ('that nobody says', null),
      ('seen through itself', (color: Color(0x8000FF00), none: false)),
    ]) {
      testWidgets('on a floor $said, a step goes up in the app\'s own frames', (
        tester,
      ) async {
        final (clock: _, together: _, :stroke, float: _, seenThrough: _) =
            await aCanvas(tester, home: CanvasViewport(), floor: floor);
        for (final at in const [2.0, 3.0]) {
          stroke.to(at);
          await atRest(tester);
        }
        expect(seen, isEmpty);
        expect(texturesLaid(tester), 1);
      });
    }

    /// [count] frames of the app's, nothing asked of any.
    Future<void> frames(WidgetTester tester, int count) async {
      for (var frame = 0; frame < count; frame += 1) {
        tester.binding.scheduleFrame();
        await tester.pump();
      }
    }

    testWidgets('🚨as the app starts, nothing thrown, a step is seen beneath', (
      tester,
    ) async {
      AppGpu.debugReset();
      final (clock: _, :together, :stroke, float: _, seenThrough: _) =
          await aCanvas(tester, home: CanvasViewport());
      stroke.to(2);
      await tester.pump();
      await tester.pump();
      expect(seen, hasLength(1));
      expect(together.seenBeneath, isTrue);
    });

    testWidgets('🚨turned off, a step goes up in the app\'s own frames and no '
        'screen is opened — turned on, the next is seen beneath, and off '
        'again, the canvas is in the app\'s frames again at rest (유저 '
        '2026-12-22 「pc에서 그거로 사용하게」)', (tester) async {
      throwIt(on: false);
      final (clock: _, :together, :stroke, float: _, seenThrough: _) =
          await aCanvas(tester, home: CanvasViewport());
      for (final at in const [2.0, 3.0]) {
        stroke.to(at);
        await tester.pump();
        await tester.pump();
      }
      expect(texturesLaid(tester), 1);
      expect(together.seenBeneath, isFalse);
      expect(seen, isEmpty);
      expect(opened, 0);

      throwIt(on: true);
      await seenAnew(tester);
      await atRest(tester);
      expect(seen, hasLength(1), reason: 'at rest');
      stroke.to(4);
      await tester.pump();
      await tester.pump();
      expect(seen, hasLength(2));
      expect(texturesLaid(tester), 0);
      expect(opened, 1, reason: 'once, for all its frames');

      throwIt(on: false);
      await frames(tester, 2);
      expect(texturesLaid(tester), 1);
      expect(together.seenBeneath, isFalse);
      expect(
        shownScreens[texturesIn(tester).single.textureId]!.read(),
        seen.last.pixels,
        reason: 'the picture it was seen beneath as',
      );
    });

    testWidgets('🚨a step that can go there no more asks the app for its '
        'frame', (tester) async {
      final (clock: _, together: _, :stroke, float: _, seenThrough: _) =
          await aCanvas(tester, home: CanvasViewport());
      stroke.to(2);
      await atRest(tester);
      expect(texturesLaid(tester), 0, reason: '⛔premise');
      throwIt(on: false);
      await tester.idle();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');

      stroke.to(3);
      await tester.idle();
      expect(seen, hasLength(1));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await atRest(tester);
      expect(texturesLaid(tester), 1);
    });

    // 관제 2026-12-23, before an app starts with it on: 「창 밑의 그림이 안
    // 보이는 기계에서는 앱을 켤 때마다 첫 획의 1초쯤이 안 보인다」.
    group('the window is looked through before a step goes beneath it', () {
      const till = ScreenTurns.framesTillSubmitted + 2;

      /// Where in the window the last frame laid a hole over a spot.
      List<Rect> holes(WidgetTester tester) => [
        for (final layer in tester.layers.whereType<LookedThrough>())
          if (layer.laid case final PictureLayer hole)
            hole.canvasBounds.shift(
              tester
                  .renderObject<RenderBox>(
                    theFrameScreenIn(theFramesPicture()),
                  )
                  .localToGlobal(Offset.zero),
            ),
      ];

      /// A window of the app's laid over all there is, as a notice or a wait
      /// is.
      NavigatorState aWindowOver(WidgetTester tester) {
        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        unawaited(
          navigator.push<void>(
            PageRouteBuilder(
              opaque: false,
              pageBuilder: (_, _, _) => const SizedBox(),
            ),
          ),
        );
        return navigator;
      }

      testWidgets('🎯by a spot of the frame at rest: a hole over it alone, '
          'laid once it is marked beneath and gone once it is found — and '
          'then the frame goes there, and a step', (tester) async {
        final look = Completer<bool>();
        looks.add(look.future);
        final (clock: _, :together, :stroke, float: _, seenThrough: _) =
            await aCanvas(
              tester,
              home: CanvasViewport(),
              at: const Offset(30, 20),
              lookedThrough: false,
            );
        await frames(tester, till);
        expect(spots, hasLength(1));
        expect(markedAt, hasLength(1));
        final box = tester.renderObject<RenderBox>(
          theFrameScreenIn(theFramesPicture()),
        );
        final texture = shownScreens[tester.layers
            .whereType<TextureLayer>()
            .single
            .textureId]!;
        final corner = (
          30 - (texture.width - box.size.width) ~/ 2,
          20 - (texture.height - box.size.height) ~/ 2,
        );
        expect(markedAt.single, _placeAt(corner.$1, corner.$2));
        // Its middle, in the window's pixels.
        final middle = Rect.fromCenter(
          center: Offset(30 + box.size.width / 2, 20 + box.size.height / 2),
          width: GpuUnder.spotSide.toDouble(),
          height: GpuUnder.spotSide.toDouble(),
        );
        expect(
          (spots.single.$1 + corner.$1, spots.single.$2 + corner.$2),
          (middle.left, middle.top),
        );

        await frames(tester, 1);
        expect(texturesLaid(tester), 1, reason: 'the frame, but for the hole');
        expect(holes(tester), [middle]);
        expect(looked, 0, reason: 'Flutter shows none of it yet');
        await frames(tester, till);
        expect(looked, 1, reason: 'once Flutter has shown the hole');
        expect(seen, isEmpty);

        look.complete(true);
        await atRest(tester);
        expect(holes(tester), isEmpty);
        expect(BeneathTheWindow.inAWord, 'seen');
        expect(seen, hasLength(1));

        stroke.to(2);
        await tester.pump();
        await tester.pump();
        expect(seen, hasLength(2));
        expect(together.seenBeneath, isTrue);
        await atRest(tester);
        expect(looked, 1, reason: 'found, it is asked no more');
        expect(tester.binding.hasScheduledFrame, isFalse);
      });

      testWidgets('🚨a step before that is up in the app\'s own frames, all of '
          'it: no hole is laid over a frame that came after the one marked', (
        tester,
      ) async {
        final (clock: _, :together, :stroke, float: _, seenThrough: _) =
            await aCanvas(
              tester,
              home: CanvasViewport(),
              lookedThrough: false,
            );
        await frames(tester, till + 1);
        expect(holes(tester), hasLength(1), reason: '⛔premise');

        for (final at in const [2.0, 3.0]) {
          stroke.to(at);
          for (var frame = 0; frame < 2; frame += 1) {
            await tester.pump();
            expect(holes(tester), isEmpty, reason: 'at $at, frame $frame');
          }
          expect(seen, isEmpty);
          expect(texturesLaid(tester), 1);
          expect(together.seenBeneath, isFalse);
        }
        expect(looked, 0, reason: 'gone before it was looked at');
        // Looked through at rest again.
        await atRest(tester);
        expect(BeneathTheWindow.inAWord, 'seen');
      });

      testWidgets('🚨a step that came before any hole was laid leaves a canvas '
          'that is looked through once it rests, with nothing else painting '
          'it', (tester) async {
        final (clock: _, together: _, :stroke, float: _, seenThrough: _) =
            await aCanvas(
              tester,
              home: CanvasViewport(),
              lookedThrough: false,
            );
        await frames(tester, 1);
        expect(markedAt, isEmpty, reason: '⛔premise: the look has begun');

        stroke.to(2);
        await atRest(tester);

        expect(markedAt, hasLength(1));
        expect(BeneathTheWindow.inAWord, 'seen');
      });

      testWidgets('🚨a canvas moved in the window meanwhile has no hole: the '
          'picture marked beneath is where it was', (tester) async {
        looks.add(Completer<bool>().future);
        final (clock: _, together: _, stroke: _, float: _, :seenThrough) =
            await aCanvas(
              tester,
              home: CanvasViewport(),
              at: const Offset(30, 20),
              lookedThrough: false,
            );
        await frames(tester, till + 1);
        expect(holes(tester), hasLength(1), reason: '⛔premise');

        await seenThrough(CanvasViewport(), at: const Offset(31, 20));
        expect(holes(tester), isEmpty);
        expect(texturesLaid(tester), 1);
      });

      testWidgets('🚨not found, the canvas is in the app\'s own frames, and '
          'each that comes to rest is looked through, at another spot — '
          'as often as a run allows', (tester) async {
        looks.addAll([for (var n = 0; n < 40; n += 1) Future.value(false)]);
        final (clock: _, :together, :stroke, float: _, seenThrough: _) =
            await aCanvas(tester, home: CanvasViewport(), lookedThrough: false);
        await frames(tester, 2 * till + 2);
        expect(looked, 1);
        expect(tester.binding.hasScheduledFrame, isFalse);
        for (var rest = 1; rest <= 30; rest += 1) {
          stroke.to(rest.toDouble());
          await atRest(tester);
          expect(texturesLaid(tester), 1);
          expect(holes(tester), isEmpty);
        }
        expect(seen, isEmpty);
        expect(together.seenBeneath, isFalse);
        expect(looked, 24);
        expect(spots.take(5).toSet(), hasLength(5));
        expect(BeneathTheWindow.inAWord, 'not seen yet');
      });

      testWidgets('🎯not found, a canvas that rests is looked through again by '
          'itself — till it is, twice as long after each —, and its next step '
          'goes there', (tester) async {
        looks.addAll([Future.value(false), Future.value(false)]);
        final (clock: _, together: _, :stroke, float: _, seenThrough: _) =
            await aCanvas(
              tester,
              home: CanvasViewport(),
              lookedThrough: false,
            );
        await frames(tester, 2 * till + 2);
        expect(looked, 1, reason: '⛔premise');
        expect(BeneathTheWindow.inAWord, 'not seen yet');

        const first = Duration(milliseconds: 250);
        for (final (at, pause) in [first, first * 2].indexed) {
          await tester.pump(pause - const Duration(milliseconds: 1));
          expect(tester.binding.hasScheduledFrame, isFalse);
          await tester.pump(const Duration(milliseconds: 1));
          await frames(tester, 2 * till + 2);
          expect(looked, at + 2);
        }
        expect(BeneathTheWindow.inAWord, 'seen');
        expect(spots.toSet(), hasLength(3), reason: 'each at another spot');

        stroke.to(2);
        await tester.pump();
        expect(seen, isNotEmpty);
        await atRest(tester);
      });

      // A file opened behind its wait window, and drawn on as that went.
      testWidgets('🎯not while a window of the app\'s stands over it — no look '
          'is used up by it — but as that window goes, and the first step '
          'after it goes there', (tester) async {
        // The one begun as the window came: it read that.
        looks.add(Future.value(false));
        final (clock: _, together: _, :stroke, float: _, seenThrough: _) =
            await aCanvas(
              tester,
              home: CanvasViewport(),
              lookedThrough: false,
            );
        final navigator = aWindowOver(tester);
        await atRest(tester);
        expect(looked, 1, reason: '⛔premise');
        await tester.pump(const Duration(minutes: 1));
        await atRest(tester);
        expect((looked, spots.length), (1, 1));

        navigator.pop();
        await atRest(tester);
        expect(looked, 2);
        expect(BeneathTheWindow.inAWord, 'seen');
        seen.clear();
        stroke.to(2);
        await tester.pump();
        expect(seen, isNotEmpty);
        await atRest(tester);
      });

      testWidgets('nor a canvas that comes under a window that stands already, '
          'its picture there from the first — till that goes', (tester) async {
        looks.add(Future.value(false));
        final (clock: _, together: _, stroke: _, float: _, :seenThrough) =
            await aCanvas(
              tester,
              home: CanvasViewport(),
              lookedThrough: false,
            );
        await frames(tester, 2 * till + 2);
        expect(looked, 1, reason: '⛔premise');
        final navigator = aWindowOver(tester);
        await tester.pumpAndSettle();
        await seenThrough(CanvasViewport(), stands: false);
        await seenThrough(CanvasViewport());
        await theFrameIsShown(tester);
        await atRest(tester);
        expect(spots, hasLength(1));

        navigator.pop();
        await atRest(tester);
        expect(looked, 2);
        expect(BeneathTheWindow.inAWord, 'seen');
      });

      testWidgets('nor once the canvas is gone: nothing is left to ask', (
        tester,
      ) async {
        looks.add(Future.value(false));
        await aCanvas(tester, home: CanvasViewport(), lookedThrough: false);
        await frames(tester, 2 * till + 2);
        expect(looked, 1, reason: '⛔premise: another look is waited for');
        await tester.pumpWidget(const SizedBox());
        // ⛔A timer left is this test's failure, by the binding's own word.
      });

      testWidgets('nor is it looked through twice where a step '
          'came', (tester) async {
        looks.add(Future.value(false));
        final (clock: _, together: _, :stroke, float: _, seenThrough: _) =
            await aCanvas(
              tester,
              home: CanvasViewport(),
              lookedThrough: false,
            );
        await frames(tester, 2 * till + 2);
        expect(looked, 1, reason: '⛔premise');
        stroke.to(2);
        await atRest(tester);
        expect(looked, 2, reason: 'the frame the step left was, at once');
        await tester.pump(const Duration(seconds: 1));
        await atRest(tester);
        expect(looked, 2);
      });

      // 관제 2026-12-30: 「창 밑을 정말 세울 수 없는 기기에서 끝없이 돌지
      // 않는지 … 쉬는 앱의 CPU 와 GPU 를 깨우지 않는 것까지 시험으로」.
      for (final read in const [true, false]) {
        testWidgets('🚨never found (its spot read: $read), it is asked as often '
            'as a run allows and no more: a canvas at rest has the app draw '
            'nothing between and nothing after', (tester) async {
          looks.addAll([for (var n = 0; n < 40; n += 1) Future.value(false)]);
          isRead = read;
          await aCanvas(tester, home: CanvasViewport(), lookedThrough: false);
          await frames(tester, 2 * till + 2);
          for (var look = 1; look < 24; look += 1) {
            expect(spots, hasLength(look));
            expect(tester.binding.hasScheduledFrame, isFalse);
            await tester.pump(BeneathTheWindow.untilTheNextLook);
            await frames(tester, 2 * till + 2);
          }
          expect((spots.length, looked), (24, read ? 24 : 0));
          var drawn = 0;
          tester.binding.addPersistentFrameCallback((_) => drawn += 1);
          // Past the longest it could rest by its law.
          await tester.pump(BeneathTheWindow.untilTheNextLook * 2);
          expect(tester.binding.hasScheduledFrame, isFalse);
          expect((spots.length, drawn), (24, 0));
        });
      }

      testWidgets('🚨where nothing can stand beneath the window, or it is '
          'thrown off, a canvas at rest is looked through never', (
        tester,
      ) async {
        for (final none in const [true, false]) {
          BeneathTheWindow.debugForget();
          BeneathTheWindow.debugOpen = (_) => none
              ? null
              : throw StateError('thrown off, none is opened');
          throwIt(on: none);
          await aCanvas(tester, home: CanvasViewport(), lookedThrough: false);
          await frames(tester, 2 * till + 2);
          await tester.pump(const Duration(days: 1));
          expect(tester.binding.hasScheduledFrame, isFalse);
          expect((looked, spots.length), (0, 0));
          await tester.pumpWidget(const SizedBox());
        }
      });

      // By the engine's own look, in a window the system composes.
      for (final gone in const [false, true]) {
        testWidgets(
          gone
              ? '🚨by the engine: where the mark is not seen, no step goes '
                    'there'
              : 'by the engine: where it is, the frame goes there, and a '
                    'step',
          skip: !Platform.isWindows,
          (tester) async {
            // A machine with no compositor, or none this engine can hand a
            // picture, has nothing to look at (관제 2026-12-23): said, and
            // passed over — one that has it and shows nothing is not.
            final UnseenAppWindow window;
            final GpuUnder under;
            try {
              window = UnseenAppWindow.open();
            } on StateError catch (why) {
              markTestSkipped('no window is composed here: ${why.message}');
              return;
            }
            addTearDown(window.close);
            try {
              under = GpuUnder(appGpuEngine);
            } on GpuRefused catch (why) {
              markTestSkipped('no screen beneath a window: ${why.message}');
              return;
            }
            bool? found;
            BeneathTheWindow.debugOpen = (_) => (
              show: (picture, place, {required marked}) {
                if (!marked) {
                  seen.add(
                    (picture: picture, place: place, pixels: picture.read()),
                  );
                }
                under.show(picture, place.x, place.y, marked: marked);
                // The window shows the picture there without its mark.
                if (gone) {
                  under.show(picture, place.x, place.y);
                }
              },
              reads: (picture, spot) =>
                  under.reads(picture, spot.$1, spot.$2),
              look: () async => found = await under.look(),
              over: () => null,
              free: under.free,
            );
            final (clock: _, :together, :stroke, float: _, seenThrough: _) =
                await aCanvas(
                  tester,
                  home: CanvasViewport(),
                  lookedThrough: false,
                );
            expect(
              await settleAsync(
                tester,
                () => found != null,
                everyFrame: window.answers,
              ),
              isTrue,
              reason: 'LIVENESS: it was looked through',
            );
            expect(found, !gone);
            await atRest(tester);

            stroke.to(2);
            await tester.pump();
            await tester.pump();
            expect(seen, hasLength(gone ? 0 : 2));
            expect(together.seenBeneath, !gone);
            await tester.pumpWidget(const SizedBox());
            expect(GpuUnder.debugLive, 1);
            BeneathTheWindow.debugForget();
            expect(GpuUnder.debugLive, 0);
          },
        );
      }
    });

    for (final (said, zoom) in const [
      ('fit', 0.61),
      ('100%', 1.0),
      ('200%', 2.0),
    ]) {
      testWidgets('🚨the picture seen beneath is the one the app\'s own '
          'frames show, pixel for pixel ($said)', (tester) async {
        final view = CanvasViewport(zoom: zoom, panX: 3, panY: 2);
        Future<Uint8List> after({required bool beneath}) async {
          seen.clear();
          final open = BeneathTheWindow.debugOpen;
          if (!beneath) {
            BeneathTheWindow.debugOpen = (_) => null;
          }
          final (clock: _, together: _, :stroke, float: _, seenThrough: _) =
              await aCanvas(tester, home: view);
          for (final at in const [2.0, 7.0, 11.0]) {
            stroke.to(at);
            await tester.pump();
            await tester.pump();
          }
          final Uint8List pixels;
          if (beneath) {
            expect(seen, hasLength(3), reason: '⛔premise: seen there');
            pixels = seen.last.pixels;
          } else {
            expect(seen, isEmpty, reason: '⛔premise: seen in the app\'s');
            expect(BeneathTheWindow.inAWord, 'none here');
            pixels = shownScreens[tester.layers
                    .whereType<TextureLayer>()
                    .single
                    .textureId]!
                .read();
          }
          await tester.pumpWidget(const SizedBox());
          BeneathTheWindow.debugForget();
          BeneathTheWindow.debugOpen = open;
          return pixels;
        }

        final inTheAppsFrames = await after(beneath: false);
        final beneath = await after(beneath: true);

        expect(beneath, inTheAppsFrames);
        expect(
          beneath.buffer.asUint32List().toSet().length,
          greaterThan(2),
          reason: 'LIVENESS: the paper, the cel and the stroke in hand',
        );
      });
    }
  });
}
