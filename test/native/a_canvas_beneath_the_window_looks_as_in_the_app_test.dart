import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/frame_id.dart' show PictureId;
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart' show EffectKind;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/stage_planes.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/viewport_point.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart' show CanvasTool;
import 'package:anicel/src/ui/canvas/paper_background.dart'
    show absentPlaneDark, absentPlaneLight;
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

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

  for (final ratio in const [1.0, 1.5]) {
    testWidgets('at a ratio of $ratio', (tester) async {
      // The shade the app lays past the camera's frame.
      late int shade;

      /// The window at each step of the way, by its name.
      Future<Map<String, Photo>> photos({
        required bool beneath,
      }) async {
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
        for (final MapEntry(key: said, value: stage) in stages.entries) {
          planes
            ..setProjectBackdrop(stage.backdrop)
            ..setPasteboard(stage.board);
          await app.inRealTime(3);
          await aStroke(said);
        }
        // The canvas's box another, and elsewhere: its corner's checker too
        // — from the very frame it is moved in.
        await tester.binding.setSurfaceSize(const Size(1420, 780));
        for (final frame in const ['first', 'second', 'third']) {
          await app.frames(1);
          taken['a window made smaller, its $frame frame'] = await app.photo();
        }
        await app.inRealTime(4);
        await aStroke('a window made smaller');
        await tester.pumpWidget(const SizedBox());
        return taken;
      }

      final inTheApp = await photos(beneath: false);
      final beneath = await photos(beneath: true);

      expect(_apart(inTheApp, beneath), isEmpty);
      // The shade is the picture's: laid by the app over what is seen beneath,
      // it would lie over the cursor there too (card
      // the-tablets-have-a-screen-beneath-too, 2026-12-30).
      expect(
        beneath['a strong one, a stroke in hand']!.halfClear.length,
        lessThan(10000),
        reason: 'what the app lays over the picture seen beneath',
      );

      // And by what the stage is set to, for the two could be off alike: a
      // floor past the pasteboard as it was set, and one seen through the
      // pasteboard as the two make it — in hand and landed.
      const backdrop = 0xFFC87832;
      int through(int floor) => _over(0x6626323A, floor);
      for (final when in const ['a stroke in hand', 'landed']) {
        for (final (said, colour) in [
          ('a dark one', 0xFF141517),
          ('a light one', 0xFFEDE6D8),
          ('a strong one', 0xFF1E8C46),
          ('none', absentPlaneLight),
          ('none', absentPlaneDark),
          ('a pasteboard seen through, on a colour', backdrop),
          ('a pasteboard seen through, on a colour', through(backdrop)),
          ('a pasteboard seen through, on none', through(absentPlaneLight)),
          ('a pasteboard seen through, on none', through(absentPlaneDark)),
        ]) {
          for (final (way, taken) in [
            ('in the app', inTheApp),
            ('beneath', beneath),
          ]) {
            expect(
              _pixelsOf(taken['$said, $when']!.shot, _over(shade, colour)),
              greaterThan(100000),
              reason: '$said, $when, $way: ${colour.toRadixString(16)}',
            );
          }
        }
      }

      // LIVENESS: the floor is seen past the pasteboard, and through it.
      int apart(String one, String two) {
        final (a, b) = (inTheApp[one]!.shot.rgba, inTheApp[two]!.shot.rgba);
        var count = 0;
        for (var at = 0; at < a.length; at += 4) {
          count += a[at] == b[at] ? 0 : 1;
        }
        return count;
      }

      expect(
        apart('a dark one, landed', 'a light one, landed'),
        greaterThan(10000),
      );
      expect(
        apart(
          'a pasteboard seen through, on a colour, landed',
          'a pasteboard seen through, on none, landed',
        ),
        greaterThan(apart('none, landed', 'a light one, landed')),
        reason: 'through the pasteboard too',
      );
    });
  }

  // The shade lies in the picture, laid anew at each build: one that says the
  // same asks the canvas for no frame.
  testWidgets('built again with nothing moved, the canvas draws no frame', (
    tester,
  ) async {
    final app = await AppOnTheGlass.open(tester, beneath: false);
    await app.inRealTime(4);
    expect(
      app.session.cameraViewMode.enabled.value,
      isTrue,
      reason: '⛔premise: a shade is laid',
    );
    final canvas = tester.element(find.byType(EditorCanvasArea));
    var before = AppOnTheGlass.framesDrawn;
    app.session.cameraViewMode.toggle();
    await app.inRealTime(2);
    app.session.cameraViewMode.toggle();
    await app.inRealTime(2);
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
  testWidgets('through every kind of view, over every kind of row, by every '
      'kind of brush', (tester) async {
    Future<({Map<String, Photo> photos, Map<String, _Ink> inks})> taken({
      required bool beneath,
    }) async {
      final app = await AppOnTheGlass.open(
        tester,
        beneath: beneath,
        forAPhoto: true,
      );
      final session = app.session;
      final straight = session.canvasViewport.value!;
      final bare = app.tool;
      final base = session.activeLayerId!;
      final anchor = ViewportPoint(x: 600, y: 300);
      void turned(CanvasViewport to) => session.canvasViewport.value = to;
      LayerId aRowOverIt() {
        session.layerStack.addLayer();
        session.createDrawingAtCurrentFrame();
        return session.activeLayerId!;
      }

      late LayerId over;
      final scenes = <String, void Function()>{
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
        'an eraser': () {
          turned(straight);
          app.tool = bare.copyWith(tool: CanvasTool.eraser, size: 24);
        },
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
      final photos = <String, Photo>{};
      final inks = <String, _Ink>{};
      for (final MapEntry(key: said, value: scene) in scenes.entries) {
        scene();
        await app.inRealTime(6);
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
        inks[said] = _inkOf(session);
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
        expect(listEquals(other[tile], pixels), isTrue, reason: '$said, $tile');
      }
    }
    expect(inks.values.last, isNotEmpty, reason: 'LIVENESS');
  });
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
    for (var at = 0; at < shown.rgba.length; at += 1) {
      final apart = (shown.rgba[at] - put.rgba[at]).abs();
      // One a channel is a rounding: the app's blend and the engine's —
      // and where Flutter draws half clear over the canvas, how much of
      // it is seen through is rounded besides, once a thing drawn.
      if (apart > (halfClear.contains(at ~/ 4) ? 4 : 1)) {
        count += 1;
        most = apart > most ? apart : most;
        first ??= (at ~/ 4 % shown.width, at ~/ 4 ~/ shown.width);
      }
    }
    if (count > 0) {
      other[said] = '$count channels, $most the most, from $first on';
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
