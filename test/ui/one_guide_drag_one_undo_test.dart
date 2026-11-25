import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/viewport_point.dart';
import 'package:anicel/src/ui/canvas/guide_overlay.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/readout_text.dart';
import 'package:anicel/src/ui/widgets/color_swatch_button.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';

import '../helpers/named_finders.dart';
import '../helpers/panel_finders.dart';
import '../helpers/rail_group_button.dart';

/// 🚨★★★ONE GUIDE DRAG IS ONE UNDO (guide-slider-one-undo).
///
/// 유저 (guide-sym): 「대칭자나 퍼스자 등 해당 자에 대한 위치이동 등 **편집도
/// 전부 언두 기록**」. 🧪Measured before touching anything, because reading
/// said the opposite: every guide write already goes through
/// `SetCutGuidesCommand` and undo already restores it. What it did NOT do is
/// stop at one — ONE drag of the settings panel's line-count slider pushed
/// **eleven** entries, so undo took the drag apart a sample at a time.
///
/// ★The law is the one the guide EDIT LAYER already kept and the opacity
/// bars keep: a drag PREVIEWS and a release COMMITS. The edit layer's preview
/// lived in the canvas area's own State, so the panel — another subtree — had
/// nowhere to preview to and committed instead. The preview is the cut
/// verbs' now, and there is one of it.
void main() {
  const id = GuideId('g');

  CutGuides oneSymmetry({int lineCount = 2, CanvasPoint? origin}) => CutGuides(
    guides: [
      DrawingGuide(
        id: id,
        name: '대칭 1',
        shape: SymmetryShape(
          axis: GuideAxis(
            origin: origin ?? CanvasPoint(x: 10, y: 10),
            angleDegrees: 0,
          ),
          lineCount: lineCount,
        ),
      ),
    ],
    activeSymmetryId: id,
  );

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  /// The whole app with the guide tool in hand; its session.
  Future<EditorSessionManager> guideToolApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    final workspace = tester.widget<EditorWorkspace>(
      find.byType(EditorWorkspace),
    );
    final s = workspace.session;
    // The default project has no cel at the playhead, and the canvas the
    // guide layers ride on is the one that draws a cel — and it mounts them
    // only while the cut HAS a guide.
    s.createDrawingAtCurrentFrame();
    s.cutVerbs.setActiveCutGuides(oneSymmetry());
    s.cutVerbs.selectedGuideId = id;
    await tester.pumpAndSettle();
    final tool = workspace.brushTool!;
    tool.value = tool.value.copyWith(tool: CanvasTool.guide);
    await tester.pumpAndSettle();
    expect(
      find.byType(GuideEditLayer),
      findsOneWidget,
      reason: '⛔전제: 가이드 툴을 들었다',
    );
    return s;
  }

  testWidgets('one drag of the settings panel\'s bar is ONE undo — and the '
      'canvas follows every sample of it', (tester) async {
    final s = await guideToolApp(tester);
    final verbs = s.cutVerbs;
    // The tool settings group ships closed on the left rail (slot 2).
    await pressToolSettingsButton(tester);
    await tester.pumpAndSettle();
    // The slider is far down the settings.
    await scrollRailToItsEnd(tester, right: false);
    await tester.pumpAndSettle();
    final slider = find.byKey(const ValueKey<String>('guide-line-count'));
    expect(slider, findsOneWidget, reason: '⛔전제: 그 가이드의 설정이 떴다');
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    final entries = s.historyManager.undoCount;

    final box = tester.getRect(slider);
    final gesture = await tester.startGesture(
      Offset(box.left + 8, box.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 1; i <= 10; i += 1) {
      await gesture.moveTo(
        Offset(box.left + 8 + i * (box.width - 16) / 10, box.center.dy),
      );
      await tester.pump();
      expect(
        verbs.activeCutGuidesForDisplay,
        isNot(verbs.activeCutGuides),
        reason: 'sample $i shows without being written',
      );
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      verbs.activeCutGuidesForDisplay,
      verbs.activeCutGuides,
      reason: 'the release lands the preview and lets it go',
    );
    expect(
      s.historyManager.undoCount,
      entries + 1,
      reason: '⛔ONE for the drag — eleven is what this file was written '
          'against',
    );

    s.undo();
    expect(
      verbs.activeCutGuides,
      oneSymmetry(),
      reason: '「편집도 전부 언두 기록」 — one undo puts the guide back',
    );
  });

  testWidgets('🚨the library\'s opacity bar is one undo too, and its swatch '
      'offers the brush\'s colour (F-544)', (tester) async {
    final s = await guideToolApp(tester);
    final verbs = s.cutVerbs;
    final slider = find.named('guide-opacity-g');
    expect(slider, findsOneWidget, reason: '⛔전제: 도구 라이브러리가 떴다');
    final entries = s.historyManager.undoCount;

    final box = tester.getRect(slider);
    final gesture = await tester.startGesture(
      box.center,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 1; i <= 4; i += 1) {
      await gesture.moveTo(
        box.center - Offset(i * (box.width / 16), 0),
      );
      await tester.pump();
    }
    expect(
      verbs.activeCutGuidesForDisplay,
      isNot(verbs.activeCutGuides),
      reason: 'the bar in flight shows without being written',
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(s.historyManager.undoCount, entries + 1);
    expect(verbs.activeCutGuides.guideFor(id)!.opacity, lessThan(1));

    final swatch = tester.widget<ColorSwatchButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is ColorSwatchButton && widget.keyValue == 'guide-color-g',
      ),
    );
    final workspace = tester.widget<EditorWorkspace>(
      find.byType(EditorWorkspace),
    );
    expect(swatch.currentColorOf!(), workspace.brushTool!.value.color);
  });

  testWidgets('🚨a number box\'s scrub is one undo, and its number follows '
      'the drag in flight (F-544)', (tester) async {
    final s = await guideToolApp(tester);
    final verbs = s.cutVerbs;
    await pressToolSettingsButton(tester);
    await tester.pumpAndSettle();
    DragValueLabel box() => tester.widget<DragValueLabel>(
      find.byWidgetPredicate(
        (widget) =>
            widget is DragValueLabel && widget.keyValue == 'guide-origin-x',
      ),
    );
    final entries = s.historyManager.undoCount;

    box().onDragDelta(5);
    box().onDragDelta(5);
    await tester.pump();
    expect(box().text, columnValueText(20), reason: 'it was at 10');
    expect(verbs.activeCutGuidesForDisplay, isNot(verbs.activeCutGuides));

    box().onOperationEnd!();
    await tester.pumpAndSettle();
    expect(s.historyManager.undoCount, entries + 1);
    expect(verbs.activeCutGuidesForDisplay, verbs.activeCutGuides);

    s.undo();
    expect(verbs.activeCutGuides, oneSymmetry());
  });

  testWidgets('a HANDLE drag on the canvas is one undo too — the same preview, '
      'and the overlay draws every sample of it', (tester) async {
    final s = await guideToolApp(tester);
    final verbs = s.cutVerbs;
    final editLayer = find.byType(GuideEditLayer);

    // The axis origin — a handle — under a point the pen can reach.
    final press = visibleCanvasPoint(tester);
    final local = press - tester.getTopLeft(editLayer);
    final origin = tester
        .widget<GuideEditLayer>(editLayer)
        .viewport
        .viewportToCanvas(ViewportPoint(x: local.dx, y: local.dy));
    verbs.setActiveCutGuides(oneSymmetry(origin: origin));
    await tester.pumpAndSettle();
    final entries = s.historyManager.undoCount;

    GuideOverlayPainter overlay() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<GuideOverlayPainter>()
        .single;

    final gesture = await tester.startGesture(
      press,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 1; i <= 8; i += 1) {
      await gesture.moveTo(press + Offset(6.0 * i, 0));
      await tester.pump();
      expect(
        verbs.activeCutGuidesForDisplay,
        isNot(verbs.activeCutGuides),
        reason: 'sample $i shows without being written',
      );
      expect(
        overlay().guides,
        verbs.activeCutGuidesForDisplay,
        reason: 'the overlay draws the drag in flight',
      );
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(s.historyManager.undoCount, entries + 1, reason: '⛔ONE');
    expect(verbs.activeCutGuidesForDisplay, verbs.activeCutGuides);
  });

  // 🗣️유저 2026-11-24 (H79): 「평소엔 작다가(인식박스크기는 동일)
  // 호버되있거나 조작중에 인식박스크기만큼 커지도록 … 싹다적용」 · H79-Q1
  // 「동그란 점도 같이」.
  testWidgets('🎯a guide handle a mouse is over is drawn as big as it is '
      'taken, and off it, small again', (tester) async {
    final s = await guideToolApp(tester);
    final editLayer = find.byType(GuideEditLayer);
    final press = visibleCanvasPoint(tester);
    final local = press - tester.getTopLeft(editLayer);
    final origin = tester
        .widget<GuideEditLayer>(editLayer)
        .viewport
        .viewportToCanvas(ViewportPoint(x: local.dx, y: local.dy));
    s.cutVerbs.setActiveCutGuides(oneSymmetry(origin: origin));
    await tester.pumpAndSettle();
    final overlay = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is GuideOverlayPainter,
    );
    final grown = _drawsCircle(local, 7.25);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: press + const Offset(60, 60));
    addTearDown(mouse.removePointer);
    await tester.pump();
    expect(overlay, isNot(grown), reason: 'at rest');
    await mouse.moveTo(press + const Offset(6, 4));
    await tester.pump();
    expect(overlay, grown);
    await mouse.moveTo(press + const Offset(60, 60));
    await tester.pump();
    expect(overlay, isNot(grown));
  });

  test('⛔a drag that ends where it began still lets go of the preview', () {
    final s = session();
    final verbs = s.cutVerbs;
    verbs
      ..setActiveCutGuides(oneSymmetry())
      ..previewActiveCutGuides(oneSymmetry(lineCount: 8));
    expect(verbs.activeCutGuidesForDisplay, isNot(verbs.activeCutGuides));
    final entries = s.historyManager.undoCount;

    // The same value the cut already holds: nothing is written, and the
    // preview must still go — or the canvas stays pinned to a picture
    // nothing will ever replace.
    verbs.setActiveCutGuides(oneSymmetry());
    expect(verbs.activeCutGuidesForDisplay, verbs.activeCutGuides);
    expect(s.historyManager.undoCount, entries, reason: 'nothing written');
  });

  test('⛔what the BRUSH snaps to is the written guides, never the preview',
      () {
    final s = session();
    final verbs = s.cutVerbs;
    verbs
      ..setActiveCutGuides(oneSymmetry())
      ..previewActiveCutGuides(
        oneSymmetry(origin: CanvasPoint(x: 500, y: 10)),
      );
    expect(
      verbs.activeCutGuides,
      oneSymmetry(),
      reason: 'two questions, two getters — a drag in flight is not saved '
          'and not snapped to',
    );
  });
}

/// What paints a circle of [radius] at [at] among the rest —
/// `paints..circle` reads only the next circle drawn, and the mark the hand
/// is on is not the first.
PaintPattern _drawsCircle(Offset at, double radius) => paints
  ..something(
    (method, arguments) =>
        method == #drawCircle &&
        ((arguments[0] as Offset) - at).distance < 0.01 &&
        ((arguments[1] as double) - radius).abs() < 1e-6,
  );
