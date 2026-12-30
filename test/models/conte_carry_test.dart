import 'package:anicel/src/models/conte/conte_carry.dart';
import 'package:anicel/src/models/conte/conte_page_tabs.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_conte_with_words.dart';

/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper): 「그거
/// 잡아서 타임라인에서 선택범위로 선택해서 서로 프레임 바꾸듯이 가능하게.
/// 타임라인이랑 규칙 동일하게」.
void main() {
  Track track(List<Cut> cuts) =>
      aConteWithWords().tracks.single.copyWith(cuts: cuts);

  final a = cutWithWords('a', {0: ('A', 4, ''), 4: ('B', 6, '')}, length: 10);
  final c = cutWithWords('c', {0: ('C', 8, '')});
  final d = cutWithWords('d', {0: ('D', 1, ''), 1: ('E', 3, '')}, length: 4);

  const first = (first: 0, last: 0);

  group('a panel\'s travel', () {
    final panels = contePanelStops(track([a, c, d]));
    int gone(double cells, [ConteRun run = first]) =>
        contePanelsGone(panels, run, cells);

    test('🎯each cell passed is that panel\'s length, down the paper and up '
        'it', () {
      expect(
        [for (final cells in <double>[0, 1, 2, 3, 4]) gone(cells)],
        [0, 6, 14, 15, 18],
      );
      const third = (first: 2, last: 2);
      expect(
        [for (final cells in <double>[-1, -2]) gone(cells, third)],
        [-6, -10],
      );
    });

    test('half a cell on is a push past the seat reached, and none past a '
        'panel of one frame', () {
      expect([gone(0.5), gone(1.5), gone(2.5)], [1, 7, 14]);
      expect(gone(-0.5, (first: 1, last: 1)), -1);
    });

    test('past the film\'s end it is at the end', () {
      expect([gone(9), gone(4.5)], [18, 18]);
      expect(gone(-9, (first: 2, last: 2)), -10);
    });

    test('a run is counted from the edge that leads', () {
      const both = (first: 0, last: 1);
      expect([gone(1, both), gone(2, both)], [8, 9]);
    });

    test('a gap between cuts is stepped over', () {
      final panels = contePanelStops(
        track([a, c.copyWith(leadingGapFrames: 5)]),
      );
      const second = (first: 1, last: 1);
      expect(contePanelsGone(panels, second, 0.5), 1);
      // Eight frames of the line from B's start: two into C, past the gap.
      expect(contePanelsGone(panels, second, 1), 13);
    });
  });

  test('a cut goes once the hand has passed every cell of the next, over the '
      'gap before it, and nowhere short of that', () {
    final cuts = conteCutStops(track([a, c.copyWith(leadingGapFrames: 5), d]));
    expect(
      [
        for (final cells in <double>[0.5, 1, 2, 3])
          conteCutsGone(cuts, first, cells),
      ],
      [0, 13, 13, 17],
    );
    const last = (first: 2, last: 2);
    expect(
      [
        for (final cells in <double>[-0.5, -1, -2.5, -3])
          conteCutsGone(cuts, last, cells),
      ],
      [0, -8, -8, -23],
    );
  });

  group('the sheet', () {
    final project = aConteWithWords();
    final source = buildConteSheetSource(project);
    final pages = layoutConteBook(source, metrics: const ConteSheetMetrics());
    final m = pages[2].metrics;

    test('🎯a cut has one handle, by its number\'s box, and each panel of a '
        'cut of more than one its own, by its picture — one cell tall', () {
      final tabs = conteTabsOf(source, pages);
      expect(tabs[0], isEmpty);
      expect(
        [
          for (final (:of, cell: _, :rect) in tabs[2]!)
            (of.cutId ?? of.cel, rect.right, rect.top),
        ],
        [
          ('a', m.cutColumnLeft, m.rowTop(0)),
          (const FrameId('A'), m.pictureLeft, m.rowTop(0)),
          (const FrameId('B'), m.pictureLeft, m.rowTop(1)),
          ('c', m.cutColumnLeft, m.rowTop(2)),
          ('d', m.cutColumnLeft, m.rowTop(3)),
        ],
      );
      for (final tab in tabs[2]!) {
        expect(tab.rect.width, conteTabWidth);
        expect(tab.rect.height, closeTo(m.rowHeight, 1e-9));
      }
    });

    test('where a hand is on it is told in cells', () {
      double at(double row) =>
          conteCellsBefore(pages, 2, m.bodyTop + row * m.rowHeight);
      expect(at(0), 0);
      expect(at(1.25), closeTo(1.25, 1e-9));
      expect(at(4.5), 4, reason: 'four cells, and nothing in the last row');
      expect(at(-3), 0);
      expect(conteCellsBefore(pages, 0, 400), 0);
    });
  });
}
