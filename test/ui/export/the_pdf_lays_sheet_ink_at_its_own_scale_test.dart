import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_windows.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/services/pdf/pdf_pressed_image.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/export/conte_pdf_writer.dart';
import '../../helpers/a_sheets_ink.dart';
import '../../helpers/pdf_content.dart';

/// Sheet ink prints in the PDF the way the page shows it: its raster laid
/// at the ink's own scale from its window's corner, and what its window
/// shows of it (`SheetInkPaper`).
///
/// A cell's ink surface is the whole BODY's (a cell that grows over more
/// rows reveals more of the same surface), and its band shows the top of
/// it. Stretched whole into the band, the handwriting came out squeezed —
/// five times over for a one-row cell — on paper only.
void main() {
  testWidgets('a cell\'s ink is laid at the ink\'s scale from its band\'s '
      'corner — not squeezed into the band', (tester) async {
    final source = ConteSheetSource(
      cuts: [
        ConteCutSource(
          cutId: const CutId('a'),
          name: '1',
          durationFrames: 24,
          cumulativeEndFrames: 24,
          cells: const [
            ConteCellSource(
              startFrame: 0,
              endFrameExclusive: 24,
              pictureFrame: 0,
              frameId: FrameId('f'),
              inkId: 'i',
            ),
          ],
        ),
      ],
    );
    final page = layoutConteSheet(source).single;
    final m = page.metrics;
    final scale = m.paperScale;
    // The row plane's surface: the body, at the ink's scale.
    final width = (m.bodyWidth * scale).ceil();
    final height = (m.bodyHeight * scale).ceil();
    final ink = inkPaperOf(
      conteInkMarks(page, m),
      (_) => inkedSurface(
        CanvasSize(width: width, height: height),
        const [0, 0, 0, 255],
      ),
    );
    final pdf = await tester.runAsync(
      () async => writeContePdf(
        source: source,
        pages: [page],
        fonts: await ContePdfFonts.load(),
        words: conteWordsIn(AppLanguage.ja),
        inkPictures: {
          0: (
            picture: PressedPicture.ofStraight(
              ink.pixels,
              ink.width,
              ink.height,
            ),
            onPaper: ink.onPaper,
          ),
        },
      ),
    );

    final band = page.cells.single.rowBandRect(m);
    // To the pixel of the ink nearest the band's edge.
    final near = 0.5 / scale + 0.01;
    final laid = pdfImagePlacements(
      pdf!,
    ).singleWhere((placed) => (placed.left - band.left).abs() < near);
    expect(laid.height, closeTo(ink.height / scale, 0.01));
    expect(laid.width, closeTo(ink.width / scale, 0.01));
    expect(
      laid.height,
      closeTo(band.height, 2 * near),
      reason: 'the band\'s height of the body\'s ink',
    );
    // PDF y runs up: its top edge is the band's top.
    expect(laid.top + laid.height, closeTo(m.pageHeight - band.top, near));
  });
}
