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
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_double_tap.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';

import '../../helpers/conte_track_fixture.dart';
import '../storyboard_conte_row_probe.dart' show conteRowRect;

/// 🚨A ZOOM STEP BUILDS NO CONTE ROW AGAIN — the timeline row's law (R28
/// #4, `zoom_does_not_rebuild_rows_test.dart`): the zoom reaches the row
/// through its live frame geometry, as a repaint and a relayout.
///
/// 🗣️F-658 (유저 2026-12-08): 「콘티패널 줌 조작할때 낮은줌에서 특히
/// 느리고」 — 🔬Surface Pro 11, the user's OP, the conte view with four big
/// rows (검증 12-08): a zoom step was one UI turn of 55–60 ms at the 95th,
/// and the conte row keyed its memo on the zoom, so every step built every
/// conte row again — its cells, its labels, its pictures' painter.
void main() {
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
              activeCutId: const CutId('cut-1'),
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
              activeCutId: const CutId('C1'),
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
