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
import '../timeline/timeline_cell_probe.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🐞검증/서피스 (2026-12-03 02:5x, card
/// a-conte-block-dragged-to-another-row-moves-one-row-only): a one-cell
/// block carried off a free row onto the conte becomes a panel of the cut —
/// it runs to the next division, the first back to the conte's start (the
/// covering grammar) — and the band that carried it stood over its first
/// cell alone: half a block, and a press on the panel's frame 5 swept a new
/// band instead of carrying it. Let go, the band stands on the blocks it
/// moved as the write laid them, on the panels as on the timeline.
const _trackId = TrackId('hop-track');

Layer _row(
  String id,
  Map<int, int> blocks, {
  AttachedPlacement? placement,
}) => Layer(
  id: LayerId(id),
  name: id,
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

/// One cut of 24: the conte one panel, two free rows above it — the top
/// one holding a one-cell block at [at] among blocks tiling the rest of the
/// cut, as a row riding the conte does (F-650), the one under it empty.
Project _project({int at = 0}) => Project(
  id: const ProjectId('hop-project'),
  name: 'Hop',
  createdAt: DateTime.utc(2026, 12, 3),
  tracks: [
    Track(
      id: _trackId,
      name: 'Video',
      cuts: [
        Cut(
          id: const CutId('cut'),
          name: 'cut',
          duration: 24,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('cel'),
              name: 'A',
              frames: const [],
              timeline: const {},
            ),
            _row('conte', {0: 24}),
            _row('over1', {}, placement: AttachedPlacement.above),
            _row('over2', {
              if (at > 0) 0: at,
              at: 1,
              at + 1: 23 - at,
            }, placement: AttachedPlacement.above),
          ],
        ),
      ],
    ),
  ],
);

Map<int, String> _rowOf(EditorSessionManager s, String id) => {
  for (final entry
      in s.repository
          .requireProject()
          .tracks
          .single
          .cuts
          .single
          .layers
          .firstWhere((layer) => layer.id == LayerId(id))
          .timeline
          .entries)
    entry.key: '${entry.value.frameId?.value}/${entry.value.length}',
};

String _key(int seat) => seat == 0
    ? _trackId.value
    : '${_trackId.value}-conte${seat > 0 ? '+' : ''}$seat';

void main() {
  group('on the panels', () {
    Future<(EditorSessionManager, double)> open(
      WidgetTester tester, {
      int at = 0,
    }) async {
      final s = await pumpStoryboardHost(
        tester,
        _project(at: at),
        surface: const Size(1900, 1000),
        pixelsPerFrame: 40,
      );
      return (
        s,
        tester.widget<StoryboardPanel>(find.byType(StoryboardPanel))
            .pixelsPerFrame,
      );
    }

    /// The Surface's hand: a mouse down at [frame] of seat [from], [across]
    /// frames along and then over to seat [to], four steps each, let go.
    Future<void> drag(
      WidgetTester tester,
      double ppf, {
      required int from,
      required double frame,
      required int to,
      double across = 0,
    }) async {
      final start = conteRowRect(tester, _key(from));
      final end = conteRowRect(tester, _key(to));
      final hand = await tester.startGesture(
        Offset(start.left + frame * ppf, start.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var step = 0; step < 4; step += 1) {
        await hand.moveBy(Offset(across * ppf / 4, 0));
        await tester.pump();
      }
      for (var step = 0; step < 4; step += 1) {
        await hand.moveBy(Offset(0, (end.center.dy - start.center.dy) / 4));
        await tester.pump();
      }
      await hand.up();
      await tester.pumpAndSettle();
    }

    ({int start, int end})? band(EditorSessionManager s) => switch (s
        .trackFrameRangeSelection
        .value) {
      final band? => (start: band.startFrame, end: band.endFrameExclusive),
      null => null,
    };

    testWidgets('🎯carried onto the conte, the band stands on the panel the '
        'block became — and carries it on from its frame 5', (tester) async {
      final (s, ppf) = await open(tester);
      // The Surface's band: a half-cell slide inside the block.
      await drag(tester, ppf, from: 2, frame: 0.3, to: 2, across: 0.5);
      expect(band(s), (start: 0, end: 1), reason: '⛔premise: the block');

      await drag(tester, ppf, from: 2, frame: 0.5, to: 0);
      expect(_rowOf(s, 'conte'), {0: 'over2-0/24'}, reason: '⛔premise');
      expect(conteLayersInTheBand(s), [const LayerId('conte')]);
      expect(band(s), (start: 0, end: 24));

      await drag(tester, ppf, from: 0, frame: 5.5, to: 1);
      expect(_rowOf(s, 'over1'), {0: 'over2-0/24'}, reason: 'carried, not '
          'swept');
    });

    testWidgets('…from the middle of the cut too: the panel reaches back to '
        'the conte\'s start, and so does the band', (tester) async {
      final (s, ppf) = await open(tester, at: 5);
      await drag(tester, ppf, from: 2, frame: 5.3, to: 2, across: 0.5);
      expect(band(s), (start: 5, end: 6), reason: '⛔premise: the block');

      await drag(tester, ppf, from: 2, frame: 5.5, to: 0);
      expect(_rowOf(s, 'conte'), {0: 'over2-5/24'}, reason: '⛔premise');
      expect(band(s), (start: 0, end: 24));
    });
  });

  testWidgets('on the timeline, the same rows in the cut: the band stands '
      'on the panel the block became', (tester) async {
    final s = await pumpTimelineHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
      pixelsPerFrame: 40,
    );
    Future<void> drag(String from, double frame, String to, double across)
    async {
      final start = timelineCellCenter(tester, from, 0);
      final end = timelineCellCenter(tester, to, 0);
      final hand = await tester.startGesture(
        Offset(start.dx - 20 + frame * 40, start.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var step = 0; step < 4; step += 1) {
        await hand.moveBy(Offset(across * 10, 0));
        await tester.pump();
      }
      for (var step = 0; step < 4; step += 1) {
        await hand.moveBy(Offset(0, (end.dy - start.dy) / 4));
        await tester.pump();
      }
      await hand.up();
      await tester.pumpAndSettle();
    }

    await drag('over2', 0.3, 'over2', 0.5);
    final picked = s.frameRangeSelection.value;
    expect(
      (picked?.startIndex, picked?.endIndexExclusive),
      (0, 1),
      reason: '⛔premise: the block',
    );

    await drag('over2', 0.5, 'conte', 0);
    expect(_rowOf(s, 'conte'), {0: 'over2-0/24'}, reason: '⛔premise');
    final landed = s.frameRangeSelection.value;
    expect(landed?.spanLayerIds, [const LayerId('conte')]);
    expect((landed?.startIndex, landed?.endIndexExclusive), (0, 24));
  });
}
