import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_ink_windows.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_strokes.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_sheets_ink.dart';

/// A stroke over two rows of the conte is two pieces, a row's surface each,
/// and shows as the one line it was drawn as: no row of pixels where the
/// two meet is lighter or darker than the line (card
/// a-stroke-over-two-rows-of-a-sheet-shows-a-seam). What an export prints
/// is a_stroke_over_two_rows_prints_without_a_seam_test.dart's.
void main() {
  opensTheEnginesScreens();
  final screen = GlobalKey();
  const panel = 96.0;

  final page = layoutConteSheet(
    ConteSheetSource(
      cuts: [
        ConteCutSource(
          cutId: const CutId('a'),
          name: '1',
          durationFrames: 48,
          cumulativeEndFrames: 48,
          cells: [
            for (var at = 0; at < 2; at += 1)
              ConteCellSource(
                startFrame: at * 24,
                endFrameExclusive: at * 24 + 24,
                pictureFrame: at * 24,
                frameId: FrameId('f$at'),
                inkId: 'i$at',
              ),
          ],
        ),
      ],
    ),
  ).first;
  final m = page.metrics;

  /// The alphas down the middle of the panel, the edge the two rows share in
  /// it — the sheet shown at [percent] of its paper's pixels, every pixel
  /// either row shows inked black at [alpha].
  Future<List<int>> downTheEdge(
    WidgetTester tester, {
    required int percent,
    required int alpha,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final strokes = SheetInkStrokes();
    addTearDown(strokes.dispose);
    final written = inkedSurface(
      CanvasSize(
        width: (m.bodyWidth * m.paperScale).ceil(),
        height: (m.bodyHeight * m.paperScale).ceil(),
      ),
      [0, 0, 0, alpha],
      // The pixels of a row the pen keeps, each whole: the ones whose middle
      // lies in it (`CanvasSelectionRegion.maskFor`).
      height: (m.rowHeight * m.paperScale).round(),
    );
    final zoom = m.paperScale * percent / 100;
    final view = CanvasViewport(
      zoom: zoom,
      panX: (panel / 2 - (m.actionLeft + m.actionWidth / 2) * zoom)
          .roundToDouble(),
      panY: (panel / 2 - m.rowTop(1) * zoom).roundToDouble(),
    );
    await tester.pumpWidget(
      onAScreen(
        screen,
        size: const Size(panel, panel),
        under: const Color(0x00000000),
        view: SheetInkScreens(
          windows: [
            for (final (index, ink) in conteInkMarks(page, m).indexed)
              SheetInkWindow(
                id: 'row-$index',
                key: ink.key,
                placement: ink.placement,
              ),
          ],
          keyPrefix: 'conte',
          views: (live: view, shown: view),
          surfaceOf: (_) => written,
          strokes: strokes,
          inkChanges: Listenable.merge(const []),
        ),
      ),
    );
    await tester.pump();
    final shot = (await shotOf(tester, screen)).rgba;
    return [
      for (var y = 0; y < panel; y += 1)
        shot[(y * panel.toInt() + panel ~/ 2) * 4 + 3],
    ];
  }

  for (final (name, alpha) in const [('black', 255), ('see-through', 128)]) {
    testWidgets('🎯two rows inked $name show as one over the edge they share, '
        'however small the sheet', (tester) async {
      final off = <String, Map<int, int>>{};
      for (final percent in const [100, 75, 50, 40, 35, 33, 25]) {
        final read = await downTheEdge(tester, percent: percent, alpha: alpha);
        final apart = {
          for (final (row, at) in read.indexed)
            if ((at - alpha).abs() > 1) row: at,
        };
        if (apart.isNotEmpty) {
          off['$percent%'] = apart;
        }
      }
      expect(off, isEmpty);
    });
  }
}
