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

  // The panels' cells: A on 0, B on 1, C on 2, D on 3, E on 4.
  group('a panel\'s travel', () {
    final panels = contePanelStops(track([a, c, d]));
    int gone(double hand, {double from = 0.5, ConteRun run = first}) =>
        contePanelsGone(panels, run, from: from, hand: hand);

    test('🎯each cell the hand comes over is that panel\'s length, down the '
        'paper and up it', () {
      expect(
        [for (final hand in <double>[0.6, 1, 1.4, 2, 3, 4]) gone(hand)],
        [0, 6, 6, 14, 15, 18],
      );
      const third = (first: 2, last: 2);
      expect(
        [
          for (final hand in <double>[1.99, 1.5, 0.99])
            gone(hand, from: 2.5, run: third),
        ],
        [-6, -6, -10],
      );
    });

    test('over the far half of a cell it is a push past it, and none before a '
        'panel of one frame', () {
      expect([gone(1.5), gone(2.5), gone(3.5)], [7, 14, 16]);
      expect(gone(1.4, from: 2.5, run: (first: 2, last: 2)), -7);
    });

    test('over none, a quarter of a cell is a push, either way', () {
      expect([gone(0.7), gone(0.75)], [0, 1]);
      const second = (first: 1, last: 1);
      expect(gone(1.3, from: 1.5, run: second), 0);
      expect(gone(1.2, from: 1.5, run: second), -1);
    });

    test('past the film\'s end it is at the end', () {
      expect([gone(9), gone(4.9)], [18, 18]);
      expect(gone(-9, from: 2.5, run: (first: 2, last: 2)), -10);
    });

    test('a run is counted from its edges, whichever cell the hand took', () {
      const both = (first: 0, last: 1);
      for (final from in [0.5, 1.5]) {
        expect(gone(1.5, from: from, run: both), from == 0.5 ? 1 : 0);
        expect(gone(2, from: from, run: both), 8);
        expect(gone(3, from: from, run: both), 9);
      }
    });

    test('a gap between cuts is stepped over', () {
      final panels = contePanelStops(
        track([a, c.copyWith(leadingGapFrames: 5)]),
      );
      int gone(double hand) => contePanelsGone(
        panels,
        (first: 1, last: 1),
        from: 1.5,
        hand: hand,
      );
      expect(gone(1.8), 1);
      // Eight frames of the line from B's start: two into C, past the gap.
      expect(gone(2), 13);
    });
  });

  test('a cut goes once the hand is over a cell of the next, over the gap '
      'before it, and nowhere short of that', () {
    final cuts = conteCutStops(track([a, c.copyWith(leadingGapFrames: 5), d]));
    expect(
      [
        for (final hand in <double>[0.9, 1.9, 2, 2.9, 3])
          conteCutsGone(cuts, first, hand),
      ],
      [0, 0, 13, 13, 17],
    );
    const last = (first: 2, last: 2);
    expect(
      [
        for (final hand in <double>[3, 2.9, 2, 1.9, 0])
          conteCutsGone(cuts, last, hand),
      ],
      [0, -8, -8, -23, -23],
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
