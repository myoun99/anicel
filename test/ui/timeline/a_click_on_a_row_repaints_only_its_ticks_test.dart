import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart' show StoryboardPanel;
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/timeline_command_bar.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_sheet.dart';
import 'package:anicel/src/ui/timeline/timeline_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_ruler_cut_end_boundary.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:anicel/src/ui/widgets/tick_layer.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/repaint_strays.dart';
import '../../helpers/the_bottom_panel_up.dart';

/// 🚨A CLICK THAT MOVES THE STAND REPAINTS TICKS, AND NOTHING ELSE OF THE
/// REGION IT IS IN (a-row-pick-breaks-the-timeline-dock-image, 11-06).
///
/// 🔬S5_BA 컷352, profile: a click on a rail row drew the bottom dock live
/// on 43–47 of 59 frames, 7.3–8.5ms of raster against a cell click's 1.5.
/// The stand rebuilt the plates of the two rows it moved between and the
/// grid sheet's grounds — each in a layout scope far above it, the rail's
/// and the grid's — so the rail was laid out again and the timeline panel
/// around it repainted, and the rows' viewport with it. Both stand on ticks
/// now, as a cells row does.
///
/// Every rail a click stands on a row in, clicked on its rows' names with
/// the mouse: the timeline's rail, the x-sheet's header strip (the rail on
/// its side) and the storyboard's rail.
///
/// 🚨AND A PICK TAKES NO IMAGE OF ITS REGION — a row clicked on its rail or
/// a frame on its cells (a-row-pick-breaks-the-timeline-dock-image, 12-18):
/// what a pick moves is drawn live (`TickLayer.alwaysLive`) or is a still
/// region of its own (the rows the stand lights, `TimelineRowsGridSheet`).
/// 🔬A tick folded into the dock's image while it stood still made the
/// next pick a change of the dock — taken again whole in the press's
/// frame, and again once the tick stood still; on the Surface 18–31 ms a
/// take.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  const frames = 48;

  /// Eight drawing rows and six S rows on one track.
  Project project() => Project(
    id: const ProjectId('row-click'),
    name: 'Row click',
    createdAt: DateTime.utc(2026, 11, 6),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('cut-0'),
            name: 'cut-0',
            duration: frames,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              for (var i = 0; i < 8; i += 1)
                Layer(
                  id: LayerId('l$i'),
                  name: 'L$i',
                  frames: const [],
                  timeline: const {},
                ),
            ],
          ),
        ],
        seLayers: [
          for (var i = 0; i < 6; i += 1)
            Layer(
              id: LayerId('s$i'),
              name: 'S$i',
              kind: LayerKind.se,
              frames: const [],
            ),
        ],
      ),
    ],
  );

  /// Each rail: the toggle that shows it, and the prefix its rows' names
  /// wear — which is the prefix of the layers they stand for.
  final rails = <String, (String?, String, String)>{
    'timeline\'s rail': (null, 'timeline-layer-name-', 'l'),
    'x-sheet\'s header strip': (
      'timeline-orientation-toggle-button',
      'xsheet-layer-name-',
      'l',
    ),
    'storyboard\'s rail': (
      'timeline-mode-storyboard-button',
      'storyboard-layer-name-',
      's',
    ),
  };

  /// The rails whose grids lay their rows on the rows' sheet
  /// ([TimelineRowsGridSheet]) — the conte lays its own.
  const onTheRowsSheet = {'timeline\'s rail', 'x-sheet\'s header strip'};

  /// The app on [project], the rail [toggle] shows, and the still region
  /// its panel stands in.
  Future<RenderStillRaster> mount(WidgetTester tester, String? toggle) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(initialProject: project()),
      ),
    );
    await tester.pumpAndSettle();
    if (toggle != null) {
      await tester.tap(find.byKey(ValueKey<String>(toggle)));
      await tester.pumpAndSettle();
    }
    await pullTheBottomPanelUp(tester);
    return tester.renderObject<RenderStillRaster>(
      find
          .ancestor(
            of: find.byWidgetPredicate(
              (widget) => switch (widget) {
                TimelinePanel() || StoryboardPanel() => true,
                _ => false,
              },
            ),
            matching: find.bySubtype<StillRaster>(),
          )
          .first,
    );
  }

  /// Frames — as something else on the screen asks for them, at 144 Hz —
  /// then a rest with none, three times: as long as a tick that moved
  /// stays live, and the gap that takes it back ([StillRaster]).
  Future<void> rest(WidgetTester tester) async {
    for (var round = 0; round < 3; round += 1) {
      for (var frame = 0; frame < 120; frame += 1) {
        tester.binding.scheduleFrame();
        await tester.pump(const Duration(milliseconds: 7));
      }
      await tester.pump(const Duration(seconds: 1));
    }
    tester.binding.scheduleFrame();
    await tester.pump(const Duration(milliseconds: 7));
  }

  for (final MapEntry(key: rail, value: (toggle, prefix, layer))
      in rails.entries) {
    testWidgets('a pick on the $rail takes no image of its region', (
      tester,
    ) async {
      StillRaster.debugCachePaysOverride = true;
      addTearDown(() => StillRaster.debugCachePaysOverride = null);
      final region = await mount(tester, toggle);
      final session = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      Future<void> click(Offset at) async {
        await mouse.moveTo(at);
        await tester.pump(const Duration(milliseconds: 7));
        await mouse.down(at);
        await tester.pump(const Duration(milliseconds: 7));
        await mouse.up();
        await rest(tester);
      }

      // The ruler's end marks stand on a live tick, the three rulers alike
      // (`TimelineFrameRuler`): a drag moves them, and the conte's is laid
      // out again for every row picked on its rail.
      final ends = find.byType(RulerEndLine);
      expect(ends, findsWidgets, reason: 'premise: the ruler ends the film');
      for (final end in ends.evaluate()) {
        expect(
          end.findAncestorRenderObjectOfType<RenderTickBoundary>()?.alwaysLive,
          isTrue,
          reason: 'the end marks are drawn live',
        );
      }

      // The rail's panel is the one worked in, and its region has taken
      // the image it draws from.
      await click(tester.getCenter(find.named('$prefix${layer}0')));
      expect(
        region.debugDrawnFromImage,
        isTrue,
        reason: 'CONTROL: the region draws from its image',
      );
      final taken = region.debugCaptureCount;
      for (var row = 1; row <= 3; row += 1) {
        await click(tester.getCenter(find.named('$prefix$layer$row')));
        expect(
          session.activeLayerId,
          LayerId('$layer$row'),
          reason: 'premise: the click stood on the row',
        );
      }
      expect(
        region.debugCaptureCount - taken,
        0,
        reason: 'a row picked took its region\'s image again',
      );
      // On the grids whose rows lie on the rows' sheet, the row the stand
      // lights is drawn from an image of its own — a blit, not the sheet's
      // lines drawn live (`TimelineRowsGridSheet`).
      if (onTheRowsSheet.contains(rail)) {
        final lit = find.descendant(
          of: find.byType(TimelineRowsGridSheet),
          matching: find.bySubtype<StillRaster>(),
        );
        expect(lit, findsOneWidget, reason: 'the lit row stands alone');
        expect(
          tester.renderObject<RenderStillRaster>(lit).debugDrawnFromImage,
          isTrue,
          reason: 'the lit row is drawn from its image',
        );
        // And the lit rows stand on a live tick: a pick that lights more
        // rows or none — a lane and its group's head with it (F-25) —
        // changes what that tick holds, where moving one lit row to
        // another, as here, leaves it the same layer.
        expect(
          tester
              .element(lit)
              .findAncestorRenderObjectOfType<RenderTickBoundary>()
              ?.alwaysLive,
          isTrue,
          reason: 'the lit rows are drawn live',
        );
      }

      // The bar the panel wears is a region of its own: what a pick turns
      // on it — a verb's gate, a pill standing down — is its own image's.
      // ↩️The first frame picked and the first sweep were let take the
      // dock's, for the gates they moved.
      final bar = tester.renderObject<RenderStillRaster>(
        find.descendant(
          of: find.byType(TimelineCommandBar),
          matching: find.bySubtype<StillRaster>(),
        ),
      );

      // The frames picked as a cell, a key or the ruler picks them.
      Future<void> pick(int frame) async {
        session.selectFrameIndex(frame);
        await rest(tester);
        expect(
          session.currentFrameIndex,
          frame,
          reason: 'premise: the frame was picked',
        );
      }

      final picked = region.debugCaptureCount;
      await pick(1);
      await pick(0);
      await pick(1);
      expect(
        region.debugCaptureCount - picked,
        0,
        reason: 'a frame picked took its region\'s image again',
      );

      // The rows a sweep selects, as its steps lay them.
      Future<void> select(List<int> rows) async {
        session.rowSelection.value = [
          for (final row in rows) LayerRowAddress(LayerId('$layer$row')),
        ];
        await rest(tester);
      }

      final swept = region.debugCaptureCount;
      await select([1, 2]);
      await select([2, 3]);
      await select([1, 3]);
      expect(
        region.debugCaptureCount - swept,
        0,
        reason: 'a sweep took its region\'s image again',
      );
      expect(
        bar.debugDrawnFromImage,
        isTrue,
        reason: 'the bar is drawn from its image',
      );
    });
  }

  // The rails that show rows of two kinds: on an S row the bar's layer
  // verbs stand down, pill and all.
  for (final MapEntry(key: rail, value: (toggle, prefix, _)) in rails.entries
      .where((rail) => onTheRowsSheet.contains(rail.key))) {
    testWidgets('a pick onto a row of another kind on the $rail takes the '
        'bar\'s image and the strip\'s buttons\', not the dock\'s nor the '
        'strip\'s', (tester) async {
      StillRaster.debugCachePaysOverride = true;
      addTearDown(() => StillRaster.debugCachePaysOverride = null);
      final region = await mount(tester, toggle);
      final session = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session;
      RenderStillRaster named(String label) => StillRaster.census.singleWhere(
        (region) => region.attached && region.debugLabel == label,
      );
      final strip = named('strip:tools');
      final history = named('strip:history');
      final bar = tester.renderObject<RenderStillRaster>(
        find.descendant(
          of: find.byType(TimelineCommandBar),
          matching: find.bySubtype<StillRaster>(),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      Future<void> stand(String row) async {
        final at = tester.getCenter(find.named('$prefix$row'));
        await mouse.moveTo(at);
        await tester.pump(const Duration(milliseconds: 7));
        await mouse.down(at);
        await tester.pump(const Duration(milliseconds: 7));
        await mouse.up();
        await rest(tester);
        expect(
          session.activeLayerId,
          LayerId(row),
          reason: 'premise: the click stood on the row',
        );
      }

      List<int> taken() => [
        for (final it in [region, strip, bar, history]) it.debugCaptureCount,
      ];
      await stand('l1');
      // The verbs of a cel, which the S row has none of.
      session.createDrawingAtCurrentFrame();
      await rest(tester);
      for (final row in ['s0', 'l1']) {
        final before = taken();
        await stand(row);
        final [dock, tools, gates, buttons] = [
          for (final (i, count) in taken().indexed) count - before[i],
        ];
        expect(dock, 0, reason: 'onto $row: the dock\'s image');
        expect(tools, 0, reason: 'onto $row: the tool strip\'s image');
        expect(gates, greaterThan(0), reason: 'CONTROL: the bar\'s gates');
        expect(
          buttons,
          greaterThan(0),
          reason: 'CONTROL: the onion\'s button stands down with the row',
        );
        for (final (name, it) in [
          ('dock', region),
          ('strip', strip),
          ('bar', bar),
          ('buttons', history),
        ]) {
          expect(it.debugDrawnFromImage, isTrue, reason: '$name, at rest');
        }
      }
    });
  }

  for (final MapEntry(key: rail, value: (toggle, prefix, layer))
      in rails.entries) {
    testWidgets('a click on a row of the $rail repaints ticks alone in '
        'its region', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1600, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: HomePage(initialProject: project()),
        ),
      );
      await tester.pumpAndSettle();
      if (toggle != null) {
        await tester.tap(find.byKey(ValueKey<String>(toggle)));
        await tester.pumpAndSettle();
      }
      await pullTheBottomPanelUp(tester);
      final session = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session;
      final region = tester.renderObject(
        find
            .ancestor(
              of: find.byWidgetPredicate(
                (widget) => switch (widget) {
                  TimelinePanel() || StoryboardPanel() => true,
                  _ => false,
                },
              ),
              matching: find.bySubtype<StillRaster>(),
            )
            .first,
      );

      // One mouse, resting over the rail before it clicks: what its coming
      // in lights is a hover's, not a click's.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(
        location: tester.getCenter(find.named('$prefix${layer}0')),
      );
      await tester.pumpAndSettle();

      final strays = <String>{};
      for (var row = 1; row <= 3; row += 1) {
        final at = tester.getCenter(find.named('$prefix$layer$row'));
        await mouse.moveTo(at);
        await tester.pumpAndSettle();
        // Marked while the region draws from its image, a boundary WAITS:
        // what a click marks is what it adds.
        final resting = tickStraysUnder(region).toSet();
        await mouse.down(at);
        // The click, run to its layout and stopped before the paint, so
        // what waits to repaint can be read.
        await tester.pump(null, EnginePhase.layout);
        expect(
          session.activeLayerId,
          LayerId('$layer$row'),
          reason: 'premise: the click stood on the row',
        );
        expect(
          tickBoundariesUnder(region).where((tick) => tick.debugNeedsPaint),
          isNotEmpty,
          reason: 'CONTROL: the stand repainted its ticks',
        );
        strays.addAll(
          tickStraysUnder(region).where((name) => !resting.contains(name)),
        );
        await tester.pump();
        await mouse.up();
        // Past a double click's wait, so the next press is a click again.
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
      }

      expect(strays, isEmpty, reason: strays.join('\n\n'));
    });
  }
}
