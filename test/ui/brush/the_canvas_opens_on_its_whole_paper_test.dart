// 🗣️the-canvas-opens-its-page-in-the-corner-under-the-pills-Q1 (유저
// 2026-12-29): 「종이 전체가 보이게 맞춘다」 — a project opens on its whole
// paper, as though Fit had been pressed: clear of the panels and the pills,
// from the first frame on. ↩️It opened at 1:1 with the paper's corner in the
// canvas's, under both.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/main_canvas_brush_host.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_gesture_layer.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/app_shortcuts.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

void main() {
  const fitKey = LogicalKeyboardKey.f9;
  const desktop = Size(1600, 1000);

  /// The window laid out once: its first frame.
  Future<void> launch(
    WidgetTester tester, {
    Size window = desktop,
    double ratio = 1,
  }) async {
    tester.view.devicePixelRatio = ratio;
    tester.view.physicalSize = window * ratio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
  }

  Future<void> resizeTo(WidgetTester tester, Size window) async {
    tester.view.physicalSize = window * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
  }

  BrushCanvasPanel panelOf(
    WidgetTester tester, [
    Type host = MainCanvasBrushHost,
  ]) => tester.widget<BrushCanvasPanel>(
    find.descendant(
      of: find.byType(host),
      matching: find.byType(BrushCanvasPanel),
    ),
  );

  /// What the panel PAINTS — a fit nobody has framed yet is stored nowhere.
  CanvasViewport painted(
    WidgetTester tester, [
    Type host = MainCanvasBrushHost,
  ]) => tester
      .widget<CanvasViewportGestureLayer>(
        find.descendant(
          of: find.byType(host),
          matching: find.byType(CanvasViewportGestureLayer),
        ),
      )
      .viewport;

  CanvasViewport? stored(WidgetTester tester) =>
      panelOf(tester).viewportController!.value;

  /// The paper as it lies on the canvas.
  Rect paper(WidgetTester tester) {
    final view = painted(tester);
    final size = panelOf(tester).canvasSize;
    return Rect.fromLTWH(
      view.panX,
      view.panY,
      size.width * view.zoom,
      size.height * view.zoom,
    );
  }

  Future<CanvasViewport> fitted(WidgetTester tester) async {
    appShortcuts(tester).setActivators(EditorActionIds.canvasFit, const [
      SingleActivator(fitKey),
    ]);
    await tester.pump();
    await tester.sendKeyEvent(fitKey);
    await tester.pumpAndSettle();
    expect(stored(tester), isNotNull, reason: 'LIVENESS — Fit was pressed');
    return painted(tester);
  }

  void expectSameView(CanvasViewport view, CanvasViewport as) {
    expect(view.zoom, closeTo(as.zoom, 1e-9));
    expect(view.panX, closeTo(as.panX, 1e-6));
    expect(view.panY, closeTo(as.panY, 1e-6));
  }

  /// Presses the paper's middle and lets go: a hand on the canvas that moves
  /// no view.
  Future<void> pressThePaper(WidgetTester tester) async {
    await tester.tapAt(
      tester.getTopLeft(find.byType(MainCanvasBrushHost)) +
          paper(tester).center,
    );
    await tester.pumpAndSettle();
  }

  for (final (where, window, ratio) in [
    ('a desktop', desktop, 1.0),
    ('a wide desktop', const Size(3840, 2160), 1.0),
    ('a tablet', const Size(1579, 986), 1.875),
    ('a phone upright', const Size(588, 1319), 1.8375),
    ('a phone sideways', const Size(1319, 588), 1.8375),
  ]) {
    testWidgets('$where opens as though Fit had been pressed, from the first '
        'frame on', (tester) async {
      await launch(tester, window: window, ratio: ratio);

      final first = painted(tester);
      await tester.pump();
      expectSameView(painted(tester), first);
      await tester.pumpAndSettle();
      expectSameView(painted(tester), first);

      expectSameView(await fitted(tester), first);
    });
  }

  testWidgets('a window that grows before the canvas is pressed fits the '
      'paper again — as a launch into a maximized window does', (
    tester,
  ) async {
    await launch(tester);
    final small = painted(tester);

    await resizeTo(tester, const Size(2200, 1300));

    expect(painted(tester).zoom, greaterThan(small.zoom));
    final grown = painted(tester);
    expectSameView(await fitted(tester), grown);
  });

  testWidgets('a phone\'s panels put away bring the paper into the room they '
      'leave', (tester) async {
    await launch(tester, window: const Size(588, 1319), ratio: 1.8375);
    await tester.pumpAndSettle();
    final between = paper(tester).width;

    await tester.tap(railGroupButton('rail-L1'));
    await tester.pump();
    final first = painted(tester);
    await tester.pumpAndSettle();

    expect(paper(tester).width, greaterThan(between * 3));
    expect(painted(tester), first, reason: 'from the first frame of it on');
    final alone = painted(tester);
    expectSameView(await fitted(tester), alone);
  });

  for (final width in [920.0, 1160.0]) {
    testWidgets('a panel that sends the view pill under the brush\'s bar, or '
        'lets it back up, frames the paper clear of it in the same frame, in '
        'a window $width across', (tester) async {
      await launch(tester, window: Size(width, 1300), ratio: 1.8375);
      await tester.pumpAndSettle();
      double pill() => tester
          .getRect(
            find.descendant(
              of: find.byType(MainCanvasBrushHost),
              matching: find.byKey(const ValueKey<String>('canvas-view-pill')),
            ),
          )
          .top;

      final stood = <double>{pill()};
      for (var toggle = 0; toggle < 2; toggle += 1) {
        await tester.tap(railGroupButton('rail-L1'));
        await tester.pump();
        final first = (painted(tester), pill());
        await tester.pumpAndSettle();
        expect(first, (painted(tester), pill()));
        stood.add(pill());
      }
      expect(stood, hasLength(2), reason: '⛔premise: the pill moved');
    });
  }

  testWidgets('the canvas pressed, the picture stays where it is drawn on — '
      'a panel opened over it, and the window changed', (tester) async {
    await launch(tester);
    await tester.pumpAndSettle();
    final opened = painted(tester);
    expect(stored(tester), isNull);

    await pressThePaper(tester);
    expect(stored(tester), isNotNull);
    expect(
      painted(tester),
      opened,
      reason: 'the very view it was: nothing is drawn again for the press',
    );

    await tester.tap(railGroupButton('rail-L1'));
    await tester.pumpAndSettle();
    expect(painted(tester), opened);
    await pressThePaper(tester);
    expect(painted(tester), opened, reason: 'the first press alone keeps');

    await resizeTo(tester, const Size(2200, 1300));
    expect(painted(tester).zoom, closeTo(opened.zoom, 1e-9));
  });

  testWidgets('⛔premise of the one above: the same panel moves a paper '
      'nobody has pressed', (tester) async {
    await launch(tester);
    await tester.pumpAndSettle();
    final opened = painted(tester);

    await tester.tap(railGroupButton('rail-L1'));
    await tester.pumpAndSettle();

    expect(painted(tester), isNot(opened));
    expect(stored(tester), isNull);
  });

  testWidgets('another project opens on its whole paper too, and the one left '
      'comes back where it stood', (tester) async {
    Future<void> press(String key) async {
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await tester.pumpAndSettle();
    }

    await launch(tester);
    await tester.pumpAndSettle();
    final opened = painted(tester);
    await pressThePaper(tester);
    final view = panelOf(tester).viewportController!;
    view.value = view.value!.translated(dx: 70, dy: 11);
    await tester.pump();
    final left = painted(tester);

    await press('top-strip-project-button');
    await press('menu-file-new');
    expect(stored(tester), isNull);
    expectSameView(painted(tester), opened);

    await press('project-tab-0');
    expect(painted(tester), left);
  });

  test('the paper is the first the canvas stands on — the camera\'s frame '
      'while there is none — and a cut stood on after it changes nothing', () {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(id: const TrackId('t'), name: 'T', cuts: const []),
        ],
      ),
    );
    addTearDown(session.dispose);
    expect(session.activeCutOrNull, isNull, reason: '⛔premise');
    expect(session.paperOpenedOn, session.camera.cameraFrameSize);

    const first = CanvasSize(width: 500, height: 400);
    const second = CanvasSize(width: 1600, height: 300);
    for (final paper in [first, second]) {
      session.cutVerbs.createCut(canvasSize: paper);
      expect(session.activeCutOrNull!.canvasSize, paper, reason: '⛔premise');
      expect(session.paperOpenedOn, first);
    }
  });

  testWidgets('a sheet laid on the floor that nobody has framed is fitted '
      'into the window as it is now', (tester) async {
    await launch(tester);
    await tester.pumpAndSettle();
    tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .panelsMenu!
        .selectFloorTab(EditorWorkspace.conteTabId);
    await tester.pumpAndSettle();
    final small = painted(tester, ConteTabHost);

    await resizeTo(tester, const Size(2200, 1300));

    expect(
      panelOf(tester, ConteTabHost).viewportController!.value,
      isNull,
      reason: 'a window that changed frames nothing',
    );
    expect(painted(tester, ConteTabHost).zoom, greaterThan(small.zoom));
    await resizeTo(tester, desktop);
    expect(painted(tester, ConteTabHost), small);

    // The sheet asked for its pictures: they land before the test ends.
    await untilThePanelPicturesLand(
      tester,
      tester.widget<ConteTabHost>(find.byType(ConteTabHost)).thumbnails!,
    );
  });
}
