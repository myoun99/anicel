import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerMarkColor;
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';

import '../helpers/exposure_of.dart';
import '../helpers/fixed_thumbnails.dart';
import 'storyboard_cut_block_probe.dart';
import 'timeline/timeline_frame_geometry_probe.dart';

/// 🗣️cut-blocks-need-a-line-between-them (검증/서피스 2026-12-02): 「줌아웃한
/// 꼴에서 맞닿은 두 컷의 틈 사이 가운데에 물리 1px 회색 이음」 — and the
/// law the card settled (Q1): two cuts that touch part by their bands'
/// ground, 1 + 1 = 2px, and nothing else. Measured 12-03: two blocks that
/// meet at an edge between two device pixels each cover it in part, and
/// what lies under them shows through — 7C7B7A between two cream partings,
/// C3FBBF between two key blocks — at 1.25 and 1.5, never at 1 and 2. So
/// every pin here is read in DEVICE pixels, at all four ratios, over the
/// zooms the probe ran.
void main() {
  const key = LayerMark(process: LayerProcess.key);
  final ground = layerMarkColor(key).toARGB32();
  const ratios = [1.0, 1.25, 1.5, 2.0];

  /// The device pixels either side of [edge] (logical), along x, on the
  /// row of device pixels [y] (logical) crosses — the two a parting or a
  /// block's paper must fill wholly when the edge is on the grid, and the
  /// one it cuts besides when it is not.
  Future<List<int>> aroundEdge(
    WidgetTester tester,
    GlobalKey boundary, {
    required double ratio,
    required double edge,
    required double y,
  }) async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final shot = (await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: ratio);
      try {
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        return (bytes: bytes!, width: image.width);
      } finally {
        image.dispose();
      }
    }))!;
    final row = (y * ratio).floor();
    final at = edge * ratio;
    // 833 can come back as 832.9999999999999 — that is on a line.
    final line = (at - at.roundToDouble()).abs() < 1e-6;
    final first = line ? at.round() - 1 : at.floor() - 1;
    final last = line ? at.round() : at.ceil();
    return [
      for (var x = first; x <= last; x++)
        Color.fromARGB(
          shot.bytes.getUint8((row * shot.width + x) * 4 + 3),
          shot.bytes.getUint8((row * shot.width + x) * 4),
          shot.bytes.getUint8((row * shot.width + x) * 4 + 1),
          shot.bytes.getUint8((row * shot.width + x) * 4 + 2),
        ).toARGB32(),
    ];
  }

  String hex(List<int> colors) => colors
      .map((c) => (c & 0xFFFFFF).toRadixString(16).padLeft(6, '0'))
      .join(' ');

  group('🚨two touching cuts on the conte panel part by their bands\' '
      'ground and nothing else — no seam between their partings', () {
    Cut cut(String id, int duration) => Cut(
      id: CutId(id),
      name: id,
      duration: duration,
      canvasSize: const CanvasSize(width: 640, height: 360),
      metadata: const CutMetadata(mark: key),
      layers: [
        Layer(
          id: LayerId('$id-cel'),
          name: 'A',
          frames: const [],
          timeline: const {},
        ),
        Layer(
          id: LayerId('$id-sb'),
          name: 'SB',
          kind: LayerKind.storyboard,
          frames: [
            Frame(id: FrameId('$id-a'), duration: 1, strokes: const []),
          ],
          timeline: {
            0: TimelineExposure.drawing(FrameId('$id-a'), length: duration),
          },
        ),
      ],
    );

    for (final ratio in ratios) {
      for (final pixelsPerFrame in [1.0, 1.3, 2.0, 2.5, 3.0, 6.0]) {
        testWidgets('at $ratio, $pixelsPerFrame px a frame', (tester) async {
          tester.view.devicePixelRatio = ratio;
          tester.view.physicalSize = Size(1400 * ratio, 500 * ratio);
          addTearDown(tester.view.reset);
          final picture = (await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            Canvas(recorder).drawRect(
              const Rect.fromLTWH(0, 0, 160, 90),
              Paint()..color = const Color(0xFFFFFFFF),
            );
            return recorder.endRecording().toImage(160, 90);
          }))!;
          addTearDown(picture.dispose);
          final boundary = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                home: Scaffold(
                  body: StoryboardPanel(
                    project: Project(
                      id: const ProjectId('touching'),
                      name: 'Touching',
                      createdAt: DateTime.utc(2026, 12, 3),
                      tracks: [
                        Track(
                          id: const TrackId('video'),
                          name: 'Video',
                          cuts: [
                            cut('cut-1', 37),
                            cut('cut-2', 41),
                            cut('cut-3', 29),
                          ],
                        ),
                      ],
                    ),
                    activeCutId: const CutId('cut-1'),
                    pixelsPerFrame: pixelsPerFrame,
                    thumbnails: fixedThumbnails(
                      (cut, frame, {required shownHeight, region}) => picture,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          for (final (before, after) in [
            ('cut-1', 'cut-2'),
            ('cut-2', 'cut-3'),
          ]) {
            final left = cutBlockScreenRect(tester, after);
            expect(
              cutBlockScreenRect(tester, before).right,
              left.left,
              reason: '⛔전제: $before and $after touch',
            );
            final around = await aroundEdge(
              tester,
              boundary,
              ratio: ratio,
              edge: left.left,
              y: left.center.dy,
            );
            expect(
              around.every((color) => color == ground),
              isTrue,
              reason:
                  '$before | $after at ${left.left * ratio} device px: '
                  '${hex(around)}',
            );
          }
        });
      }
    }
  });

  group('🚨two touching frame blocks on a timeline row meet on one device '
      'column — no seam of the row\'s ground between them', () {
    const row = 28.0;
    final layer = Layer(
      id: const LayerId('a'),
      name: 'A',
      kind: LayerKind.animation,
      mark: key,
      frames: [
        for (final id in ['f1', 'f2', 'f3'])
          Frame(id: FrameId(id), duration: 1, strokes: const []),
      ],
      timeline: const {
        0: TimelineExposure.drawing(FrameId('f1'), length: 3),
        3: TimelineExposure.drawing(FrameId('f2'), length: 2),
        5: TimelineExposure.drawing(FrameId('f3'), length: 4),
      },
    );

    for (final ratio in ratios) {
      for (final cell in [3.0, 5.0, 7.0, 13.0, 24.0]) {
        testWidgets('at $ratio, $cell px a frame', (tester) async {
          tester.view.devicePixelRatio = ratio;
          tester.view.physicalSize = Size(800 * ratio, 200 * ratio);
          addTearDown(tester.view.reset);
          final boundary = GlobalKey();
          final geometry = testFrameGeometry(
            frameCellExtent: cell,
            frameEndIndexExclusive: 16,
          );
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                home: Scaffold(
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 16 * cell,
                      height: row,
                      child: TimelineFrameCellsRow(
                        axis: Axis.horizontal,
                        layer: layer,
                        drawnFrameCount: 16,
                        geometry: geometry,
                        crossAxisExtent: row,
                        exposureStateForLayer: exposureOf,
                        onSelectLayer: (_) {},
                        onSelectFrame: (_) {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          for (final frame in [3, 5]) {
            final edge = geometry.value.edgeAt(frame);
            // Above the cel's name, on the block's paper alone.
            final around = await aroundEdge(
              tester,
              boundary,
              ratio: ratio,
              edge: edge,
              y: row * 0.3,
            );
            expect(
              around.every((color) => color == ground),
              isTrue,
              reason:
                  'the blocks meeting at frame $frame, '
                  '${edge * ratio} device px: ${hex(around)}',
            );
          }
        });
      }
    }
  });
}
