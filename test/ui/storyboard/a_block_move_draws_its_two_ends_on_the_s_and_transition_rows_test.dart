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
const _se2 = LayerId('ends-s-2');

/// An S row of [id] holding [sounds] — `start: (name, length)`.
Layer _sRow(LayerId id, Map<int, (String, int)> sounds) => Layer(
  id: id,
  name: id.value,
  kind: LayerKind.se,
  frames: [
    for (final (name, length) in sounds.values)
      Frame(id: FrameId(name), duration: length, name: name),
  ],
  timeline: {
    for (final MapEntry(key: start, value: (name, length)) in sounds.entries)
      start: TimelineExposure.drawing(FrameId(name), length: length),
  },
);

/// One cut, [0,16): S1 and S2 holding [s1] and [s2], and the transition row
/// [spans].
Project _project({
  required Map<int, (String, int)> s1,
  Map<int, (String, int)> s2 = const {},
  Map<int, InstructionEvent> spans = const {},
}) => Project(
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
      seLayers: [_sRow(_se, s1), _sRow(_se2, s2)],
      transitionLayer: Layer(
        id: transitionLayerIdForTrack(_trackId),
        name: 'Transition',
        frames: const [],
        timeline: const {},
        kind: LayerKind.transition,
        instructions: spans,
      ),
    ),
  ],
);

void main() {
  Finder line(String key) => find.byKey(ValueKey<String>(key));
  Color colourOf(WidgetTester tester, Finder found) =>
      tester.widget<ColoredBox>(found).color;
  double ppfOf(WidgetTester tester) => tester
      .widget<StoryboardPanel>(find.byType(StoryboardPanel))
      .pixelsPerFrame;

  testWidgets('the sound carried past the O.L sets the outer end; the O.L '
      'that meets the one staying gets a line on its row alone', (
    tester,
  ) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(
        s1: {2: ('one', 4)},
        spans: const {
          2: InstructionEvent(instructionId: 'ol', length: 3),
          8: InstructionEvent(instructionId: 'ol', length: 2),
        },
      ),
      surface: const Size(1900, 800),
    );
    session.updateTrackRowRangeSelectionByFrame(
      layerId: _se,
      anchorGlobalFrame: 2,
      headGlobalFrame: 5,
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

    final ppf = ppfOf(tester);
    final start = tester.getRect(line('block-move-start'));
    final end = tester.getRect(line('block-move-end'));
    expect(
      (end.center.dx - start.center.dx) / ppf,
      closeTo(4, 1 / 6),
      reason: 'the sound\'s [5,9) — the O.L ends a frame short',
    );
    expect(
      colourOf(tester, line('block-move-end')),
      timelineSelectedFrameBorderColor,
      reason: 'the sound meets nothing on S1',
    );
    final touch = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'block-move-touch-',
          ),
    );
    expect(touch, findsOneWidget, reason: 'the O.L meets the one at 8');
    expect(
      (tester.getRect(touch).center.dx - start.center.dx) / ppf,
      closeTo(3, 1 / 6),
    );
    expect(colourOf(tester, touch), AppColors.snapLine);

    session.rangeMove.endFrameRangeMoveDrag();
    await tester.pump();
    expect(line('block-move-end'), findsNothing);
  });

  testWidgets('⛔a sound the hop sent back to a row outside its band is not '
      'one it carries — it meets a neighbour there, and lights nothing', (
    tester,
  ) async {
    // S1's 'a' hops onto S2, where it lands on 'b': 'b' goes back to S1 on
    // its own frames, beside 'n' — and the band is S2's alone.
    final session = await pumpStoryboardHost(
      tester,
      _project(s1: {2: ('a', 3), 5: ('n', 2)}, s2: {2: ('b', 3)}),
      surface: const Size(1900, 800),
    );
    session.updateTrackRowRangeSelectionByFrame(
      layerId: _se,
      anchorGlobalFrame: 2,
      headGlobalFrame: 4,
      spanRows: [const LayerRowAddress(_se)],
    );
    expect(session.rangeMove.beginTrackRangeMoveDrag(_se), isTrue);
    session.rangeMove.updateFrameRangeMoveDrag(
      frameDelta: 0,
      targetLayerId: _se2,
    );
    await tester.pump();

    expect(
      colourOf(tester, line('block-move-end')),
      timelineSelectedFrameBorderColor,
      reason: '\'a\' meets nothing on S2',
    );
    session.rangeMove.endFrameRangeMoveDrag();
  });
}
