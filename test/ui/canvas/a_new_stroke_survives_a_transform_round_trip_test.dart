import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:math' as math;
import 'dart:ui' show ImageByteFormat;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/a_move_lands.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/test_window.dart';
import '../../helpers/wait_window.dart' show windowBehind;
import '../../helpers/surface_rgba_in_place.dart';

/// 🚨★★★**F-164 ⑤ — 유저 2026-09-18: 「새로 선을 그어도 긋고나서 커밋하면
/// 사라짐」**, the last symptom of the report whose first four this round
/// closed.
///
/// ⛔**IT NEEDS A RIG THAT DRAWS.** The panel-level file pins the session
/// itself, and its own note says why it stops one step short: a stroke
/// committed straight through the coordinator moves the drawn ink by ZERO
/// on a cel that panel has already painted, so an assertion there measures
/// nothing (measured, with a control, 2026-09-18). The symptom is about a
/// stroke the USER draws, so this one drives the real workspace — the pen,
/// the keys and the seeks.
///
/// 🧪**WHAT IT TOOK TO MAKE THIS PIN REAL**, in the order it was measured:
/// ①asking the CEL what it holds catches nothing, because a session never
/// writes to the cel; ②asking the SCREEN catches it, but only inside the
/// canvas, because this app's chrome is dark too; ③and the defect needs
/// BOTH halves switched off to reappear — a silent let-go alone no longer
/// reproduces it, since arriving on the next cel now opens a session that
/// replaces the stale one (F-164 ③). With both off, the assertion that
/// fails is ⑤'s own: the new stroke does not show.
///
/// It is also the rig that answers in PIXELS what the panel fixtures cannot:
/// a pending move's hole (the last test here).
void main() {
  opensTheEnginesScreens();
  const frameA = FrameId('rt-frame-a');
  const frameB = FrameId('rt-frame-b');
  const layerId = LayerId('rt-layer');
  const captureKey = ValueKey<String>('rt-capture');

  /// How far a stroke runs on screen from where it starts ([strokeAt]).
  const strokeRun = Offset(48, 24);

  Project twoFrameProject() => Project(
    id: const ProjectId('rt-project'),
    name: 'Round Trip',
    createdAt: DateTime.utc(2026),
    tracks: [
      Track(
        id: const TrackId('rt-track'),
        name: 'Video Track',
        cuts: [
          Cut(
            id: const CutId('rt-cut'),
            name: 'Round Trip Cut',
            duration: defaultCutDuration,
            canvasSize: defaultCutCanvasSize,
            layers: [
              Layer(
                id: layerId,
                name: 'Round Trip Layer',
                frames: [
                  Frame(id: frameA, name: 'A', duration: 1),
                  Frame(id: frameB, name: 'B', duration: 1),
                ],
                timeline: {
                  0: const TimelineExposure.drawing(frameA, length: 1),
                  1: const TimelineExposure.drawing(frameB, length: 1),
                },
              ),
            ],
          ),
        ],
      ),
    ],
  );

  BrushFrameKey keyFor(FrameId frameId) => BrushFrameKey(
    projectId: const ProjectId('rt-project'),
    trackId: const TrackId('rt-track'),
    cutId: const CutId('rt-cut'),
    layerId: layerId,
    pictureId: PictureId.first(frameId),
  );

  /// Where a cel HOLDS ink, sampled on a grid over the whole canvas.
  List<(int, int)> inkedOn(
    WidgetTester tester,
    FrameId frameId, {
    int step = 8,
  }) {
    final workspace = tester.widget<EditorWorkspace>(
      find.byType(EditorWorkspace),
    );
    final coordinator = workspace.session.pixelEditing.coordinator;
    expect(coordinator, isNotNull, reason: '⛔fixture: the canvas built one');
    final surface = coordinator!.currentSurfaceOf(keyFor(frameId));
    final size = surface.canvasSize;
    return [
      for (var y = 0; y < size.height; y += step)
        for (var x = 0; x < size.width; x += step)
          if ((surfaceRgbaInPlace(surface, x, y) ?? 0) != 0) (x, y),
    ];
  }

  /// How much ink a cel HOLDS, on that grid.
  int inkOn(WidgetTester tester, FrameId frameId) =>
      inkedOn(tester, frameId).length;

  /// Which pixels of the screen are dark, as it stands.
  Future<bool Function(int x, int y)> darkOnScreen(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(captureKey),
    );
    final image = boundary.toImageSync();
    final width = image.width;
    late final List<int> bytes;
    await tester.runAsync(() async {
      final data = await image.toByteData(format: ImageByteFormat.rawRgba);
      bytes = data!.buffer.asUint8List();
    });
    image.dispose();
    return (int x, int y) {
      final i = (y * width + x) * 4;
      return i >= 0 &&
          i + 2 < bytes.length &&
          bytes[i] < 80 &&
          bytes[i + 1] < 80 &&
          bytes[i + 2] < 80;
    };
  }

  /// How much of the stroke [strokeAt] draws from [start] is ON SCREEN:
  /// points along the middle of its run, each read with the pixels around
  /// it. ⚠️The middle only, so a box drawn around the stroke is never read
  /// as the stroke — and clear of the very middle, where the cross of a box
  /// around it stands: arms of 8 pixels, over the ink. ↩️Read through it
  /// till 2026-12-22, one point of a float's 13 stood on the cross at 42 of
  /// the 80 that is dark; the hand opened on another brush, the box closed a
  /// pixel over, and that point read 240 with the line whole beneath it.
  ///
  /// 🚨★★★**THIS IS THE AXIS, AND [inkOn] IS NOT.** 🧪Measured 2026-09-18:
  /// with the layer letting go of a session silently — the original defect
  /// — every cel assertion in this file stays green, because a session
  /// never writes to the cel. The hole 유저 sees is a VIEW the panel
  /// derives and draws, so 「그림이 사라짐」 is a fact about the screen and
  /// only the screen can report it.
  ///
  /// ↩️The round trip counted every dark pixel inside the drawing canvas
  /// (`inkOnScreen`), where dark means drawing — and whatever the tool in
  /// hand lays on the canvas: a selection's ants, which are black (F-65),
  /// and the Transform tool's pill, which stands under its box at rest
  /// since F-585. Picking the brush took the pill's dark away, and the count
  /// after the new stroke came out UNDER the one before it (3535 against
  /// 3549; 🧪2026-11-14, green with the pill held back until a box opens
  /// and red with it at rest). A stroke is asked for along its own run.
  Future<int> inkAlong(WidgetTester tester, Offset start) async {
    final dark = await darkOnScreen(tester);
    final from = visibleCanvasPoint(tester, offset: start);
    var ink = 0;
    for (final step in const [4, 5, 6, 7, 13, 14, 15, 16]) {
      final point = from + strokeRun * (step / 20);
      final x = point.dx.round();
      final y = point.dy.round();
      if ([
        for (var dy = -1; dy <= 1; dy += 1)
          for (var dx = -1; dx <= 1; dx += 1) dark(x + dx, y + dy),
      ].contains(true)) {
        ink += 1;
      }
    }
    return ink;
  }

  /// ⛔**`pumpAndSettle` CANNOT BE USED ONCE A BOX CAN BE OPEN.** The
  /// marching ants animate for as long as there is a selection, so the tree
  /// never goes quiet and the wait dies on its own timeout — which reads
  /// exactly like a hang in the code under test, and 🧪did: the first run
  /// of the mutant below failed on the timeout instead of on the assertion
  /// that names 유저's symptom. A fixed few frames is enough here, because
  /// nothing in this script waits on a clock — only on state reaching the
  /// next build.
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
    await gesture.moveBy(strokeRun / 2);
    await tester.pump();
    await gesture.moveBy(strokeRun / 2);
    await tester.pump();
    await gesture.up();
    await pumpFrames(tester);
  }

  /// Whether a pen put down [offset] from the canvas's middle
  /// ([visibleCanvasPoint]) reaches the drawing view. The floor is
  /// full-bleed under the controls lying on it, and a control hit there
  /// takes the press: the view is not in its route at all.
  bool landsOnTheCanvas(WidgetTester tester, Offset offset) {
    final canvas = tester.renderObject(mainCanvasView());
    return tester
        .hitTestOnBinding(visibleCanvasPoint(tester, offset: offset))
        .path
        .any((entry) => entry.target == canvas);
  }

  Future<void> seekTo(WidgetTester tester, int index) async {
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session
      ..selectFrameIndex(index);
    // It stands with its picture: it waits for the frame's picture to land.
    await theMoveLands(tester, session);
    await pumpFrames(tester);
  }

  testWidgets('a new stroke on the cel a transform round-tripped through '
      'survives its own commit', (tester) async {
    // Room for the strokes clear of the pills that lie on the canvas: with
    // no ground under the strips it runs beneath them all.
    openTestWindow(tester, const Size(1600, 1000));
    await tester.pumpWidget(
      // ⚠️The boundary is the TEST's, not the app's: nothing in the
      // workspace is a repaint boundary at the root, and the pixels are
      // what this file is about.
      RepaintBoundary(
        key: captureKey,
        child: MaterialApp(home: HomePage(initialProject: twoFrameProject())),
      ),
    );
    await tester.pumpAndSettle();
    // The page where it is seen whole, so that the strokes are on it.
    await tester.tap(
      inMainCanvas(
        find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      ),
    );
    await tester.pumpAndSettle();

    // 유저: 「프레임1,2에 그림을 그려두고」.
    await strokeAt(tester, Offset.zero);
    final drewOnA = inkOn(tester, frameA);
    final showedA = await inkAlong(tester, Offset.zero);
    await seekTo(tester, 1);
    await strokeAt(tester, const Offset(40, 0));
    final drewOnB = inkOn(tester, frameB);

    // ⛔**THE CONTROL COMES FIRST.** An instrument that cannot move
    // satisfies 「the ink is still there」 by being blind, so this rig says
    // out loud that it can see a stroke arrive before it is allowed to say
    // one survived.
    expect(drewOnA, greaterThan(0), reason: '⛔CONTROL: the rig draws at all');
    expect(drewOnB, greaterThan(0), reason: '⛔CONTROL: and on the next cel');
    expect(
      showedA,
      greaterThan(0),
      reason: '⛔CONTROL: and the SCREEN shows what was drawn',
    );

    // 유저: 「프레임1에서 변형으로 확대한 다음 확정하지 않고」.
    await seekTo(tester, 0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await pumpFrames(tester);
    // ⚠️A REAL transform, not an identity box: Enter on an identity affine
    // 「closes the box with the session still pending」, which is a
    // different path from the confirm 유저 describes.
    final drag = await tester.startGesture(
      visibleCanvasPoint(tester),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    await drag.moveBy(const Offset(30, 20));
    await tester.pump();
    await drag.up();
    await pumpFrames(tester);
    expect(
      inkOn(tester, frameA),
      drewOnA,
      reason: 'a session writes NOTHING until it is confirmed (F-116)',
    );

    // 유저: 「프레임2가면」 … 「그 상태에서 엔터버튼으로 확정시키고」.
    await seekTo(tester, 1);
    // Behind the wait window, which goes before the next key (F-551).
    await windowBehind(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.enter),
    );
    await pumpFrames(tester);

    // 유저: 「프레임1가면 프레임1의 그림이 사라짐」 — it must not.
    await seekTo(tester, 0);
    expect(
      inkOn(tester, frameA),
      drewOnA,
      reason: '프레임1은 확정된 적이 없으니 셀은 그대로다',
    );
    final backOnA = await inkAlong(tester, Offset.zero);
    expect(
      backOnA,
      greaterThan(showedA ~/ 2),
      reason:
          '④유저: 「엔터버튼으로 확정시키고 프레임1가면 프레임1의 그림이 '
          '사라짐」 — a cel still drawn through a session the host never '
          'closed shows its HOLE, and the hole here is the whole picture',
    );

    // 유저: 「새로 선을 그어도 긋고나서 커밋하면 사라짐」 — and drawing means
    // the BRUSH: Ctrl+T left the move tool in hand.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await pumpFrames(tester);
    // ↩️It started 70 left of the middle, 0.7px off the brush size pill's
    // edge, and the pill grew over it when its number stood up (I-125,
    // `7adae440a`): a share of the canvas, as the hole's test takes one.
    final canvas = visibleCanvasRect(tester);
    final fresh = Offset(-canvas.width * 0.3, -canvas.height * 0.25);
    expect(
      landsOnTheCanvas(tester, fresh),
      isTrue,
      reason: '⛔CONTROL: the new stroke starts on the canvas, clear of the '
          'controls lying on it',
    );
    expect(
      await inkAlong(tester, fresh),
      0,
      reason: '⛔CONTROL: and nothing is there yet',
    );
    await strokeAt(tester, fresh);

    expect(
      inkOn(tester, frameA),
      greaterThan(drewOnA),
      reason: '⛔CONTROL: the new stroke reached the cel at all',
    );
    const swallowed =
        '⑤유저: 「새로 선을 그어도 긋고나서 커밋하면 사라짐」 — a cel drawn '
        'through a stale hole swallows whatever is drawn on it next, so '
        'the new stroke has to show ON SCREEN and the old ink has to '
        'still be under it';
    expect(await inkAlong(tester, fresh), greaterThan(0), reason: swallowed);
    expect(
      await inkAlong(tester, Offset.zero),
      greaterThanOrEqualTo(backOnA),
      reason: swallowed,
    );
  });

  /// 🚨★★★**A PENDING MOVE SHOWS ITS HOLE, ON THE SCREEN**
  /// (stack-hole-needs-a-compositing-host — the debt the non-destructive
  /// session left on 2026-09-17).
  ///
  /// A move session writes nothing to the cel until it lands, so what the
  /// box took out leaves the picture through what the composite draws: the
  /// active row's painter is built on the session's holed surface
  /// (`_activeSurfacePainter`'s token). The panel fixtures can only ask what
  /// the composite was GIVEN (`the_transform_first_frame_test`) — four
  /// instruments there read 0 → 0 for a dab added, a widget-test panel
  /// never showing its active row's committed pixels. This workspace shows
  /// them, so here it is asked what came OUT. ↩️Without the hole the cel
  /// still holds the ink and the float draws it again: the picture twice,
  /// R28 #10 「원본그림 존재하고 변형된 그림도 존재」.
  ///
  /// 🚨**And the box is left OPEN as the window goes**
  /// (a-box-left-open-lands-after-its-history-is-gone): the canvas lands
  /// it as it unmounts, a frame later, so the window's projects have to be
  /// let go after that frame too — as a closed tab's are. This rig is the
  /// one that leaves a real move pending, so the window goes here.
  testWidgets('🚨a pending move shows its hole: what the box took out is '
      'gone from where it was, the float is where the hand put it, and the '
      'ink outside the box stays — and as the window goes, it lands before '
      'its history is let go', (tester) async {
    // Room for the strokes clear of the pills that lie on the canvas: with
    // no ground under the strips it runs beneath them all.
    openTestWindow(tester, const Size(1600, 1000));
    await tester.pumpWidget(
      RepaintBoundary(
        key: captureKey,
        child: MaterialApp(home: HomePage(initialProject: twoFrameProject())),
      ),
    );
    await tester.pumpAndSettle();
    // The page where it is seen whole, so that the strokes are on it.
    await tester.tap(
      inMainCanvas(
        find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      ),
    );
    await tester.pumpAndSettle();
    final canvas = visibleCanvasRect(tester);
    // ⚠️Where nothing the box brings lies over them: the strip under an open
    // box, its menu, and the canvas's own scroll lanes.
    final taken = Offset(-canvas.width * 0.3, -canvas.height * 0.25);
    final kept = Offset(canvas.width * 0.07, -canvas.height * 0.27);
    final moveBy = Offset(0, canvas.height * 0.25);

    await strokeAt(tester, taken);
    final takenInk = inkedOn(tester, frameA);
    await strokeAt(tester, kept);
    final drew = inkOn(tester, frameA);
    expect(takenInk, isNotEmpty, reason: '⛔CONTROL: the rig draws at all');
    expect(
      drew,
      greaterThan(takenInk.length),
      reason: '⛔CONTROL: and both strokes reached the cel',
    );
    final shownTaken = await inkAlong(tester, taken);
    final shownKept = await inkAlong(tester, kept);
    expect(
      shownTaken,
      greaterThan(0),
      reason: '⛔CONTROL: the SCREEN shows the stroke the box will take',
    );
    expect(
      shownKept,
      greaterThan(0),
      reason: '⛔CONTROL: and the one it will leave',
    );
    expect(
      await inkAlong(tester, taken + moveBy),
      0,
      reason: '⛔CONTROL: and nothing yet where the float goes',
    );

    // A box around the first stroke alone, on the cel's own pixels — then
    // moved the way a hand moves it.
    final xs = [for (final (x, _) in takenInk) x.toDouble()];
    final ys = [for (final (_, y) in takenInk) y.toDouble()];
    final commands = tester
        .widget<BrushCanvasPanel>(mainCanvasPanelShell())
        .selectionCommands!;
    commands.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(
          left: xs.reduce(math.min) - 24,
          top: ys.reduce(math.min) - 24,
          right: xs.reduce(math.max) + 24,
          bottom: ys.reduce(math.max) + 24,
        ),
      ),
    );
    await pumpFrames(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await pumpFrames(tester);
    // ⚠️Off the cross: a press on the box's centre takes the anchor
    // (`boxPressAt` — the cross first), and the box stays where it was.
    final drag = await tester.startGesture(
      visibleCanvasPoint(tester, offset: taken + strokeRun / 4),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    await drag.moveBy(moveBy);
    await tester.pump();
    await drag.up();
    await pumpFrames(tester);
    expect(
      commands.movePending,
      isTrue,
      reason: '🚨the session has to be OPEN or this proves nothing',
    );
    expect(
      inkOn(tester, frameA),
      drew,
      reason: 'and it wrote nothing to the cel (F-116)',
    );

    expect(
      await inkAlong(tester, taken),
      0,
      reason: 'what the box took out is gone from where it was',
    );
    expect(
      await inkAlong(tester, taken + moveBy),
      shownTaken,
      reason: 'the float is where the hand put it',
    );
    expect(
      await inkAlong(tester, kept),
      shownKept,
      reason: 'the ink outside the box is as it was',
    );

    final history = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session
        .historyManager;
    final entries = history.undoCount;
    // Heard as it lands, not read after: a history let go empties its
    // stacks (F-505, 2026-10-30), so what it holds once the window has
    // gone says nothing of what was written to it.
    final heard = <int>[];
    history.addListener(() => heard.add(history.undoCount));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(
      tester.takeException(),
      isNull,
      reason: 'the landing wrote to a history that was still there',
    );
    expect(
      heard,
      contains(entries + 1),
      reason: 'and the box LANDED — an unmount is not a revert',
    );
  });
}
