import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';

import '../storyboard_conte_row_probe.dart';
import '../../helpers/storyboard_host.dart';

/// 🐞유저 2026-12-02: 「콘티패널에서 콘티레이어 블록 다른행으로 옮기는거
/// 한칸 옮기고 그 이상으로 안옮겨지는데」 — a block carried on the panels
/// across the conte's rows the way a hand carries it, over each row between,
/// lands on the row under the hand where it is let go, as one carried
/// straight there does (a_block_carried_past_an_open_graph_lands_under_the_
/// hand_test).
const _trackId = TrackId('hop-track');

Layer _row(
  String id,
  String name,
  Map<int, int> blocks, {
  AttachedPlacement? placement,
}) => Layer(
  id: LayerId(id),
  name: name,
  kind: LayerKind.storyboard,
  attachedToLayerId: placement == null ? null : const LayerId('conte'),
  attachedPlacement: placement ?? AttachedPlacement.below,
  attachedMode: AttachedMode.free,
  frames: [
    for (final start in blocks.keys)
      Frame(id: FrameId('$id-$start'), duration: 1),
  ],
  timeline: {
    for (final entry in blocks.entries)
      entry.key: TimelineExposure.drawing(
        FrameId('$id-${entry.key}'),
        length: entry.value,
      ),
  },
);

Project _project() => Project(
  id: const ProjectId('hop-project'),
  name: 'Hop',
  createdAt: DateTime.utc(2026, 12, 2),
  tracks: [
    Track(
      id: _trackId,
      name: 'Video',
      cuts: [
        Cut(
          id: const CutId('cut'),
          name: 'cut',
          duration: 10,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('cel'),
              name: 'A',
              frames: const [],
              timeline: const {},
            ),
            // The rows riding the conte tile the cut, as it does (F-650).
            _row(
              'under',
              'Under',
              {0: 4, 4: 6},
              placement: AttachedPlacement.below,
            ),
            _row('conte', 'Conte', {0: 5, 5: 5}),
            _row(
              'over',
              'Over',
              {0: 4, 4: 6},
              placement: AttachedPlacement.above,
            ),
          ],
        ),
      ],
    ),
  ],
);

StoryboardPanel _panel(WidgetTester tester) =>
    tester.widget<StoryboardPanel>(find.byType(StoryboardPanel));

Map<int, FrameId?> _rowOf(WidgetTester tester, String id) => {
  for (final entry
      in _panel(tester).project.tracks.single.cuts.single.layers
          .firstWhere((layer) => layer.id == LayerId(id))
          .timeline
          .entries)
    entry.key: entry.value.frameId,
};

String _key(int seat) => seat == 0
    ? _trackId.value
    : '${_trackId.value}-conte${seat > 0 ? '+' : ''}$seat';

void main() {
  Future<EditorSessionManager> open(WidgetTester tester) => pumpStoryboardHost(
    tester,
    _project(),
    surface: const Size(1900, 1000),
  );

  /// A mouse drag from seat [from]'s frame [frame], over to seat [to] in
  /// [steps] even steps down (or up) the rows, let go.
  Future<void> carry(
    WidgetTester tester, {
    required int from,
    required int frame,
    required int to,
    int steps = 1,
    int across = 0,
  }) async {
    final start = conteRowRect(tester, _key(from));
    final end = conteRowRect(tester, _key(to));
    final ppf = _panel(tester).pixelsPerFrame;
    final gesture = await tester.startGesture(
      Offset(start.left + frame * ppf + ppf / 2, start.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(Offset(across * ppf, 0));
    await tester.pump();
    final down = (end.center.dy - start.center.dy) / steps;
    for (var step = 0; step < steps; step += 1) {
      await gesture.moveBy(Offset(0, down));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> selectTheFirstBlock(
    WidgetTester tester,
    EditorSessionManager s,
    int seat,
    String id,
  ) async {
    await carry(tester, from: seat, frame: 1, to: seat, across: 1);
    expect(
      conteLayersInTheBand(s).contains(LayerId(id)),
      isTrue,
      reason: '⛔전제',
    );
  }

  /// A mouse drag along seat [seat] from its frame [frame], [across]
  /// frames on in [steps] even steps, let go.
  Future<void> slide(
    WidgetTester tester, {
    required int seat,
    required int frame,
    required int across,
    required int steps,
  }) async {
    final row = conteRowRect(tester, _key(seat));
    final ppf = _panel(tester).pixelsPerFrame;
    final gesture = await tester.startGesture(
      Offset(row.left + frame * ppf + ppf / 2, row.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < steps; step += 1) {
      await gesture.moveBy(Offset(across * ppf / steps, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  // ⛔전제 (same day): along a row the hand's path never mattered — as
  // many steps land where one does.
  for (final steps in [1, 5]) {
    testWidgets('along the upper row in $steps step(s): where one lands', (
      tester,
    ) async {
      final s = await open(tester);
      await selectTheFirstBlock(tester, s, 1, 'over');
      await slide(tester, seat: 1, frame: 2, across: 7, steps: steps);
      expect(_rowOf(tester, 'over'), {
        0: const FrameId('over-4'),
        6: const FrameId('over-0'),
      });
    });

    testWidgets('along the conte in $steps step(s): where one lands', (
      tester,
    ) async {
      final s = await open(tester);
      await selectTheFirstBlock(tester, s, 0, 'conte');
      await slide(tester, seat: 0, frame: 2, across: 6, steps: steps);
      expect(_rowOf(tester, 'conte'), {
        0: const FrameId('conte-5'),
        5: const FrameId('conte-0'),
      });
    });
  }

  for (final steps in [1, 2, 6]) {
    testWidgets('🎯down two rows in $steps step(s): the block lands on the '
        'row under the conte, with that row', (tester) async {
      final s = await open(tester);
      await selectTheFirstBlock(tester, s, 1, 'over');

      await carry(tester, from: 1, frame: 2, to: -1, steps: steps);

      expect(_rowOf(tester, 'over'), {
        0: const FrameId('under-0'),
        4: const FrameId('over-4'),
      });
      expect(_rowOf(tester, 'conte'), {
        0: const FrameId('conte-0'),
        5: const FrameId('conte-5'),
      });
      expect(_rowOf(tester, 'under'), {
        0: const FrameId('over-0'),
        4: const FrameId('under-4'),
      });
    });

    testWidgets('…and up two rows in $steps step(s)', (tester) async {
      final s = await open(tester);
      await selectTheFirstBlock(tester, s, -1, 'under');

      await carry(tester, from: -1, frame: 2, to: 1, steps: steps);

      expect(_rowOf(tester, 'under'), {
        0: const FrameId('over-0'),
        4: const FrameId('under-4'),
      });
      expect(_rowOf(tester, 'over'), {
        0: const FrameId('under-0'),
        4: const FrameId('over-4'),
      });
    });
  }
}
