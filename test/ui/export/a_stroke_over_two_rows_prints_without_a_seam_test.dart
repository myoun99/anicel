import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_windows.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/export/export_conte_render.dart';
import '../../helpers/a_sheets_ink.dart';

/// A stroke over two rows of the conte is two pieces, a row's surface each,
/// and prints as the one line it was drawn as: no row of pixels between the
/// two is lighter than the line (card
/// a-stroke-over-two-rows-of-a-sheet-shows-a-seam).
void main() {
  testWidgets('🎯two rows inked black down their whole height print black '
      'over the edge they share, at any size of the page', (tester) async {
    final source = ConteSheetSource(
      cuts: [
        ConteCutSource(
          cutId: const CutId('a'),
          name: '1',
          durationFrames: 72,
          cumulativeEndFrames: 72,
          cells: [
            for (var at = 0; at < 3; at += 1)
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
    );
    final page = layoutConteSheet(source).first;
    final m = page.metrics;
    // Black down the pixels of its surface the pen keeps for each row — the
    // ones whose middle lies in it — and nothing under them.
    final written = inkedSurface(
      CanvasSize(
        width: (m.bodyWidth * m.paperScale).ceil(),
        height: (m.bodyHeight * m.paperScale).ceil(),
      ),
      const [0, 0, 0, 255],
      height: (m.rowHeight * m.paperScale).round(),
    );
    await tester.runAsync(() async {
      final ink = (await inkPaperOf(
        conteInkMarks(page, m),
        (_) => written,
      ).picture())!;
      addTearDown(ink.picture.dispose);
      final worst = <String, int>{};
      for (final wide in const [3508, 2480, 1400, 1000, 827, 595, 413, 300]) {
        final tall = (wide * m.pageHeight / m.pageWidth).round();
        final printed = await renderContePageImage(
          page: page,
          source: source,
          inkLaid: ink,
          outputSize: CanvasSize(width: wide, height: tall),
          words: conteWordsIn(AppLanguage.ja),
          layers: const {SheetPaintLayer.ink},
        );
        final read = (await printed.toByteData())!;
        // Down the middle of the action column, over both edges the three
        // rows share.
        final scale = printed.width / m.pageWidth;
        final x = ((m.actionLeft + m.actionWidth / 2) * scale).round();
        var least = 255;
        for (
          var y = ((m.rowTop(0) + 20) * scale).ceil();
          y < ((m.rowTop(3) - 20) * scale).floor();
          y += 1
        ) {
          final alpha = read.getUint8((y * printed.width + x) * 4 + 3);
          if (alpha < least) {
            least = alpha;
          }
        }
        worst['${printed.width}×${printed.height}'] = least;
        printed.dispose();
      }
      expect(worst.values, everyElement(255), reason: '$worst');
    });
  });
}
