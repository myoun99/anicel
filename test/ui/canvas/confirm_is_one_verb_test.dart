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
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/last_stroke_slot.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/tools_panel.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/wait_window.dart'
    show waitOutTheWaitWindow, windowBehind;
import '../../helpers/surface_rgba_in_place.dart';

/// 🚨★★★**확정 — ONE verb, three doors** (confirm-button, 유저 2026-09-24):
/// 「입구 확실하게 안전하게 해서 **일반상태=마지막 스트로크 재입력,
/// 변형도구=변형중이지 않으면 마지막 변형 재실행, 변형중이면 확정**」, and
/// how the stroke comes back: 「**그린걸 픽셀 보관해서 덮는게** 가장 쉽고
/// 깔끔하고 가벼운 근본적인 방법」 — at the same place, on the cel you stand
/// on, one step and one undo.
///
/// ⛔It needs a rig that DRAWS: the stroke has to come through the canvas's
/// own funnel for it to be the last drawing action at all, so the pen, the
/// keys and the rail button are the real ones.
void main() {
  // The bucket's test below reads the frame's picture on the engine, and
  // nothing holds a test's app while that opens (`appEngineGetsReady`): a
  // launch's hold is what keeps a tap from coming before it. ↩️Missed here
  // when 9c22d9bcc opened them for the two other files that press the
  // bucket through HomePage — red alone since 6bd7706fb (11-12), green
  // where a test before it in the process had opened them (card
  // the-bucket-comes-back-too-is-red-on-master).
  opensTheEnginesScreens();

  const frameA = FrameId('cv-frame-a');
  const frameB = FrameId('cv-frame-b');
  const frameC = FrameId('cv-frame-c');
  const layerId = LayerId('cv-layer');
  const otherLayerId = LayerId('cv-other-layer');
  const cutId = CutId('cv-cut');
  const otherCutId = CutId('cv-other-cut');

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

  // Two cels side by side and an EMPTY cell after them; a second cut to
  // walk to.
  Project project() => Project(
    id: const ProjectId('cv-project'),
    name: 'Confirm',
    createdAt: DateTime.utc(2026),
    tracks: [
      Track(
        id: const TrackId('cv-track'),
        name: 'Video Track',
        cuts: [
          cut(cutId, layerId, const [frameA, frameB]),
          cut(otherCutId, otherLayerId, const [frameC]),
        ],
      ),
    ],
  );

  BrushFrameKey keyFor(FrameId frameId, {CutId cut = cutId}) =>
      BrushFrameKey(
        projectId: const ProjectId('cv-project'),
        trackId: const TrackId('cv-track'),
        cutId: cut,
        layerId: cut == cutId ? layerId : otherLayerId,
        pictureId: PictureId.first(frameId),
      );

  EditorWorkspace workspaceOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));

  EditorSessionManager sessionOf(WidgetTester tester) =>
      workspaceOf(tester).session;

  /// A cel's pixels on a grid over the whole canvas — 「the same place」
  /// is two of these being equal.
  List<int> pixelsOf(
    WidgetTester tester,
    FrameId frameId, {
    CutId cut = cutId,
    int step = 4,
  }) {
    final coordinator = sessionOf(tester).pixelEditing.coordinator!;
    final surface = coordinator.currentSurfaceOf(keyFor(frameId, cut: cut));
    final size = surface.canvasSize;
    return [
      for (var y = 0; y < size.height; y += step)
        for (var x = 0; x < size.width; x += step)
          surfaceRgbaInPlace(surface, x, y) ?? 0,
    ];
  }

  int inkIn(List<int> pixels) => pixels.where((pixel) => pixel != 0).length;

  /// ⛔Not `pumpAndSettle`: the marching ants of an open box never settle.
  Future<void> pumpFrames(WidgetTester tester, [int frames = 6]) async {
    for (var i = 0; i < frames; i += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> strokeAt(WidgetTester tester, Offset offset) async {
    final gesture = await tester.startGesture(
      visibleCanvasPoint(tester, offset: offset),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(24, 12));
    await tester.pump();
    await gesture.moveBy(const Offset(24, 12));
    await tester.pump();
    await gesture.up();
    await pumpFrames(tester);
  }

  Future<void> seekTo(WidgetTester tester, int index) async {
    sessionOf(tester).selectFrameIndex(index);
    await pumpFrames(tester);
  }

  Future<void> useTool(WidgetTester tester, CanvasTool tool) async {
    final brush = workspaceOf(tester).brushTool!;
    brush.value = brush.value.copyWith(tool: tool);
    await pumpFrames(tester);
  }

  // A transform's 확정 stands behind the wait window (F-551) — waited out.
  Future<void> pressEnter(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await pumpFrames(tester);
    await waitOutTheWaitWindow(tester);
  }

  final railConfirm = find.byWidgetPredicate(
    (widget) => widget is RailButton && widget.keyValue == 'rail-confirm-button',
  );

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project())),
    );
    // This small window's panels leave the whole paper a strip a stroke
    // and the bucket would miss, onto the pasteboard.
    frameOneToOne(sessionOf(tester));
    await tester.pumpAndSettle();
  }

  testWidgets('Enter lays the last stroke down again on the cel you stand '
      'on — the same pixels at the same place, and ONE undo takes it back', (
    tester,
  ) async {
    await pumpApp(tester);
    await strokeAt(tester, Offset.zero);
    final drawn = pixelsOf(tester, frameA);
    expect(inkIn(drawn), greaterThan(0), reason: '⛔CONTROL: the rig draws');
    expect(inkIn(pixelsOf(tester, frameB)), 0, reason: '⛔전제: B는 비어 있다');

    await seekTo(tester, 1);
    final entriesBefore = sessionOf(tester).historyManager.undoCount;
    await pressEnter(tester);

    expect(pixelsOf(tester, frameB), drawn, reason: '그린 픽셀 그대로, 같은 자리');
    expect(sessionOf(tester).historyManager.undoCount, entriesBefore + 1);
    expect(pixelsOf(tester, frameA), drawn, reason: '⛔A는 그대로');

    sessionOf(tester).undo();
    await pumpFrames(tester);
    expect(inkIn(pixelsOf(tester, frameB)), 0, reason: '되돌리기 한 번에 사라진다');
  });

  /// Within one level a channel — see the erase pin for why a stroke laid
  /// down again can round an edge one level off the one drawn live.
  int worstGap(List<int> a, List<int> b) {
    var worst = 0;
    for (var i = 0; i < a.length; i += 1) {
      for (var shift = 0; shift < 32; shift += 8) {
        final gap = (((a[i] >> shift) & 0xFF) - ((b[i] >> shift) & 0xFF))
            .abs();
        worst = gap > worst ? gap : worst;
      }
    }
    return worst;
  }

  /// How many ink pixels [frameId]'s cel holds right of canvas x [edge].
  int inkRightOf(WidgetTester tester, FrameId frameId, double edge) {
    final coordinator = sessionOf(tester).pixelEditing.coordinator!;
    final surface = coordinator.currentSurfaceOf(keyFor(frameId));
    final size = surface.canvasSize;
    var ink = 0;
    for (var y = 0; y < size.height; y += 2) {
      for (var x = edge.ceil() + 1; x < size.width; x += 1) {
        if ((surfaceRgbaInPlace(surface, x, y) ?? 0) != 0) {
          ink += 1;
        }
      }
    }
    return ink;
  }

  // 🚨The live selection clips a stroke laid down again as it clips any
  // stroke. It used to pass a PROMOTED stroke straight through — and the
  // cel the stroke is laid on is never the surface those tiles were
  // blended against, so the commit re-derived the WHOLE stroke there from
  // its dabs, the selection forgotten.
  testWidgets('with a selection the stroke comes back clipped as it was '
      'drawn — not whole', (tester) async {
    await pumpApp(tester);
    await strokeAt(tester, Offset.zero);
    final coordinator = sessionOf(tester).pixelEditing.coordinator!;
    final surface = coordinator.currentSurfaceOf(keyFor(frameA));
    final size = surface.canvasSize;
    var left = size.width;
    var right = -1;
    for (var y = 0; y < size.height; y += 2) {
      for (var x = 0; x < size.width; x += 2) {
        if ((surfaceRgbaInPlace(surface, x, y) ?? 0) != 0) {
          left = x < left ? x : left;
          right = x > right ? x : right;
        }
      }
    }
    expect(right, greaterThan(left + 16), reason: '⛔CONTROL: a line');
    sessionOf(tester).undo();
    await pumpFrames(tester);

    final edge = (left + right) / 2;
    final selection = workspaceOf(tester).canvasSelectionCommands!;
    selection.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(
          left: 0,
          top: 0,
          right: edge,
          bottom: size.height.toDouble(),
        ),
      ),
    );
    await pumpFrames(tester);
    await strokeAt(tester, Offset.zero);
    expect(inkRightOf(tester, frameA, edge), 0, reason: '⛔전제: 잘려서 그려졌다');
    final drawn = pixelsOf(tester, frameA);
    expect(inkIn(drawn), greaterThan(0), reason: '⛔CONTROL: the rig draws');

    await seekTo(tester, 1);
    expect(selection.region, isNotNull, reason: '⛔전제: 선택은 그대로다');
    await pressEnter(tester);
    expect(inkRightOf(tester, frameB, edge), 0, reason: '선택 밖에는 안 놓인다');
    expect(worstGap(pixelsOf(tester, frameB), drawn), lessThanOrEqualTo(1));
  });

  testWidgets('a stroke drawn at 40% comes back at 40% — the tool\'s '
      'opacity travels with it', (tester) async {
    // 🧪The dabs carry only their own variation; the tool's opacity is a
    // ceiling on the WHOLE stroke (F-12). A stroke laid down again without
    // it lands at full strength.
    await pumpApp(tester);
    final brush = workspaceOf(tester).brushTool!;
    brush.value = brush.value.copyWith(opacity: 0.4);
    await pumpFrames(tester);
    await strokeAt(tester, Offset.zero);
    final drawn = pixelsOf(tester, frameA);
    expect(inkIn(drawn), greaterThan(0), reason: '⛔CONTROL: the rig draws');

    await seekTo(tester, 1);
    await pressEnter(tester);
    expect(
      worstGap(pixelsOf(tester, frameB), drawn),
      lessThanOrEqualTo(1),
      reason: '40% 로 그린 선은 40% 로 덮인다',
    );
  });

  testWidgets('the bucket comes back too — its picture is what it holds, and '
      'the memory census sees it', (tester) async {
    // Round a line, the same on both cels.
    // ↩️Over a blank one till 2026-12-25: what a flood covers whole is held
    // as its box, not a byte of it a pixel (F-747, 2026-12-24), and the
    // census had nothing to see of it.
    await pumpApp(tester);
    await strokeAt(tester, Offset.zero);
    await seekTo(tester, 1);
    await strokeAt(tester, Offset.zero);
    await seekTo(tester, 0);
    final line = inkIn(pixelsOf(tester, frameA));
    expect(line, greaterThan(0), reason: '⛔premise: a line to fill round');
    await useTool(tester, CanvasTool.fill);
    await tester.pumpAndSettle();
    await tester.tapAt(
      visibleCanvasPoint(tester, offset: const Offset(-40, -40)),
      kind: PointerDeviceKind.stylus,
    );
    // The flood is asked at the tap, told on the engine's thread and lands
    // in the frame it is told (`_BrushEditFill`): real time, beside the
    // frames.
    // ↩️It was worked out at the tap, and the frames settled landed it
    // (till 2026-11-25); before that it waited six rounds of real time,
    // worked out off the frame.
    expect(
      await settleAsync(tester, () => inkIn(pixelsOf(tester, frameA)) > line),
      isTrue,
      reason: '⛔premise: the flood was told',
    );
    await tester.pumpAndSettle();
    final filled = pixelsOf(tester, frameA);
    expect(
      inkIn(filled),
      greaterThan(10 * line),
      reason: '⛔CONTROL: the bucket filled',
    );
    expect(
      LastStrokeSlot.allStrokeBytes,
      greaterThan(0),
      reason: '들고 있는 그림은 메모리 집계에 보인다',
    );

    await seekTo(tester, 1);
    await pressEnter(tester);
    // Its edge is the engine's to lay, in real time as well.
    await settleAsync(tester, () => inkIn(pixelsOf(tester, frameB)) > line);
    expect(pixelsOf(tester, frameB), filled);
  });

  testWidgets('an ERASE comes back as an erase — the blend travels with '
      'the pixels', (tester) async {
    await pumpApp(tester);
    await strokeAt(tester, Offset.zero);
    await seekTo(tester, 1);
    await strokeAt(tester, Offset.zero);
    expect(
      pixelsOf(tester, frameB),
      pixelsOf(tester, frameA),
      reason: '⛔전제: 두 셀에 같은 선',
    );

    await seekTo(tester, 0);
    // The eraser's own key: it arms the eraser WITH its settings, the erase
    // blend among them (a bare tool swap would keep the brush's).
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await pumpFrames(tester);
    await strokeAt(tester, Offset.zero);
    final erased = pixelsOf(tester, frameA);
    // ⚠️A count of inked pixels cannot see this: an erase that thins a pixel
    // leaves it inked. The pixels themselves can.
    expect(
      erased,
      isNot(pixelsOf(tester, frameB)),
      reason: '⛔CONTROL: the eraser changed A',
    );

    await seekTo(tester, 1);
    await pressEnter(tester);
    // ⚠️Within one level a channel, not byte for byte: the live erase on A
    // landed as the tiles the pen drew (promoted), and the one laid down
    // here is re-derived from its dabs, and the two round an erased edge
    // one level apart (measured: one sample, 10 against 11). An erase that
    // did not come back as an erase would differ by the whole line.
    expect(
      worstGap(pixelsOf(tester, frameB), erased),
      lessThanOrEqualTo(1),
      reason: '지우개면 지우는 모양으로 덮는다',
    );
  });

  testWidgets('on an EMPTY cell it takes the STROKE\'s door whatever tool is '
      'up: with the auto frame on the cel is made and the stroke lands in it '
      'as ONE undo', (tester) async {
    AppInput.settings.value = const AppInputSettings(
      autoCreateFrameOnDraw: true,
    );
    await pumpApp(tester);
    await strokeAt(tester, Offset.zero);
    final drawn = pixelsOf(tester, frameA);

    // ⚠️The SELECT tool: a press with it on an empty cell makes nothing,
    // because selecting marks no cel. 재입력 is a stroke whichever tool is
    // up, so it asks the stroke's question — the tool's would refuse here.
    await useTool(tester, CanvasTool.select);
    await seekTo(tester, 2);
    final session = sessionOf(tester);
    expect(
      session.activeLayer!.timeline.containsKey(2),
      isFalse,
      reason: '⛔전제: 빈 칸',
    );
    final entriesBefore = session.historyManager.undoCount;
    await pressEnter(tester);

    final made = session.activeLayer!.timeline[2];
    expect(made, isNotNull, reason: '칸이 만들어졌다');
    expect(pixelsOf(tester, made!.frameId!), drawn, reason: '그리고 덮였다');
    expect(
      session.historyManager.undoCount,
      entriesBefore + 1,
      reason: '⛔블록과 선이 한 걸음 — 펜으로 빈 칸에 그은 것과 같다',
    );

    session.undo();
    await pumpFrames(tester);
    expect(
      session.activeLayer!.timeline.containsKey(2),
      isFalse,
      reason: '되돌리기 한 번에 칸까지',
    );
  });

  testWidgets('…and with the auto frame OFF an empty cell takes nothing', (
    tester,
  ) async {
    await pumpApp(tester);
    await strokeAt(tester, Offset.zero);

    await seekTo(tester, 2);
    final session = sessionOf(tester);
    final entriesBefore = session.historyManager.undoCount;
    await pressEnter(tester);

    expect(session.activeLayer!.timeline.containsKey(2), isFalse);
    expect(session.historyManager.undoCount, entriesBefore);
  });

  testWidgets('the rail\'s ↵ is the same verb — grey until there is a '
      'stroke, and the stroke survives a walk to another CUT', (tester) async {
    await pumpApp(tester);
    expect(railConfirm, findsOneWidget);
    expect(
      tester.widget<RailButton>(railConfirm).onPressed,
      isNull,
      reason: '할 게 없으면 회색',
    );

    await strokeAt(tester, Offset.zero);
    final drawn = pixelsOf(tester, frameA);
    expect(tester.widget<RailButton>(railConfirm).onPressed, isNotNull);

    // 유저 08-27: 「프로그램을 닫을 때까지」 — the cut is left behind, the
    // stroke is not.
    sessionOf(tester).selectCut(otherCutId);
    await pumpFrames(tester);
    await tester.tap(railConfirm);
    await pumpFrames(tester);
    expect(pixelsOf(tester, frameC, cut: otherCutId), drawn);
  });

  testWidgets('the ↵ follows the transform MODE — a 일반 transform to replay '
      'lights it in 일반 and not in 퍼스', (tester) async {
    // ⚠️Nothing but the mode changes here: no history entry, no box, no
    // selection news. The button has to hear the verb's own inputs.
    await pumpApp(tester);
    await strokeAt(tester, Offset.zero);
    await useTool(tester, CanvasTool.move);
    final commands = workspaceOf(tester).canvasSelectionCommands!;
    commands.editTransformValues(
      (now) => now.copyWith(
        tx: 10,
        ty: 0,
        rotationDegrees: 0,
        sx: 1,
        sy: 1,
      ),
    );
    await pumpFrames(tester);
    await windowBehind(tester, () async => commands.applyTransform());
    await pumpFrames(tester);
    expect(commands.transformActive, isFalse, reason: '⛔전제: 일반 변형 확정');
    expect(
      tester.widget<RailButton>(railConfirm).onPressed,
      isNotNull,
      reason: '일반에서 재현할 변형이 있다',
    );

    final options = workspaceOf(tester).transformOptions!;
    options.value = options.value.copyWith(mode: TransformMode.perspective);
    await pumpFrames(tester);
    expect(
      tester.widget<RailButton>(railConfirm).onPressed,
      isNull,
      reason: '퍼스에는 재현할 변형이 없다 — 모드마다 따로 기억한다',
    );
  });

  testWidgets('the TRANSFORM tool never lays the stroke down: with nothing '
      'to replay its Enter does nothing, and its ↵ is grey', (tester) async {
    await pumpApp(tester);
    await strokeAt(tester, Offset.zero);
    await seekTo(tester, 1);
    await useTool(tester, CanvasTool.move);
    expect(
      tester.widget<RailButton>(railConfirm).onPressed,
      isNull,
      reason: '변형도구에서 확정은 적용이다 — 재현할 변형도, 확정할 것도 없다',
    );

    final entriesBefore = sessionOf(tester).historyManager.undoCount;
    await pressEnter(tester);
    expect(inkIn(pixelsOf(tester, frameB)), 0, reason: '⛔재입력이 아니다');
    expect(sessionOf(tester).historyManager.undoCount, entriesBefore);
  });
}
