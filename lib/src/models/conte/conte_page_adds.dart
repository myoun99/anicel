import 'conte_sheet_layout.dart';

/// Where a new cut goes in between two cuts of the sheet: after the cut
/// [after] — before the first where it is null — on the line at [y] of its
/// page.
typedef ConteCutSeat = ({String? after, double y});

/// What one page of the conte adds: its [cuts]' seats in the left margin,
/// and the cuts that end on it with the box each is numbered in, at whose
/// foot a panel joins them ([panels]).
typedef ContePageAdds = ({
  List<ConteCutSeat> cuts,
  List<ContePlacedCutBand> panels,
});

/// How much of a row a press on the paper is given at the head or at the
/// foot of a box: a cut's name, its length, a ＋. What lies between two of
/// them is the box's own.
const double conteEndShare = 0.3;

/// What each of [pages] adds, by its place in the book.
///
/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper):
/// 「그냥 컷번호칸쪽의 아래쪽을 패널추가로하고, 컷 추가를 그 왼쪽 여백쪽의
/// 컷 사이에 + 두자. 이러면 언제든지 어떤상황에서든지 사이에 컷 추가나 뒤에
/// 컷 추가같은거 되니까」 — a seat over every cut, and one under the last.
///
/// ⚖️Mine: between two pages the seat is the lower one's, over its first
/// cut — one gap, one ＋; and a film with no cut has one, over its first row.
Map<int, ContePageAdds> conteAddsOf(List<ContePageLayout> pages) {
  final body = [
    for (final page in pages)
      if (page.kind == ContePageKind.body) page,
  ];
  final last = body.lastOrNull;
  final adds = <int, ContePageAdds>{};
  String? above;
  for (final page in body) {
    final cuts = <ConteCutSeat>[];
    for (final band in page.cutBands) {
      if (band.showsNumber) {
        cuts.add((after: above, y: band.cutRect.top));
      }
      above = band.cutId;
    }
    if (identical(page, last)) {
      cuts.add((
        after: above,
        y: page.cutBands.lastOrNull?.cutRect.bottom ?? page.metrics.bodyTop,
      ));
    }
    adds[page.pageIndex] = (
      cuts: cuts,
      panels: [
        for (final band in page.cutBands)
          if (band.showsLength) band,
      ],
    );
  }
  return adds;
}
