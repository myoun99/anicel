/// The list a launch compiles ahead is compiled here on a second engine
/// and a third, beside a busy line: the bound is this file's own
/// (`a_session_goes_on_once_the_app_opens_another_engine_test.dart`).
@Timeout(Duration(minutes: 8))
library;

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_refusals.dart';
import 'package:anicel/src/services/cel_looks.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart'
    show CanvasStackRow, FramePage;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart'
    show exportFrameGround;
import 'package:anicel/src/ui/frame_shots.dart';
import 'package:anicel/src/ui/panel_pictures.dart';
import 'package:anicel/src/ui/playback/engine_frame_picture_store.dart'
    show EngineFramePicture;
import 'package:anicel/src/ui/playback/frame_pictures.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🚨A SHOT IS WORK OF ONE ENGINE, SHOT AGAIN ON THE NEXT
/// (`frameOnTheEngine`, `pictureOfShot`): the picture a panel is handed of
/// a frame — a conte cell's, a storyboard block's — comes out the same
/// where the app's engine went under the shot and another stands in its
/// place.
///
/// 🗣️유저 2026-12-01 (card the-screen-stands-again-but-the-apps-own-
/// pictures-do-not): 「고쳣으면 메시지안뜨고 알아서 재개하는 방향성아닌가?」
/// — 관제 2026-12-01 09:51: 「핀은 샷 도중 debugLose → 다음 엔진에서 같은
/// 바이트」. ↩️A shot in flight as the app opened another engine showed
/// the one engine's picture on the other's target and was refused (🔬the
/// Surface's probe, 12-01: one such refusal at every opening): the cell
/// stood stale till its next edit.
///
/// On the app's own engine, which each test loses: alone in its file.
void main() {
  opensTheEnginesScreens();
  const canvas = CanvasSize(
    width: defaultCelTileSize,
    height: defaultCelTileSize,
  );
  const layerId = LayerId('a');
  const frameId = FrameId('f');

  EditorSessionManager oneCut() => EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('film'),
      name: 'Film',
      cameraSize: canvas,
      createdAt: DateTime.utc(2026, 12, 1),
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Video',
          cuts: [
            Cut(
              id: const CutId('c'),
              name: '1',
              duration: 1,
              canvasSize: canvas,
              layers: [
                Layer(
                  id: layerId,
                  name: 'A',
                  kind: LayerKind.animation,
                  frames: [
                    Frame(id: frameId, duration: 1),
                  ],
                  timeline: {
                    0: const TimelineExposure.drawing(frameId, length: 1),
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );

  /// A cel red on its left half: a picture that says where it lies.
  BitmapSurface ink() {
    final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
    for (var y = 0; y < defaultCelTileSize; y += 1) {
      for (var x = 0; x < defaultCelTileSize ~/ 2; x += 1) {
        final at = (y * defaultCelTileSize + x) * 4;
        pixels[at] = 255;
        pixels[at + 3] = 255;
      }
    }
    return BitmapSurface(
      canvasSize: canvas,
      tileSize: defaultCelTileSize,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: defaultCelTileSize,
          pixels: pixels,
        ),
      },
    );
  }

  Future<Uint8List> bytesOf(ui.Image image) async {
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// The session's one cut, its cel inked.
  (EditorSessionManager, Cut) inked() {
    final session = oneCut();
    addTearDown(session.dispose);
    final cut = session.repository.requireProject().tracks.single.cuts.single;
    parkCold(session.renderCaches.brushFrameStore, {
      session.brushFrameKeyForCut(
        cut,
        layerId,
        const PictureId.first(frameId),
      ): ink(),
    });
    return (session, cut);
  }

  /// A panel's picture of [cut]'s frame, a blue box drawn over it —
  /// [under] called as the box is drawn: inside the shot, its picture
  /// shown and laid by then, what is drawn over it still to be. Of
  /// [pictures], the session's where none are named.
  Future<ui.Image> shot(
    EditorSessionManager session,
    Cut cut, {
    void Function()? under,
    FramePictures? pictures,
  }) {
    final view = session.camera.panelViewForCut(
      cut,
      0,
      null,
      session.camera.shotLanding,
    );
    return pictureOfShot(
      () => frameOnTheEngine(
        pictures: pictures ?? session.playbackRig.framePictures,
        letGoUnwanted: session.playbackRig.playbackCache.letGoUnwanted,
        nodes: session.editingCanvas
            .stackAt(cut: cut, frameIndex: 0, drawingLayerId: null)
            .nodes,
        frame: panelFrame(cut, 0),
        view: view,
        output: view.frameSize.scaledToWidth(32),
        ground: exportFrameGround,
        over: (canvas, _) {
          under?.call();
          canvas.drawRect(
            const ui.Rect.fromLTWH(
              defaultCelTileSize / 2,
              defaultCelTileSize / 4,
              defaultCelTileSize / 4,
              defaultCelTileSize / 4,
            ),
            ui.Paint()..color = const ui.Color(0xFF0000FF),
          );
        },
      ),
    );
  }

  /// [under], once: what loses the engine under one shot loses it under
  /// none of those shot again.
  void Function() once(void Function() under) {
    var done = false;
    return () {
      if (!done) {
        done = true;
        under();
      }
    };
  }

  /// Each test stands on an engine that is not gone and may open another,
  /// whatever the one before left — and leaves the file after as much.
  void stoodAnew() {
    letTheGoneAppGpuEngineGo();
    EngineRefusals.debugForget();
  }

  setUp(stoodAnew);
  tearDown(stoodAnew);

  testWidgets('🚨a shot handed its picture as the app lets its engine go '
      '— the picture of one engine, its target of the next — comes out '
      'the same picture, shot again on the next', (tester) async {
    await tester.runAsync(() async {
      final (session, cut) = inked();
      final before = await bytesOf(await shot(session, cut));
      expect(
        before.toSet().length,
        greaterThan(2),
        reason: '⛔premise: the ink, the box and the paper are told apart',
      );
      final was = appGpuEngine;
      var handed = 0;

      final after = await bytesOf(
        await shot(
          session,
          cut,
          pictures: _HandedAs(
            session.playbackRig.framePictures,
            once(() {
              handed += 1;
              theAppsEngineLostAndLetGo();
            }),
          ),
        ),
      );

      expect(handed, 1, reason: '⛔premise: let go as it was handed one');
      expect(after, before);
      expect(appGpuEngineOpen.value, isNot(same(was)));
    });
  });

  testWidgets('🚨a shot whose engine\'s device goes under it, the word of '
      'it come at the read, is shot again once another engine stands in '
      'its place: the same picture, and no refusal', (tester) async {
    await tester.runAsync(() async {
      final (session, cut) = inked();
      final before = await bytesOf(await shot(session, cut));
      final was = appGpuEngine;
      expect(was.isGone, isFalse, reason: '⛔premise: it stands');
      var lost = 0;

      final after = await bytesOf(
        await shot(
          session,
          cut,
          under: once(() {
            lost += 1;
            was.debugLose();
          }),
        ),
      );

      expect(lost, 1, reason: '⛔premise: lost inside the shot');
      expect(after, before);
      expect(was.isGone, isTrue, reason: '⛔premise: its device went');
      expect(appGpuEngineOpen.value, isNot(same(was)));
    });
  });

  // Its isolate goes on as a frame is read back (저장 2026-12-28), so the
  // app may let its engine go meanwhile.
  testWidgets('🚨a shot whose frame is on its way back as the app lets its '
      'engine go is shot again on the next: the same '
      'picture', (tester) async {
    await tester.runAsync(() async {
      final (session, cut) = inked();
      final before = await bytesOf(await shot(session, cut));
      final was = appGpuEngine;
      var letGo = 0;
      GpuReadout.debugBeforeMapping = once(
        () => scheduleMicrotask(() {
          letGo += 1;
          theAppsEngineLostAndLetGo();
        }),
      );
      addTearDown(() => GpuReadout.debugBeforeMapping = null);

      final after = await bytesOf(await shot(session, cut));

      expect(letGo, 1, reason: '⛔premise: let go under the read');
      expect(after, before);
      expect(appGpuEngineOpen.value, isNot(same(was)));
    });
  });

  testWidgets('🚨a shot begun on an engine whose device is gone with no '
      'word of it yet — the word come as its picture is laid — is shot '
      'again once another engine stands in its place: the same '
      'picture', (tester) async {
    await tester.runAsync(() async {
      final (session, cut) = inked();
      final before = await bytesOf(await shot(session, cut));
      final was = appGpuEngine..debugLose();
      var boxes = 0;

      final after = await bytesOf(
        await shot(session, cut, under: () => boxes += 1),
      );

      expect(after, before);
      expect(
        boxes,
        1,
        reason: 'refused before its picture was shown: one shot drew',
      );
      expect(was.isGone, isTrue, reason: '⛔premise: its device went');
      expect(appGpuEngineOpen.value, isNot(same(was)));
    });
  });

  testWidgets('another stands for an engine the app let go, and for its '
      'own once that is gone and another opens in its place — none for '
      'the one it stands on, nor for one gone within the time it opens '
      'no other', (tester) async {
    await tester.runAsync(() async {
      final stands = appGpuEngine;
      expect(await EngineRefusals.anotherStandsFor(stands), isFalse);
      expect(isTheAppsEngine(stands), isTrue, reason: 'and it is kept');

      theAppsEngineLost();
      expect(await EngineRefusals.anotherStandsFor(stands), isTrue);
      final next = appGpuEngineOpen.value!;
      expect(next, isNot(same(stands)));
      expect(
        await EngineRefusals.anotherStandsFor(stands),
        isTrue,
        reason: 'let go: whatever the app stands on is another',
      );

      theAppsEngineLost();
      expect(
        await EngineRefusals.anotherStandsFor(next),
        isFalse,
        reason: 'within `openAnotherApart` of the last: none is opened',
      );
      expect(isTheAppsEngine(next), isTrue, reason: 'the app stays on it');
    });
  });

  testWidgets('a refusal of an engine that stands is the shot\'s own: '
      'told, not shot again', (tester) async {
    await tester.runAsync(() async {
      final (session, cut) = inked();
      var shots = 0;

      await expectLater(
        shot(
          session,
          cut,
          under: () {
            shots += 1;
            throw GpuRefused('a refusal of the shot\'s own');
          },
        ),
        throwsA(isA<GpuRefused>()),
      );

      expect(shots, 1);
      expect(appGpuEngine.isGone, isFalse, reason: '⛔premise: it stands');
    });
  });
}

/// [_real]'s pictures, [_asHanded] called as each is handed over: in the
/// wait a shot stands in between its picture and the tools it shows it
/// with — where the Surface's probe had the app open another engine
/// (12-01).
class _HandedAs extends FramePictures {
  _HandedAs(this._real, this._asHanded)
    : super(
        store: _real.store,
        layerImages: _real.layerImages,
        stackOf: _real.stackOf,
        pageOf: _real.pageOf,
        treeStamp: _real.treeStamp,
        line: _real.line,
        quietTurns: _real.quietTurns,
      );

  final FramePictures _real;
  final void Function() _asHanded;

  @override
  Future<EngineFramePicture?> pictureOf(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture, {
    required bool Function() shouldAbort,
    FramePage? page,
    CelLooks? looks,
    bool shownNow = false,
  }) async {
    final handed = await _real.pictureOf(
      nodes,
      picture,
      shouldAbort: shouldAbort,
      page: page,
      looks: looks,
      shownNow: shownNow,
    );
    expect(handed, isNotNull, reason: '⛔premise: a picture to hand over');
    _asHanded();
    return handed;
  }
}
