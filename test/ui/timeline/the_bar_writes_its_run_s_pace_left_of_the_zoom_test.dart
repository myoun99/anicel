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
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/playback/shown_pace_readout.dart';
import 'package:anicel/src/ui/timeline/timeline_view_cluster.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️I-208-Q1 b (유저 2026-12-09): 「타임라인 · 콘티 막대, 컷 이름과 줌 %
/// 사이 · 늘 보임」 (「타임라인 줌 왼쪽이란 뜻이었음」) — each tab's bar writes
/// the pace of the run its own transport plays.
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
  const zoom = ValueKey<String>('timeline-zoom-readout');
  const name = ValueKey<String>('timeline-cut-name');

  final rightGroup = find.byType(TimelineViewCluster);

  PaceRun? written(WidgetTester tester) =>
      tester.widget<ShownPaceReadout>(find.byType(ShownPaceReadout)).run;

  void standsLeftOfTheZoom(WidgetTester tester) {
    expect(
      find.descendant(of: rightGroup, matching: find.byKey(pace)),
      findsOneWidget,
    );
    final paced = tester.getRect(find.byType(ShownPaceReadout));
    expect(
      tester.getRect(find.byKey(zoom)).left - paced.right,
      inInclusiveRange(0, 4),
      reason: '「줌 왼쪽」',
    );
    expect(
      '${tester.widget<Text>(find.byKey(pace)).data}'
      '${tester.widget<Text>(find.byKey(goal)).data}',
      '–/23.976 fps',
      reason: 'nothing plays: 「–/24 fps」, the project\'s own rate after it '
          '(I-208-Q3 = 1)',
    );
  }

  testWidgets('the timeline\'s bar writes the pace of the cut it plays, '
      'left of the zoom', (tester) async {
    final session = await pumpTimelineHost(tester, project());
    session.selectCut(const CutId('cut'));
    await tester.pumpAndSettle();
    standsLeftOfTheZoom(tester);
    expect(written(tester), (
      controller: session.playbackRig.playback,
      scope: PlaybackScope.activeCut,
    ));
  });

  testWidgets('the storyboard\'s bar writes the pace of the track it plays, '
      'between the cut\'s name and the zoom', (tester) async {
    final session = await pumpStoryboardHost(tester, project());
    session.selectCut(const CutId('cut'));
    await tester.pumpAndSettle();
    standsLeftOfTheZoom(tester);
    expect(
      tester.getRect(find.byKey(name)).right,
      lessThanOrEqualTo(tester.getRect(find.byType(ShownPaceReadout)).left),
      reason: '「컷 이름과 줌 % 사이」',
    );
    expect(written(tester), (
      controller: session.playbackRig.playback,
      scope: PlaybackScope.allCuts,
    ));
  });
}
