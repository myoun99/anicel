import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/onion_skin_settings.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/models/timeline_coverage.dart' show TimelineBlockEdge;
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show standingPicturesOf;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/shown_with_the_picture.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectLaneId;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart'
    show debugOpenEngineScreen;
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/playback/playback_clock_mount.dart';
import 'package:anicel/src/ui/session/playhead_cursors.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart'
    show opensTheEnginesScreens, shotOf, theFrameIsShown;
import '../../helpers/cel_text_fixture.dart' show textOf;
import '../../helpers/a_canvas_whose_frame_is_told.dart'
    show waitsForItsPicture;
import '../../helpers/a_move_lands.dart';
import '../../helpers/a_shown_surface.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/settle_async.dart';

/// 🚨THE EDITOR'S OWN CANVAS SAYS WHOSE PICTURE IS UP, AND THE PLAYHEAD IS
/// DRAWN THERE — standing, scrubbed, and under a run of the cut or of the
/// film (`FrameOnCanvas`, `PlayheadCursors`; D7-2-Q4, 유저 2026-12-19:
/// 「눈금자가 캔버스를 따라간다」).
///
/// The test is the canvas's GPU: a frame drawn is not up till it lets go.
void main() {
  opensTheEnginesScreens();

  /// What the GPU is held by: null while it finishes what it is handed.
  Completer<void>? held;

  late final opener = debugOpenEngineScreen;

  setUp(() {
    held = null;
    final openedBefore = opener;
    addTearDown(() => debugOpenEngineScreen = openedBefore);
    // Three surfaces in turn, as the app's screens have.
    debugOpenEngineScreen = (_, width, height) async {
      final first = shownScreens.length + 1;
      final surfaces = {
        for (var i = 0; i < 3; i += 1)
          first + i: shownSurfaceOf(width, height),
      };
      shownScreens.addAll(surfaces);
      return ScreenTexture.debugInTurn(
        surfaces,
        done: () async {
          await held?.future;
          return null;
        },
      );
    };
  });

  void holdTheGpu() => held = Completer<void>();
  void letItGo() {
    final was = held!;
    held = null;
    was.complete();
  }

  final area = GlobalKey();

  /// The canvas on a cut with a drawing over frames 0–4 and another over
  /// the rest, both pictures made, standing on 0 with its frame up — or
  /// with what [dressed] does to it, the pictures of [visited] made.
  ///
  /// Off the screen while [away] says so, as a canvas is whose tab is not
  /// the one in front.
  Future<EditorSessionManager> aCanvas(
    WidgetTester tester, {
    ValueListenable<bool>? away,
    void Function(EditorSessionManager session)? dressed,
    List<int> visited = const [5, 0],
    CanvasTool inHand = CanvasTool.brush,
    bool? cameraView,
  }) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    for (final (frame, held) in [(0, 4), (5, 18)]) {
      session.selectFrameIndex(frame);
      drawOnCurrentFrame(session);
      session.edgeDrag
        ..beginExposureEdgeDrag(
          layerId: session.activeLayerId!,
          blockStartIndex: frame,
          edge: TimelineBlockEdge.end,
        )
        ..updateExposureEdgeDrag(held)
        ..endExposureEdgeDrag();
    }
    dressed?.call(session);
    final tool = ValueNotifier(BrushToolState.defaults.copyWith(tool: inHand));
    final camera = ValueNotifier(cameraView ?? dressed != null);
    final dim = ValueNotifier(0.5);
    addTearDown(tool.dispose);
    addTearDown(camera.dispose);
    addTearDown(dim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaybackClockMount(
            controller: session.playbackRig.playback,
            child: ValueListenableBuilder<bool>(
              valueListenable: away ?? const AlwaysStoppedAnimation(false),
              builder: (context, away, canvas) =>
                  Offstage(offstage: away, child: canvas),
              child: RepaintBoundary(
                key: area,
                child: EditorCanvasArea(
                  session: session,
                  brushToolState: tool,
                  cameraViewEnabled: camera,
                  cameraDimOpacity: dim,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final cursors = session.playheadCursors;
    for (final frame in visited) {
      session.frameScrub.scrubFrameIndex(frame);
      await theMoveLands(tester, session);
      await theFrameIsShown(tester);
    }
    expect(
      await settleAsync(
        tester,
        () =>
            (dressed != null ||
                identical(cursors.canvas.screen?.standUp, cursors.stand)) &&
            !waitsForItsPicture(cursors),
      ),
      isTrue,
      reason: '⛔premise: the canvas stands on frame 0, its frame up',
    );
    bool made(int frame) => session.playbackRig.framePictures.has(
      standingPicturesOf(
        session.activeCutOrNull!,
        frame,
        session.onionSkin.settings.value.placement,
      ).frame,
    );
    expect(
      await settleAsync(
        tester,
        () => [
          for (var frame = 0; frame < 24; frame += 1)
            if (dressed == null || visited.contains(frame)) frame,
        ].every(made),
      ),
      isTrue,
      reason: '⛔premise: the pictures, over every frame gone to',
    );
    return session;
  }

  /// The warmer's debounced timers cannot be cancelled by a dispose.
  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  testWidgets('🚨scrubbed to a frame, it stays till the GPU has finished its '
      'picture, and goes in the frame that shows it', (tester) async {
    final session = await aCanvas(tester);
    final cursors = session.playheadCursors;

    holdTheGpu();
    session.frameScrub.scrubFrameIndex(5);
    for (var frame = 0; frame < 4; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(cursors.cutFrame.value, 0);
    }

    letItGo();
    await tester.pump(const Duration(milliseconds: 16));
    expect(cursors.canvas.screen?.standUp, same(cursors.stand));
    expect(cursors.cutFrame.value, 5);
    expect(waitsForItsPicture(cursors), isFalse);
    await drain(tester);
  });

  /// Card a-jumped-to-frame-reaches-the-canvas-90-ms-after-the-hand: held
  /// again before the frame that lands is made, the GPU finishes nothing
  /// that frame draws — what it shows was drawn ahead of it.
  group('🚨a frame gone to is up in the one frame of the app\'s that goes '
      'to it, drawn as the hand asked:', () {
    /// The drawing on 5 unlike the one on 0.
    void inkTheSecond(EditorSessionManager session) {
      session.selectFrameIndex(5);
      inkCel(
        session,
        session.brushFrameKeyForCut(
          session.requireActiveCut,
          session.activeLayerId!,
          session.editingCanvas.activeBrushEditorSelection!.frameId,
        ),
        canvasSize: session.requireActiveCut.canvasSize,
        at: CanvasPoint(x: 900, y: 500),
        size: 300,
      );
    }

    /// The names of who speaks, one to each drawing.
    void twoSpeak(EditorSessionManager session) {
      session.selectLayer(session.activeTrack.seLayers.first.id);
      for (final (frame, name) in [(0, 'a'), (5, 'bbbb')]) {
        session
          ..selectFrameIndex(frame)
          ..seEntries.createSeEntryAtCurrentFrame(
            name: name,
            seName: name,
            lengthFrames: 5,
          );
      }
    }

    /// The name of who speaks over the first drawing alone.
    void oneSpeaks(EditorSessionManager session) => session
      ..selectLayer(session.activeTrack.seLayers.first.id)
      ..selectFrameIndex(0)
      ..seEntries.createSeEntryAtCurrentFrame(
        name: 'a',
        seName: 'a',
        lengthFrames: 5,
      );

    for (final (what, dressed) in <(
      String,
      void Function(EditorSessionManager),
    )>[
      ('the picture alone', (_) {}),
      ('with who speaks there named over it', twoSpeak),
      ('of one no one speaks in, from one named over', oneSpeaks),
      (
        'with its ghosts over it',
        (session) {
          final onion = session.onionSkin
            ..toggleLayerOnionSkin(session.activeLayerId!);
          onion.settings.value = onion.settings.value.copyWith(
            placement: OnionSkinPlacement.onTop,
          );
        },
      ),
    ]) {
      testWidgets(what, (tester) async {
        final session = await aCanvas(
          tester,
          dressed: (session) {
            inkTheSecond(session);
            dressed(session);
          },
          cameraView: false,
        );
        final cursors = session.playheadCursors;
        session.frameScrub.scrubFrameIndex(5);
        await theMoveLands(tester, session);
        await theFrameIsShown(tester);
        await tester.pump();
        final five = (await shotOf(tester, area)).rgba;
        session.frameScrub.scrubFrameIndex(0);
        await theMoveLands(tester, session);
        await theFrameIsShown(tester);
        await tester.pump();
        expect(
          listEquals((await shotOf(tester, area)).rgba, five),
          isFalse,
          reason: '⛔premise: the two are told apart',
        );

        holdTheGpu();
        session.frameScrub.scrubFrameIndex(5);
        expect(session.currentFrameIndex, 0);
        letItGo();
        await tester.idle();
        expect(session.currentFrameIndex, 5);
        holdTheGpu();
        await tester.pump(const Duration(milliseconds: 16));

        expect(cursors.cutFrame.value, 5);
        expect(waitsForItsPicture(cursors), isFalse);
        expect(cursors.canvas.screen?.standUp, same(cursors.stand));
        expect(
          listEquals((await shotOf(tester, area)).rgba, five),
          isTrue,
          reason: 'what is up is the frame as it is shown at rest',
        );
        letItGo();
        await drain(tester);
      });
    }

    testWidgets('and where the frame stood on is painted again meanwhile', (
      tester,
    ) async {
      final session = await aCanvas(
        tester,
        dressed: inkTheSecond,
        cameraView: false,
      );
      final cursors = session.playheadCursors;
      session.frameScrub.scrubFrameIndex(5);
      await theMoveLands(tester, session);
      await theFrameIsShown(tester);
      await tester.pump();
      final five = (await shotOf(tester, area)).rgba;
      session.frameScrub.scrubFrameIndex(0);
      await theMoveLands(tester, session);
      await theFrameIsShown(tester);
      await tester.pump();

      holdTheGpu();
      session.frameScrub.scrubFrameIndex(5);
      (cursors.canvas.screen! as RenderObject).markNeedsPaint();
      await tester.pump(const Duration(milliseconds: 16));
      expect(session.currentFrameIndex, 0, reason: '⛔premise');
      letItGo();
      await tester.idle();
      expect(session.currentFrameIndex, 5);
      holdTheGpu();
      await tester.pump(const Duration(milliseconds: 16));

      expect(cursors.cutFrame.value, 5);
      expect(waitsForItsPicture(cursors), isFalse);
      expect(
        listEquals((await shotOf(tester, area)).rgba, five),
        isTrue,
        reason: 'the frame gone to, not the one painted meanwhile',
      );
      letItGo();
      await drain(tester);
    });

    testWidgets('and where the GPU still draws the frame stood on, painted '
        'again: once that one is up', (tester) async {
      final session = await aCanvas(tester);
      final cursors = session.playheadCursors;

      holdTheGpu();
      (cursors.canvas.screen! as RenderObject).markNeedsPaint();
      await tester.pump(const Duration(milliseconds: 16));
      session.frameScrub.scrubFrameIndex(5);
      expect(session.currentFrameIndex, 0);
      letItGo();
      await tester.idle();
      expect(session.currentFrameIndex, 5);
      holdTheGpu();
      await tester.pump(const Duration(milliseconds: 16));

      expect(cursors.cutFrame.value, 5);
      expect(waitsForItsPicture(cursors), isFalse);
      expect(cursors.canvas.screen?.standUp, same(cursors.stand));
      letItGo();
      await drain(tester);
    });

    testWidgets('but not where a fade lies over the cut, another at each '
        'frame: it is gone to at once', (tester) async {
      final session = await aCanvas(
        tester,
        dressed: (session) {
          final track = session.activeTrack;
          session.repository.updateTrackTransitionLayer(
            trackId: track.id,
            transitionLayer: track.transitionLayer.copyWith(
              instructions: {
                0: const InstructionEvent(instructionId: 'fi', length: 12),
              },
            ),
          );
        },
        cameraView: false,
      );
      expect(
        session.opacityVerbs.activeCutEditingVeils(),
        isNotEmpty,
        reason: '⛔premise',
      );

      holdTheGpu();
      session.frameScrub.scrubFrameIndex(5);
      expect(session.currentFrameIndex, 5);
      letItGo();
      await drain(tester);
    });

    testWidgets('but not where the view moved since: it is drawn again, '
        'through the view as it is', (tester) async {
      final session = await aCanvas(tester);
      final cursors = session.playheadCursors;
      final view = CanvasViewport(zoom: 0.5, panX: 20, panY: 10);
      session.canvasViewport.value = view;
      await tester.pump();
      await theFrameIsShown(tester);

      holdTheGpu();
      session.frameScrub.scrubFrameIndex(5);
      session.canvasViewport.value = view.copyWith(zoom: 1);
      letItGo();
      await tester.idle();
      expect(session.currentFrameIndex, 5, reason: '⛔premise');
      holdTheGpu();
      await tester.pump(const Duration(milliseconds: 16));
      expect(waitsForItsPicture(cursors), isTrue);

      letItGo();
      await tester.pump(const Duration(milliseconds: 16));
      expect(cursors.cutFrame.value, 5);
      expect(waitsForItsPicture(cursors), isFalse);
      final up = (await shotOf(tester, area)).rgba;
      (cursors.canvas.screen! as RenderObject).markNeedsPaint();
      await theFrameIsShown(tester);
      await tester.pump();
      expect(listEquals((await shotOf(tester, area)).rgba, up), isTrue);
      await drain(tester);
    });
  });

  testWidgets('what Flutter lays over the canvas waits with it: what lies on '
      'the canvas, the row\'s box over the tools, and the canvas\'s warning', (
    tester,
  ) async {
    final session = await aCanvas(tester);

    expect(
      [
        for (final over in tester.widgetList<ShownWithThePicture>(
          find.byType(ShownWithThePicture),
        ))
          over.shown,
      ],
      List.filled(3, same(session.playheadCursors.shown)),
    );
    await drain(tester);
  });

  /// 🗣️F-728 (유저 2026-12-20): 「fx에 서있는채로 스크럽할때 변형등의 사각형
  /// ui가 바로바로 안따라옴. 그림은 오히려 바로 바뀌는데 사각형 ui가 안맞음.
  /// 이걸 넘어서 다른곳도 확인해서 법 통일하면서 해결」.
  group('🚨every frame the app makes of a scrub is one frame of the cut, '
      'whole — its picture and all that lies over it:', () {
    const frames = [0, 1, 2, 3, 4];

    /// A row's walk across [session]'s canvas, from its middle.
    TransformTrack walkOver(EditorSessionManager session) {
      final size = session.requireActiveCut.canvasSize;
      return TransformTrack(
        keyframes: {
          for (final frame in [0, 8])
            frame: TransformPose(
              center: CanvasPoint(
                x: size.width / 2 + 60 * frame,
                y: size.height / 2,
              ),
            ),
        },
      );
    }

    /// The row drawn on walks, so every frame has a picture of its own.
    LayerId walks(EditorSessionManager session) {
      final row = session.activeLayerId!;
      session.selectFrameIndex(0);
      inkCel(
        session,
        session.brushFrameKeyForCut(
          session.requireActiveCut,
          row,
          session.editingCanvas.activeBrushEditorSelection!.frameId,
        ),
        canvasSize: session.requireActiveCut.canvasSize,
        at: CanvasPoint(x: 400, y: 400),
        size: 200,
      );
      session.laneVerbs.updateLayerTransformTrack(row, walkOver(session));
      return row;
    }

    for (final (what, inHand, dressed)
        in <(String, CanvasTool, void Function(EditorSessionManager))>[
      (
        'the transform tool\'s box at rest on the cel\'s ink',
        CanvasTool.move,
        (session) => session.standOnRow(LayerRowAddress(walks(session))),
      ),
      (
        'the text tool\'s boxes on the cel\'s texts',
        CanvasTool.text,
        (session) {
          final row = walks(session);
          final key = session.brushFrameKeyForCut(
            session.requireActiveCut,
            row,
            session.editingCanvas.activeBrushEditorSelection!.frameId,
          );
          final cels = BrushFrameEditingCoordinator(
            initialFrameKey: key,
            frameStore: session.renderCaches.brushFrameStore,
            sessionStore: BrushFrameEditSessionStore(
              canvasSize: session.requireActiveCut.canvasSize,
            ),
            historyPolicy: const BrushHistoryPolicy(),
          );
          cels.restoreSurfaceSnapshot(
            key,
            cels.currentSurfaceOf(key).withTexts([
              textOf(1, anchor: CanvasPoint(x: 700, y: 700)),
            ]),
          );
          session.standOnRow(LayerRowAddress(row));
        },
      ),
      (
        'a row stood on at its position, its box and its path',
        CanvasTool.brush,
        (session) =>
            session.standOnRow(LaneRowAddress(walks(session), 'position')),
      ),
      (
        'an effect\'s point, its cross',
        CanvasTool.brush,
        (session) {
          final row = walks(session);
          session.effectsAndFx.addEffectToActiveLayer(EffectKind.radialBlur);
          final lane = effectLaneId(
            session.layerById(row)!.effects.single.id,
            'center',
          );
          for (final frame in [0, 8]) {
            session.selectFrameIndex(frame);
            session.laneVerbs.editEffectKeysAtPlayhead(
              row,
              lane,
              (track, at) => track.copyWith(
                position: track.position.withKey(
                  at,
                  CanvasPoint(x: 900 + 40.0 * frame, y: 900),
                ),
              ),
              description: 'the point',
            );
          }
          session.standOnRow(LaneRowAddress(row, lane));
        },
      ),
      (
        'an SE row\'s tag and its box',
        CanvasTool.brush,
        (session) {
          walks(session);
          final se = session.activeTrack.seLayers.first;
          session
            ..selectLayer(se.id)
            ..selectFrameIndex(0)
            ..seEntries.createSeEntryAtCurrentFrame(name: 'a', seName: 'b')
            ..laneVerbs.updateLayerTransformTrack(se.id, walkOver(session))
            ..standOnRow(LaneRowAddress(se.id, 'position'));
        },
      ),
      (
        'the camera\'s frame, its box and its path',
        CanvasTool.brush,
        (session) {
          walks(session);
          final camera = session.camera;
          session.selectFrameIndex(0);
          final start = camera.cameraPoseAtCurrentFrame;
          camera.setCameraKeyframeAtCurrentFrame(start);
          session.selectFrameIndex(8);
          camera.setCameraKeyframeAtCurrentFrame(
            start.copyWith(
              center: CanvasPoint(
                x: start.center.x - 480,
                y: start.center.y - 240,
              ),
            ),
          );
          session.standOnRow(
            LayerRowAddress(
              session.requireActiveCut.layers
                  .firstWhere((layer) => layer.kind == LayerKind.camera)
                  .id,
            ),
          );
        },
      ),
    ]) {
      testWidgets(what, (tester) async {
        final session = await aCanvas(
          tester,
          dressed: dressed,
          inHand: inHand,
          visited: [for (final frame in frames.reversed) frame],
        );
        final settled = <Uint8List>[];
        for (final frame in frames) {
          session.frameScrub.scrubFrameIndex(frame);
          await theMoveLands(tester, session);
          await theFrameIsShown(tester);
          expect(
            await settleAsync(
              tester,
              () => !waitsForItsPicture(session.playheadCursors),
            ),
            isTrue,
          );
          await tester.pump();
          settled.add((await shotOf(tester, area)).rgba);
        }
        for (final (i, one) in settled.indexed) {
          for (final other in settled.skip(i + 1)) {
            expect(listEquals(one, other), isFalse, reason: '⛔premise: each '
                'frame of the cut is its own');
          }
        }
        int frameOf(Uint8List shot) =>
            settled.indexWhere((one) => listEquals(one, shot));

        session.frameScrub.scrubFrameIndex(0);
        await theMoveLands(tester, session);
        await theFrameIsShown(tester);
        await tester.pump();
        expect(frameOf((await shotOf(tester, area)).rgba), 0, reason: '⛔전제');

        // A hand that never stops: the GPU's word of each frame comes after
        // the app has made the next.
        final seen = <int>[];
        for (final frame in frames.skip(1)) {
          holdTheGpu();
          session.frameScrub.scrubFrameIndex(frame);
          await tester.pump(const Duration(milliseconds: 16));
          seen.add(frameOf((await shotOf(tester, area)).rgba));
          letItGo();
          await tester.idle();
        }
        for (var after = 0; after < 3; after += 1) {
          await tester.pump(const Duration(milliseconds: 16));
          seen.add(frameOf((await shotOf(tester, area)).rgba));
        }
        expect(seen, [0, 1, 2, 3, 4, 4, 4]);
        await drain(tester);
      });
    }
  });

  testWidgets('a canvas off the screen, which no paint comes to, holds '
      'nothing', (tester) async {
    final away = ValueNotifier(false);
    addTearDown(away.dispose);
    final session = await aCanvas(tester, away: away);
    final cursors = session.playheadCursors;
    away.value = true;
    await tester.pump();

    session.frameScrub.scrubFrameIndex(5);
    await theMoveLands(tester, session);
    await tester.pump(const Duration(milliseconds: 16));

    expect(session.currentFrameIndex, 5, reason: '⛔premise');
    expect(cursors.cutFrame.value, 5);
    expect(waitsForItsPicture(cursors), isFalse);
    await drain(tester);
  });

  testWidgets('a canvas asked to draw again after it has painted has its '
      'frame on its way till it paints', (tester) async {
    final session = await aCanvas(tester);
    final screen = session.playheadCursors.canvas.screen!;
    expect(screen.isOnItsWay, isFalse, reason: '⛔premise');

    (screen as RenderObject).markNeedsPaint();
    expect(screen.isOnItsWay, isTrue);

    await tester.pump();
    expect(screen.isOnItsWay, isFalse);
    await drain(tester);
  });

  testWidgets('a frame that shows the picture up already is gone to with the '
      'GPU asked for nothing', (tester) async {
    final session = await aCanvas(tester);
    final cursors = session.playheadCursors;

    holdTheGpu();
    session.frameScrub.scrubFrameIndex(3);
    expect(session.currentFrameIndex, 3, reason: '⛔premise');
    await tester.pump(const Duration(milliseconds: 16));

    expect(cursors.cutFrame.value, 3);
    expect(waitsForItsPicture(cursors), isFalse);
    letItGo();
    await drain(tester);
  });

  for (final scope in PlaybackScope.values) {
    testWidgets('🚨under a run of ${scope.name} it is drawn for the picture '
        'up at every frame of the app\'s', (tester) async {
      final session = await aCanvas(tester);
      final cursors = session.playheadCursors;
      final playback = session.playbackRig.playback;

      playback.play(scope: scope);
      final drawn = <int>{};
      var held = 0;

      /// The second drawing's picture is up just where the playhead is
      /// drawn on one of its frames.
      void together(String when) {
        final up = cursors.canvas.screen?.standUp as PlayheadStand?;
        expect(up, isNotNull, reason: '⛔premise: the run is on the canvas');
        expect(
          cursors.cutFrame.value >= 5,
          up!.cutFrame >= 5,
          reason: '$when: drawn on ${cursors.cutFrame.value}, the picture of '
              '${up.cutFrame} up',
        );
        drawn.add(cursors.cutFrame.value);
      }

      for (var frame = 0; frame < 90; frame += 1) {
        // The GPU's word of a frame comes after the frame that asked — two
        // after, every third.
        final late = frame % 3 == 0;
        holdTheGpu();
        await tester.pump(const Duration(milliseconds: 16));
        together('a frame made');
        if (late) {
          await tester.pump(const Duration(milliseconds: 16));
          together('the next made, the GPU at it still');
        }
        if (waitsForItsPicture(cursors)) {
          held += 1;
        }
        letItGo();
        await tester.idle();
        together('the GPU done');
      }
      expect(playback.isActive, isTrue, reason: '⛔premise: it still runs');
      expect(held, greaterThan(0), reason: '⛔premise: the GPU held it');
      expect(drawn.length, greaterThan(20), reason: 'it goes with the run');
      playback.stop();
      await drain(tester);
    });
  }
}
