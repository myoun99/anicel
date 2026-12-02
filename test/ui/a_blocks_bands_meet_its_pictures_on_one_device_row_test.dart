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
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerMarkColor;
import 'package:anicel/src/ui/timeline/row_picture.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show timelineRowPaperExtent;
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';

import '../helpers/exposure_of.dart';
import '../helpers/fixed_thumbnails.dart';
import 'storyboard_cut_block_probe.dart';
import 'timeline/timeline_frame_geometry_probe.dart';

/// 🗣️F-639 ④ (유저 2026-12-03): 「컷블록도 마찬가지였는데, 썸네일이 블록의
/// 위아래 띠보다 미묘하게 삐져나오는데 딱딱 안삐져나오게 근본/구조적으로 해결.
/// 딱딱맞도록」. Measured 12-03: a band 13px thick ends a quarter, a half or
/// three quarters into a device pixel at 1.25, 1.5 and 1.75, and the
/// picture drawn after it leans that pixel its way — one device row of
/// picture in the band, above and below. So every pin here is read in
/// DEVICE pixels down one column of a block: band, picture, band, and no
/// row a blend of two — across the cut blocks' law, the device grid
/// (cut-blocks-need-a-line-between-them).
void main() {
  const ratios = [1.0, 1.25, 1.5, 1.75, 2.0];

  /// What [boundary] shows at [ratio]: the colour of the device pixel at
  /// (x, y), both counted in device pixels.
  Future<int Function(int x, int y)> shotOf(
    WidgetTester tester,
    GlobalKey boundary,
    double ratio,
  ) async {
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
    return (int x, int y) {
      final at = (y * shot.width + x) * 4;
      return Color.fromARGB(
        shot.bytes.getUint8(at + 3),
        shot.bytes.getUint8(at),
        shot.bytes.getUint8(at + 1),
        shot.bytes.getUint8(at + 2),
      ).toARGB32();
    };
  }

  /// The device rows down the column [x] (logical) crosses, from the one
  /// [top] (logical, on the grid) begins up to the last one wholly above
  /// [bottom] — a block's own, its outer edge left out — each colour run
  /// said once.
  List<int> runsDown(
    int Function(int x, int y) shot, {
    required double ratio,
    required double x,
    required double top,
    required double bottom,
  }) {
    final column = (x * ratio).floor();
    final runs = <int>[];
    for (var y = (top * ratio).round(); y < (bottom * ratio).floor(); y++) {
      final color = shot(column, y);
      if (runs.isEmpty || runs.last != color) {
        runs.add(color);
      }
    }
    return runs;
  }

  String hex(List<int> colors) => colors
      .map((c) => (c & 0xFFFFFF).toRadixString(16).padLeft(6, '0'))
      .join(' ');

  void expectOnTheGrid(double logical, double ratio, String what) => expect(
    (logical * ratio - (logical * ratio).roundToDouble()).abs(),
    lessThan(1e-6),
    reason: '⛔전제: $what at ${logical * ratio} device px',
  );

  group('🚨a cut block on the conte panel: its bands and its pictures meet '
      'on one device row', () {
    const key = LayerMark(process: LayerProcess.key);
    final ground = layerMarkColor(key).toARGB32();
    final wash = AppColors.washUp.toARGB32();

    for (final ratio in ratios) {
      testWidgets('at $ratio', (tester) async {
        tester.view.devicePixelRatio = ratio;
        tester.view.physicalSize = Size(1400 * ratio, 500 * ratio);
        addTearDown(tester.view.reset);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              home: Scaffold(
                body: StoryboardPanel(
                  project: Project(
                    id: const ProjectId('bands'),
                    name: 'Bands',
                    createdAt: DateTime.utc(2026, 12, 3),
                    tracks: [
                      Track(
                        id: const TrackId('video'),
                        name: 'Video',
                        cuts: [
                          Cut(
                            id: const CutId('cut-1'),
                            name: 'cut-1',
                            duration: 60,
                            canvasSize: const CanvasSize(width: 640, height: 360),
                            metadata: const CutMetadata(mark: key),
                            layers: [
                              Layer(
                                id: const LayerId('sb'),
                                name: 'SB',
                                kind: LayerKind.storyboard,
                                frames: [
                                  Frame(
                                    id: const FrameId('a'),
                                    duration: 1,
                                    strokes: const [],
                                  ),
                                ],
                                timeline: const {
                                  0: TimelineExposure.drawing(
                                    FrameId('a'),
                                    length: 60,
                                  ),
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                  activeCutId: const CutId('cut-1'),
                  pixelsPerFrame: 6,
                  // Pictures still to come: the slot is the wash it waits
                  // on, the strip's whole height.
                  thumbnails: fixedThumbnails(
                    (cut, frame, {required shownHeight, region}) => null,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final block = cutBlockScreenRect(tester, 'cut-1');
        expectOnTheGrid(block.top, ratio, 'the block\'s top');
        final down = runsDown(
          await shotOf(tester, boundary, ratio),
          ratio: ratio,
          x: block.left + block.width * 0.6,
          top: block.top,
          bottom: block.bottom,
        );
        expect(down, [ground, wash, ground], reason: hex(down));
      });
    }
  });

  group('🚨a big row\'s frame block: its bands and its picture meet on one '
      'device row', () {
    const cell = 48.0;
    const row = 84.0;
    const red = Color(0xFFFF0000);
    final layer = Layer(
      id: const LayerId('a'),
      name: 'A',
      kind: LayerKind.animation,
      frames: [Frame(id: const FrameId('f1'), duration: 1, strokes: const [])],
      timeline: const {
        0: TimelineExposure.drawing(FrameId('f1'), length: 3),
      },
    );

    for (final ratio in ratios) {
      testWidgets('at $ratio', (tester) async {
        tester.view.devicePixelRatio = ratio;
        tester.view.physicalSize = Size(800 * ratio, 200 * ratio);
        addTearDown(tester.view.reset);
        final f1 = (await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          Canvas(
            recorder,
          ).drawRect(const Rect.fromLTWH(0, 0, 16, 9), Paint()..color = red);
          final picture = recorder.endRecording();
          try {
            return await picture.toImage(16, 9);
          } finally {
            picture.dispose();
          }
        }))!;
        addTearDown(f1.dispose);
        final RowPictures pictures = (
          standsAt: (_) => 0,
          at: (_, frame, {required shownHeight}) =>
              (canvas: const ui.Size(16, 9), image: f1, drawn: true),
          noticesFor: (_) => const _Silent(),
          cursor: const _Silent(),
        );
        final boundary = GlobalKey();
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
                      geometry: testFrameGeometry(
                        frameCellExtent: cell,
                        frameEndIndexExclusive: 16,
                      ),
                      crossAxisExtent: row,
                      exposureStateForLayer: exposureOf,
                      onSelectLayer: (_) {},
                      onSelectFrame: (_) {},
                      pictures: pictures,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final shot = await shotOf(tester, boundary, ratio);
        // Past the cel's name in the band above, inside the picture held
        // to the block's left.
        final down = runsDown(
          shot,
          ratio: ratio,
          x: 90,
          top: 0,
          bottom: timelineRowPaperExtent(row),
        );
        expect(down.length, 3, reason: hex(down));
        expect(down[1], red.toARGB32(), reason: hex(down));
        expect(down.first, down.last, reason: 'one paper: ${hex(down)}');
      });
    }
  });
}

class _Silent implements Listenable {
  const _Silent();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
