import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_ink_windows.dart';
import 'package:anicel/src/models/conte/conte_page_marks.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/ui/canvas/viewport_canvas_transform.dart';
import 'package:anicel/src/ui/conte/conte_page_painter.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/export/export_conte_render.dart';
import 'package:anicel/src/ui/sheet_painting.dart';
import '../../helpers/a_sheets_ink.dart';

/// 🚨A PICTURE MEETS ITS WINDOW'S EDGE AT EVERY ZOOM (F-197).
///
/// 유저 2026-09-27: 「해당컷 채우기로 전면 검정색됫는데 콘티프리뷰패널에서
/// 줌하거나 팬할때 그림이랑 실루엣 경계에 흰 여백? 선이 생김」 · 「팬은
/// 아니고 줌할때마다 생김. 그상태로고정」. A black picture in the black
/// silhouette leaves no light pixel anywhere across the edge between them,
/// whatever pixel a zoom puts that edge inside. The live picture over it
/// while the brush is on is pinned beside the panel's other live pins
/// (`a_picture_takes_the_pen_into_its_blocks_cel_test.dart`).
void main() {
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
          ),
        ],
      ),
    ],
  );
  final page = layoutConteSheet(source).single;
  final window = contePictureSlot(page.cells.single, page.metrics);

  testWidgets('a black picture in the black silhouette leaves no light pixel '
      'across any side of its window, at any zoom', (tester) async {
    await tester.runAsync(() async {
      final black = await _solid(640, 360, const Color(0xFF000000));
      final seams = <String>[];
      var scans = 0;
      for (final zoom in const [0.61, 0.83, 1.0, 1.37, 1.9, 2.46, 3.3]) {
        final view = renderSnappedViewport(
          CanvasViewport(zoom: zoom, panX: 11, panY: 7),
          1,
        );
        final shot = await _print(page, source, view, black);
        double x(double paper) => view.panX + view.zoom * paper;
        double y(double paper) => view.panY + view.zoom * paper;
        final midX = x(window.center.dx).round();
        final midY = y(window.center.dy).round();
        // Across each side: from the first pixel wholly inside the
        // silhouette's black — a zoomed-out border is only a few pixels
        // wide, and past it lies the white paper — to three pixels into the
        // picture.
        final border = page.metrics.silhouetteBorder;
        for (final (side, from, to, across) in [
          (
            'left',
            x(window.left - border).ceil(),
            x(window.left).floor() + 3,
            true,
          ),
          (
            'right',
            x(window.right).ceil() - 4,
            x(window.right + border).floor() - 1,
            true,
          ),
          (
            'top',
            y(window.top - border).ceil(),
            y(window.top).floor() + 3,
            false,
          ),
          (
            'bottom',
            y(window.bottom).ceil() - 4,
            y(window.bottom + border).floor() - 1,
            false,
          ),
        ]) {
          for (var d = from; d <= to; d += 1) {
            final value = across ? shot.red(d, midY) : shot.red(midX, d);
            scans += 1;
            if (value > 64) {
              seams.add('zoom $zoom, $side side, pixel $d: $value');
            }
          }
        }
      }
      black.dispose();
      expect(scans, greaterThan(100), reason: 'fixture: the edges are read');
      expect(seams, isEmpty);
    });
  });

  // 🗣️F-631 (유저 2026-12-01): 「아직도 검은외곽선 꺼도 선이랑 프레임그림
  // 사이에 여백이 존재함. 좌우는 없는거같은데 위아래에 존재. 제대로
  // 정수픽셀로 하고있는거맞나 … 근본/구조적으로 해결」 — measured on the
  // user's shot: a white pixel row over and under every picture, none
  // beside it. Swept over every hundredth of a zoom where a rule is
  // thinner than a pixel, a rule between two pictures also went under the
  // one above, and the column's sides and the foot under theirs: F-630's
  // 「이 가로선은 있어야하고」.
  testWidgets('🎯with no black, every side of every picture meets its rule '
      'and the rule shows — no light pixel between, none under the picture '
      '— at every zoom, thinner than a pixel or not', (tester) async {
    await tester.runAsync(() async {
      final black = await _solid(640, 360, const Color(0xFF000000));
      final misses = <String>[];
      var sides = 0;
      for (final form in ConteSheetForm.values) {
        final (laid, rows) = _picturedRows(form);
        final m = laid.metrics;
        expect(laid.cells, hasLength(m.rowsPerPage), reason: 'premise');
        for (final zoom in _zooms) {
          final view = renderSnappedViewport(
            CanvasViewport(zoom: zoom, panX: 11, panY: 7),
            1,
          );
          final shot = await _print(laid, rows, view, black);
          double x(double paper) => view.panX + view.zoom * paper;
          double y(double paper) => view.panY + view.zoom * paper;
          for (var row = 0; row < m.rowsPerPage; row += 1) {
            final window = contePictureSlot(laid.cells[row], m);
            final midX = x(window.center.dx).round();
            final midY = y(window.center.dy).round();
            // Out of each side from two pixels inside the picture: past
            // its last pixel, the first is its rule's.
            for (final (side, from, step, across) in [
              ('top', y(window.top).round() + 2, -1, false),
              ('bottom', y(window.bottom).round() - 3, 1, false),
              ('left', x(window.left).round() + 2, -1, true),
              ('right', x(window.right).round() - 3, 1, true),
            ]) {
              sides += 1;
              int? past;
              for (var k = 0; k < 8 && past == null; k += 1) {
                final d = from + step * k;
                final value = across ? shot.red(d, midY) : shot.red(midX, d);
                if (value >= _darkest) past = value;
              }
              if (past == null || past > _ruleGrey) {
                misses.add(
                  '${form.name} zoom $zoom row $row, $side: '
                  '${past == null ? 'no rule' : 'paper $past'}',
                );
              }
            }
          }
        }
      }
      black.dispose();
      expect(sides, greaterThan(1000), reason: 'fixture: the edges are read');
      expect(misses, isEmpty);
    });
  });

  // 🗣️I-118 (유저 2026-10-21): 「컷 마다 가로로 선 그어서 칸 제대로
  // 나누는방식」 — the picture column's rule between two windows and a cut's
  // end beside it are one line across the table, widened to a pixel or not.
  testWidgets('a line across the table is one pixel row through the cut '
      'column, the picture column and the words, at every zoom', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final black = await _solid(640, 360, const Color(0xFF000000));
      final steps = <String>[];
      var lines = 0;
      final (laid, rows) = _picturedRows(
        ConteSheetForm.digital,
        cutPerRow: true,
      );
      final m = laid.metrics;
      for (final zoom in _zooms) {
        final view = renderSnappedViewport(
          CanvasViewport(zoom: zoom, panX: 11, panY: 7),
          1,
        );
        final shot = await _print(laid, rows, view, black);
        double x(double paper) => view.panX + view.zoom * paper;
        double y(double paper) => view.panY + view.zoom * paper;
        for (var row = 1; row < m.rowsPerPage; row += 1) {
          // The line's pixel rows and the one under them — the rule lies
          // over its line; a cut's name stands lower down.
          final line = y(m.rowTop(row)).round();
          List<int> ruled(double paperX) => [
            for (var d = line - 4; d <= line; d += 1)
              if (shot.red(x(paperX).round(), d) case final v
                  when v >= _darkest && v <= _ruleGrey)
                d,
          ];
          final through = [
            ruled((m.cutColumnLeft + m.pictureLeft) / 2),
            ruled((m.pictureLeft + m.actionLeft) / 2),
            ruled((m.actionLeft + m.dialogueLeft) / 2),
          ];
          lines += 1;
          if (through.first.isEmpty ||
              through.any((pixels) => !listEquals(pixels, through.first))) {
            steps.add('zoom $zoom row $row: $through');
          }
        }
      }
      black.dispose();
      expect(lines, greaterThan(300), reason: 'fixture: the lines are read');
      expect(steps, isEmpty);
    });
  });

  _inkYieldsWhereThePictureShows();
}

/// An export of every row pictured and written on, at [width] pixels — the
/// preview's way ([renderContePageImage]'s `outputSize`) — read down the
/// picture column's middle, from the first row's top to the last row's
/// foot: what shows no picture and no ink there, and what shows the ink
/// where the picture does.
Future<List<String>> _inkedColumnMisses(
  ConteSheetForm form,
  int width,
  ui.Image picture,
  SheetInkLaid ink,
) async {
  final (laid, rows) = _picturedRows(form, inked: true);
  final m = laid.metrics;
  final height = (width * m.pageHeight / m.pageWidth).round();
  // Each picture shows its whole frame of the cut's canvas.
  SheetPictureOverInk overInk(SheetPicture shown) => (
    picture: shown,
    canvas: [
      shown.frame.topLeft,
      shown.frame.topRight,
      shown.frame.bottomRight,
      shown.frame.bottomLeft,
    ],
    canvasToPaper: Matrix4.identity(),
  );
  final shot = await renderContePageImage(
    page: laid,
    source: rows,
    pictureFor: (_, _) => picture,
    inkLaid: ink,
    picturesOverInk: [
      for (final cell in laid.cells) overInk(contePictureOf(cell, m)),
    ],
    outputSize: CanvasSize(width: width, height: height),
    words: conteWordsIn(AppLanguage.ja),
  );
  final bytes = (await shot.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  ))!.buffer.asUint8List();
  shot.dispose();
  final grid = SheetDeviceGrid.of(Size(width.toDouble(), height.toDouble()), (
    viewport: null,
    devicePixelRatio: 1,
    paper: Size(m.pageWidth, m.pageHeight),
  ));
  final column = grid
      .onDevice(Offset((m.pictureLeft + m.actionLeft) / 2, 0))
      .dx
      .round();
  final top = grid.onDevice(Offset(0, m.rowTop(0))).dy.ceil() + 1;
  final foot = grid.onDevice(Offset(0, m.rowTop(m.rowsPerPage))).dy.floor();
  final pictured = [
    for (final cell in laid.cells)
      if (contePictureOf(cell, m).frame case final frame)
        (
          from: grid.onDevice(frame.topLeft).dy.ceil() + 1,
          to: grid.onDevice(frame.bottomLeft).dy.floor() - 1,
        ),
  ];
  final misses = <String>[];
  for (var y = top; y < foot - 1; y += 1) {
    final at = (y * width + column) * 4;
    // The picture's black and the ink's red have no green; the rule's grey
    // has 0x40 and the paper's white all. ↩️Where two rows' ink met on a
    // rule, their edges left it half showing (0x20 to 0x22) and were let be,
    // till the page's ink was one picture (`SheetInkPaper`).
    final (red, green) = (bytes[at], bytes[at + 1]);
    final onAPicture = pictured.any((rows) => y >= rows.from && y < rows.to);
    if (green > 0 || onAPicture && red > 0) {
      misses.add('${form.name} $width wide, pixel $y: red $red green $green');
    }
  }
  return misses;
}

/// 🗣️F-631 with F-215 (「on하든off하든 바뀌는게 없어야」): the page's ink
/// yields where a picture SHOWS, on screen and in an export alike — so
/// where a picture yields a pixel to its rule, the ink lies over that
/// rule, as everywhere else on the sheet.
void _inkYieldsWhereThePictureShows() {
  testWidgets('with ink over every row, an export\'s picture column is the '
      'picture or the ink — no rule through the ink, no paper — at every '
      'scale a preview prints it', (tester) async {
    await tester.runAsync(() async {
      final black = await _solid(640, 360, const Color(0xFF000000));
      final misses = <String>[];
      for (final form in ConteSheetForm.values) {
        final (laid, _) = _picturedRows(form, inked: true);
        final m = laid.metrics;
        final written = inkedSurface(
          CanvasSize(
            width: (m.bodyWidth * m.paperScale).ceil(),
            height: (m.bodyHeight * m.paperScale).ceil(),
          ),
          const [255, 0, 0, 255],
        );
        final ink = (await inkPaperOf(
          conteInkMarks(laid, m),
          (_) => written,
        ).picture())!;
        // From a rule of four tenths of a pixel to one of a pixel and more.
        for (var width = 300; width <= 900; width += 6) {
          misses.addAll(await _inkedColumnMisses(form, width, black, ink));
        }
        ink.picture.dispose();
      }
      black.dispose();
      expect(misses, isEmpty);
    });
  });
}

/// Every hundredth of a zoom from where a rule is a third of a pixel to
/// where it is a whole one and more, and a few past it.
final _zooms = [
  for (var hundredths = 40; hundredths <= 130; hundredths += 1)
    hundredths / 100,
  1.37,
  1.9,
  2.46,
  3.3,
];

/// The red a picture of black never reaches past — and the rule's grey,
/// which paper is lighter than.
const _darkest = 0x20;
const _ruleGrey = 0x60;

/// A page of [form] with no black, a picture in every row — one cut, or
/// with [cutPerRow] a cut a row, so a cut ends under each — each row
/// written on with [inked].
(ContePageLayout, ConteSheetSource) _picturedRows(
  ConteSheetForm form, {
  bool cutPerRow = false,
  bool inked = false,
}) {
  final metrics = ConteSheetMetrics(form: form, outlined: false);
  final count = metrics.rowsPerPage;
  ConteCellSource cell(int row, {int from = 0}) => ConteCellSource(
    startFrame: 24 * row - from,
    endFrameExclusive: 24 * (row + 1) - from,
    pictureFrame: 24 * row - from,
    inkId: inked ? 'ink$row' : null,
  );
  final source = ConteSheetSource(
    cuts: [
      if (cutPerRow)
        for (var row = 0; row < count; row += 1)
          ConteCutSource(
            cutId: CutId('$row'),
            name: '${row + 1}',
            durationFrames: 24,
            cumulativeEndFrames: 24 * (row + 1),
            cells: [cell(row, from: 24 * row)],
          )
      else
        ConteCutSource(
          cutId: const CutId('a'),
          name: '1',
          durationFrames: 24 * count,
          cumulativeEndFrames: 24 * count,
          cells: [for (var row = 0; row < count; row += 1) cell(row)],
        ),
    ],
  );
  return (layoutConteSheet(source, metrics: metrics).single, source);
}

/// A [width]×[height] picture of one colour — a cell whose whole frame is
/// that colour.
Future<ui.Image> _solid(int width, int height, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  return image;
}

/// [page] printed through [view] at one device pixel a point of screen,
/// with [image] in every cell.
Future<_Shot> _print(
  ContePageLayout page,
  ConteSheetSource source,
  CanvasViewport view,
  ui.Image image,
) async {
  final m = page.metrics;
  final size = Size(
    (view.panX + view.zoom * m.pageWidth).ceilToDouble(),
    (view.panY + view.zoom * m.pageHeight).ceilToDouble(),
  );
  final recorder = ui.PictureRecorder();
  ContePagePainter(
    page: page,
    source: source,
    words: conteWordsIn(AppLanguage.ja),
    viewport: view,
    pictureFor: (_, _) => image,
  ).paint(Canvas(recorder, Offset.zero & size), size);
  final picture = recorder.endRecording();
  final shot = await picture.toImage(size.width.round(), size.height.round());
  picture.dispose();
  final bytes = (await shot.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  ))!.buffer.asUint8List();
  final width = shot.width;
  shot.dispose();
  return _Shot(bytes, width);
}

class _Shot {
  const _Shot(this.rgba, this.width);

  final Uint8List rgba;
  final int width;

  int red(int x, int y) => rgba[(y * width + x) * 4];
}
