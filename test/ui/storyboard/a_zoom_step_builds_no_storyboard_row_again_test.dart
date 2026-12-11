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
import 'package:anicel/src/models/layer_section_defaults.dart'
    show transitionLayerIdForTrack;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart'
    show TimelineActionToolbar;
import 'package:anicel/src/ui/timeline/timeline_view_cluster.dart'
    show TimelineViewCluster;
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_double_tap.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_se_row_visual.dart'
    show SePaperSpan;

import '../../helpers/conte_track_fixture.dart';
import '../storyboard_conte_row_probe.dart' show conteRowRect;

/// 🚨A ZOOM STEP BUILDS NO STORYBOARD ROW AGAIN — the timeline row's law
/// (R28 #4, `zoom_does_not_rebuild_rows_test.dart`): the zoom reaches the
/// row through its live frame geometry, as a repaint and a relayout.
///
/// 🗣️F-658 (유저 2026-12-08): 「콘티패널 줌 조작할때 낮은줌에서 특히
/// 느리고」 — 🔬Surface Pro 11, the user's OP, the conte view with four big
/// rows (검증 12-08): a zoom step was one UI turn of 55–60 ms at the 95th,
/// and the conte, transition and cut rows keyed their memos on the zoom, so
/// every step built every one of them again.
///
/// ⚠️The camera row builds its keys for the window of frames the view
/// reaches, and a zoom moves those frames — they are built again for the
/// window they reach, as a scroll across a bucket builds them. The S rows
/// pick theirs by what the window reaches, and a step that brings no sound
/// in builds none (the_s_row_builds_what_its_window_reaches_test).
void main() {
  testWidgets('a zoom step through the listenable reaches the panel and the '
      'bar\'s readout, and builds neither the tab\'s bar nor the panel '
      'again (UI-R6 #4, the timeline tab\'s zoom scoping; F-658)', (
    tester,
  ) async {
    final session = EditorSessionManager(initialProject: conteTrackProject());
    addTearDown(session.dispose);
    final zoom = ValueNotifier<double>(12);
    addTearDown(zoom.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoryboardTabHost(
            session: session,
            rail: TabRailWiring.of(session),
            pixelsPerFrame: zoom.value,
            pixelsPerFrameListenable: zoom,
            onPixelsPerFrameChanged: (value) => zoom.value = value,
            rulerView: FrameRulerView.frames,
            onRulerViewChanged: (_) {},
            thumbnails: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final cells = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is TimelineRowCellsPainter,
    );
    double panelZoom() =>
        (tester.widget<CustomPaint>(cells.first).painter!
                as TimelineRowCellsPainter)
            .geometry
            .value
            .frameCellExtent;
    double readout() =>
        tester.widget<TimelineViewCluster>(find.byType(TimelineViewCluster))
            .pixelsPerFrame;
    expect(panelZoom(), 12, reason: '⛔전제');
    final toolbarBefore = tester.widget(find.byType(TimelineActionToolbar));
    final panelBefore = tester.widget(find.byType(StoryboardPanel));

    zoom.value = 7;
    await tester.pump();

    expect(panelZoom(), 7, reason: 'the panel follows the zoom listenable');
    expect(readout(), 7, reason: 'and so does the bar\'s readout');
    expect(
      tester.widget(find.byType(TimelineActionToolbar)),
      same(toolbarBefore),
      reason: 'a zoom step builds the host and its bar again nowhere',
    );
    expect(
      tester.widget(find.byType(StoryboardPanel)),
      same(panelBefore),
      reason: 'nor the panel: it hears its place\'s zoom itself',
    );
  });

  testWidgets('a zoom step hands the transition and cut rows back as they '
      'were, their spans laid at the new zoom', (tester) async {
    final zoom = ValueNotifier<double>(12);
    addTearDown(zoom.dispose);
    final project = conteTrackProject();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<double>(
            valueListenable: zoom,
            builder: (_, pixelsPerFrame, _) => StoryboardPanel(
              project: project,
              stoodCut: ValueNotifier<CutId?>(const CutId('cut-1')),
              rulerView: FrameRulerView.frames,
              pixelsPerFrame: pixelsPerFrame,
            ),
          ),
        ),
      ),
    );
    final fade = find.byKey(
      ValueKey<String>(
        'storyboard-transition-paper-'
        '${transitionLayerIdForTrack(conteTrackId)}-6',
      ),
    );
    final cuts = find.byKey(
      ValueKey<String>('storyboard-cut-blocks-${conteTrackId.value}'),
    );
    final fadeBefore = tester.widget(fade);
    final cutsBefore = tester.widget(cuts);
    expect(
      tester.getSize(fade).width,
      3 * 12,
      reason: '⛔전제: the fade [6, 9) at the zoom it opened at',
    );

    zoom.value = 7;
    await tester.pump();

    expect(tester.widget(fade), same(fadeBefore), reason: 'transition row');
    expect(tester.widget(cuts), same(cutsBefore), reason: 'cut row');
    expect(
      tester.getSize(fade).width,
      3 * 7,
      reason: 'not vacuous: the fade is laid at the new zoom',
    );
    expect(
      tester
          .widget<SePaperSpan>(
            find.descendant(of: fade, matching: find.byType(SePaperSpan)),
          )
          .frameCellExtent,
      7,
      reason: 'and its paper ruled at it — its frame lines and its corners',
    );
  });

  testWidgets('a zoom step hands the conte row back as it was, its cells '
      'drawn at the new zoom', (tester) async {
    final zoom = ValueNotifier<double>(12);
    addTearDown(zoom.dispose);
    final project = conteTrackProject();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<double>(
            valueListenable: zoom,
            builder: (_, pixelsPerFrame, _) => StoryboardPanel(
              project: project,
              stoodCut: ValueNotifier<CutId?>(const CutId('cut-1')),
              rulerView: FrameRulerView.frames,
              pixelsPerFrame: pixelsPerFrame,
            ),
          ),
        ),
      ),
    );
    final cells = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is TimelineRowCellsPainter,
    );
    TimelineRowCellsPainter conteCells() =>
        tester.widget<CustomPaint>(cells).painter! as TimelineRowCellsPainter;
    final before = tester.widget<CustomPaint>(cells);
    expect(
      conteCells().geometry.value.frameCellExtent,
      12,
      reason: '⛔전제: the row drawn at the zoom it opened at',
    );

    zoom.value = 7;
    await tester.pump();

    expect(
      tester.widget<CustomPaint>(cells),
      same(before),
      reason: 'the row was not built again',
    );
    expect(
      conteCells().geometry.value.frameCellExtent,
      7,
      reason: 'not vacuous: its cells are drawn at the new zoom',
    );
  });

  testWidgets('kept across a zoom step to cells under a pixel, the row\'s '
      'double tap aims by the pixel at the zoom it stands at '
      '(「1px 보다 좁은 칸은 같은 픽셀이면 같은 칸」)', (tester) async {
    TimelineDoubleTapGate.reset();
    addTearDown(TimelineDoubleTapGate.reset);
    final zoom = ValueNotifier<double>(12);
    addTearDown(zoom.dispose);
    final edits = <int>[];
    const track = TrackId('t');
    final project = Project(
      id: const ProjectId('p'),
      name: 'P',
      createdAt: DateTime.utc(2026, 12, 8),
      tracks: [
        Track(
          id: track,
          name: 'V',
          cuts: [
            Cut(
              id: const CutId('C1'),
              name: 'C1',
              duration: 400,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: [
                Layer(
                  id: const LayerId('sb'),
                  name: 'SB',
                  kind: LayerKind.storyboard,
                  frames: [Frame(id: const FrameId('panel'), duration: 1)],
                  timeline: {
                    0: const TimelineExposure.drawing(
                      FrameId('panel'),
                      length: 400,
                    ),
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<double>(
            valueListenable: zoom,
            builder: (_, pixelsPerFrame, _) => StoryboardPanel(
              project: project,
              stoodCut: ValueNotifier<CutId?>(const CutId('C1')),
              pixelsPerFrame: pixelsPerFrame,
              thumbnails: null,
              onEditConteBlock: (_, _, frame) => edits.add(frame),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    zoom.value = 1 / 8;
    await tester.pumpAndSettle();

    // 20.1 and 20.8 are frames 160 and 166; the pixel's middle is 164.
    final origin = conteRowRect(tester, track.value).topLeft;
    await tester.tapAt(origin + const Offset(20.1, 12));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(origin + const Offset(20.8, 12));
    await tester.pump(const Duration(milliseconds: 700));

    expect(edits, [164]);
  });
}
