import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/storyboard_host.dart';
import '../storyboard_conte_row_probe.dart';

/// 🗣️I-73-cross-cut-sweep-Q5 (유저 2026-12-02 → a): 「경계 자리 그대로 나눠
/// 넣는다」 — a clip replacing a band over two cuts' conte goes into each
/// cut as many of its cells as the band covers there, the last cut the
/// rest; a block across the boundary is cut in two there.
const _track = 'split-track';

Layer _conte(String cut, Map<int, int> panels) => Layer(
  id: LayerId('$cut-conte'),
  name: 'conte',
  kind: LayerKind.storyboard,
  frames: [
    for (final start in panels.keys)
      Frame(id: FrameId('$cut-$start'), duration: 1, strokes: const []),
  ],
  timeline: {
    for (final MapEntry(key: start, value: length) in panels.entries)
      start: TimelineExposure.drawing(FrameId('$cut-$start'), length: length),
  },
);

/// Cut one: panels of three and five; cut two: two of four.
Project _project() => Project(
  id: const ProjectId('split-project'),
  name: 'Split',
  createdAt: DateTime.utc(2026, 12, 2),
  tracks: [
    Track(
      id: const TrackId(_track),
      name: 'Video',
      cuts: [
        for (final (id, panels) in [
          ('one', {0: 3, 3: 5}),
          ('two', {0: 4, 4: 4}),
        ])
          Cut(
            id: CutId(id),
            name: id,
            duration: 8,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [_conte(id, panels)],
          ),
      ],
    ),
  ],
);

Cut _cut(EditorSessionManager session, String id) => session.repository
    .requireProject()
    .tracks
    .single
    .cuts
    .firstWhere((cut) => cut.id == CutId(id));

/// The cut's conte as `{start: 'cel/length'}`, in its own frames.
Map<int, String> _panels(EditorSessionManager session, String cut) => {
  for (final MapEntry(:key, :value)
      in _cut(session, cut).layers.single.timeline.entries)
    if (!value.ghost) key: '${value.frameId!.value}/${value.length}',
};

/// [panels]' starts, each with its block's length.
List<(int, String)> _lengthsOf(Map<int, String> panels) => [
  for (final MapEntry(:key, :value) in panels.entries)
    (key, value.split('/').last),
];

void main() {
  double ppf(WidgetTester tester) =>
      tester.widget<StoryboardPanel>(find.byType(StoryboardPanel)).pixelsPerFrame;

  /// A mouse sweep on the conte row from the track's frame [from] to [to].
  Future<void> sweep(WidgetTester tester, int from, int to) async {
    final rect = conteRowRect(tester, _track);
    Offset at(int frame) =>
        Offset(rect.left + (frame + 0.5) * ppf(tester), rect.center.dy);
    final gesture = await tester.startGesture(
      at(from),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(at(to));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// Cut one's whole conte copied, then a band swept over its second panel
  /// and cut two's first.
  Future<EditorSessionManager> copiedThenSwept(WidgetTester tester) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    // From inside the last panel: a press on a block's first frame takes
    // its lead edge.
    await sweep(tester, 6, 1);
    final copied = session.trackFrameRangeSelection.value;
    expect(
      (copied?.startFrame, copied?.endFrameExclusive),
      (0, 8),
      reason: '⛔전제: the band holds cut one\'s conte',
    );
    StoryboardToolbarPanelContext(session).copyFrame();
    await sweep(tester, 10, 5);
    final band = session.trackFrameRangeSelection.value;
    expect(
      (band?.startFrame, band?.endFrameExclusive),
      (3, 12),
      reason: '⛔전제: five cells of cut one, four of cut two',
    );
    expect(
      conteLayersInTheBand(session),
      {const LayerId('one-conte'), const LayerId('two-conte')},
      reason: '⛔전제',
    );
    return session;
  }

  testWidgets('🎯an independent paste: cut one takes the clip\'s first five '
      'cells, cut two the rest — the five-cell panel cut at the boundary', (
    tester,
  ) async {
    final session = await copiedThenSwept(tester);
    final pasted = StoryboardToolbarPanelContext(session);
    expect(pasted.canPasteIndependentFrame, isTrue, reason: 'LIVENESS');
    pasted.pasteIndependentFrame();
    await tester.pumpAndSettle();

    final one = _panels(session, 'one');
    final two = _panels(session, 'two');
    expect(
      _lengthsOf(one),
      [(0, '3'), (3, '3'), (6, '2')],
      reason: 'its own first panel, then the clip\'s three and the first two '
          'of its five',
    );
    expect(
      _lengthsOf(two),
      [(0, '3'), (3, '4')],
      reason: 'the five-cell panel\'s last three, then its own second panel',
    );
    expect(one[0], 'one-0/3', reason: 'cut one\'s own first panel stays');
    expect(two[3], 'two-4/4', reason: 'cut two\'s own second panel stays');
    final minted = {
      for (final cel in [one[3], one[6], two[0]]) cel!.split('/').first,
    };
    expect(minted, hasLength(3), reason: 'a drawing of its own each');
    expect(
      minted.intersection({'one-0', 'one-3'}),
      isEmpty,
      reason: 'an independent paste mints its drawings',
    );
    expect(_cut(session, 'one').duration, 8, reason: 'five cells for five');
    expect(_cut(session, 'two').duration, 7, reason: 'three for four');
  });

  testWidgets('one undo puts both cuts back', (tester) async {
    final session = await copiedThenSwept(tester);
    StoryboardToolbarPanelContext(session).pasteIndependentFrame();
    await tester.pumpAndSettle();
    expect(_cut(session, 'two').duration, 7, reason: '⛔전제: it pasted');

    session.undo();
    await tester.pumpAndSettle();

    expect(_panels(session, 'one'), {0: 'one-0/3', 3: 'one-3/5'});
    expect(_panels(session, 'two'), {0: 'two-0/4', 4: 'two-4/4'});
    expect(_cut(session, 'two').duration, 8);
  });
}
