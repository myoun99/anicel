import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_section_defaults.dart'
    show transitionLayerIdForTrack;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';

import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineSelectedFrameBorderColor;

import '../../helpers/storyboard_host.dart';

/// 🗣️유저 2026-12-01 (card a-block-drag-draws-its-two-ends-down-the-frame-
/// area) — the conte panel's S rows and its transition row draw a carried
/// block's ends by the same law as its conte rows: an O.L is a block a hand
/// moves, and meets the O.L that stays as a cel meets its neighbour.
const _trackId = TrackId('ends-s-track');
const _se = LayerId('ends-s-1');

/// One cut, [0,16). S1 holds a sound at [2,5); the transition row an O.L
/// at [2,5) and one that stays at [8,10).
Project _project() => Project(
  id: const ProjectId('ends-s-project'),
  name: 'Ends S',
  createdAt: DateTime.utc(2026, 12, 5),
  tracks: [
    Track(
      id: _trackId,
      name: 'Video',
      cuts: [
        Cut(
          id: const CutId('cut-1'),
          name: 'cut-1',
          duration: 16,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('cut-1-cel'),
              name: 'A',
              frames: const [],
              timeline: const {},
            ),
          ],
        ),
      ],
      seLayers: [
        Layer(
          id: _se,
          name: 'S1',
          kind: LayerKind.se,
          frames: [
            Frame(id: const FrameId('se-one'), duration: 3, name: 'One!'),
          ],
          timeline: const {
            2: TimelineExposure.drawing(FrameId('se-one'), length: 3),
          },
        ),
      ],
      transitionLayer: Layer(
        id: transitionLayerIdForTrack(_trackId),
        name: 'Transition',
        frames: const [],
        timeline: const {},
        kind: LayerKind.transition,
        instructions: {
          2: const InstructionEvent(instructionId: 'ol', length: 3),
          8: const InstructionEvent(instructionId: 'ol', length: 2),
        },
      ),
    ),
  ],
);

void main() {
  Finder line(String key) => find.byKey(ValueKey<String>(key));

  testWidgets('the sound and the O.L carried three frames meet the O.L that '
      'stays: that end is lit, the other plain', (tester) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    session.updateTrackRowRangeSelectionByFrame(
      layerId: _se,
      anchorGlobalFrame: 2,
      headGlobalFrame: 4,
      spanRows: [
        LayerRowAddress(transitionLayerIdForTrack(_trackId)),
        const LayerRowAddress(_se),
      ],
    );
    expect(session.rangeMove.beginTrackRangeMoveDrag(_se), isTrue);
    session.rangeMove.updateFrameRangeMoveDrag(
      frameDelta: 3,
      targetLayerId: _se,
    );
    await tester.pump();

    final ppf = tester
        .widget<StoryboardPanel>(find.byType(StoryboardPanel))
        .pixelsPerFrame;
    final start = tester.getRect(line('block-move-start'));
    final end = tester.getRect(line('block-move-end'));
    expect(
      (end.center.dx - start.center.dx) / ppf,
      closeTo(3, 1 / 6),
      reason: 'the ends of [5,8)',
    );
    expect(
      tester.widget<ColoredBox>(line('block-move-start')).color,
      timelineSelectedFrameBorderColor,
    );
    expect(
      tester.widget<ColoredBox>(line('block-move-end')).color,
      AppColors.snapLine,
      reason: 'the O.L carried meets the one at 8',
    );

    session.rangeMove.endFrameRangeMoveDrag();
    await tester.pump();
    expect(line('block-move-end'), findsNothing);
  });
}
