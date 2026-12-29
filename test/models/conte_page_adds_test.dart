import 'package:anicel/src/models/conte/conte_page_adds.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_conte_with_words.dart';

/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper): 「컷
/// 추가를 그 왼쪽 여백쪽의 컷 사이에 + 두자. 이러면 언제든지 어떤상황에서든지
/// 사이에 컷 추가나 뒤에 컷 추가같은거 되니까. 패널추가도 문제없고」.
void main() {
  /// The book of a film whose cuts have [panels] panels, one frame each.
  List<ContePageLayout> bookOf(List<int> panels) {
    final base = aConteWithWords();
    return layoutConteBook(
      buildConteSheetSource(
        base.copyWith(
          tracks: [
            base.tracks.single.copyWith(
              cuts: [
                for (final (index, count) in panels.indexed)
                  cutWithWords('$index', {
                    for (var at = 0; at < count; at += 1)
                      at: ('$index-$at', 1, ''),
                  }, length: count),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<ContePageLayout> bodyOf(List<ContePageLayout> pages) => [
    for (final page in pages)
      if (page.kind == ContePageKind.body) page,
  ];

  List<(String?, double)> seatsOf(ContePageAdds adds) => [
    for (final (:after, :y) in adds.cuts) (after, y),
  ];

  List<String> panelsOf(ContePageAdds adds) => [
    for (final band in adds.panels) band.cutId,
  ];

  test('🎯over every cut and under the last there is a seat for one, and at '
      'the foot of every cut a panel', () {
    final pages = bookOf([1, 2, 1]);
    final page = bodyOf(pages).single;
    final adds = conteAddsOf(pages);

    expect(adds.keys, [page.pageIndex], reason: 'the cover adds nothing');
    final its = adds[page.pageIndex]!;
    final m = page.metrics;
    expect(seatsOf(its), [
      (null, m.rowTop(0)),
      ('0', m.rowTop(1)),
      ('1', m.rowTop(3)),
      ('2', m.rowTop(4)),
    ]);
    expect(panelsOf(its), ['0', '1', '2']);
    expect(its.panels[1].cutRect.bottom, m.rowTop(3));
  });

  test('a cut over two pages takes its panel where it ends, and where the '
      'page breaks it is no seat', () {
    final pages = bookOf([3, 4, 1]);
    final [first, second] = bodyOf(pages);
    final adds = conteAddsOf(pages);
    final m = first.metrics;

    expect(seatsOf(adds[first.pageIndex]!), [
      (null, m.rowTop(0)),
      ('0', m.rowTop(3)),
    ]);
    expect(panelsOf(adds[first.pageIndex]!), ['0']);
    expect(seatsOf(adds[second.pageIndex]!), [
      ('1', m.rowTop(2)),
      ('2', m.rowTop(3)),
    ]);
    expect(panelsOf(adds[second.pageIndex]!), ['1', '2']);
  });

  test('between two pages the seat is over the lower one\'s first cut, and a '
      'full last page has one at its foot', () {
    final pages = bookOf([5, 5]);
    final [first, second] = bodyOf(pages);
    final adds = conteAddsOf(pages);
    final m = first.metrics;

    expect(seatsOf(adds[first.pageIndex]!), [(null, m.rowTop(0))]);
    expect(seatsOf(adds[second.pageIndex]!), [
      ('0', m.rowTop(0)),
      ('1', m.rowTop(5)),
    ]);
  });

  test('a film with no cut is laid on one empty page, whose head is the seat '
      'of its first', () {
    final pages = bookOf([]);
    final page = bodyOf(pages).single;
    final its = conteAddsOf(pages)[page.pageIndex]!;

    expect(seatsOf(its), [(null, page.metrics.rowTop(0))]);
    expect(its.panels, isEmpty);
  });
}
