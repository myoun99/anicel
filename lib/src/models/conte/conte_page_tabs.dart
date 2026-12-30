import 'dart:ui' show Rect;

import '../frame_id.dart';
import 'conte_sheet_layout.dart';
import 'conte_sheet_source.dart';

/// What a handle of the paper carries, by what it stays known by while it
/// moves: a cut its id, a panel the cel it shows and which of the panels
/// showing it this is — a panel with nothing drawn, its cut's place.
typedef ConteTabOf = ({String? cutId, FrameId? cel, int nth});

/// A HANDLE of the conte's paper: what it carries ([of]), the cell it stands
/// at — a cut's its first — and where it lies on its page ([rect], in the
/// page's points).
typedef ConteTab = ({ConteTabOf of, ContePlacedCell cell, Rect rect});

/// How wide a handle is, in the page's points.
///
/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper-Q4): 「한
/// 칸만큼 세로길이 차지하게하고, 좌우를 좀 더 얇게. 지금의 절반정도」 — and
/// -Q7: 「줌에따라 크기 바뀌게하자. +버튼도 그렇게되니까 통일할겸」.
const double conteTabWidth = 9;

/// The handles of each of [pages], by its place in the book.
///
/// 🗣️유저 2026-12-29: 「해당 칸의 왼쪽에 딱 붙어있고」 · 「손잡이 둘다 모양새
/// 통일하고싶음. 위치만 다르단느낌」 — a cut's stands against the box its
/// number is in, by its first cell alone, and a panel's against its picture;
/// 「패널이 하나면 초수가 패널초수 안보이게하듯이 패널손잡이도 없게」 — the
/// one question ([ConteCutSource.tellsItsPanels]).
Map<int, List<ConteTab>> conteTabsOf(
  ConteSheetSource source,
  List<ContePageLayout> pages,
) {
  final shown = <FrameId, int>{};
  ConteTabOf panelOf(ContePlacedCell cell) => switch (cell.source.frameId) {
    final cel? => (
      cutId: null,
      cel: cel,
      nth: shown.update(cel, (nth) => nth + 1, ifAbsent: () => 0),
    ),
    null => (cutId: cell.cutId, cel: null, nth: cell.cellIndex + 1),
  };
  Iterable<ConteTab> tabsAt(ContePlacedCell cell, ConteSheetMetrics m) sync* {
    // One cell tall, however many rows a camera's picture takes.
    Rect against(double left) => Rect.fromLTWH(
      left - conteTabWidth,
      m.rowTop(cell.rowOnPage),
      conteTabWidth,
      m.rowHeight,
    );
    if (cell.cellIndex == 0) {
      yield (
        of: (cutId: cell.cutId, cel: null, nth: 0),
        cell: cell,
        rect: against(m.cutColumnLeft),
      );
    }
    if (source.cutById(cell.cutId).tellsItsPanels) {
      yield (
        of: panelOf(cell),
        cell: cell,
        rect: against(cell.pictureRect.left),
      );
    }
  }

  return {
    for (final page in pages)
      page.pageIndex: [
        for (final cell in page.cells) ...tabsAt(cell, page.metrics),
      ],
  };
}

/// Whether [tab] carries its whole cut.
bool carriesTheCut(ConteTabOf tab) => tab.cutId != null && tab.nth == 0;
