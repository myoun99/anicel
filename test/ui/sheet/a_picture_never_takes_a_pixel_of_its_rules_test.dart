import 'package:flutter/painting.dart' show Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_page_marks.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/ui/sheet_painting.dart';

/// 🗣️F-631 (유저 2026-12-01): 「아직도 검은외곽선 꺼도 선이랑 프레임그림
/// 사이에 여백이 존재함 … 근본/구조적으로 해결」.
///
/// With no black, every side of a window is an edge of a rule
/// (`ConteSheetMetrics.windowInsets`), and on the device grid a rule
/// thinner than a pixel is widened to one — between two windows, into one
/// of them. A picture's print, and its live composite over it while the
/// brush is on, stop where each rule round it starts: the print MEETS the
/// rule, and neither takes a pixel of it (`SheetPicture.ruledRound`).
void main() {
  /// A page of [form], with no black unless [outlined], a picture in every
  /// row.
  ContePageLayout pictured(ConteSheetForm form, {bool outlined = false}) {
    final m = ConteSheetMetrics(form: form, outlined: outlined);
    return layoutConteSheet(
      ConteSheetSource(
        cuts: [
          ConteCutSource(
            cutId: const CutId('a'),
            name: '1',
            durationFrames: 24 * m.rowsPerPage,
            cumulativeEndFrames: 24 * m.rowsPerPage,
            cells: [
              for (var row = 0; row < m.rowsPerPage; row += 1)
                ConteCellSource(
                  startFrame: 24 * row,
                  endFrameExclusive: 24 * (row + 1),
                  pictureFrame: 24 * row,
                ),
            ],
          ),
        ],
      ),
      metrics: m,
    ).single;
  }

  test('a still window\'s picture is ruled round on all four sides with no '
      'black, and on none in the black', () {
    for (final form in ConteSheetForm.values) {
      for (final outlined in [false, true]) {
        final page = pictured(form, outlined: outlined);
        final m = page.metrics;
        for (final cell in page.cells) {
          final (:over, :under, :left, :right) = contePictureOf(
            cell,
            m,
          ).ruledRound;
          final sides = [over, under, left, right];
          expect(
            sides.every((rule) => rule != null),
            !outlined,
            reason: '${form.name} outlined $outlined row ${cell.rowOnPage}',
          );
          expect(
            sides.every((rule) => rule == null),
            outlined,
            reason: '${form.name} outlined $outlined row ${cell.rowOnPage}',
          );
        }
      }
    }
  });

  test('🎯at every zoom, a picture\'s print meets each rule round it and '
      'takes none of its pixels, and its live composite takes none either', () {
    final misses = <String>[];
    var sides = 0;
    for (final form in ConteSheetForm.values) {
      final page = pictured(form);
      final m = page.metrics;
      for (var hundredths = 30; hundredths <= 330; hundredths += 1) {
        final zoom = hundredths / 100;
        final grid = SheetDeviceGrid.through(
          CanvasViewport(zoom: zoom, panX: 11, panY: 7),
          1,
        );
        for (final cell in page.cells) {
          final picture = contePictureOf(cell, m);
          final (:over, :under, :left, :right) = picture.ruledRound;
          final print = grid.printedPictureShows(picture);
          final live = grid.livePicture(picture);
          for (final (side, rule, meets, clear) in [
            (
              'over',
              over!,
              (Rect shot, Rect r) => shot.top == r.bottom,
              (Rect shot, Rect r) => shot.top >= r.bottom,
            ),
            (
              'under',
              under!,
              (Rect shot, Rect r) => shot.bottom == r.top,
              (Rect shot, Rect r) => shot.bottom <= r.top,
            ),
            (
              'left',
              left!,
              (Rect shot, Rect r) => shot.left == r.right,
              (Rect shot, Rect r) => shot.left >= r.right,
            ),
            (
              'right',
              right!,
              (Rect shot, Rect r) => shot.right == r.left,
              (Rect shot, Rect r) => shot.right <= r.left,
            ),
          ]) {
            sides += 1;
            final ruled = grid.snapRule(rule);
            final where = '${form.name} zoom $zoom row ${cell.rowOnPage} '
                '$side';
            if (!meets(print, ruled)) misses.add('$where: print $print');
            if (!clear(live, ruled)) misses.add('$where: live $live');
          }
        }
      }
    }
    expect(sides, greaterThan(5000), reason: 'fixture: the sides are read');
    expect(misses, isEmpty);
  });
}
