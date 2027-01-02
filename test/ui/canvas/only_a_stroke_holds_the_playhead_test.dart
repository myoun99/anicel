import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/surface_rgba_in_place.dart';
import '../../helpers/the_layer_panel.dart';

/// 🗣️F-196 (유저 2026-09-27): 「타임라인이 잠금상태? 룰러쪽 드래그
/// 안먹는데 위아래 이동은 먹힘. 애초에 잠그는 기능을 싹 다 빼고 필요한거만
/// 보고해」.
///
/// The one lock that stayed, and the ones that went. Switched off in turn
/// and measured (2026-09-27): a SEEK under the pen was already safe — the
/// canvas pins a live stroke to its cel — but a ruler SCRUB and a CUT
/// SWITCH under the pen threw the stroke away. So a live stroke keeps the
/// playhead and the cut where they are until the pen lifts (R15-⑤), and a
/// selection drag — marquee or move — holds nothing: a session walks to the
/// next cel and a float writes nothing until it lands.
void main() {
  const frameA = FrameId('nl-frame-a');
  const frameB = FrameId('nl-frame-b');
  const frameC = FrameId('nl-frame-c');
  const layerId = LayerId('nl-layer');
  const otherLayerId = LayerId('nl-other-layer');
  const underLayerId = LayerId('nl-under-layer');
  const cutId = CutId('nl-cut');
  const otherCutId = CutId('nl-other-cut');

  setUp(() => AppInput.settings.value = const AppInputSettings());
  tearDown(() => AppInput.settings.value = const AppInputSettings());

  Cut cut(CutId id, LayerId layer, List<FrameId> frames) => Cut(
    id: id,
    name: id.value,
    duration: defaultCutDuration,
    canvasSize: defaultCutCanvasSize,
    layers: [
      Layer(
        id: layer,
        name: layer.value,
        frames: [
          for (final frame in frames)
            Frame(id: frame, name: frame.spelling, duration: 1),
        ],
        timeline: {
          for (var i = 0; i < frames.length; i += 1)
            i: TimelineExposure.drawing(frames[i], length: 1),
        },
      ),
    ],
  );

  /// With [under], a row of no blocks under the one drawn on.
  Project project({bool under = false}) => Project(
    id: const ProjectId('nl-project'),
    name: 'No lock',
    createdAt: DateTime.utc(2026),
    tracks: [
      Track(
        id: const TrackId('nl-track'),
        name: 'Video Track',
        cuts: [
          switch (cut(cutId, layerId, const [frameA, frameB])) {
            final drawn when under => drawn.copyWith(
              layers: [
                Layer(id: underLayerId, name: 'under', frames: const []),
                ...drawn.layers,
              ],
            ),
            final drawn => drawn,
          },
          cut(otherCutId, otherLayerId, const [frameC]),
        ],
      ),
    ],
  );

  BrushFrameKey keyFor(
    FrameId frameId, {
    CutId cut = cutId,
    int number = 1,
  }) =>
      BrushFrameKey(
        projectId: const ProjectId('nl-project'),
        trackId: const TrackId('nl-track'),
        cutId: cut,
        layerId: cut == cutId ? layerId : otherLayerId,
        pictureId: PictureId.at(frameId, number),
      );

  EditorWorkspace workspaceOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));

  EditorSessionManager sessionOf(WidgetTester tester) =>
      workspaceOf(tester).session;

  int inkOf(
    WidgetTester tester,
    FrameId frameId, {
    CutId cut = cutId,
    int number = 1,
  }) {
    final coordinator = sessionOf(tester).pixelEditing.coordinator!;
    final surface = coordinator.currentSurfaceOf(
      keyFor(frameId, cut: cut, number: number),
    );
    final size = surface.canvasSize;
    var ink = 0;
    for (var y = 0; y < size.height; y += 4) {
      for (var x = 0; x < size.width; x += 4) {
        if ((surfaceRgbaInPlace(surface, x, y) ?? 0) != 0) {
          ink += 1;
        }
      }
    }
    return ink;
  }

  /// ⛔Not `pumpAndSettle`: the marching ants of an open box never settle.
  Future<void> pumpFrames(WidgetTester tester, [int frames = 6]) async {
    for (var i = 0; i < frames; i += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> pumpApp(WidgetTester tester, {bool under = false}) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project(under: under))),
    );
    await tester.pumpAndSettle();
  }

  Future<void> useTool(WidgetTester tester, CanvasTool tool) async {
    final brush = workspaceOf(tester).brushTool!;
    brush.value = brush.value.copyWith(tool: tool);
    await pumpFrames(tester);
  }

  /// A pen drag across the canvas; [midway] runs with the pen down.
  Future<void> drag(
    WidgetTester tester, {
    required FutureOr<void> Function(EditorSessionManager session) midway,
    PointerDeviceKind kind = PointerDeviceKind.stylus,
  }) async {
    final gesture = await tester.startGesture(
      visibleCanvasPoint(tester),
      kind: kind,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(24, 12));
    await tester.pump();
    await midway(sessionOf(tester));
    await pumpFrames(tester, 2);
    await gesture.moveBy(const Offset(24, 12));
    await tester.pump();
    await gesture.up();
    await pumpFrames(tester);
  }

  testWidgets('a scrub under the pen waits, and the stroke lands where it '
      'began', (tester) async {
    await pumpApp(tester);
    await drag(
      tester,
      midway: (session) {
        session.frameScrub.scrubFrameIndex(1);
        session.frameScrub.commitFrameScrub();
      },
    );
    expect(tester.takeException(), isNull);
    expect(sessionOf(tester).currentFrameIndex, 0, reason: 'the scrub waited');
    expect(inkOf(tester, frameA), greaterThan(0), reason: 'A took the line');
    expect(inkOf(tester, frameB), 0);
  });

  testWidgets('a cut switch under the pen waits too', (tester) async {
    await pumpApp(tester);
    await drag(tester, midway: (session) => session.selectCut(otherCutId));
    expect(tester.takeException(), isNull);
    expect(sessionOf(tester).activeCutOrNull?.id, cutId);
    expect(inkOf(tester, frameA), greaterThan(0), reason: 'the line survived');
    expect(inkOf(tester, frameC, cut: otherCutId), 0);
  });

  // 유저: 「남긴다 — 거둬 간 자리까지 그린 획을 그대로 착지」, 「하나하나가
  // 소중하니까」. 🔬검증/메인PC 2027-01-02, in the whole app: a palm on a
  // layer's 🗑, and on a row's eye, threw the line away — undone, the layer
  // was back and the line was not.
  group('🚨an edit by another hand leaves the line as far as it had gone', () {
    Future<void> tapWithAPalm(WidgetTester tester, Finder button) async {
      await tester.tapAt(
        tester.getCenter(button),
        pointer: 77,
        kind: PointerDeviceKind.touch,
      );
      await pumpFrames(tester, 12);
    }

    /// The app where the line's first half lies on the paper.
    Future<EditorSessionManager> pumpWideApp(
      WidgetTester tester, {
      bool under = false,
    }) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpApp(tester, under: under);
      return sessionOf(tester);
    }

    for (final (named, press) in <(String, String)>[
      ('a layer\'s 🗑', 'layers-inner-delete'),
      ('a row\'s eye', 'timeline-layer-visibility-nl-layer'),
    ]) {
      testWidgets('$named pressed by a palm', (tester) async {
        final session = await pumpWideApp(tester);
        await openTheLayerPanel(tester);
        session.celLayers.add(layerId, frameA);
        await pumpFrames(tester, 12);
        final cel = session.layers
            .firstWhere((row) => row.id == layerId)
            .frameById(frameA)!;
        final number = session.standingCelLayers.numberIn(layerId, cel);
        expect(number, isNot(1), reason: '⛔premise: the one added is drawn on');
        final steps = session.historyManager.undoCount;

        await drag(
          tester,
          midway: (_) => tapWithAPalm(
            tester,
            press.startsWith('layers-')
                ? find.byKey(ValueKey<String>(press))
                : find.named(press),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(session.historyManager.undoCount, steps + 2);
        session.undo();
        await pumpFrames(tester, 12);
        final half = inkOf(tester, frameA, number: number);
        expect(half, greaterThan(0), reason: 'the line, as far as it went');

        session.undo();
        await pumpFrames(tester, 12);
        expect(inkOf(tester, frameA, number: number), 0);
        await drag(tester, midway: (_) {});
        expect(
          inkOf(tester, frameA, number: number),
          greaterThan(half),
          reason: 'CONTROL: nobody pressed, the line goes on',
        );
      });
    }

    for (final (named, edit) in <(String, void Function(EditorSessionManager))>[
      ('a layer added', (session) => session.celLayers.add(layerId, frameA)),
      (
        'the block deleted',
        (session) => session.cells.deleteCellAtCurrentFrame(),
      ),
    ]) {
      testWidgets('$named under the pen', (tester) async {
        final session = await pumpWideApp(tester);
        final steps = session.historyManager.undoCount;
        await drag(tester, midway: edit);
        expect(tester.takeException(), isNull);
        expect(session.historyManager.undoCount, steps + 2);
        session.undo();
        await pumpFrames(tester, 12);
        expect(inkOf(tester, frameA), greaterThan(0));
      });
    }

    // 🗣️유저 2027-01-02 (-Q1 a): 「누른 자리에서 선을 끊고 버튼이 바로 일한다」.
    testWidgets('🎯a new frame\'s ＋ pressed by a palm: the line is cut there, '
        'and the button does its work at once', (tester) async {
      final session = await pumpWideApp(tester);
      final steps = session.historyManager.undoCount;
      int? atThePress;
      await drag(
        tester,
        midway: (_) async {
          await tapWithAPalm(
            tester,
            find.byKey(const ValueKey<String>('new-frame-button')).first,
          );
          atThePress = session.historyManager.undoCount;
        },
      );
      expect(tester.takeException(), isNull);
      expect(atThePress, steps + 2, reason: 'the line, then the frame');
      expect(session.historyManager.undoCount, steps + 2);
      session.undo();
      await pumpFrames(tester, 12);
      expect(inkOf(tester, frameA), greaterThan(0));
    });

    // No edit, so nothing lands the line first: a row stood on waits for the
    // pen, as the playhead does (F-196), and the line goes on whole.
    for (final (named, press) in <(String, Future<void> Function(WidgetTester))>[
      for (final (named, key) in const [
        ('↑', LogicalKeyboardKey.arrowUp),
        ('↓', LogicalKeyboardKey.arrowDown),
      ])
        (named, (tester) => tester.sendKeyEvent(key)),
      (
        'another row\'s name',
        (tester) => tapWithAPalm(
          tester,
          find.named('timeline-layer-name-nl-under-layer'),
        ),
      ),
      (
        'another row\'s empty cell',
        (tester) => tester.tapAt(
          tester.getTopLeft(
                find.named('timeline-row-cells-nl-under-layer'),
              ) +
              const Offset(60, 8),
          pointer: 77,
          kind: PointerDeviceKind.touch,
        ),
      ),
    ]) {
      testWidgets('🎯$named pressed under the pen takes none of the line', (
        tester,
      ) async {
        final session = await pumpWideApp(tester, under: true);
        session.selectLayer(layerId);
        await pumpFrames(tester, 12);
        final steps = session.historyManager.undoCount;

        await drag(tester, midway: (_) => press(tester));
        expect(tester.takeException(), isNull);
        expect(session.activeLayerId, layerId, reason: 'it waited');
        expect(session.historyManager.undoCount, steps + 1);
        final pressed = inkOf(tester, frameA);

        session.undo();
        await pumpFrames(tester, 12);
        expect(inkOf(tester, frameA), 0, reason: '⛔premise: the one line');
        await drag(tester, midway: (_) {});
        expect(pressed, inkOf(tester, frameA), reason: 'whole');
        expect(pressed, greaterThan(0));
      });
    }

    testWidgets('CONTROL: the same hands stand on the other row once the pen '
        'is up', (tester) async {
      final session = await pumpWideApp(tester, under: true);
      for (final name in ['name', 'cell']) {
        session.selectLayer(layerId);
        await pumpFrames(tester, 12);
        await tester.tapAt(
          name == 'name'
              ? tester.getCenter(
                  find.named('timeline-layer-name-nl-under-layer'),
                )
              : tester.getTopLeft(
                      find.named('timeline-row-cells-nl-under-layer'),
                    ) +
                    const Offset(60, 8),
          kind: PointerDeviceKind.touch,
        );
        await pumpFrames(tester, 12);
        expect(session.activeLayerId, underLayerId, reason: name);
      }
      final stood = <LayerId?>{};
      for (final key in [
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowDown,
      ]) {
        final before = session.activeLayerId;
        await tester.sendKeyEvent(key);
        await pumpFrames(tester, 12);
        expect(session.activeLayerId, isNot(before), reason: key.keyLabel);
        stood.add(session.activeLayerId);
      }
      expect(stood, {layerId, underLayerId});
    });

    testWidgets('a run begun under the pen', (tester) async {
      final session = await pumpWideApp(tester);
      await drag(
        tester,
        midway: (_) => tapWithAPalm(
          tester,
          find.byKey(const ValueKey<String>('playback-play-button')).first,
        ),
      );
      final playback = session.playbackRig.playback;
      expect(playback.isPlaying, isTrue, reason: '⛔premise: it runs');
      playback.stop();
      await pumpFrames(tester, 12);
      expect(tester.takeException(), isNull);
      expect(inkOf(tester, frameA), greaterThan(0));
      expect(session.historyManager.undoCount, 1);
    });
  });

  testWidgets('a marquee holds nothing — the seek runs mid-drag', (
    tester,
  ) async {
    await pumpApp(tester);
    await useTool(tester, CanvasTool.select);
    await drag(
      tester,
      kind: PointerDeviceKind.mouse,
      midway: (session) => session.selectFrameIndex(1),
    );
    expect(tester.takeException(), isNull);
    expect(sessionOf(tester).currentFrameIndex, 1);
  });

  testWidgets('a move holds nothing — the seek runs, and nothing lands '
      'anywhere', (tester) async {
    await pumpApp(tester);
    await drag(tester, midway: (_) {});
    final drawn = inkOf(tester, frameA);
    expect(drawn, greaterThan(0), reason: 'CONTROL: the rig draws');
    await useTool(tester, CanvasTool.move);
    await drag(
      tester,
      kind: PointerDeviceKind.mouse,
      midway: (session) => session.selectFrameIndex(1),
    );
    expect(tester.takeException(), isNull);
    expect(sessionOf(tester).currentFrameIndex, 1);
    expect(inkOf(tester, frameA), drawn, reason: 'A is as it was');
    expect(inkOf(tester, frameB), 0, reason: 'nothing floated onto B');
  });
}
