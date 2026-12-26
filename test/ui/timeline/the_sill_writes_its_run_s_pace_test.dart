import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/playback/shown_pace_readout.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';

import '../../helpers/home_page_probes.dart' show showStoryboardPanel;
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🗣️I-228-Q2 (유저 2026-12-24): 「오른쪽의 재생속도/x시트전환을 문턱
/// 오른쪽정렬. 즉 접기버튼왼쪽에 오게 내리자」 — each frame panel's sill
/// writes the pace of the run its own transport plays, always (I-208-Q1 b,
/// 유저 2026-12-09: 「늘 보임」), and the timeline's its turn after it, up
/// against the fold's button.
///
/// ↩️The pace stood on each tab's bar between the cut's name and the zoom
/// (I-208-Q1 b: 「컷 이름과 줌 % 사이」), the turn after the zoom's fit.
///
/// The sill is the workspace's to stand, so this opens the app.
void main() {
  Project project() => Project(
    id: const ProjectId('pace'),
    name: 'Pace',
    frameRate: const ProjectFrameRate.ntsc(24),
    createdAt: DateTime.utc(2026, 12, 9),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('cut'),
            name: '001',
            duration: 24,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(id: const LayerId('a'), name: 'A', frames: const []),
            ],
          ),
        ],
      ),
    ],
  );

  const pace = ValueKey<String>('playback-shown-pace');
  const goal = ValueKey<String>('playback-shown-goal');
  const turn = ValueKey<String>('timeline-orientation-toggle-button');
  const fold = ValueKey<String>('floating-bottom-collapse');
  const timelineTab = ValueKey<String>('timeline-mode-timeline-button');

  Future<EditorSessionManager> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project())),
    );
    await tester.pumpAndSettle();
    return tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
  }

  PaceRun written(WidgetTester tester) =>
      tester.widget<ShownPaceReadout>(find.byType(ShownPaceReadout)).run;

  /// The pace on the sill — level with the tabs — and [after] it, each up
  /// against the next, to the fold's button.
  void standsOnTheSill(WidgetTester tester, List<ValueKey<String>> after) {
    final paced = tester.getRect(find.byType(ShownPaceReadout));
    expect(
      paced.center.dy,
      moreOrLessEquals(
        tester.getCenter(find.byKey(timelineTab)).dy,
        epsilon: 1,
      ),
      reason: '「문턱」',
    );
    var end = paced.right;
    for (final key in [...after, fold]) {
      final next = tester.getRect(find.byKey(key));
      expect(
        next.left - end,
        inInclusiveRange(-0.01, 4),
        reason: '「접기버튼왼쪽에 오게」: ${key.value}',
      );
      end = next.right;
    }
    expect(
      '${tester.widget<Text>(find.byKey(pace)).data}'
      '${tester.widget<Text>(find.byKey(goal)).data}',
      '–/23.976 fps',
      reason: 'nothing plays: 「–/24 fps」, the project\'s own rate after it '
          '(I-208-Q3 = 1)',
    );
  }

  testWidgets('the timeline\'s sill writes the pace of the cut it plays, '
      'then its turn, up against the fold\'s button — folded or not', (
    tester,
  ) async {
    final session = await open(tester);
    session.selectCut(const CutId('cut'));
    await tester.pumpAndSettle();
    standsOnTheSill(tester, [turn]);
    expect(written(tester), (
      controller: session.playbackRig.playback,
      scope: PlaybackScope.activeCut,
    ));

    await tester.tap(find.byKey(fold));
    await tester.pumpAndSettle();
    standsOnTheSill(tester, [turn]);
  });

  testWidgets('the storyboard\'s sill writes the pace of the track it plays, '
      'and no turn', (tester) async {
    final session = await open(tester);
    session.selectCut(const CutId('cut'));
    await showStoryboardPanel(tester);
    await untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );
    standsOnTheSill(tester, const []);
    expect(find.byKey(turn), findsNothing);
    expect(written(tester), (
      controller: session.playbackRig.playback,
      scope: PlaybackScope.allCuts,
    ));
  });

  testWidgets('both give their sill up to the tabs where it is short of '
      'room — 「얘네는 공간부족해지면 그냥 잘려도되」', (tester) async {
    await open(tester);
    final group = tester
        .widgetList<EditorPanelTabs>(find.byType(EditorPanelTabs))
        .singleWhere(
          (group) =>
              group.tabs.any((tab) => tab.id == EditorWorkspace.timelineTabId),
        );
    for (final id in [
      EditorWorkspace.timelineTabId,
      EditorWorkspace.storyboardTabId,
    ]) {
      final tab = group.tabs.singleWhere((tab) => tab.id == id);
      expect(tab.sill, isNotNull, reason: id);
      expect(tab.sillGivesWay, isTrue, reason: id);
    }
  });

  testWidgets('a rate changed in the project is the sill\'s at once', (
    tester,
  ) async {
    final session = await open(tester);
    session.projectSettings.setProjectFrameRate(
      const ProjectFrameRate.integer(30),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(goal)).data, '/30 fps');
  });
}
