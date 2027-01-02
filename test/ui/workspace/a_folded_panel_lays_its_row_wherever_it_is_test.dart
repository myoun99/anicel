import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/layer_rail_window.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/models/working_panel.dart';

import '../../helpers/panel_finders.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️F-771 (유저 2027-01-01): 「타임라인패널 지금 아래있을때만 접었을때
/// 오버레이 보이는데, 법 통일해서 다른곳에 있어도 접히면 오버레이
/// 보이도록.」
///
/// The timeline and the conte, folded in a rail, lay the row they stand on
/// over the artwork as they do in the region: under their group, in the
/// column's own room, and letting every press through.
void main() {
  const region = EditorWorkspace.bottomGroupId;
  const timeline = EditorWorkspace.timelineTabId;
  const conte = EditorWorkspace.storyboardTabId;
  final right = EditorWorkspace.railGroupId(right: true, slot: 2);
  final left = EditorWorkspace.railGroupId(right: false, slot: 3);
  final underRight = EditorWorkspace.railGroupId(right: true, slot: 3);

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));
  Finder body(String dock) => keyed('rail-group-body-$dock');
  Finder rowUnder(String dock) => keyed('rail-group-row-$dock');
  Finder overlayIn(Finder where) =>
      find.descendant(of: where, matching: find.byType(CollapsedRowOverlay));

  Future<EditorSessionManager> pump(
    WidgetTester tester, {
    Size window = const Size(1600, 1100),
  }) async {
    openTestWindow(tester, window);
    theTreesScreensGo(tester);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    return tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
  }

  Future<void> press(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String dock) async {
    if (body(dock).evaluate().isEmpty) {
      await press(tester, railGroupButton(dock));
    }
    expect(body(dock), findsOneWidget, reason: '⛔premise');
  }

  /// [tabId] docked in front of the rail group [dock], from the region.
  Future<void> dockIn(WidgetTester tester, String tabId, String dock) async {
    await open(tester, dock);
    tester
        .widget<EditorPanelTabs>(
          find.descendant(
            of: body(dock),
            matching: find.byType(EditorPanelTabs),
          ),
        )
        .onPanelsDropped!(
          PanelsInHand(tabIds: [tabId], front: tabId, fromGroupId: region),
          0,
        );
    await tester.pumpAndSettle();
  }

  Future<void> fold(WidgetTester tester, String dock) => press(
    tester,
    keyed(dock == region ? 'floating-bottom-collapse' : '$dock-collapse'),
  );

  for (final (panel, tabId, head) in [
    ('timeline', timeline, find.byType(TimelineLayerControlsRow)),
    ('conte', conte, find.byType(StoryboardTrackLabelRow)),
  ]) {
    for (final (side, dock) in [('right', right), ('left', left)]) {
      testWidgets('🎯the $panel folded in the $side rail lays its row under '
          'its strip, as wide as it, and takes it back as it opens', (
        tester,
      ) async {
        await pump(tester);
        await dockIn(tester, tabId, dock);
        expect(find.byType(CollapsedRowOverlay), findsNothing);

        await fold(tester, dock);

        final row = overlayIn(rowUnder(dock));
        expect(row, findsOneWidget);
        expect(find.byType(CollapsedRowOverlay), findsOneWidget);
        expect(
          find.descendant(of: row, matching: head),
          findsOneWidget,
          reason: 'its own row, and not the other panel\'s',
        );
        final group = tester.getRect(body(dock));
        final laid = tester.getRect(row);
        expect(laid.top, moreOrLessEquals(group.bottom, epsilon: 0.01));
        expect(laid.left, group.left);
        expect(laid.width, group.width);
        expect(
          laid.height,
          moreOrLessEquals(
            tester.widget<CollapsedRowOverlay>(row).height,
            epsilon: 1,
          ),
        );

        await fold(tester, dock);
        expect(find.byType(CollapsedRowOverlay), findsNothing);
      });
    }
  }

  testWidgets('🚨the group under it stands under the row, and what is folded '
      'without one leaves no room for it', (tester) async {
    await pump(tester);
    await open(tester, underRight);
    await dockIn(tester, timeline, right);
    double between(Rect above) =>
        tester.getTopLeft(body(underRight)).dy - above.bottom;
    final gap = between(tester.getRect(body(right)));

    await fold(tester, right);
    expect(
      between(tester.getRect(overlayIn(rowUnder(right)))),
      moreOrLessEquals(gap, epsilon: 1),
    );

    await press(
      tester,
      keyed('panel-tab-${EditorWorkspace.stopwatchTabId}'),
    );
    // The stopwatch has no line to show folded, and its tab opened the group.
    await fold(tester, right);
    expect(rowUnder(right), findsNothing);
    expect(
      between(tester.getRect(body(right))),
      moreOrLessEquals(gap, epsilon: 1),
    );
  });

  testWidgets('🎯each folded where it is, each lays its own', (tester) async {
    await pump(tester);
    await dockIn(tester, timeline, left);
    await fold(tester, left);
    await fold(tester, region);

    expect(find.byType(CollapsedRowOverlay), findsNWidgets(2));
    expect(
      find.descendant(
        of: rowUnder(left),
        matching: find.byType(TimelineLayerControlsRow),
      ),
      findsOneWidget,
    );
    final below = find.descendant(
      of: find.byType(CollapsedRowOverlay),
      matching: find.byType(StoryboardTrackLabelRow),
    );
    expect(below, findsOneWidget);
    expect(
      tester.getRect(below).bottom,
      moreOrLessEquals(
        tester.getRect(keyed('floating-bottom-region')).top,
        epsilon: 1,
      ),
    );
  });

  testWidgets('a rail group closed lays no row', (tester) async {
    await pump(tester);
    await dockIn(tester, timeline, right);
    await fold(tester, right);
    expect(find.byType(CollapsedRowOverlay), findsOneWidget);

    await press(tester, railGroupButton(right));
    expect(find.byType(CollapsedRowOverlay), findsNothing);
  });

  testWidgets('🚨the conte folded in a rail is the row it stands on, as tall '
      'as that row, and what is under it moves with it', (tester) async {
    final session = await pump(tester);
    await open(tester, underRight);
    await dockIn(tester, conte, right);
    await fold(tester, right);
    final track = session.repository.requireProject().tracks.first.id;
    double height() => tester.getSize(overlayIn(rowUnder(right))).height;
    double under() => tester.getTopLeft(body(underRight)).dy;
    Future<void> standOn(TimelineRowAddress row) async {
      session.standOnRow(
        row,
        panel: WorkingPanel.storyboard,
        globalFrameIndex: 0,
      );
      await tester.pumpAndSettle();
      expect(session.storyboardStandingRow, row, reason: '⛔premise');
    }

    await standOn(TrackRowAddress(track));
    final (tall, stood) = (height(), under());
    await standOn(LayerRowAddress(trackConteRowId(track)));
    expect(height(), lessThan(tall), reason: '⛔premise: another height');
    expect(
      under(),
      moreOrLessEquals(stood - (tall - height()), epsilon: 1),
    );
  });

  testWidgets('🚨a press on the row reaches the canvas under it', (
    tester,
  ) async {
    await pump(tester);
    await dockIn(tester, timeline, right);
    await fold(tester, right);
    final row = overlayIn(rowUnder(right));
    expect(row.hitTestable(), findsNothing);

    final under = tester.hitTestOnBinding(tester.getCenter(row));
    final canvas = tester.renderObject(mainCanvasPanel());
    bool within(RenderObject? at) =>
        at != null && (at == canvas || within(at.parent));
    expect(
      under.path.any(
        (entry) => entry.target is RenderObject &&
            within(entry.target as RenderObject),
      ),
      isTrue,
    );
  });

  testWidgets('🚨in a rail as narrow as it goes the frames keep their two '
      'cells beside the row\'s head', (tester) async {
    await pump(tester);
    await dockIn(tester, timeline, right);
    await tester.drag(
      keyed('dock-resize-$right'),
      const Offset(1200, 0),
    );
    await tester.pumpAndSettle();
    await fold(tester, right);

    final row = overlayIn(rowUnder(right));
    final head = find.descendant(
      of: row,
      matching: find.byType(LayerRailWindow),
    );
    expect(
      tester.getSize(row).width - tester.getSize(head).width,
      greaterThanOrEqualTo(layerRailFrameReserveExtent),
    );
    expect(tester.takeException(), isNull);
  });

  group('in a rail too short for its groups', () {
    const short = Size(1600, 560);

    /// The rail's own scroll, and where its view ends.
    (ScrollPosition, double) scrollOf(WidgetTester tester, String dock) {
      final scroll = Scrollable.of(
        tester.element(body(dock)),
        axis: Axis.vertical,
      );
      final box = scroll.context.findRenderObject()! as RenderBox;
      return (
        scroll.position,
        box.localToGlobal(box.size.bottomLeft(Offset.zero)).dy,
      );
    }

    testWidgets('🚨the row is in how far the column scrolls: its end is the '
        'last group\'s foot', (tester) async {
      await pump(tester, window: short);
      await open(tester, underRight);
      await dockIn(tester, timeline, right);
      await fold(tester, right);
      final (position, foot) = scrollOf(tester, underRight);
      expect(position.maxScrollExtent, greaterThan(0), reason: '⛔premise');
      expect(rowUnder(right), findsOneWidget, reason: '⛔premise');

      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(body(underRight)).bottom,
        moreOrLessEquals(foot, epsilon: 1),
      );
    });

    testWidgets('🚨a group opened folded is brought into view with its row',
        (tester) async {
      await pump(tester, window: short);
      await dockIn(tester, timeline, underRight);
      await fold(tester, underRight);
      await press(tester, railGroupButton(underRight));
      await open(tester, right);
      scrollOf(tester, right).$1.jumpTo(0);
      await tester.pumpAndSettle();

      await tester.tap(railGroupButton(underRight));
      await tester.pumpAndSettle();

      final (position, foot) = scrollOf(tester, underRight);
      expect(position.maxScrollExtent, greaterThan(0), reason: '⛔premise');
      expect(
        tester.getRect(rowUnder(underRight)).bottom,
        lessThanOrEqualTo(foot + 1),
      );
    });
  });

  testWidgets('🚨what lies on the canvas beside a rail is told that the row '
      'of its last group lies there', (tester) async {
    await pump(tester);
    await dockIn(tester, timeline, underRight);
    await fold(tester, underRight);
    final floor = find.byType(CanvasFloorInsets);
    final band = tester.widget<CanvasFloorInsets>(floor).rightRailBand!;
    expect(
      tester.getTopLeft(floor).dy + band.bottom,
      moreOrLessEquals(
        tester.getRect(rowUnder(underRight)).bottom,
        epsilon: 1,
      ),
    );
  });

  testWidgets('the region folded on a panel of no line of its own lays '
      'nothing on the canvas and holds no room there', (tester) async {
    await pump(tester);
    await fold(tester, region);
    double held() => tester
        .widget<CanvasFloorInsets>(find.byType(CanvasFloorInsets))
        .overlay
        .bottom;
    expect(held(), greaterThan(0), reason: '⛔premise');
    await fold(tester, region);

    final tabs = tester
        .widgetList<EditorPanelTabs>(find.byType(EditorPanelTabs))
        .singleWhere((group) => group.groupId == region);
    tabs.onPanelsDropped!(
      PanelsInHand(
        tabIds: const [EditorWorkspace.stopwatchTabId],
        front: EditorWorkspace.stopwatchTabId,
        fromGroupId: right,
      ),
      0,
    );
    await tester.pumpAndSettle();
    await fold(tester, region);
    expect(find.byType(CollapsedRowOverlay), findsNothing);
    expect(held(), 0);
  });
}
