import 'package:flutter/gestures.dart' show PointerDeviceKind, kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/layer.dart' show layerAcceptsBrushInput;
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/tile_origin.dart' show surfaceInkWorldRect;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/presses_wait_for_the_frame.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart'
    show PlaybackScope;
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/a_move_lands.dart';
import '../../helpers/home_page_probes.dart' show addLayer;
import '../../helpers/panel_finders.dart' show visibleCanvasPoint;
import '../../helpers/settle_async.dart';

/// Card a-stroke-begun-right-behind-the-next-frame-key-is-lost (검증/메인PC
/// 2026-12-27, a Galaxy Tab): a pen that touched the canvas within 40 ms of
/// the next-frame key drew on nothing — not on the frame left, not on the
/// one stepped to, and with nothing to undo. Each pen here comes in the same
/// frame's time as what it follows, no frame built between the two.
void main() {
  BrushFrameKey celStoodOn(EditorSessionManager session) {
    final on = session.editingCanvas.activeBrushEditorSelection!;
    return session.brushFrameKeyForCut(
      session.requireActiveCut,
      on.layerId,
      on.pictureId,
    );
  }

  BitmapSurface? inkOf(EditorSessionManager session, BrushFrameKey cel) =>
      session.renderCaches.brushFrameStore.bakedSurfaceOrNull(cel);

  Future<TestGesture> penDown(WidgetTester tester, double dx) =>
      tester.startGesture(
        visibleCanvasPoint(tester) + Offset(dx, 0),
        kind: PointerDeviceKind.stylus,
        buttons: kPrimaryButton,
      );

  Future<void> strokeAt(WidgetTester tester, double dx) async {
    final pen = await penDown(tester, dx);
    await tester.pump();
    await pen.moveBy(const Offset(24, 6));
    await tester.pump();
    await pen.up();
    await tester.pump();
  }

  /// The app standing on frame 0 of the upper of two rows, a drawing of its
  /// on frames 0 and 1.
  Future<({EditorSessionManager session, List<BrushFrameKey> cels})> twoDrawn(
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    await addLayer(tester);
    final session = tester
        .widget<EditorCanvasArea>(find.byType(EditorCanvasArea))
        .session;
    final cels = <BrushFrameKey>[];
    for (final frame in [0, 1]) {
      session.selectFrameIndex(frame);
      await theMoveLands(tester, session);
      session.createDrawingAtCurrentFrame();
      await tester.pumpAndSettle();
      await strokeAt(tester, frame * 30.0);
      await tester.pumpAndSettle();
      cels.add(celStoodOn(session));
    }
    session.selectFrameIndex(0);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    for (final frame in [0, 1]) {
      expect(
        await settleAsync(tester, () => pictureIsThere(session, frame)),
        isTrue,
        reason: 'premise: a step to either lands at once',
      );
    }
    return (session: session, cels: cels);
  }

  /// The canvas that stands where the session does, as last built.
  PressesWaitForTheFrame canvasOf(WidgetTester tester) => tester
      .widgetList<PressesWaitForTheFrame>(find.byType(PressesWaitForTheFrame))
      .singleWhere((canvas) => canvas.standing != null);

  /// [step] taken, and [stroke] drawn before a frame is built for it: where
  /// it went, and what is to be undone of it.
  Future<void> strokeRightBehind(
    WidgetTester tester,
    EditorSessionManager session,
    Future<void> Function() step, {
    bool overBeforeTheFrame = false,
  }) async {
    await step();
    final pen = await penDown(tester, 60);
    if (!overBeforeTheFrame) {
      await tester.pump();
    }
    await pen.moveBy(const Offset(24, 6));
    if (!overBeforeTheFrame) {
      await tester.pump();
    }
    await pen.up();
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
  }

  for (final over in [false, true]) {
    final how = over ? ', up again before the frame' : '';
    testWidgets('🚨a pen on the canvas right behind the next-frame key draws '
        'on the frame stepped to$how', (tester) async {
      final (:session, :cels) = await twoDrawn(tester);
      final undos = session.historyManager.undoCount;
      final was = [for (final cel in cels) inkOf(session, cel)];

      await strokeRightBehind(tester, session, () async {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        expect(session.currentFrameIndex, 1, reason: 'premise: at once');
      }, overBeforeTheFrame: over);

      expect(session.currentFrameIndex, 1);
      expect(session.historyManager.undoCount, undos + 1);
      expect(inkOf(session, cels[0]), same(was[0]));
      expect(inkOf(session, cels[1]), isNot(same(was[1])));
    });

    testWidgets('🚨and where the step waits for its picture, once$how', (
      tester,
    ) async {
      final (:session, :cels) = await twoDrawn(tester);
      session.playbackRig.framePictures.store.letGoUnpinnedWhere((_) => true);
      final undos = session.historyManager.undoCount;
      final was = [for (final cel in cels) inkOf(session, cel)];

      await strokeRightBehind(tester, session, () async {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        expect(
          session.standsWithItsPicture.waitsFor.value,
          1,
          reason: 'premise: it waits',
        );
      }, overBeforeTheFrame: over);

      expect(session.currentFrameIndex, 1);
      expect(session.historyManager.undoCount, undos + 1);
      expect(inkOf(session, cels[0]), same(was[0]));
      expect(inkOf(session, cels[1]), isNot(same(was[1])));
    });
  }

  for (final over in [false, true]) {
    final how = over ? ', up again before the frame' : '';
    testWidgets('🚨right behind a step to a frame with nothing on it, it draws '
        'the drawing it makes there$how', (tester) async {
      AppInput.settings.value = AppInput.settings.value.copyWith(
        autoCreateFrameOnDraw: true,
      );
      addTearDown(() => AppInput.settings.value = const AppInputSettings());
      final (:session, :cels) = await twoDrawn(tester);
      final was = [for (final cel in cels) inkOf(session, cel)];
      for (final frame in [4, 6]) {
        final undos = session.historyManager.undoCount;

        await strokeRightBehind(
          tester,
          session,
          () async => session.selectFrameIndex(frame),
          overBeforeTheFrame: over,
        );

        expect(session.currentFrameIndex, frame);
        expect(session.historyManager.undoCount, undos + 1);
        final made = celStoodOn(session);
        expect(cels, isNot(contains(made)));
        expect(inkOf(session, made)!.tiles, isNotEmpty);
        cels.add(made);
      }
      expect([for (final cel in cels.take(2)) inkOf(session, cel)], was);
    });
  }

  /// 🚨THE FIRST LINE OF A DRAWING, OVER BEFORE THE FRAME THAT SHOWS ITS CEL:
  /// a dot, a quick tick, any line while the app stands — its block was made
  /// and it was not in it.
  for (final kind in [PointerDeviceKind.stylus, PointerDeviceKind.touch]) {
    testWidgets('🚨two quick $kind lines on a frame with nothing on it are '
        'both on the drawing they make', (tester) async {
      AppInput.settings.value = AppInput.settings.value.copyWith(
        autoCreateFrameOnDraw: true,
        touchDragOneFinger: CanvasTouchDragAction.draw,
      );
      addTearDown(() => AppInput.settings.value = const AppInputSettings());
      final (:session, cels: _) = await twoDrawn(tester);
      session.selectFrameIndex(4);
      await theMoveLands(tester, session);
      await tester.pumpAndSettle();
      final undos = session.historyManager.undoCount;

      for (final dx in [0.0, 150.0]) {
        final line = await tester.startGesture(
          visibleCanvasPoint(tester) + Offset(dx, 0),
          kind: kind,
          buttons: kPrimaryButton,
        );
        await line.moveBy(const Offset(24, 6));
        await line.up();
      }
      await tester.pumpAndSettle();

      expect(session.historyManager.undoCount, undos + 2);
      expect(
        surfaceInkWorldRect(inkOf(session, celStoodOn(session))!).width,
        greaterThan(150),
        reason: 'both are there',
      );
      session
        ..undo()
        ..undo();
      expect(
        session.editingCanvas.activeBrushEditorSelection,
        isNull,
        reason: 'the first takes the drawing it made with it',
      );
    });
  }

  for (final (over, gradient) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets('🚨a fill on a frame with nothing on it is one step with the '
        'drawing it makes (up before the frame: $over, gradient: $gradient)', (
      tester,
    ) async {
      AppInput.settings.value = AppInput.settings.value.copyWith(
        autoCreateFrameOnDraw: true,
      );
      addTearDown(() => AppInput.settings.value = const AppInputSettings());
      final (:session, cels: _) = await twoDrawn(tester);
      final brush = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .brushTool!;
      brush.value = brush.value.copyWith(
        tool: CanvasTool.fill,
        fillOptions: brush.value.fillOptions.copyWith(
          gradient: brush.value.fillOptions.gradient.copyWith(
            enabled: gradient,
          ),
        ),
      );
      session.selectFrameIndex(4);
      await theMoveLands(tester, session);
      await tester.pumpAndSettle();
      final undos = session.historyManager.undoCount;

      // On the paper: the canvas's middle is beside it here.
      final press = await penDown(tester, -300);
      if (!over) {
        await tester.pump();
      }
      await press.up();
      if (gradient) {
        // Its range is held once it is told, for the press that lays it.
        final told = await settleAsync(
          tester,
          () => tester
              .widget<InteractiveBrushEditCanvasView>(
                find.byKey(const ValueKey<String>('brush-canvas-view')),
              )
              .gradientRangeHold!
              .now!
              .holdsARange,
          step: const Duration(milliseconds: 16),
        );
        expect(told, isTrue, reason: 'premise: its range is told');
        final lay = await penDown(tester, -350);
        await lay.moveBy(const Offset(100, 0));
        await tester.pump();
        await lay.up();
      }
      await settleAsync(
        tester,
        () => inkOf(session, celStoodOn(session))?.tiles.isNotEmpty ?? false,
        step: const Duration(milliseconds: 16),
      );
      await tester.pumpAndSettle();

      expect(inkOf(session, celStoodOn(session))?.tiles, isNotEmpty);
      expect(session.historyManager.undoCount, undos + 1);
      session.undo();
      expect(session.editingCanvas.activeBrushEditorSelection, isNull);
      expect(session.historyManager.undoCount, undos);
    });
  }

  testWidgets('⛔a fill over the line that made the drawing is a step of its '
      'own: the drawing is the line\'s', (tester) async {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      autoCreateFrameOnDraw: true,
    );
    addTearDown(() => AppInput.settings.value = const AppInputSettings());
    final (:session, cels: _) = await twoDrawn(tester);
    session.selectFrameIndex(4);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    final undos = session.historyManager.undoCount;
    await strokeAt(tester, -300);
    await tester.pumpAndSettle();
    final cel = celStoodOn(session);
    final line = inkOf(session, cel);
    expect(line?.tiles, isNotEmpty, reason: 'premise: the line is drawn');
    expect(session.historyManager.undoCount, undos + 1);

    final brush = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .brushTool!;
    brush.value = brush.value.copyWith(tool: CanvasTool.fill);
    await tester.pumpAndSettle();
    final press = await penDown(tester, -200);
    await tester.pump();
    await press.up();
    await settleAsync(
      tester,
      () => !identical(inkOf(session, cel), line),
      step: const Duration(milliseconds: 16),
    );
    await tester.pumpAndSettle();
    expect(session.historyManager.undoCount, undos + 2);

    session.undo();
    expect(celStoodOn(session), cel);
    expect(inkOf(session, cel)?.tiles.keys, line!.tiles.keys);
  });

  testWidgets('🚨a quick press that lays nothing leaves the drawing it made to '
      'be undone', (tester) async {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      autoCreateFrameOnDraw: true,
    );
    addTearDown(() => AppInput.settings.value = const AppInputSettings());
    final (:session, cels: _) = await twoDrawn(tester);
    final brush = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .brushTool!;
    brush.value = brush.value.copyWith(tool: CanvasTool.fill);
    session.selectFrameIndex(4);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    final undos = session.historyManager.undoCount;

    // Beside the paper, where there is nothing to fill.
    await (await penDown(tester, 0)).up();
    await tester.pumpAndSettle();

    expect(session.editingCanvas.activeBrushEditorSelection, isNotNull);
    expect(session.historyManager.undoCount, undos + 1);
    session.undo();
    expect(session.editingCanvas.activeBrushEditorSelection, isNull);
  });

  testWidgets('🚨right behind a step onto another row it draws on that row', (
    tester,
  ) async {
    final (:session, :cels) = await twoDrawn(tester);
    final upper = session.activeLayerId!;
    await addLayer(tester);
    final other = session.activeLayerId!;
    expect(other, isNot(upper), reason: 'premise');
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    await strokeAt(tester, 0);
    await tester.pumpAndSettle();
    final there = celStoodOn(session);
    final (left, went) = (inkOf(session, there), inkOf(session, cels[0]));
    final undos = session.historyManager.undoCount;

    await strokeRightBehind(
      tester,
      session,
      () async => session.selectLayer(upper),
    );

    expect(session.activeLayerId, upper);
    expect(session.historyManager.undoCount, undos + 1);
    expect(inkOf(session, there), same(left));
    expect(inkOf(session, cels[0]), isNot(same(went)));
  });

  // The cel is the one stood on; where it lies is not. A stroke still down as
  // the frame is built lies where that has it.
  testWidgets('🚨right behind a step along a drawing that moves it lies where '
      'the drawing has come, up again before the frame', (tester) async {
    final (:session, :cels) = await twoDrawn(tester);
    final row = session.activeLayerId!;
    session.selectFrameIndex(1);
    await theMoveLands(tester, session);
    expect(
      session.edgeDrag.beginExposureEdgeDrag(
        layerId: row,
        blockStartIndex: 1,
        edge: TimelineBlockEdge.end,
      ),
      isTrue,
      reason: 'premise: held on',
    );
    session.edgeDrag
      ..updateExposureEdgeDrag(3)
      ..endExposureEdgeDrag();
    // Neither where it lies unmoved, which no pose says.
    for (final (frame, place) in [(1, '300, 170'), (3, '120, 60')]) {
      session.laneVerbs.setLaneValueAt(
        row,
        'position',
        frame,
        place,
        frameIsGlobal: false,
        description: 'Move',
        scaleLinked: false,
      );
    }
    await tester.pumpAndSettle();
    final was = inkOf(session, cels[1]);

    Future<Rect> strokeOnFrameThree({required bool settled}) async {
      session.selectFrameIndex(1);
      await theMoveLands(tester, session);
      await tester.pumpAndSettle();
      expect(
        await settleAsync(tester, () => pictureIsThere(session, 3)),
        isTrue,
        reason: 'premise',
      );
      await strokeRightBehind(tester, session, () async {
        session.selectFrameIndex(3);
        // The pen's points are put on the row by the frame, whatever takes
        // the press; a tool that puts its own there as it is pressed goes by
        // the pose the canvas was built with.
        expect(canvasOf(tester).standing!.isLaidOut(), isFalse);
        if (settled) {
          await theMoveLands(tester, session);
          await tester.pumpAndSettle();
        }
      }, overBeforeTheFrame: true);
      expect(celStoodOn(session), cels[1], reason: 'premise: one cel');
      final drawn = inkOf(session, cels[1])!;
      expect(drawn, isNot(same(was)));
      final box = surfaceInkWorldRect(drawn);
      session.historyManager.undo();
      await tester.pumpAndSettle();
      return box;
    }

    final there = await strokeOnFrameThree(settled: true);
    expect(await strokeOnFrameThree(settled: false), there);
  });

  // A press on a frame with nothing on it makes its cel and draws once that
  // is built, so none of these is drawn wrong; what else a press takes hold
  // of is as it was built.
  testWidgets('🚨a canvas is not laid out for a cut or a row\'s eye till it is '
      'built for it, though no cel tells', (tester) async {
    final (:session, cels: _) = await twoDrawn(tester);
    final duration = session.requireActiveCut.duration;
    session.cutVerbs.createCut();
    session.selectGlobalFrame(6);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    final row = session.activeLayerId!;
    void eye() => session.layerSwitches.toggleLayerVisibility(row);

    for (final (where, stand) in <(String, VoidCallback)>[
      ('its eye shut', eye),
      ('its eye open', eye),
      ('the other cut', () => session.selectGlobalFrame(duration + 6)),
    ]) {
      expect(session.editingCanvas.activeBrushEditorSelection, isNull);
      final canvas = canvasOf(tester).standing!;
      expect(canvas.isLaidOut(), isTrue, reason: 'premise: $where');
      stand();
      expect(session.standsWithItsPicture.waitsFor.value, isNull);
      expect(canvas.isLaidOut(), isFalse, reason: where);
      await tester.pumpAndSettle();
      expect(canvasOf(tester).standing!.isLaidOut(), isTrue, reason: where);
    }
    expect(session.editingCanvas.activeBrushEditorSelection, isNull);
  });

  testWidgets('🚨right behind a step onto a row that takes no stroke it draws '
      'none, and back on its row it does', (tester) async {
    final (:session, :cels) = await twoDrawn(tester);
    final row = session.activeLayerId!;
    final undos = session.historyManager.undoCount;
    final was = inkOf(session, cels[0]);

    await strokeRightBehind(
      tester,
      session,
      () async => session.standOnRow(LaneRowAddress(row, 'opacity')),
    );
    expect(inkOf(session, cels[0]), same(was));
    expect(session.historyManager.undoCount, undos);

    await strokeRightBehind(
      tester,
      session,
      () async => session.selectLayer(row),
    );
    expect(inkOf(session, cels[0]), isNot(same(was)));
    expect(session.historyManager.undoCount, undos + 1);

    // Its eye put out, it is the tool's still and takes none.
    final drawn = inkOf(session, cels[0]);
    await strokeRightBehind(
      tester,
      session,
      () async => session.layerSwitches.toggleLayerVisibility(row),
    );
    expect(inkOf(session, cels[0]), same(drawn));
  });

  testWidgets('🚨right behind the key that stops a run it draws on the frame '
      'the run stopped on', (tester) async {
    final (:session, :cels) = await twoDrawn(tester);
    final was = [for (final cel in cels) inkOf(session, cel)];
    final undos = session.historyManager.undoCount;
    final playback = session.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    await tester.pump();
    expect(playback.isActive, isTrue, reason: 'premise');

    await strokeRightBehind(tester, session, () async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(playback.isActive, isFalse, reason: 'premise: stopped');
    });

    expect(session.currentFrameIndex, lessThan(2), reason: 'premise');
    expect(session.historyManager.undoCount, undos + 1);
    final at = session.currentFrameIndex;
    expect(inkOf(session, cels[at]), isNot(same(was[at])));
    expect(inkOf(session, cels[1 - at]), same(was[1 - at]));
  });

  testWidgets('🚨right behind a tool\'s key it does what that tool does', (
    tester,
  ) async {
    final (:session, :cels) = await twoDrawn(tester);
    final undos = session.historyManager.undoCount;
    var strokes = 0;
    for (final (key, draws) in const [
      (LogicalKeyboardKey.keyI, false),
      (LogicalKeyboardKey.keyB, true),
      (LogicalKeyboardKey.keyG, false),
      (LogicalKeyboardKey.keyB, true),
    ]) {
      final was = inkOf(session, cels[0]);

      await strokeRightBehind(tester, session, () => tester.sendKeyEvent(key));

      strokes += draws ? 1 : 0;
      expect(
        session.historyManager.undoCount,
        undos + strokes,
        reason: key.debugName,
      );
      expect(
        inkOf(session, cels[0]),
        draws ? isNot(same(was)) : same(was),
        reason: key.debugName,
      );
    }
  });

  // 🐞A row stood on tells the canvas alone, and the area that says what it
  // is laid out for is not built for it: every press on a property lane was
  // one behind (2026-12-27, before it landed).
  testWidgets('🚨a canvas at rest is laid out for where it stands, whatever it '
      'stands on: a press goes at once', (tester) async {
    final (:session, cels: _) = await twoDrawn(tester);
    final row = session.activeLayerId!;
    final layers = session.requireActiveCut.layers;
    final other = layers
        .firstWhere((layer) => layer.id != row && layerAcceptsBrushInput(layer))
        .id;
    final camera = layers
        .firstWhere((layer) => layer.kind == LayerKind.camera)
        .id;
    for (final (where, stand) in <(String, VoidCallback)>[
      (
        'a property lane',
        () => session.standOnRow(
          LaneRowAddress(row, transformGroupHeaderLane.laneId),
        ),
      ),
      ('its row', () => session.selectLayer(row)),
      // It takes hold of nothing on the canvas, so nothing else tells.
      (
        'a lane with no handle',
        () => session.standOnRow(LaneRowAddress(row, 'opacity')),
      ),
      ('its row again', () => session.selectLayer(row)),
      ('another row', () => session.selectLayer(other)),
      (
        'a row put out',
        () => session.layerSwitches.toggleLayerVisibility(other),
      ),
      ('the camera', () => session.selectLayer(camera)),
      ('a frame with nothing on it', () {
        session.selectLayer(row);
        session.selectFrameIndex(9);
      }),
      ('past the last cut', () => session.selectFrameIndex(2000)),
      ('a drawing', () => session.selectFrameIndex(1)),
    ]) {
      stand();
      await theMoveLands(tester, session);
      await tester.pumpAndSettle();
      final canvas = canvasOf(tester);
      expect(canvas.isLaidOut(), isTrue, reason: '$where: the tool');
      expect(canvas.standing!.isLaidOut(), isTrue, reason: where);
    }
  });

  // A press on a run moves the view, or stops it: neither draws, so neither
  // waits for where the run has come.
  testWidgets('a canvas on a run takes a press at once, wherever the run has '
      'come', (tester) async {
    final (:session, cels: _) = await twoDrawn(tester);
    final playback = session.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut);
    for (var frame = 0; frame < 3; frame += 1) {
      await tester.pump(const Duration(milliseconds: 42));
      expect(playback.isActive, isTrue, reason: 'premise');
      expect(canvasOf(tester).standing!.isLaidOut(), isTrue, reason: '$frame');
    }
    playback.stop();
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
  });

  // A canvas on a run shows no frame the playhead stands on: the move that
  // waited for one lands as the run is built, and not under it.
  testWidgets('a move that waits lands as a run begins', (tester) async {
    final (:session, cels: _) = await twoDrawn(tester);
    session.playbackRig.framePictures.store.letGoUnpinnedWhere((_) => true);
    expect(pictureIsThere(session, 0), isTrue, reason: 'premise: held');
    session.selectFrameIndex(1);
    final moves = session.standsWithItsPicture;
    expect(moves.waitsFor.value, 1, reason: 'premise');
    final playback = session.playbackRig.playback;

    playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();

    expect(playback.isActive, isTrue, reason: 'premise');
    expect(moves.waitsFor.value, isNull);
    playback.stop();
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
  });

  testWidgets('🚨right behind an undo that walks to the frame it takes back on, '
      'it draws there', (tester) async {
    final (:session, :cels) = await twoDrawn(tester);
    final was = inkOf(session, cels[0]);
    final undos = session.historyManager.undoCount;

    await strokeRightBehind(tester, session, () async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(session.currentFrameIndex, 1, reason: 'premise: walked');
    });

    expect(session.currentFrameIndex, 1);
    expect(session.historyManager.undoCount, undos + 1);
    expect(inkOf(session, cels[0]), same(was));
  });
}
