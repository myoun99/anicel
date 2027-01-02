import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/conte/conte_ink_windows.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/export/conte_pdf_pictures.dart';
import 'package:anicel/src/ui/export/conte_pdf_writer.dart';
import 'package:anicel/src/ui/export/sheet_ink_picture.dart';
import '../../helpers/a_sheets_ink.dart';
import '../../helpers/cel_photo_fixture.dart';
import '../../helpers/pdf_content.dart';

/// What a sheet's windows show of their ink, side by side on one raster of
/// the paper ([SheetInkPaper]) — card
/// a-stroke-over-two-rows-of-a-sheet-shows-a-seam.
void main() {
  const size = CanvasSize(width: 16, height: 16);

  BrushFrameKey key(String name) => conteInkRowKey(const CutId('cut'), name);

  SheetInk window(String name, Rect at, {Offset origin = Offset.zero}) =>
      SheetInk(
        SheetPaintLayer.ink,
        key: key(name),
        placement: SheetInkPlacement(window: at, scale: 1, origin: origin),
      );

  /// A surface whose every pixel says where it stands: its column in red,
  /// its row in green, [blue] in blue.
  BitmapSurface told(int blue) {
    final pixels = Uint8List(16 * 16 * 4);
    for (var y = 0; y < 16; y += 1) {
      for (var x = 0; x < 16; x += 1) {
        pixels.setAll((y * 16 + x) * 4, [x, y, blue, 255]);
      }
    }
    return BitmapSurface(
      canvasSize: size,
      tileSize: 16,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: 16, pixels: pixels)},
    );
  }

  List<int> at(SheetInkPaper paper, int x, int y) {
    final o = (y * paper.width + x) * 4;
    return paper.pixels.sublist(o, o + 4);
  }

  test('a window shows its own slice of its surface, pixel for pixel, from '
      'the window\'s corner', () {
    final paper = inkPaperOf([
      window('a', const Rect.fromLTWH(3, 5, 4, 6), origin: const Offset(2, 1)),
    ], (_) => told(9));

    expect(paper.onPaper, const Rect.fromLTWH(3, 5, 4, 6));
    expect((paper.width, paper.height), (4, 6));
    expect(at(paper, 0, 0), [2, 1, 9, 255]);
    expect(at(paper, 3, 5), [5, 6, 9, 255]);
  });

  test('🎯two windows that meet inside a pixel meet on the raster: every '
      'pixel is one window\'s, whole', () {
    // 5.4 rows each: the one edge at 5.4, the next at 10.8.
    final paper = inkPaperOf([
      window('a', const Rect.fromLTWH(0, 0, 2, 5.4)),
      window('b', const Rect.fromLTWH(0, 5.4, 2, 5.4)),
    ], (shown) => told(shown.key == key('a') ? 1 : 2));

    expect(paper.height, 11);
    expect(
      [for (var y = 0; y < 11; y += 1) at(paper, 1, y)],
      [
        for (var y = 0; y < 5; y += 1) [1, y, 1, 255],
        for (var y = 0; y < 5; y += 1) [1, y, 2, 255],
        // The box is one row longer than the pixels the window keeps — the
        // ones whose middle lies in it: the last stands for it.
        [1, 4, 2, 255],
      ],
    );
  });

  test('a pixel whose middle lies in the window is the window\'s, and shown '
      'as it is', () {
    // 5.7 rows: the sixth row's middle is in.
    final paper = inkPaperOf([
      window('a', const Rect.fromLTWH(0, 0, 3.6, 5.7)),
    ], (_) => told(1));

    expect((paper.width, paper.height), (4, 6));
    expect(at(paper, 3, 5), [3, 5, 1, 255]);
  });

  test('🎯the pixels are counted from the paper\'s own corner, wherever it '
      'lies', () {
    final paper = SheetInkPaper([
      window('a', const Rect.fromLTWH(2.3, 40.6, 4, 6)),
    ], corner: const Offset(1.3, 40.6));
    paper.lay(paper.windows.single, told(9));

    expect((paper.width, paper.height), (4, 6));
    expect(at(paper, 0, 0), [0, 0, 9, 255]);
    expect(
      (paper.onPaper.topLeft - const Offset(2.3, 40.6)).distance,
      lessThan(1e-9),
    );
  });

  test('the windows with no ink laid in them are the ones to go on with', () {
    final paper = SheetInkPaper([
      window('a', const Rect.fromLTWH(0, 0, 4, 4)),
      window('b', const Rect.fromLTWH(0, 4, 4, 4)),
    ]);
    paper.lay(paper.windows.first, told(1));

    expect([for (final bare in paper.bare) bare.key], [key('b')]);
  });

  test('a window that lies over another takes its pixels', () {
    final paper = inkPaperOf([
      window('a', const Rect.fromLTWH(0, 0, 8, 8)),
      window('b', const Rect.fromLTWH(2, 2, 3, 3)),
    ], (shown) => told(shown.key == key('a') ? 1 : 2));

    expect(at(paper, 1, 1), [1, 1, 1, 255]);
    expect(at(paper, 2, 2), [0, 0, 2, 255]);
    expect(at(paper, 4, 4), [2, 2, 2, 255]);
    expect(at(paper, 5, 5), [5, 5, 1, 255]);
  });

  test('a window not written on leaves its place bare, and a sheet of none '
      'has no ink', () async {
    final windows = [
      window('a', const Rect.fromLTWH(0, 0, 4, 4)),
      window('b', const Rect.fromLTWH(0, 4, 4, 4)),
    ];
    final paper = inkPaperOf(
      windows,
      (shown) => shown.key == key('b') ? told(2) : null,
    );
    expect(at(paper, 0, 3), [0, 0, 0, 0]);
    expect(at(paper, 0, 4), [0, 0, 2, 255]);

    for (final none in [inkPaperOf(windows, (_) => null), SheetInkPaper([])]) {
      expect(none.hasInk, isFalse);
      expect(await none.picture(), isNull);
    }
  });

  test('a window\'s photos are kept by it', () {
    final photo = photoOf(1);
    final paper = inkPaperOf([
      window('a', const Rect.fromLTWH(0, 0, 4, 4)),
      window('b', const Rect.fromLTWH(0, 4, 4, 4)),
    ], (shown) => shown.key == key('b') ? told(2).withPhotos([photo]) : null);

    expect(paper.photos, {
      key('b'): [photo],
    });
  });

  testWidgets('a PDF keeps one picture of ink for a page that has some, on '
      'that page', (tester) async {
    // Seven cells of a page of five: the second page holds two.
    final source = ConteSheetSource(
      cuts: [
        ConteCutSource(
          cutId: const CutId('cut'),
          name: '1',
          durationFrames: 7 * 24,
          cumulativeEndFrames: 7 * 24,
          cells: [
            for (var n = 0; n < 7; n += 1)
              ConteCellSource(
                startFrame: n * 24,
                endFrameExclusive: n * 24 + 24,
                pictureFrame: n * 24,
                inkId: 'i$n',
              ),
          ],
        ),
      ],
    );
    final pages = layoutConteSheet(source);
    expect(pages.length, greaterThan(1), reason: '⛔fixture: two pages');
    final last = pages.length - 1;
    final m = pages[last].metrics;
    final body = inkedSurface(
      CanvasSize(
        width: (m.bodyWidth * m.paperScale).ceil(),
        height: (m.bodyHeight * m.paperScale).ceil(),
      ),
      const [255, 0, 0, 255],
    );
    final pdf = (await tester.runAsync(() async {
      final pictures = ContePdfPictures();
      for (final (index, page) in pages.indexed) {
        await pictures.takeInk(
          index,
          inkPaperOf(
            conteInkMarks(page, page.metrics),
            (_) => index == last ? body : null,
          ),
        );
        expect(pictures.has(index), isTrue);
      }
      await pictures.allIn();
      expect(pictures.ink.keys, [last]);
      return writeContePdf(
        source: source,
        pages: pages,
        fonts: await ContePdfFonts.load(),
        words: conteWordsIn(AppLanguage.ja),
        inkPictures: {
          last: (
            picture: pictures.ink[last]!,
            onPaper: pictures.inkOnPaper[last]!,
          ),
        },
      );
    }))!;

    expect(pages[last].cells.length, greaterThan(1), reason: '⛔fixture');
    final rows = pages[last].cells.map((cell) => cell.rowBandRect(m));
    final ink = pdfImagePlacements(pdf).single;
    final whole = rows.reduce((one, next) => one.expandToInclude(next));
    final near = 0.5 / m.paperScale + 0.01;
    expect(ink.width, closeTo(whole.width, 2 * near));
    expect(ink.height, closeTo(whole.height, 2 * near));
  });
}
