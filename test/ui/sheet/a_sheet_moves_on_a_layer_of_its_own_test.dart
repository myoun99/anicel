import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart' show BrushCanvasPanel;
import 'package:anicel/src/ui/brush/sheet_canvas_panel.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_paper.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_tab_host.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timesheet/timesheet_paper.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:anicel/src/ui/widgets/tick_layer.dart';

import '../../helpers/device_viewport.dart';
import '../../helpers/repaint_strays.dart';

/// 🚨A SHEET PANS AND TURNS OVER ON A LAYER OF ITS OWN
/// (timesheet-rebuilds-on-every-scrub-move, found by I-22's scrub
/// measurement 09-27).
///
/// A sheet tab's host is rebuilt by its tab on every pan or zoom — the view
/// it is printed through — and, for the two that show the cut under the
/// playhead (F-90), on every crossing a scrub makes: at a far zoom, every
/// move. Rebuilt bare in the dock's layout scope, each laid the dock out
/// again and repainted it whole. This moves each sheet and names, at every
/// step, any boundary of the dock region waiting to repaint that is not a
/// tick's ([tickBoundariesUnder] — a panel's host is not one) or inside
/// one.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  // Short cuts: a move of a scrub crosses into the next.
  const cuts = 12;
  const frames = 8;

  Project project() => Project(
    id: const ProjectId('sheet-layers'),
    name: 'Sheet layers',
    createdAt: DateTime.utc(2026, 9, 29),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'Video',
        cuts: [
          for (var i = 0; i < cuts; i += 1)
            Cut(
              id: CutId('cut-$i'),
              name: 'cut-$i',
              duration: frames,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: [
                Layer(id: LayerId('cut-$i-cel'), name: 'A', frames: const []),
              ],
            ),
        ],
      ),
    ],
  );

  /// The app with [tab]'s sheet brought forward in the dock beside the
  /// drawing, and the storyboard on the floor.
  Future<Finder> pumpSheet(WidgetTester tester, String tab) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(initialProject: project()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
    final host = find.byType(switch (tab) {
      'conte' => ConteTabHost,
      'envelope' => CutEnvelopeTabHost,
      _ => TimesheetTabHost,
    });
    if (host.hitTestable().evaluate().isEmpty) {
      await tester.tap(
        find.byKey(ValueKey<String>('timeline-mode-$tab-button')),
      );
      await tester.pumpAndSettle();
    }
    expect(host.hitTestable(), findsOneWidget, reason: 'fixture: $tab shows');
    return host;
  }

  /// Every boundary of the dock region around [host] waiting to repaint in
  /// the scene that is not the sheet's own layer, a tick's, or inside one.
  /// The REGION, not the sheet: a layout in the sheet marks the boundary
  /// above it, and that is the region's.
  ///
  /// 🚨The sheet's OWN layer and nothing else of the dock: the sheet a pan
  /// moves and a crossing turns over is painted again, as what changed —
  /// what this keeps in is the dock round it. ↩️Asked of every [TickLayer]
  /// in the region, it let any other panel's host there repaint too
  /// (tick-pins-allow-panel-hosts, 10-24).
  List<String> strays(WidgetTester tester, Finder host) {
    final region = find
        .ancestor(of: host, matching: find.byType(StillRaster))
        .first;
    final ownLayer = find
        .ancestor(of: host, matching: find.byType(TickLayer))
        .first;
    return tickStraysUnder(
      tester.renderObject(region),
      alsoAllowed: {tester.renderObject(ownLayer)},
    );
  }

  /// [steps] steps of [gesture], [by] each, and what each one repaints of
  /// the dock around [host] outside its tick layers — [afterEach] told of
  /// every step once it has landed.
  Future<List<String>> movesOf(
    WidgetTester tester,
    Finder host,
    TestGesture gesture,
    Offset by, {
    int steps = 12,
    void Function()? afterEach,
  }) async {
    final moves = <String>[];
    for (var move = 1; move <= steps; move += 1) {
      await gesture.moveBy(by);
      // The move's frame, run to its layout and stopped before the paint.
      await tester.pump(const Duration(milliseconds: 16), EnginePhase.layout);
      final now = strays(tester, host);
      if (now.isNotEmpty) {
        moves.add('move $move:\n${now.join('\n')}');
      }
      await tester.pump();
      afterEach?.call();
    }
    await gesture.up();
    await tester.pumpAndSettle();
    return moves;
  }

  for (final tab in const ['timesheet', 'conte', 'envelope']) {
    testWidgets('a pan of the $tab repaints its tick layers and nothing else '
        'of the dock', (tester) async {
      final host = await pumpSheet(tester, tab);
      final panel = find.descendant(
        of: host,
        matching: find.byType(SheetCanvasPanel),
      );
      CanvasViewport? view() {
        final sheet = tester.widget<SheetCanvasPanel>(panel.first);
        return sheet.viewportController?.value ?? sheet.viewport;
      }

      // The conte is a BOOK: zoomed in on its first page first, so the short
      // pan below moves the paper and no page enters or leaves the view — a
      // page's bakes disposed inside one of these part-frames are what trips
      // flushPaint's `layer != null` (below). Measured when a docked
      // panel's lanes (F-209) framed the book a lane smaller: its first
      // page's last sliver left the view on the SECOND step. (The other
      // sheets keep their framing: at 1:1 the timesheet's middle is a cell,
      // and a mouse drag there is not a pan.)
      if (tab == 'conte') {
        final sheet = tester.widget<SheetCanvasPanel>(panel.first);
        sheet.viewportController!.value = seedFromRender(
          tester,
          CanvasViewport(zoom: 1),
        );
        await tester.pumpAndSettle();
      }
      final before = view();
      final gesture = await tester.startGesture(
        tester.getCenter(panel.first),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();

      // 🚨A pan builds none of the sheet's host: the panel hears the view
      // itself ([BrushCanvasPanel.viewportController], 08-21) and prints
      // the sheet over it. 🔬The host heard the view as well and was built
      // again, whole, at every step of a pan (10-24).
      final hostType = tester.widget(host).runtimeType;
      var hostBuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget.runtimeType == hostType) {
          hostBuilds += 1;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      // A short pan all the same: a boundary disposed while still waiting to
      // repaint trips flushPaint's `layer != null` at teardown (measured
      // before the zoom above: twelve steps tripped it, three did not; and
      // on F-209's frame, pages 1·2·3 became 2·3 on the step that did). The
      // app's frames never stop before their paint.
      final moves = await movesOf(
        tester,
        host,
        gesture,
        const Offset(0, -9),
        steps: 4,
      );
      debugOnRebuildDirtyWidget = null;
      expect(view(), isNot(before), reason: 'fixture: the $tab panned');
      expect(moves, isEmpty, reason: moves.join('\n\n'));
      expect(hostBuilds, 0, reason: 'a pan built the $tab\'s host');
    });
  }

  for (final tab in const ['timesheet', 'envelope']) {
    testWidgets('a scrub across cuts turns the $tab over on its tick layers '
        'and nothing else of the dock', (tester) async {
      final host = await pumpSheet(tester, tab);
      final ruler = find.byKey(const ValueKey<String>('storyboard-ruler'));
      final area = tester.getRect(ruler.first);
      // Over the middle of the ruler only: a scrub that reaches the edge
      // pans the storyboard.
      final step = area.width * 0.55 / 12;
      final session = switch (tester.widget(host)) {
        final TimesheetTabHost sheet => sheet.session,
        final CutEnvelopeTabHost envelope => envelope.session,
        final other => throw StateError('not a sheet: $other'),
      };
      final crossed = <CutId?>{};
      final gesture = await tester.startGesture(
        Offset(area.left + 4, area.center.dy),
      );
      await tester.pump();

      // 🚨A crossing turns the PAPER over and builds none of the panel round
      // it — its pill, its view, its tools — while the paper keeps its
      // shape: every cut here is one page. 🔬The workspace built the whole
      // host again for the cut under the playhead, 94 elements at every cut
      // a conte scrub crossed (F-657, test VM 2026-12-11).
      final hostElement = tester.element(host);
      final paperType = tab == 'envelope' ? CutEnvelopePaper : TimesheetPaper;
      final shellBuilds = <String>[];
      var paperBuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        final type = element.widget.runtimeType;
        if (type == paperType) {
          paperBuilds += 1;
          return;
        }
        if (element != hostElement &&
            type != SheetCanvasPanel &&
            type != BrushCanvasPanel) {
          return;
        }
        // The sheet's own — the drawing's canvas beside it steps with
        // every frame.
        var under = element == hostElement;
        element.visitAncestorElements((ancestor) {
          under = under || ancestor == hostElement;
          return !under;
        });
        if (under) {
          shellBuilds.add('$type');
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      final moves = await movesOf(
        tester,
        host,
        gesture,
        Offset(step, 0),
        afterEach: () =>
            crossed.add(session.cutUnderPlayhead.listenable.value),
      );
      debugOnRebuildDirtyWidget = null;
      expect(
        crossed.length,
        greaterThan(5),
        reason: 'fixture: the scrub crossed cut after cut',
      );
      expect(moves, isEmpty, reason: moves.join('\n\n'));
      expect(
        paperBuilds,
        greaterThanOrEqualTo(crossed.length - 1),
        reason: 'the $tab turns its paper over to the cut under the playhead',
      );
      expect(
        shellBuilds,
        isEmpty,
        reason: 'a crossing built the panel round the $tab\'s paper',
      );
    });
  }
}
