import 'package:flutter/gestures.dart' show kMiddleMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';
import 'timeline_ruler_probe.dart';

/// 🗣️scrub-lets-the-frame-selection-go (유저 2026-12-01): 「지금
/// 프레임영역 선택범위로 선택하고 룰러이동해도 안풀리잖아 … tvp에서 확인하니
/// 스크럽하면 풀리는 동작인데, 우리도 그렇게 통일」 · 「레이어 여러개선택
/// 같이풀림 문제없고」. ↩️「룰러 스크럽시 취소안되는건 그대로 남김」 (F-13,
/// 08-24).
///
/// By real input on the three strips the one scrub area serves — the ruler
/// across, the X-sheet's rail down and the conte panel's ruler: a press
/// lets every timeline selection go, a frame range and a run of rows alike,
/// whether a run plays or not; a press that pans is the pan's, and keeps
/// them.
///
/// And a drag a run begins under ends as the hand lets go, on all three.
void main() {
  Project project() => Project(
    id: const ProjectId('press'),
    name: 'Press',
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
              duration: 48,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: [
                for (final row in ['A', 'B'])
                  Layer(
                    id: LayerId('$name-$row'),
                    name: row,
                    frames: const [],
                  ),
              ],
            ),
        ],
      ),
    ],
  );

  /// A frame range the strip's panel sweeps: the cut's cells on the
  /// timeline's two strips, the track's on the conte panel.
  void sweepCells(EditorSessionManager session) {
    session.updateFrameRangeSelectionDrag(
      layerId: const LayerId('a-A'),
      anchorIndex: 1,
      headIndex: 5,
    );
  }

  void sweepTrack(EditorSessionManager session) {
    session.trackFrameRangeSelection.value = const TrackFrameRangeSelection(
      trackId: TrackId('track'),
      anchorRow: TrackRowAddress(TrackId('track')),
      startFrame: 1,
      endFrameExclusive: 6,
    );
  }

  void holdRows(EditorSessionManager session) {
    session.rowSelection.value = const [
      LayerRowAddress(LayerId('a-A')),
      LayerRowAddress(LayerId('a-B')),
    ];
  }

  bool nothingSelected(EditorSessionManager session) =>
      session.frameRangeSelection.value == null &&
      session.trackFrameRangeSelection.value == null &&
      session.laneRangeSelection.value == null &&
      session.rowSelection.value.isEmpty;

  final strips = <_Strip>[
    _Strip(
      name: 'the ruler across',
      axis: Axis.horizontal,
      pump: (tester) => pumpTimelineHost(tester, project()),
      cell: timelineHeaderGlobalRect,
      sweep: sweepCells,
      scope: PlaybackScope.activeCut,
    ),
    _Strip(
      name: 'the X-sheet\'s rail',
      axis: Axis.vertical,
      pump: (tester) => pumpTimelineHost(
        tester,
        project(),
        orientation: TimelineOrientation.vertical,
      ),
      cell: xsheetFrameRowGlobalRect,
      sweep: sweepCells,
      scope: PlaybackScope.activeCut,
    ),
    _Strip(
      name: 'the conte panel\'s ruler',
      axis: Axis.horizontal,
      pump: (tester) => pumpStoryboardHost(tester, project()),
      cell: timelineHeaderGlobalRect,
      sweep: sweepTrack,
      scope: PlaybackScope.allCuts,
    ),
  ];

  /// Lets a double click's window go by.
  Future<void> rest(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 500));

  for (final strip in strips) {
    group(strip.name, () {
      for (final (what, select) in [
        ('a frame range', strip.sweep),
        ('a run of rows', holdRows),
      ]) {
        testWidgets('🎯a press lets $what go', (tester) async {
          final session = await strip.pump(tester);
          select(session);
          await tester.pump();
          expect(nothingSelected(session), isFalse, reason: 'premise');

          final gesture = await tester.startGesture(
            strip.numbers(strip.cell(tester, 3)),
          );
          await tester.pump();
          expect(
            nothingSelected(session),
            isTrue,
            reason: 'at the press, before it lets go',
          );
          await gesture.up();
          await tester.pump();
          await rest(tester);
        });
      }

      testWidgets('🎯while a run plays, a press lets it go all the same', (
        tester,
      ) async {
        final session = await strip.pump(tester);
        strip.sweep(session);
        session.playbackRig.playback.play(scope: strip.scope);
        await tester.pump();
        expect(session.playbackRig.playback.isActive, isTrue, reason: 'premise');
        expect(nothingSelected(session), isFalse, reason: 'premise');

        await tester.tapAt(strip.numbers(strip.cell(tester, 3)));
        await tester.pump();
        expect(nothingSelected(session), isTrue);
        session.playbackRig.playback.stop();
        await tester.pump();
        await rest(tester);
      });

      testWidgets('🎯a drag a run begins under is over once the hand lets go', (
        tester,
      ) async {
        final session = await strip.pump(tester);
        final gesture = await tester.startGesture(
          strip.numbers(strip.cell(tester, 3)),
        );
        await tester.pump();
        await gesture.moveTo(strip.numbers(strip.cell(tester, 6)));
        await tester.pump();
        expect(session.frameScrub.active.value, isTrue, reason: 'premise');
        session.playbackRig.playback.play(scope: strip.scope);
        await tester.pump();
        expect(session.playbackRig.playback.isActive, isTrue, reason: 'premise');

        await gesture.up();
        await tester.pump();
        expect(session.frameScrub.active.value, isFalse);
        expect(session.playbackRig.playback.isActive, isTrue);
        session.playbackRig.playback.stop();
        await tester.pump();
        expect(session.playheadIsCarried, isFalse, reason: 'nor after the run');
        await rest(tester);
      });

      testWidgets('a press that pans is the pan\'s — the selection stays', (
        tester,
      ) async {
        final session = await strip.pump(tester);
        strip.sweep(session);
        await tester.pump();
        final gesture = await tester.startGesture(
          strip.numbers(strip.cell(tester, 3)),
          buttons: kMiddleMouseButton,
        );
        await tester.pump();
        expect(nothingSelected(session), isFalse);
        await gesture.up();
        await tester.pump();
        await rest(tester);
      });
    });
  }
}

class _Strip {
  const _Strip({
    required this.name,
    required this.axis,
    required this.pump,
    required this.cell,
    required this.sweep,
    required this.scope,
  });

  final String name;
  final Axis axis;
  final Future<EditorSessionManager> Function(WidgetTester tester) pump;

  /// The global rect of [frame]'s cell.
  final Rect Function(WidgetTester tester, int frame) cell;

  /// Sweeps the frame range this strip's panel makes.
  final void Function(EditorSessionManager session) sweep;

  /// What a run plays on this strip's panel.
  final PlaybackScope scope;

  /// A point of [cell] in the half the numbers stand in — where a press
  /// scrubs, the markers' being the leading one (I-169-Q1).
  Offset numbers(Rect cell) => offsetAlong(
    axis,
    along: partAlong(axis, cell.center),
    across: startAcross(axis, cell) + extentAcross(axis, cell.size) * 0.75,
  );
}
