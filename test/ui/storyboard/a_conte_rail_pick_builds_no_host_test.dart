import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapTimeout;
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
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart'
    show StoryboardThumbnails;
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/timeline_row_filter.dart';

import '../../helpers/frame_census.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// A ROW PICKED ON THE CONTE'S RAIL IS NEWS TO THE TWO ROWS IT MOVES
/// BETWEEN, as one picked on the timeline's is (I-22-rest) — card
/// a-conte-rail-pick-builds-the-host-and-the-canvas.
///
/// 🔬12-19, the test VM: a pick built 600 elements where the timeline's
/// builds 121 — 323 of them the conte's host, which was told the row to hand
/// its panel, and 236 the workspace's floor and the canvas panel on it
/// (`a_row_stood_on_leaves_the_floor_alone_test`). It builds 122 now.
void main() {
  Project project() => Project(
    id: const ProjectId('conte-pick'),
    name: 'Conte pick',
    createdAt: DateTime.utc(2026, 12, 19),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('cut-0'),
            name: 'cut-0',
            duration: 24,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(
                id: const LayerId('cel'),
                name: 'A',
                frames: const [],
                timeline: const {},
              ),
            ],
          ),
        ],
        seLayers: [
          for (var i = 0; i < 4; i += 1)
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

  /// The conte's pictures. One still being laid when a test ends is never
  /// freed, so what may ask for more is waited for.
  late StoryboardThumbnails pictures;

  Future<EditorSessionManager> pumpTheConte(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1200));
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
    pictures = tester
        .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
        .thumbnails!;
    await untilThePanelPicturesLand(tester, pictures);
    return tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
  }

  final litLayer = find.named('storyboard-selected-layer');
  Finder litName(String layer) => find.descendant(
    of: litLayer,
    matching: find.named('storyboard-layer-name-$layer'),
  );

  testWidgets('a row picked on the rail lights, and builds neither the panel '
      'nor the floor', (tester) async {
    final session = await pumpTheConte(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);

    for (final layer in ['s1', 's2', 's1']) {
      final at = tester.getCenter(find.named('storyboard-layer-name-$layer'));
      await mouse.moveTo(at);
      await tester.pumpAndSettle();
      final news = session.newsBesideTheCutRevision;

      await mouse.down(at);
      final frame = await frameCensus(tester, () {});
      await mouse.up();
      // The press over, and no half of a double one.
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();

      expect(
        session.selectedRow,
        LayerRowAddress(LayerId(layer)),
        reason: '⛔premise: the press stood on the row',
      );
      expect(litLayer, findsOneWidget, reason: 'one row is lit, the last let go');
      expect(litName(layer), findsOneWidget);
      expect(session.newsBesideTheCutRevision, news);
      expect(frame.rebuilt, isNot(contains(StoryboardPanel)));
      expect(frame.rebuilt, isNot(contains(CanvasFloorInsets)));
    }
  });

  for (final (name, stand) in <(String, void Function(EditorSessionManager))>[
    ('the V row picked', (s) => s.selectTrackRow(const TrackId('t'))),
    (
      'a lane stood on',
      (s) => s.standOnRow(
        const LaneRowAddress(LayerId('s1'), 'rotation'),
        panel: WorkingPanel.storyboard,
      ),
    ),
  ]) {
    testWidgets('$name, the V row lights as the S row let go of it, with no '
        'panel built', (tester) async {
      final session = await pumpTheConte(tester);
      session.standOnRow(
        const LayerRowAddress(LayerId('s1')),
        panel: WorkingPanel.storyboard,
      );
      await tester.pumpAndSettle();
      expect(litName('s1'), findsOneWidget, reason: '⛔premise');
      final lit = find.named('storyboard-selected-row');
      expect(lit, findsNothing, reason: '⛔premise');

      final frame = await frameCensus(tester, () => stand(session));

      expect(session.selectedRow, const TrackRowAddress(TrackId('t')));
      expect(lit, findsOneWidget);
      expect(litLayer, findsNothing);
      expect(frame.rebuilt, isNot(contains(StoryboardPanel)));
    });
  }

  testWidgets('folded, the row stood on is the lit one still', (tester) async {
    final session = await pumpTheConte(tester);
    session.standOnRow(
      const LayerRowAddress(LayerId('s1')),
      panel: WorkingPanel.storyboard,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('floating-bottom-collapse')),
    );
    await tester.pumpAndSettle();
    await untilThePanelPicturesLand(tester, pictures);
    expect(
      find.byType(StoryboardTrackLabelRow),
      findsNothing,
      reason: '⛔premise: the rail is away, and the fold is no V row',
    );

    expect(litName('s1'), findsOneWidget);
  });

  testWidgets('while the filter is on a pick changes which rows show, and the '
      'panel is built for it', (tester) async {
    final session = await pumpTheConte(tester);
    session.standOnRow(
      const LayerRowAddress(LayerId('s1')),
      panel: WorkingPanel.storyboard,
    );
    session.railView.rowFilter.value = const TimelineRowFilter(
      kinds: {LayerKind.animation},
    );
    await tester.pumpAndSettle();
    final s1 = find.named('storyboard-layer-name-s1');
    final s2 = find.named('storyboard-layer-name-s2');
    expect(s1, findsOneWidget, reason: '⛔premise: the row stood on is spared');
    expect(s2, findsNothing, reason: '⛔premise: the filter hides the others');

    session.standOnRow(
      const LayerRowAddress(LayerId('s2')),
      panel: WorkingPanel.storyboard,
    );
    await tester.pumpAndSettle();

    expect(s2, findsOneWidget, reason: 'the row come to is spared');
    expect(s1, findsNothing, reason: 'and the one left is not');
    await untilThePanelPicturesLand(tester, pictures);
  });
}
