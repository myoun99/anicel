import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerMarkColor;
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/timeline/timeline_row_run_labels_painter.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';
import 'tile_store_idle.dart';
import 'timeline_cell_probe.dart';

/// 🗣️cut-blocks-need-a-line-between-them ② (검증/서피스 2026-12-03, 150%):
/// 「맞닿은 두 프레임 블록 … 391% 에서는 FDFBF5 + CECDC8 두 픽셀」. Measured
/// the same day with the engine open — its tiles baked and laid on the
/// screen it shows: where a block's edge falls between device pixels, the
/// paper stood on the grid (a60d16a26) and its grips did not, their legs
/// smeared over two columns. A grip is its paper's corner, inked (F-604): it
/// stands by the paper's own coordinate and rounding, its leg in the one
/// device column the paper's edge leaves — the end grip's in the block
/// before the edge, up its near half; the start grip's in the block after
/// it, down its far half.
void main() {
  setUpAll(openAppGpuEngine);
  const mark = LayerMark(process: LayerProcess.finish);
  final paper = layerMarkColor(mark).toARGB32() & 0xFFFFFF;

  Layer rowOf(String id) => Layer(
    id: LayerId(id),
    name: id.toUpperCase(),
    mark: mark,
    frames: [
      for (var cel = 0; cel < 6; cel += 1)
        Frame(id: FrameId('$id-$cel'), duration: 1),
    ],
    timeline: {
      for (var cel = 0; cel < 6; cel += 1)
        cel * 3: TimelineExposure.drawing(FrameId('$id-$cel'), length: 3),
    },
  );

  Project film() => Project(
    id: const ProjectId('grips'),
    name: 'Grips',
    createdAt: DateTime.utc(2026, 12, 3),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'V',
        cuts: [
          Cut(
            id: const CutId('c'),
            name: 'C',
            duration: 18,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [for (var row = 0; row < 3; row += 1) rowOf('r$row')],
          ),
        ],
      ),
    ],
  );

  for (final ratio in [1.25, 1.5, 1.75]) {
    for (final zoom in [24.0, 29.9328, 17.2, 11.3]) {
      testWidgets('at $ratio, $zoom px a frame', (tester) async {
        tester.view.devicePixelRatio = ratio;
        addTearDown(tester.view.resetDevicePixelRatio);
        final session = inkEveryCel(
          EditorSessionManager(initialProject: film()),
        );
        addTearDown(session.dispose);
        await pumpTimelineHostOn(
          tester,
          session,
          surface: const Size(1200, 500),
          pixelsPerFrame: zoom,
        );
        final store = TimelineGridTileStore.instance;
        for (var turn = 0; turn < 8; turn += 1) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tileStoreIdle(store, tester: tester);
          await tester.pump();
        }
        final painter = timelineRowCellsPainterFor(
          tester,
          'r1',
          prefix: 'timeline',
        );
        final row = tester.getRect(find.named('timeline-row-cells-r1'));
        final numbersPaint = find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint &&
              switch (widget.foregroundPainter) {
                TimelineRowRunLabelsPainter(:final layer) =>
                  layer.id == const LayerId('r1'),
                _ => false,
              },
        );
        final numbers =
            tester.widget<CustomPaint>(numbersPaint).foregroundPainter!
                as TimelineRowRunLabelsPainter;
        final numbersAt = tester.getTopLeft(numbersPaint);
        RenderRepaintBoundary? boundary;
        for (
          RenderObject? up = tester.renderObject(find.byType(Scaffold).first);
          up != null && boundary == null;
          up = up.parent
        ) {
          if (up is RenderRepaintBoundary) {
            boundary = up;
          }
        }
        final shot = (await tester.runAsync(() async {
          final image = await boundary!.toImage(pixelRatio: ratio);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            return (bytes: bytes!, width: image.width);
          } finally {
            image.dispose();
          }
        }))!;
        final origin = (boundary! as RenderBox).localToGlobal(Offset.zero);
        int at(int x, int y) {
          final i = (y * shot.width + x) * 4;
          return (shot.bytes.getUint8(i) << 16) |
              (shot.bytes.getUint8(i + 1) << 8) |
              shot.bytes.getUint8(i + 2);
        }

        String hex(Iterable<int> colors) =>
            colors.map((c) => c.toRadixString(16).padLeft(6, '0')).join(' ');
        // One colour give or take a level of blending: what the raster's
        // own anti-aliasing leaves beside an edge, not a grip half off it.
        bool near(int a, int b) => [16, 8, 0].every(
          (shift) => ((a >> shift & 0xFF) - (b >> shift & 0xFF)).abs() <= 8,
        );
        for (final frame in [3, 6, 9, 12, 15]) {
          final edge =
              (row.left + painter.cellRectFor(frame).left - origin.dx) * ratio;
          // The paper's edge on the grid (timelineFrameEdgeOnTheGrid): the
          // column the block after it begins on.
          final column = edge.round();
          // 🚨The block before the edge writes its length at the far end of
          // its last cell (R10, I-43: 「코마 number at the far end of the last
          // one」, the grips in the two corners nothing else uses) — beside
          // the start grip's leg, across the edge, at the paper's foot. Its
          // letters are the platform's own: at 11.3 px a frame they came a
          // column nearer the edge on the Linux CI (PR 1510: 5f5152 d4a7a2 —
          // the number's ink, read as a grip run over). So across the start
          // grip the paper is read above the number's box.
          final number = numbers.runLabels().firstWhere(
            (label) => label.endIndexExclusive == frame,
          );
          final box = numbers.boxOf(number).shift(numbersAt - origin);
          final numberTop = (box.top * ratio).floor();
          // ⛔전제: the box is where the number's ink is — some inside it,
          // none on the paper just above it (two rows up, past a row of
          // anti-aliasing) — or a box laid apart from the paint would send
          // the read above it onto the letters again.
          final boxLeft = (box.left * ratio).ceil() + 1;
          final boxRight = (box.right * ratio).floor() - 1;
          final inked = [
            for (var x = boxLeft; x <= boxRight; x++)
              for (
                var y = numberTop + 2;
                y <= (box.bottom * ratio).floor() - 2;
                y++
              )
                !near(at(x, y), paper),
          ];
          expect(inked, contains(true), reason: '⛔전제: the number is inked');
          final aboveIt = [
            for (var x = boxLeft; x <= boxRight; x++) at(x, numberTop - 2),
          ];
          expect(
            aboveIt.every((c) => near(c, paper)),
            isTrue,
            reason:
                '⛔전제: no ink of frame $frame\'s number above its box: '
                '${hex(aboveIt)}',
          );
          // The end grip up the near half of the block before the edge, the
          // start grip down the far half of the one after it — each a
          // triangle wider there than its edge column, so its ink is read
          // deeper in.
          for (final (leg, share, inside, across, deeper) in [
            ('end', 0.25, column - 1, column, column - 3),
            ('start', 0.75, column, column - 1, column + 2),
          ]) {
            final y = ((row.top + row.height * share - origin.dy) * ratio)
                .floor();
            final ink = at(deeper, y);
            expect(ink, isNot(paper), reason: '⛔전제: the $leg grip is there');
            // Its leg, where nothing but the paper stands across the edge:
            // above the number for the start grip — still on the leg, which
            // runs the far half down from the paper's middle.
            final read = leg == 'start' ? math.min(y, numberTop - 1) : y;
            final seen = [
              for (var x = column - 2; x <= column + 1; x++) at(x, read),
            ];
            expect(
              near(at(inside, read), ink) && near(at(across, read), paper),
              isTrue,
              reason:
                  'the $leg grip at frame $frame (${edge.toStringAsFixed(2)} '
                  'device px, its paper\'s edge column $column, row $read), '
                  'its ink ${hex([ink])}: ${hex(seen)}',
            );
          }
        }
      });
    }
  }
}
