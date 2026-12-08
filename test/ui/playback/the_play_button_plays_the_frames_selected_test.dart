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
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/playback/playback_lap.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/frame_panel_transport.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️playback-plays-the-selected-range (유저 2026-12-01): 「선택구간만 재생
/// 만들자. tvp처럼」 — from the first frame selected, the playhead standing
/// in the middle of them (「선택이 블록이면 블록의 중앙에 헤드가 오는일이
/// 발생해」, relayed 관제 17:13) — and every kind of selection that has
/// frames says where it is on the track the one way
/// (`RangeSelections.onTrack`), the take punched into it reading the same.
void main() {
  Project project() => Project(
    id: const ProjectId('selected'),
    name: 'Selected',
    createdAt: DateTime.utc(2026, 12, 3),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Video',
        cuts: [
          for (final name in ['a', 'b'])
            Cut(
              id: CutId('cut-$name'),
              name: name,
              duration: 24,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: [
                Layer(id: LayerId('$name-A'), name: 'A', frames: const []),
              ],
            ),
        ],
        seLayers: [
          Layer(
            id: const LayerId('se'),
            name: 'S1',
            kind: LayerKind.se,
            frames: const [],
          ),
        ],
      ),
    ],
  );

  Finder playButton() => find.descendant(
    of: find.byType(FramePanelTransport),
    matching: find.byKey(const ValueKey<String>('playback-play-button')),
  );

  testWidgets('🎯timeline: the frames swept, the playhead in the middle of '
      'them — play goes round them from the first', (tester) async {
    final session = await pumpTimelineHost(tester, project());
    session.updateFrameRangeSelectionDrag(
      layerId: const LayerId('a-A'),
      anchorIndex: 2,
      headIndex: 5,
    );
    session.selectFrameIndex(4);
    await tester.pump();
    expect(
      session.frameRangeSelection.value?.startIndex,
      2,
      reason: 'premise',
    );
    expect(session.currentFrameIndex, 4, reason: 'premise');

    await tester.tap(playButton());
    await tester.pump();

    final playback = session.playbackRig.playback;
    expect(playback.isPlaying, isTrue);
    expect(playback.playlistFrame, 2);
    expect(playback.lap, const PlaybackLap(start: 2, endExclusive: 6));
    playback.stop();
    await tester.pump();
  });

  testWidgets('🎯conte panel: the track\'s frames swept — play goes round '
      'them from the first', (tester) async {
    final session = await pumpStoryboardHost(tester, project());
    session.trackFrameRangeSelection.value = const TrackFrameRangeSelection(
      trackId: TrackId('track'),
      anchorRow: TrackRowAddress(TrackId('track')),
      startFrame: 20,
      endFrameExclusive: 30,
    );
    await tester.pump();

    await tester.tap(playButton());
    await tester.pump();

    final playback = session.playbackRig.playback;
    expect(playback.isPlaying, isTrue);
    expect(playback.playlistFrame, 20);
    expect(playback.lap, const PlaybackLap(start: 20, endExclusive: 30));
    playback.stop();
    await tester.pump();
  });

  group('every kind says where it is on the track — cut b open, its frame '
      '0 the track\'s 24', () {
    late EditorSessionManager session;

    setUp(() {
      session = EditorSessionManager(initialProject: project());
      session.goToCut(const CutId('cut-b'), 0);
    });
    tearDown(() => session.dispose());

    test('premise', () {
      expect(session.activeCutId, const CutId('cut-b'));
      expect(session.activeCutMediaStartFrame, 24);
    });

    test('🎯the cut\'s cells, on the track', () {
      session.frameRangeSelection.value = const TimelineFrameRangeSelection(
        layerId: LayerId('b-A'),
        startIndex: 2,
        endIndexExclusive: 6,
      );
      final on = session.rangeSelections.onTrack()!;
      expect(on.span, (start: 26, endExclusive: 30));
      expect(on.covers(const LayerRowAddress(LayerId('b-A'))), isTrue);
      expect(on.covers(const LayerRowAddress(LayerId('se'))), isFalse);
    });

    test('🎯a cut row\'s lane keys, on the track', () {
      session.laneRangeSelection.value = const TimelineLaneSelection(
        layerId: LayerId('b-A'),
        laneId: 'position',
        startIndex: 1,
        endIndexExclusive: 3,
      );
      final on = session.rangeSelections.onTrack()!;
      expect(on.span, (start: 25, endExclusive: 27));
      expect(on.covers(const LaneRowAddress(LayerId('b-A'), 'position')), isTrue);
      expect(on.covers(const LayerRowAddress(LayerId('b-A'))), isFalse);
    });

    test('a track row\'s lane keys are the track\'s already', () {
      session.laneRangeSelection.value = const TimelineLaneSelection(
        layerId: LayerId('se'),
        laneId: 'volume',
        startIndex: 30,
        endIndexExclusive: 33,
      );
      expect(
        session.rangeSelections.onTrack()!.span,
        (start: 30, endExclusive: 33),
      );
    });

    test('the track\'s frames are where they are', () {
      session.trackFrameRangeSelection.value = const TrackFrameRangeSelection(
        trackId: TrackId('track'),
        anchorRow: LayerRowAddress(LayerId('se')),
        startFrame: 10,
        endFrameExclusive: 14,
      );
      final on = session.rangeSelections.onTrack()!;
      expect(on.span, (start: 10, endExclusive: 14));
      expect(on.covers(const LayerRowAddress(LayerId('se'))), isTrue);
    });

    test('a run of rows has no frames', () {
      session.rowSelection.value = const [LayerRowAddress(LayerId('b-A'))];
      expect(session.rangeSelections.onTrack(), isNull);
    });
  });
}
