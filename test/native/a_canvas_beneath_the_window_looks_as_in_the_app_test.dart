import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/frame_id.dart' show PictureId;
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart' show EffectKind;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/stage_planes.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/viewport_point.dart';
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart' show CanvasTool;
import 'package:anicel/src/ui/camera/camera_frame_overlay.dart';
import 'package:anicel/src/ui/canvas/paper_background.dart'
    show absentPlaneDark, absentPlaneLight;
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/canvas_adjust.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_folder_made_by_hand.dart';
import '../helpers/an_app_on_the_glass.dart';
import '../helpers/panel_finders.dart' show visibleCanvasPoint;

/// 🚨★★★THE WINDOW LOOKS THE SAME WHICHEVER WAY THE CANVAS IS SEEN: put
/// together as the compositor does, what the app draws over the canvas seen
/// beneath it is, pixel for pixel, the app with the canvas in its own
/// frames — while a stroke is in hand, and once it landed.
///
/// 🗣️유저 2026-12-23 (card the-backdrop-is-black-while-the-canvas-is-seen-
/// beneath-the-window): 「줌인/아웃하면 페이스트보드 밖? 배경쪽이 밝아졋다가
/// 선 그리기 시작하면 다시 정상적으로 돌아와」 · 「최대한 둘 다 근본/구조적으로
/// 해결할것」. ⛔Never the picture alone: the canvas's picture was the same
/// both ways all along, and what showed through it was not (관제 the same
/// day, 「시험은 그림 표면이 아니라 합성된 결과로 견줍니다」).
void main() {
  opensTheEnginesScreens();

  const opaque = (argb: 0xFF26323A, none: false);
  final stages =
      <String, ({StagePlaneSetting backdrop, StagePlaneSetting board})>{
    'a dark one': (backdrop: (argb: 0xFF141517, none: false), board: opaque),
    'a light one': (backdrop: (argb: 0xFFEDE6D8, none: false), board: opaque),
    'a strong one': (backdrop: (argb: 0xFF1E8C46, none: false), board: opaque),
    'none': (backdrop: (argb: 0xFF141517, none: true), board: opaque),
    'a pasteboard seen through, on a colour': (
      backdrop: (argb: 0xFFC87832, none: false),
      board: (argb: 0x6626323A, none: false),
    ),
    'a pasteboard seen through, on none': (
      backdrop: (argb: 0xFF141517, none: true),
      board: (argb: 0x6626323A, none: false),
    ),
  };

  // ⚠️A case for each few: both ways photographed whole, all of them in one
  // took as long as a case may on a busy machine.
  for (final ratio in const [1.0, 1.5]) {
    // The shade the app lays past the camera's frame.
    late int shade;

    /// The window on each floor of [on], by its name — and made [smaller]
    /// then — with the canvas in the app's own frames and beneath the window:
    /// alike.
    Future<({Map<String, Photo> inTheApp, Map<String, Photo> beneath})>
    photosOn(
      WidgetTester tester,
      List<String> on, {
      bool smaller = false,
    }) async {
      Future<Map<String, Photo>> photos({required bool beneath}) async {
        final app = await AppOnTheGlass.open(
          tester,
          beneath: beneath,
          devicePixelRatio: ratio,
          forAPhoto: true,
        );
        // Out till the floor is seen past the pasteboard.
        for (var notch = 0; notch < 24; notch += 1) {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: visibleCanvasPoint(tester),
              scrollDelta: const Offset(0, 100),
              kind: PointerDeviceKind.mouse,
            ),
          );
          await app.frames(1);
        }
        await app.inRealTime(4);

        final taken = <String, Photo>{};
        Future<void> aStroke(String said) async {
          final pen = await app.aLine(
            Offset(-40, -30 + 5.0 * taken.length),
            step: const Offset(9, 3),
          );
          await app.frames(2);
          expect(
            app.beneathNow != null,
            beneath,
            reason: '⛔premise: $said, a stroke in hand',
          );
          taken['$said, a stroke in hand'] = await app.photo();
          await pen.up();
          await app.frames(4);
          taken['$said, landed'] = await app.photo();
        }

        final dim = app.session.cameraViewMode.dim.value;
        shade = (dim * 255).round() << 24;
        final planes = app.session.projectSettings;
        for (final said in on) {
          final stage = stages[said]!;
          planes
            ..setProjectBackdrop(stage.backdrop)
            ..setPasteboard(stage.board);
          await app.inRealTime(3);
          if (beneath) {
            await app.goesBeneath();
          }
          await aStroke(said);
        }
        if (smaller) {
          // The canvas's box another, and elsewhere: its corner's checker too
          // — from the very frame it is moved in.
          // ⚠️Its canvas moves 120 device pixels at the most: a frame drawn as
          // the box holds alone, as one that lets the shade go is, spares 128
          // to a side, and a step past them stands bare there for a frame.
          await tester.binding.setSurfaceSize(const Size(1440, 800));
          for (final frame in const ['first', 'second', 'third']) {
            await app.frames(1);
            taken['a window made smaller, its $frame frame'] =
                await app.photo();
          }
          await app.inRealTime(4);
          await aStroke('a window made smaller');
        }
        await tester.pumpWidget(const SizedBox());
        return taken;
      }

      final inTheApp = await photos(beneath: false);
      final beneath = await photos(beneath: true);
      expect(_apart(inTheApp, beneath), isEmpty);
      return (inTheApp: inTheApp, beneath: beneath);
    }

    /// And by what the stage is set to, for the two could be off alike: a
    /// floor past the pasteboard as it was set, and one seen through the
    /// pasteboard as the two make it — in hand and landed.
    void showsTheColours(
      ({Map<String, Photo> inTheApp, Map<String, Photo> beneath}) taken,
      List<(String, int)> colours,
    ) {
      for (final when in const ['a stroke in hand', 'landed']) {
        for (final (said, colour) in colours) {
          for (final (way, photos) in [
            ('in the app', taken.inTheApp),
            ('beneath', taken.beneath),
          ]) {
            expect(
              _pixelsOf(photos['$said, $when']!.shot, _over(shade, colour)),
              greaterThan(100000),
              reason: '$said, $when, $way: ${colour.toRadixString(16)}',
            );
          }
        }
      }
    }

    int apart(Photo one, Photo two) {
      final (a, b) = (one.shot.rgba, two.shot.rgba);
      var count = 0;
      for (var at = 0; at < a.length; at += 4) {
        count += a[at] == b[at] ? 0 : 1;
      }
      return count;
    }

    testWidgets('at a ratio of $ratio, over a floor of a colour', (
      tester,
    ) async {
      final taken = await photosOn(tester, const [
        'a dark one',
        'a light one',
        'a strong one',
      ]);
      // The shade is the picture's there: laid by the app over what is seen
      // beneath, it would lie over the cursor too (card
      // the-tablets-have-a-screen-beneath-too, 2026-12-30).
      expect(
        taken.beneath['a strong one, a stroke in hand']!.halfClear.length,
        lessThan(10000),
        reason: 'what the app lays over the picture seen beneath',
      );
      showsTheColours(taken, const [
        ('a dark one', 0xFF141517),
        ('a light one', 0xFFEDE6D8),
        ('a strong one', 0xFF1E8C46),
      ]);
      expect(
        apart(
          taken.inTheApp['a dark one, landed']!,
          taken.inTheApp['a light one, landed']!,
        ),
        greaterThan(10000),
        reason: 'LIVENESS: the floor is seen past the pasteboard',
      );
    });

    testWidgets('at a ratio of $ratio, over none, and through the pasteboard', (
      tester,
    ) async {
      final taken = await photosOn(tester, const [
        'a light one',
        'none',
        'a pasteboard seen through, on a colour',
        'a pasteboard seen through, on none',
      ]);
      const backdrop = 0xFFC87832;
      int through(int floor) => _over(0x6626323A, floor);
      showsTheColours(taken, [
        ('none', absentPlaneLight),
        ('none', absentPlaneDark),
        ('a pasteboard seen through, on a colour', backdrop),
        ('a pasteboard seen through, on a colour', through(backdrop)),
        ('a pasteboard seen through, on none', through(absentPlaneLight)),
        ('a pasteboard seen through, on none', through(absentPlaneDark)),
      ]);
      Photo landed(String said) => taken.inTheApp['$said, landed']!;
      expect(
        apart(
          landed('a pasteboard seen through, on a colour'),
          landed('a pasteboard seen through, on none'),
        ),
        greaterThan(apart(landed('none'), landed('a light one'))),
        reason: 'LIVENESS: through the pasteboard too',
      );
    });

    testWidgets('at a ratio of $ratio, in a window made smaller', (
      tester,
    ) async {
      await photosOn(
        tester,
        const ['a pasteboard seen through, on none'],
        smaller: true,
      );
    });
  }

  // 🚨WHAT MOVES IS THE APP'S TO DRAW (card an-outline-drawn-by-hand-keeps-up-
  // with-the-cursor). 🔬검증/서피스 2026-12-31: with the shade in every
  // picture, the camera's frame dragged stood 3 px and more off it in 71 of
  // 97 pictures, and a drag of 6 s took 1.6 s more of the GPU.
  //
  // And where it goes from the picture to the app and back, 관제 the same day:
  // 「끌기 시작의 첫 프레임과 멈춘 뒤 그림 안으로 들어가는 프레임에서, 어둠이 한
  // 프레임도 없거나 두 번 깔리지 않는지」.
  for (final beneath in const [true, false]) {
    testWidgets('🎯the shade past the camera\'s frame is at its outline, laid '
        'once, in every frame of a canvas seen '
        '${beneath ? 'beneath the window' : 'in the app'} — as it is dragged, '
        'let rest, turned off and on, zoomed, panned, stepped and played', (
      tester,
    ) async {
      final app = await AppOnTheGlass.open(
        tester,
        beneath: beneath,
        forAPhoto: true,
      );
      final session = app.session;
      final camera = session.camera;
      final view = session.cameraViewMode;
      // The frame small, in the midst of the paper that no panel covers, and
      // elsewhere three frames on.
      final stood = camera.cameraPoseAtCurrentFrame;
      final off =
          visibleCanvasPoint(tester) -
          cameraCenterInViewport(
            pose: stood,
            viewport: session.canvasViewport.value!,
          );
      CameraPose smallAt(Offset place) => stood.copyWith(
        scale: 0.25,
        center: CanvasPoint(
          x: stood.center.x + place.dx,
          y: stood.center.y + place.dy,
        ),
      );
      final small = smallAt(off);
      camera.setCameraKeyframeAtCurrentFrame(small);
      session.selectFrameIndex(3);
      camera.setCameraKeyframeAtCurrentFrame(
        smallAt(off + const Offset(45, 21)),
      );
      session.selectFrameIndex(0);
      await app.inRealTime(8);
      if (beneath) {
        await app.goesBeneath();
      }

      late int paper;
      late Rect stoodAt;
      int shadeOf(double dim) => (dim * 255).round() << 24;

      /// How the window as it is now has the shade otherwise than once past
      /// each side of the outline drawn and nowhere before it — or anywhere,
      /// where none is drawn; null where it is right — or, with [orStill],
      /// where the picture before is seen yet, whole, with the shade it had.
      Future<String?> isWrong({int? orStill}) async {
        final shot = (await app.photo()).shot;
        int at(Offset place) {
          final pixel = (place.dy.floor() * shot.width + place.dx.floor()) * 4;
          final [r, g, b] = shot.rgba.sublist(pixel, pixel + 3);
          return 0xFF << 24 | r << 16 | g << 8 | b;
        }

        final outline = find.byType(CameraFrameOverlay);
        final isDrawn = outline.evaluate().isNotEmpty;
        if (isDrawn) {
          final drawn = tester.widget<CameraFrameOverlay>(outline);
          final from = tester.getTopLeft(outline);
          final corners = cameraFrameCornersInViewport(
            pose: drawn.pose,
            cameraFrameSize: drawn.cameraFrameSize,
            viewport: drawn.viewport,
          );
          stoodAt = Rect.fromPoints(corners[0] + from, corners[2] + from);
        }
        final aside = Offset(stoodAt.width / 5, stoodAt.height / 5);
        String? against(int? shade) {
          for (final (side, spot, out) in [
            ('above', stoodAt.topLeft + Offset(aside.dx, 0), const Offset(0, -1)),
            (
              'below',
              stoodAt.bottomRight - Offset(aside.dx, 0),
              const Offset(0, 1),
            ),
            (
              'before',
              stoodAt.topLeft + Offset(0, aside.dy),
              const Offset(-1, 0),
            ),
            (
              'after',
              stoodAt.bottomRight - Offset(0, aside.dy),
              const Offset(1, 0),
            ),
          ]) {
            for (final (where, place, should) in [
              ('in', spot - out * 4, paper),
              (
                'out',
                spot + out * 4,
                shade == null ? paper : _over(shade, paper),
              ),
            ]) {
              final is_ = at(place);
              if (const [16, 8, 0].any(
                (shift) =>
                    ((is_ >> shift & 0xFF) - (should >> shift & 0xFF)).abs() > 4,
              )) {
                return '$side, $where: ${is_.toRadixString(16)}, not '
                    '${should.toRadixString(16)}';
              }
            }
          }
          return null;
        }

        final how = against(isDrawn ? shadeOf(view.dim.value) : null);
        return orStill != null && against(orStill) == null ? null : how;
      }

      // The paper bare: what it is without the shade.
      paper = 0xFFFFFFFF;
      expect(await isWrong(), isNull, reason: 'at rest');

      /// Whether the picture seen has the shade: the app lays it else.
      Future<bool> isInThePicture() async =>
          app.beneathNow != null &&
          (await app.photo()).halfClear.length < 10000;
      expect(await isInThePicture(), beneath, reason: '⛔premise');

      app.putUnderTheHole = 0;
      final wrong = <String>[];

      /// [frames] frames, looked at each — the first [orStill] as it stood,
      /// where what is asked is a picture the frame after has.
      Future<void> looksAt(String said, int frames, {int? orStill}) async {
        for (var frame = 1; frame <= frames; frame += 1) {
          await app.inRealTime(1);
          if (await isWrong(orStill: frame == 1 ? orStill : null)
              case final how?) {
            wrong.add('$said, its frame $frame: $how');
          }
        }
      }

      // The frame dragged on the canvas (I-80).
      final whole = CameraSizeDraft(size: camera.cameraFrameSize);
      session.canvasAdjust.begin(whole);
      await looksAt('opened', 2);
      var drawn = 0;
      for (var step = 1; step <= 8; step += 1) {
        session.canvasAdjust.show(whole.scaled(1 + step / 20, 1 + step / 20));
        await looksAt('dragged to $step', 1);
        if (step > 2) {
          expect(
            AppOnTheGlass.framesDrawn,
            drawn,
            reason: 'step $step: the outline is the app\'s to move',
          );
        }
        // The first takes the shade out of the picture.
        drawn = AppOnTheGlass.framesDrawn;
      }
      await looksAt('held', 10);
      expect(await isInThePicture(), beneath, reason: 'at rest again');
      session.canvasAdjust.end();
      await looksAt('let go of', 10);

      // Keyed elsewhere, the playhead where it is.
      camera.setCameraKeyframeAtCurrentFrame(
        smallAt(off + const Offset(30, 14)),
      );
      await looksAt('moved', 10);
      expect(await isInThePicture(), beneath, reason: 'moved');
      camera.setCameraKeyframeAtCurrentFrame(small);
      await looksAt('moved back', 10);

      view.toggle();
      await looksAt('turned off', 10);
      expect(find.byType(CameraFrameOverlay), findsNothing);
      view.toggle();
      await looksAt('turned on', 10);
      expect(await isInThePicture(), beneath, reason: 'turned on');
      final darker = shadeOf(view.dim.value);
      session.opacityVerbs.setLayerOpacity(
        layerId: session.activeCutOrNull!.layers
            .firstWhere((row) => row.kind == LayerKind.camera)
            .id,
        opacity: 0.3,
      );
      await looksAt('made lighter', 10, orStill: darker);

      final straight = session.canvasViewport.value!;
      session.canvasViewport.value = straight.zoomedAround(
        nextZoom: straight.zoom * 1.25,
        anchor: ViewportPoint(x: 600, y: 300),
      );
      await looksAt('zoomed', 10);
      for (var step = 1; step <= 3; step += 1) {
        session.canvasViewport.value = session.canvasViewport.value!.translated(
          dx: 12,
          dy: 7,
        );
        await looksAt('panned by $step', 1);
      }
      await looksAt('panned', 10);
      session.canvasViewport.value = straight;
      await looksAt('put back', 10);
      expect(await isInThePicture(), beneath, reason: 'put back');

      for (final frame in const [1, 2, 3, 0]) {
        session.selectFrameIndex(frame);
        await looksAt('stepped to $frame', 3);
      }
      await looksAt('stepped', 8);
      expect(await isInThePicture(), beneath, reason: 'stepped');

      session.playbackRig.playback.play(scope: PlaybackScope.activeCut);
      await looksAt('played', 6, orStill: shadeOf(view.dim.value));
      session.playbackRig.playback.stop();
      await looksAt('stopped', 10);

      expect(wrong, isEmpty);
      expect(
        app.putUnderTheHole,
        0,
        reason: 'the shade comes and goes by a frame of the app\'s',
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  // The shade is laid anew at each build: one that says the same asks the
  // canvas for no frame.
  testWidgets('built again with nothing moved, the canvas draws no frame', (
    tester,
  ) async {
    final app = await AppOnTheGlass.open(
      tester,
      beneath: true,
      forAPhoto: true,
    );
    await app.inRealTime(8);
    expect(
      app.session.cameraViewMode.enabled.value,
      isTrue,
      reason: '⛔premise: a shade is laid',
    );
    final canvas = tester.element(find.byType(EditorCanvasArea));
    var before = AppOnTheGlass.framesDrawn;
    app.session.cameraViewMode.toggle();
    await app.inRealTime(8);
    app.session.cameraViewMode.toggle();
    await app.inRealTime(8);
    expect(
      AppOnTheGlass.framesDrawn,
      greaterThan(before + 1),
      reason: '⛔premise: the shade gone and laid again is drawn',
    );
    before = AppOnTheGlass.framesDrawn;
    canvas.markNeedsBuild();
    await app.inRealTime(2);
    expect(AppOnTheGlass.framesDrawn, before);
    await tester.pumpWidget(const SizedBox());
  });

  // 🗣️유저 2026-12-30 (card the-tablets-have-a-screen-beneath-too): 「버그같은거
  // 확실하게 싹 다 확인하고 괜찮으면 on인상태로 해도 될거같은데」 — and turned
  // off, a stroke goes the way it goes where no such screen stands (관제 the
  // same day: 「켬과 끔의 화소가 같은지 보는 것은 한 번 재고 끝내지 말고
  // 시험으로」).
  final ways = <String, Map<String, void Function()> Function(AppOnTheGlass)>{
    'through every kind of view': (app) {
      final shown = app.session.canvasViewport;
      final straight = shown.value!;
      final anchor = ViewportPoint(x: 600, y: 300);
      void turned(CanvasViewport to) => shown.value = to;
      return {
        'bare': () {},
        'closer': () =>
            turned(straight.zoomedAround(nextZoom: 2.5, anchor: anchor)),
        'turned by 15 degrees': () => turned(
          straight.rotatedAround(nextRotationDegrees: 15, anchor: anchor),
        ),
        'turned and flipped': () => turned(
          straight
              .rotatedAround(nextRotationDegrees: 15, anchor: anchor)
              .flippedAround(anchor: anchor),
        ),
        'straight again': () => turned(straight),
      };
    },
    'by every kind of brush': (app) {
      final bare = app.tool;
      return {
        'bare': () {},
        'an eraser': () =>
            app.tool = bare.copyWith(tool: CanvasTool.eraser, size: 24),
        'a soft brush': () =>
            app.tool = bare.copyWith(size: 60, hardness: 0.1, opacity: 0.6),
        'a brush that multiplies': () => app.tool = bare.copyWith(
          size: 30,
          color: 0xFFE05030,
          opacity: 0.7,
          blendMode: BrushBlendMode.multiply,
        ),
        'a brush that mixes': () => app.tool = bare.copyWith(
          size: 30,
          color: 0xFF3060E0,
          mixesGroundColor: true,
        ),
        'a very large brush': () => app.tool = bare.copyWith(
          size: 700,
          color: 0xFF60B070,
          opacity: 0.3,
        ),
      };
    },
    'over every kind of row': (app) {
      final session = app.session;
      final bare = app.tool;
      final base = session.activeLayerId!;
      LayerId aRowOverIt() {
        session.layerStack.addLayer();
        session.createDrawingAtCurrentFrame();
        return session.activeLayerId!;
      }

      late LayerId over;
      return {
        'a very large brush': () => app.tool = bare.copyWith(
          size: 700,
          color: 0xFF60B070,
          opacity: 0.3,
        ),
        'a row over it, half seen, that multiplies': () {
          app.tool = bare.copyWith(size: 30, color: 0xFFC0A020);
          over = aRowOverIt();
          session.opacityVerbs.setLayerOpacity(layerId: over, opacity: 0.55);
          session.layerSwitches.setLayerBlendMode(
            over,
            LayerBlendMode.multiply,
          );
        },
        'beneath that row': () => session.selectLayer(base),
        'clipped to the row beneath': () {
          session.selectLayer(over);
          session.layerSwitches.toggleLayerClip(over);
        },
        'in a folder half seen': () {
          session.layerSwitches.toggleLayerClip(over);
          final folder = groupTheActiveRowIntoAFolder(session);
          session.opacityVerbs.setLayerOpacity(layerId: folder, opacity: 0.6);
        },
        'blurred': () =>
            session.effectsAndFx.addEffectToActiveLayer(EffectKind.blur),
        'through a matte': () {
          final shown = aRowOverIt();
          session.layerSwitches.setLayerMatteRow(shown, base);
        },
        'over the ghost of the drawing before': () {
          session.selectLayer(base);
          session.selectFrameIndex(session.currentFrameIndex + 2);
          session.createDrawingAtCurrentFrame();
          session.onionSkin.toggleOnionSkin();
        },
      };
    },
  };
  for (final MapEntry(key: named, value: scenesOf) in ways.entries) {
    testWidgets(named, (tester) async {
      Future<({Map<String, Photo> photos, Map<String, _Ink> inks})> taken({
        required bool beneath,
      }) async {
        final app = await AppOnTheGlass.open(
          tester,
          beneath: beneath,
          forAPhoto: true,
        );
        final scenes = scenesOf(app);
        final photos = <String, Photo>{};
        final inks = <String, _Ink>{};
        for (final MapEntry(key: said, value: scene) in scenes.entries) {
          scene();
          await app.inRealTime(6);
          if (beneath) {
            await app.goesBeneath();
          }
          photos['$said, at rest'] = await app.photo();
          final pen = await app.aLine(
            Offset(-60, -40 + 6.0 * photos.length / 3),
            step: const Offset(30, 9),
          );
          await app.frames(2);
          expect(
            app.beneathNow != null,
            beneath,
            reason: '⛔premise: $said, a stroke in hand',
          );
          photos['$said, a stroke in hand'] = await app.photo();
          await pen.up();
          await app.inRealTime(4);
          photos['$said, landed'] = await app.photo();
          inks[said] = _inkOf(app.session);
          // Nor is a pen over the canvas the next app opens on.
          await pen.removePointer();
        }
        await tester.pumpWidget(const SizedBox());
        return (photos: photos, inks: inks);
      }

      final (photos: inTheApp, :inks) = await taken(beneath: false);
      for (final said in inTheApp.keys.where(
        (said) => said.endsWith('a stroke in hand'),
      )) {
        final rest = said.replaceFirst('a stroke in hand', 'at rest');
        expect(
          _apart({'': inTheApp[rest]!}, {'': inTheApp[said]!}),
          isNotEmpty,
          reason: '⛔premise: $said, it draws',
        );
      }
      final beneath = await taken(beneath: true);
      expect(_apart(inTheApp, beneath.photos), isEmpty);

      // And what lands is the same, to the byte: which way a stroke is seen is
      // no part of the drawing (관제 2026-12-30: 「남은 잉크가 정말 다르면
      // 그것은 화면이 아니라 저장되는 그림이 스위치에 따라 달라지는 것」).
      for (final MapEntry(key: said, value: ink) in inks.entries) {
        final other = beneath.inks[said]!;
        expect(other.keys, unorderedEquals(ink.keys), reason: said);
        for (final MapEntry(key: tile, value: pixels) in ink.entries) {
          expect(
            listEquals(other[tile], pixels),
            isTrue,
            reason: '$said, $tile',
          );
        }
      }
      expect(inks.values.last, isNotEmpty, reason: 'LIVENESS');
    });
  }
}

/// Every drawing of the cut stood in, as its store holds it: its tiles'
/// pixels by its row, its place in it and the tile's.
typedef _Ink = Map<String, Uint8List>;

_Ink _inkOf(EditorSessionManager session) {
  final cut = session.requireActiveCut;
  return {
    for (final (row, layer) in cut.layers.indexed)
      for (final (at, frame) in layer.frames.indexed)
        for (final MapEntry(key: tile, :value)
            in session.renderCaches.brushFrameStore
                    .bakedSurfaceOrNull(
                      session.brushFrameKeyForCut(
                        cut,
                        layer.id,
                        PictureId.first(frame.id),
                      ),
                    )
                    ?.tiles
                    .entries ??
                const <MapEntry<TileCoord, BitmapTile>>[])
          'row $row, drawing $at, tile ${tile.x} ${tile.y}': value.pixels,
  };
}

/// A window as the compositor puts it together ([AppOnTheGlass.photo]).
typedef Photo = ({Shot shot, Set<int> halfClear});

/// What of [inTheApp]'s photos is another colour in [beneath]'s of the same
/// name, how much of it, how far and from where — none where they look alike.
Map<String, String> _apart(
  Map<String, Photo> inTheApp,
  Map<String, Photo> beneath,
) {
  final other = <String, String>{};
  for (final MapEntry(key: said, value: (shot: shown, halfClear: _))
      in inTheApp.entries) {
    final (shot: put, :halfClear) = beneath[said]!;
    expect(put.width, shown.width, reason: said);
    var (count, most) = (0, 0);
    (int, int)? first;
    String? read;
    for (var at = 0; at < shown.rgba.length; at += 1) {
      final apart = (shown.rgba[at] - put.rgba[at]).abs();
      // One a channel is a rounding: the app's blend and the engine's —
      // and where Flutter draws half clear over the canvas, how much of
      // it is seen through is rounded besides, once a thing drawn.
      if (apart > (halfClear.contains(at ~/ 4) ? 4 : 1)) {
        count += 1;
        most = apart > most ? apart : most;
        first ??= (at ~/ 4 % shown.width, at ~/ 4 ~/ shown.width);
        final from = at ~/ 4 * 4;
        read ??= '${shown.rgba.sublist(from, from + 3)} in the app and '
            '${put.rgba.sublist(from, from + 3)} beneath';
      }
    }
    // The shade's own edge is Flutter's to smooth where the app lays it, and
    // the engine's in the picture: a few of 255 apart, along it alone.
    if (count > 0 && (most > 8 || count > 1000)) {
      other[said] =
          '$count channels, $most the most, from $first on: $read';
    }
  }
  return other;
}

/// [top] over an opaque [floor], both 0xAARRGGBB.
int _over(int top, int floor) {
  final alpha = (top >> 24) / 255;
  var made = 0xFF;
  for (final shift in const [16, 8, 0]) {
    final (above, below) = (top >> shift & 0xFF, floor >> shift & 0xFF);
    made = made << 8 | (above * alpha + below * (1 - alpha)).round();
  }
  return made;
}

/// How many pixels of [shot] are [argb], a rounding a channel aside.
int _pixelsOf(Shot shot, int argb) {
  var count = 0;
  for (var at = 0; at < shot.rgba.length; at += 4) {
    final itIs = const [16, 8, 0].indexed.every(
      (one) =>
          (shot.rgba[at + one.$1] - (argb >> one.$2 & 0xFF)).abs() <= 1,
    );
    count += itIs ? 1 : 0;
  }
  return count;
}
