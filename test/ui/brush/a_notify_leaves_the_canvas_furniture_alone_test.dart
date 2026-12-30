import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_cursor_geometry.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/canvas/canvas_capsule.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_gesture_layer.dart';
import 'package:anicel/src/ui/canvas/flip_hud_overlay.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/sliced_value_listenable_builder.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';

import '../../helpers/frame_census.dart';

/// I-57 (10-13): a notify that changed nothing in a canvas panel painted
/// its whole shell again — the pill with its swatches and readouts, the
/// panbars — on the floor and on a docked panel alike. The shell measured
/// the room in three LayoutBuilders that ran again whenever the panel was
/// built, and a docked panel's host laid its layer out with every rebuild.
/// Every cut a run crosses is such a notify, for the shell.
///
/// ↩️The notify was a bare `notifyChanged`. Since the canvas hears the
/// session only for what it shows (session-news-rebuilds-unsliced ㉡,
/// `the_canvas_hears_what_it_shows_test.dart`), that one builds no panel at
/// all — so it is asked with a notify the canvas DOES hear and its shell
/// does not show: a layer's eye.
void main() {
  EditorSessionManager sessionOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
  }

  /// The pills and panbars of every canvas panel on screen — after
  /// checking there is one on the floor and one docked.
  List<RenderObject> furniture(WidgetTester tester) {
    const pill = ValueKey<String>('canvas-view-pill');
    for (final panel in ['canvas', 'timesheet']) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey<String>('panel-content-$panel')),
          matching: find.byKey(pill),
        ),
        findsOneWidget,
        reason: 'premise: the $panel panel shows its pill',
      );
    }
    return [
      for (final key in [
        'canvas-view-pill',
        'canvas-panbar-vertical',
        'canvas-panbar-horizontal',
      ])
        ...tester.renderObjectList(find.byKey(ValueKey<String>(key))),
    ];
  }

  void expectNonePainted(
    List<RenderObject> pieces,
    ({List<Type> rebuilt, List<RenderObject> painted}) frame,
  ) {
    expect(
      frame.rebuilt,
      contains(BrushCanvasPanel),
      reason: 'premise: the panels were built again',
    );
    for (final piece in pieces) {
      expect(
        frame.painted.any((object) => identical(object, piece)) ||
            paintedInside(frame.painted, piece),
        isFalse,
        reason: '$piece was painted again',
      );
    }
  }

  testWidgets('a notify that changes nothing the shell shows paints none of '
      'the canvas furniture, on the floor or docked', (tester) async {
    await pumpApp(tester);
    final session = sessionOf(tester);
    final pieces = furniture(tester);

    final frame = await frameCensus(
      tester,
      () => session.layerSwitches.toggleLayerVisibility(
        session.activeLayerId!,
      ),
    );

    expectNonePainted(pieces, frame);
  });

  /// A canvas panel on a floor of 900×420 under [cover] — mounted afresh
  /// for every new [mount].
  Widget floor(
    EdgeInsets cover, {
    required String mount,
    EdgeInsets strips = EdgeInsets.zero,
    EdgeInsets overlay = EdgeInsets.zero,
    CanvasFloorBand? leftRailBand,
    CanvasEdgePills edgePills = CanvasEdgePills.none,
    double words = 1,
  }) => MaterialApp(
    builder: (context, home) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(words),
      ),
      child: home!,
    ),
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 900,
          height: 420,
          child: CanvasFloorInsets(
            key: ValueKey<String>(mount),
            insets: cover,
            strips: strips,
            overlay: overlay,
            leftRailBand: leftRailBand,
            edgePills: edgePills,
            child: BrushCanvasPanel(
              coordinator: null,
              availableFrameKeys: const [],
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              canvasSize: const CanvasSize(width: 300, height: 300),
              contentOverride: (context, viewport) => const SizedBox.expand(),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('and a cover that moves over a floor of the same size moves '
      'the panbars where a floor laid under it puts them', (tester) async {
    const near = EdgeInsets.only(top: 30, bottom: 40);
    const far = EdgeInsets.only(top: 90, bottom: 110);
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<Rect> panbars() => [
      for (final key in ['canvas-panbar-vertical', 'canvas-panbar-horizontal'])
        tester.getRect(find.byKey(ValueKey<String>(key))),
    ];
    await tester.pumpWidget(floor(far, mount: 'laid under it'));
    await tester.pumpAndSettle();
    final laidUnder = panbars();
    await tester.pumpWidget(floor(near, mount: 'moved'));
    await tester.pumpAndSettle();
    final before = panbars();
    for (var bar = 0; bar < 2; bar += 1) {
      expect(before[bar], isNot(laidUnder[bar]), reason: 'premise');
    }

    await tester.pumpWidget(floor(far, mount: 'moved'));
    await tester.pumpAndSettle();

    expect(panbars(), laidUnder);
  });

  // The pill is seated by the panel's own box, which is laid out again only
  // where something it is seated by moved.
  const side = EdgeInsets.only(left: 500);
  for (final (what, before, after) in [
    (
      'the strips\' pills',
      (String mount) => floor(EdgeInsets.zero, mount: mount),
      (String mount) => floor(
        EdgeInsets.zero,
        mount: mount,
        strips: const EdgeInsets.fromLTRB(54, 78, 34, 0),
      ),
    ),
    (
      'a cover on the top edge',
      (String mount) => floor(EdgeInsets.zero, mount: mount),
      (String mount) => floor(const EdgeInsets.only(top: 60), mount: mount),
    ),
    (
      'a row over the top edge',
      (String mount) => floor(EdgeInsets.zero, mount: mount),
      (String mount) => floor(
        EdgeInsets.zero,
        mount: mount,
        overlay: const EdgeInsets.only(top: 40),
      ),
    ),
    (
      'a side panel that grows up to it',
      (String mount) => floor(
        side,
        mount: mount,
        leftRailBand: (top: 200, bottom: 420),
      ),
      (String mount) => floor(
        side,
        mount: mount,
        leftRailBand: (top: 0, bottom: 420),
      ),
    ),
    (
      'larger words on it',
      (String mount) => floor(EdgeInsets.zero, mount: mount),
      (String mount) => floor(EdgeInsets.zero, mount: mount, words: 2),
    ),
    (
      'a bar set on its edge',
      (String mount) => floor(EdgeInsets.zero, mount: mount),
      (String mount) => floor(
        EdgeInsets.zero,
        mount: mount,
        edgePills: const CanvasEdgePills([
          CanvasEdgePill(
            name: 'bar',
            edge: CanvasEdge.top,
            rect: Rect.fromLTWH(300, 6, 300, 40),
            floor: Size(900, 420),
            child: null,
          ),
        ]),
      ),
    ),
  ]) {
    testWidgets('$what moves the view pill in the frame it comes in', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Rect pill() => tester.getRect(
        find.byKey(const ValueKey<String>('canvas-view-pill')),
      );
      await tester.pumpWidget(after('laid with it'));
      await tester.pumpAndSettle();
      final laidWithIt = pill();
      await tester.pumpWidget(before('moved'));
      await tester.pumpAndSettle();
      expect(pill(), isNot(laidWithIt), reason: '⛔premise');

      await tester.pumpWidget(after('moved'));

      expect(pill(), laidWithIt);
    });
  }

  testWidgets('strips that leave little room fold the view pill into it', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Rect rectOf(String key) =>
        tester.getRect(find.byKey(ValueKey<String>(key)));
    await tester.pumpWidget(floor(EdgeInsets.zero, mount: 'wide'));
    await tester.pumpAndSettle();
    expect(
      rectOf('canvas-view-pill').width,
      greaterThan(260),
      reason: '⛔premise: it takes more where there is more',
    );

    await tester.pumpWidget(
      floor(
        EdgeInsets.zero,
        mount: 'narrow',
        strips: const EdgeInsets.symmetric(horizontal: 320),
      ),
    );
    await tester.pumpAndSettle();

    final (pill, panel) = (
      rectOf('canvas-view-pill'),
      rectOf('canvas-editor-panel-shell'),
    );
    expect(pill.left, greaterThanOrEqualTo(panel.left + 320));
    expect(pill.right, lessThanOrEqualTo(panel.right - 320));
  });

  /// 🔬F-657 (12-11): a step inside a cut builds the panel again for the
  /// picture it shows, and built the furniture with it — its seats, the
  /// three capsules and the sheets under them, 32 of the 117 widgets a step
  /// built — for bars that had not moved.
  ///
  /// ↩️(12-12) A step that moves nothing the host stands on builds no panel
  /// at all now (`a_step_hands_the_canvas_back_as_it_was_test.dart`), so
  /// the step asked here is onto another cel: one that builds the panel.
  testWidgets('a step inside a cut builds the deck under the view again '
      'and none of the furniture', (tester) async {
    await pumpApp(tester);
    final session = sessionOf(tester);
    final row = session.activeLayer!;
    session.repository.replaceLayer(
      layer: row.copyWith(
        frames: [
          for (final cel in ['c1', 'c2']) Frame(id: FrameId(cel), duration: 1),
        ],
        timeline: {
          for (final (at, cel) in [(1, 'c1'), (2, 'c2')])
            at: TimelineExposure.drawing(FrameId(cel), length: 1),
        },
      ),
    );
    session.frameScrub.scrubGlobalFrame(1);
    await tester.pumpAndSettle();
    final cut = session.activeCutOrNull;

    final frame = await frameCensus(
      tester,
      () => session.frameScrub.scrubGlobalFrame(2),
    );

    expect(session.currentFrameIndex, 2, reason: 'premise: it stepped');
    expect(session.activeCutOrNull, same(cut), reason: 'premise: in a cut');
    expect(
      frame.rebuilt,
      containsAll([BrushCanvasPanel, CanvasViewportGestureLayer]),
      reason: 'premise: the step built the panel and the deck again',
    );
    expect(frame.rebuilt, isNot(contains(CanvasCapsule)));
    expect(frame.rebuilt, isNot(contains(LiveSheet)));
    // …nor what lies on the view and shows no frame: the flip's HUD, the
    // brush's cursor.
    expect(frame.rebuilt, isNot(contains(FlipHudOverlay)));
    expect(
      frame.rebuilt,
      isNot(contains(SlicedListenableBuilder<BrushCursorShape?>)),
    );
  });

  testWidgets('nor does crossing to another cut', (tester) async {
    await pumpApp(tester);
    final session = sessionOf(tester);
    session.cutVerbs.createCut();
    await tester.pumpAndSettle();
    final cuts = session.repository.requireProject().tracks.first.cuts;
    session.selectCut(cuts.first.id);
    await tester.pumpAndSettle();
    final pieces = furniture(tester);

    final frame = await frameCensus(
      tester,
      () => session.selectCut(cuts.last.id),
    );

    expectNonePainted(pieces, frame);
  });
}
