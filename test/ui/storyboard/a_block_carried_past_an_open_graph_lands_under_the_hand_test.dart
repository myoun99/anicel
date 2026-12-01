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
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../storyboard_conte_row_probe.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';

/// 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
/// 그림교체라던가 가능하게. 제발 이런거 별개규칙 만들지않고 통일」 — a
/// block carried off its row on the panels lands on the row under the hand,
/// as on the timeline, and trades pictures there. A cut of three seats —
/// a row riding over the conte, the conte, a row riding under it — with the
/// upper row's lanes and its graph open between it and the conte: the
/// graph's room is no row (I-89 ③). ↩️The move counted every row as tall as
/// the one pressed, so a block carried past the graph onto the conte traded
/// with the row under the conte — with two seats only, the end row cut the
/// count short and the conte took it, as if right.
const _trackId = TrackId('graph-track');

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
  // Free: each keeps its own timing, and a block carried onto another row
  // trades pictures with it.
  attachedMode: AttachedMode.free,
  frames: [
    for (final start in blocks.keys)
      Frame(id: FrameId('$id-$start'), duration: 1, strokes: const []),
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
  id: const ProjectId('graph-project'),
  name: 'Graph',
  createdAt: DateTime.utc(2026, 12, 1),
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
            // A row riding below its base stands before it in the stack.
            _row(
              'under',
              'Under',
              {0: 4, 4: 3},
              placement: AttachedPlacement.below,
            ),
            _row('conte', 'Conte', {0: 5, 5: 5}),
            _row(
              'over',
              'Over',
              {0: 4, 4: 3},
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

/// [id]'s blocks, frame ids by start.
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
  /// The panels with the upper row's lanes and its graph open under it.
  Future<EditorSessionManager> open(WidgetTester tester) async {
    final s = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 1000),
    );
    s.layerSwitches.toggleLayerLanes(const LayerId('over'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.named(
        'storyboard-lane-group-graph-'
        '${trackConteRowId(_trackId, seat: 1).value}-'
        '${transformGroupHeaderLane.laneId}',
      ),
    );
    await tester.pumpAndSettle();
    final over = conteRowRect(tester, _key(1));
    final conte = conteRowRect(tester, _key(0));
    final under = conteRowRect(tester, _key(-1));
    expect(
      conte.top - over.bottom,
      greaterThan(3 * over.height),
      reason: '⛔전제: lanes and an open graph between the upper row and '
          'the conte',
    );
    expect(under.top, greaterThanOrEqualTo(conte.bottom - 0.5));
    return s;
  }

  /// A mouse drag from the upper row's frame [from], [across] frames on
  /// and then down to [to]'s middle, let go.
  Future<void> drag(
    WidgetTester tester, {
    required int from,
    required int across,
    required Rect? to,
  }) async {
    final over = conteRowRect(tester, _key(1));
    final ppf = _panel(tester).pixelsPerFrame;
    final gesture = await tester.startGesture(
      Offset(over.left + from * ppf + ppf / 2, over.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(Offset(across * ppf, 0));
    await tester.pump();
    if (to != null) {
      await gesture.moveBy(Offset(0, to.center.dy - over.center.dy));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// The upper row's first block, [0,4), selected — swept inside it.
  Future<void> selectTheFirstBlock(
    WidgetTester tester,
    EditorSessionManager s,
  ) async {
    await drag(tester, from: 1, across: 1, to: null);
    expect(
      s.frameRangeSelection.value?.coversLayer(const LayerId('over')),
      isTrue,
      reason: '⛔전제',
    );
  }

  testWidgets('a block carried down past the open graph onto the conte '
      'trades with the conte — the row under the hand', (tester) async {
    final s = await open(tester);
    await selectTheFirstBlock(tester, s);

    await drag(
      tester,
      from: 2,
      across: 0,
      to: conteRowRect(tester, _key(0)),
    );

    // The blocks trade with their lengths, as a carry onto the conte with
    // the lanes alone open does (a_row_riding_the_conte_hangs_its_blocks_
    // edges_test).
    expect(_rowOf(tester, 'over'), {
      0: const FrameId('conte-0'),
      5: const FrameId('over-4'),
    });
    expect(_rowOf(tester, 'conte'), {
      0: const FrameId('over-0'),
      5: const FrameId('conte-5'),
    });
    expect(_rowOf(tester, 'under'), {
      0: const FrameId('under-0'),
      4: const FrameId('under-4'),
    });
  });

  testWidgets('…and on onto the row under the conte, with that row', (
    tester,
  ) async {
    final s = await open(tester);
    await selectTheFirstBlock(tester, s);

    await drag(
      tester,
      from: 2,
      across: 0,
      to: conteRowRect(tester, _key(-1)),
    );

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
}
