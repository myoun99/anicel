import 'package:flutter/gestures.dart' show PointerDeviceKind;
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
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_coverage.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/dialogs/rename_frame_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_double_tap.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart'
    show timelineDragPreviewLayerFor;
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge;

import '../../helpers/storyboard_host.dart';
import '../storyboard_conte_row_probe.dart';

/// 🧪I-73 (2026-10-08, measured before the row was built): a cut an O.L
/// arrives into keeps its conte AFTER the のりしろ it owes (F-227) — its
/// conte layer's first panel is keyed that many frames in. The panels'
/// gesture counted from the cut's start and handed that on as the layer's
/// frame, so a sweep over the cut's first panel selected the のりしろ before
/// it, and one over its second panel the first.
///
/// The conte row reads a frame of the track as the frame of the layer it
/// stands on ([conteRowOwnFrameAt]) — for its blocks, its gesture and its
/// band alike. The band is the track's (I-73-cross-cut-sweep): it stands
/// on the track's frames, and what it holds of a cut is read in the cut's
/// own ([conteRowPieces]).
void main() {
  const trackId = 'ol-track';

  Cut cut(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 24,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: [
      Layer(id: LayerId('cel-$id'), name: 'A', frames: const []),
      Layer(
        id: LayerId('sb-$id'),
        name: 'Conte',
        kind: LayerKind.storyboard,
        frames: [
          for (final panel in ['p1', 'p2'])
            Frame(id: FrameId('$panel-$id'), duration: 1),
        ],
        timeline: {
          0: TimelineExposure.drawing(FrameId('p1-$id'), length: 12),
          12: TimelineExposure.drawing(FrameId('p2-$id'), length: 12),
        },
      ),
    ],
  );

  /// Cuts a [0, 24) and b [24, 48), two panels of twelve each, joined by an
  /// O.L over [18, 30): six frames of it are b's のりしろ.
  Future<EditorSessionManager> open(WidgetTester tester) async {
    final session = await pumpStoryboardHost(
      tester,
      Project(
        id: const ProjectId('ol-project'),
        name: 'O.L',
        createdAt: DateTime.utc(2026, 10, 8),
        tracks: [
          Track(
            id: const TrackId(trackId),
            name: 'Video',
            cuts: [cut('a'), cut('b')],
          ),
        ],
      ),
    );
    session.transitions.updateTransitionInstructions({
      18: const InstructionEvent(instructionId: 'ol', length: 12),
    });
    await tester.pumpAndSettle();
    return session;
  }

  StoryboardPanel panel(WidgetTester tester) =>
      tester.widget<StoryboardPanel>(find.byType(StoryboardPanel));

  Offset contePoint(WidgetTester tester, int globalFrame) {
    final rect = conteRowRect(tester, trackId);
    return Offset(
      rect.left + (globalFrame + 0.5) * panel(tester).pixelsPerFrame,
      rect.center.dy,
    );
  }

  Future<void> sweep(WidgetTester tester, int from, int to) async {
    final gesture = await tester.startGesture(
      contePoint(tester, from),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(contePoint(tester, to));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Layer conteOf(EditorSessionManager session, String cutId) => session
      .repository
      .requireProject()
      .tracks
      .single
      .cuts
      .firstWhere((cut) => cut.id == CutId(cutId))
      .layers
      .firstWhere((layer) => layer.kind == LayerKind.storyboard);

  testWidgets('⛔전제: the arriving cut\'s conte begins six frames into its '
      'row', (tester) async {
    final session = await open(tester);

    expect(storyboardConteStart(conteOf(session, 'a').timeline), 0);
    expect(storyboardConteStart(conteOf(session, 'b').timeline), 6);
  });

  testWidgets('the row draws the arriving cut\'s panels from the cut\'s '
      'own start', (tester) async {
    await open(tester);

    expect(conteRowBlocks(tester, trackId), {0: 12, 12: 12, 24: 12, 36: 12});
  });

  testWidgets('🚨a sweep over the arriving cut\'s first panel selects THAT '
      'panel — in the row\'s own frames, past the のりしろ', (tester) async {
    final session = await open(tester);

    await sweep(tester, 26, 28);

    final band = session.trackFrameRangeSelection.value!;
    expect(
      (band.startFrame, band.endFrameExclusive),
      (24, 36),
      reason: 'the first panel, as the row draws it',
    );
    expect(
      session.rangeSelections.selectionBlocksToDeleteByLayer(),
      {
        const LayerId('sb-b'): [6],
      },
      reason: '↩️[0, 6): the のりしろ before the panel under the pointer',
    );
  });

  testWidgets('🚨…and one over its second panel, the second', (tester) async {
    final session = await open(tester);

    await sweep(tester, 38, 39);

    final band = session.trackFrameRangeSelection.value!;
    expect((band.startFrame, band.endFrameExclusive), (36, 48));
    expect(session.rangeSelections.selectionBlocksToDeleteByLayer(), {
      const LayerId('sb-b'): [18],
    });
  });

  // I-237: a front edge pulled forward takes the panels it passes — and the
  // のりしろ before the first is none of them.
  testWidgets('its second panel\'s front edge, pulled forward past the first, '
      'stops where the conte starts', (tester) async {
    final session = await open(tester);
    session.selectCut(const CutId('b'));
    final conte = conteOf(session, 'b');
    expect(conte.timeline[18]?.isDrawing, isTrue, reason: '⛔premise');

    session.edgeDrag.beginExposureEdgeDrag(
      layerId: conte.id,
      blockStartIndex: 18,
      edge: TimelineBlockEdge.start,
    );
    session.edgeDrag.updateExposureEdgeDrag(-99);
    final shown = timelineDragPreviewLayerFor(
      session.dragPreview.value,
      conte.id,
    )!;
    expect(storyboardConteStart(shown.timeline), 6, reason: 'in the hand');
    session.edgeDrag.endExposureEdgeDrag();
    await tester.pumpAndSettle();

    final after = conteOf(session, 'b');
    expect(storyboardConteStart(after.timeline), 6);
    expect(after.timeline[6]?.frameId, const FrameId('p2-b'));
    expect(after.timeline[6]?.length, 24);
  });

  testWidgets('the band stands over the panel that was swept', (tester) async {
    await open(tester);
    final row = conteRowRect(tester, trackId);
    final ppf = panel(tester).pixelsPerFrame;
    // A boundary is where the frame axis lays it (F-220) — the conte opens
    // between whole pixels (F-403's 40%).
    double edge(int frame) => timelineFrameEdge(frame, ppf);
    Rect band() => tester.getRect(
      find.byKey(const ValueKey<String>('storyboard-frame-range-selection')),
    );

    // The first panel, [6, 18) of the row: BOTH its ends lie inside the
    // cut, so neither is the cut's edge standing in for it.
    await sweep(tester, 26, 28);
    expect(band().left, moreOrLessEquals(row.left + edge(24)));
    expect(
      band().width,
      moreOrLessEquals(edge(36) - edge(24)),
      reason: 'it ends where the second panel begins, not a のりしろ later',
    );

    await sweep(tester, 38, 39);
    expect(band().left, moreOrLessEquals(row.left + edge(36)));
    expect(band().width, moreOrLessEquals(edge(48) - edge(36)));
  });

  // ↩️The cell that opened was the one the のりしろ before it: the
  // storyboard's seek left the session that far short of the row's own
  // frame (🧪2026-10-08: the name landed on the first panel). The seek
  // counts the cut's own frames now (I-73-ol-index-space).
  testWidgets('🚨a double click on the arriving cut\'s second panel opens '
      'THAT panel\'s name — the cell at the row\'s own frame', (tester) async {
    TimelineDoubleTapGate.reset();
    final session = await open(tester);

    final at = contePoint(tester, 38);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(find.byType(RenameFrameDialog), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('rename-frame-text-field')),
      'B2',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('rename-frame-ok-button')),
    );
    await tester.pumpAndSettle();

    final row = conteOf(session, 'b');
    expect(row.frameById(const FrameId('p2-b'))?.name, 'B2');
    expect(row.frameById(const FrameId('p1-b'))?.name, isNot('B2'));
    expect(
      session.storyboardStandingRow,
      LayerRowAddress(trackConteRowId(const TrackId(trackId))),
    );
  });

  testWidgets('a press inside the selection is inside it: a drag from the '
      'selected panel slides the panels', (tester) async {
    final session = await open(tester);
    await sweep(tester, 26, 28);

    // From the first panel past the middle of the second.
    await sweep(tester, 27, 44);

    final row = conteOf(session, 'b');
    expect(
      [
        for (final entry in row.timeline.entries)
          if (!entry.value.ghost) (entry.key, entry.value.frameId!.value),
      ],
      [(6, 'p2-b'), (18, 'p1-b')],
      reason: 'the two panels traded places, as on any cut',
    );
  });
}
