import '../conte_group.dart' show storyboardLayerForCut;
import '../cut.dart';
import '../storyboard_coverage.dart' show storyboardConteStart;
import 'conte_sheet_layout.dart';

/// A cell of the conte paper where it lies: the page it is on (the index
/// the panel turns to) and the cell.
typedef ContePlayheadCell = ({int page, ContePlacedCell cell});

/// WHERE THE PLAYHEAD STANDS ON THE CONTE PAPER — the cell of a cut that
/// prints a frame of the cut's own, and its page: the place the paper
/// washes and the page it turns to.
///
/// 🗣️conte-paper-follows-the-active-cut-and-the-playhead (유저 2026-12-14,
/// 관제 전달 Q1 = 3 · Q2 over).
///
/// A frame before the cut's first cell or past its last — an O.L's
/// のりしろ, the frames a cut's own axis runs before its start — stands on
/// that first or last cell: the cut is the one the playhead names (관제
/// 12-13: 「cutUnderPlayhead 의 답 그대로」), and that cell is where it lies
/// on the paper. ⚠️The nearest cell is my reading, no user's word.
///
/// Kept by cut, built once for a book (its pages are laid again only when
/// the project changes), so a playback tick finds its cell among its cut's
/// alone however long the film.
class ContePlayheadIndex {
  ContePlayheadIndex(List<ContePageLayout> pages)
    : _byCut = _byCutOf(pages);

  final Map<String, List<ContePlayheadCell>> _byCut;

  static Map<String, List<ContePlayheadCell>> _byCutOf(
    List<ContePageLayout> pages,
  ) {
    final byCut = <String, List<ContePlayheadCell>>{};
    for (final page in pages) {
      for (final cell in page.cells) {
        (byCut[cell.cutId] ??= []).add((page: page.pageIndex, cell: cell));
      }
    }
    return byCut;
  }

  /// The cell of [cut] that prints its own frame [ownFrame], or none where
  /// the paper prints no cell of that cut.
  ///
  /// A cell counts the CONTE's frames, which begin [storyboardConteStart]
  /// into the cut's own in a cut an O.L arrives into (F-227) — the
  /// builder's count. ↩️The own frame was read as the conte's: in such a
  /// cut the wash stood that many frames on, a cell late.
  ContePlayheadCell? at(Cut cut, int ownFrame) {
    final frame =
        ownFrame -
        storyboardConteStart(storyboardLayerForCut(cut)?.timeline);
    final cells = _byCut[cut.id.value];
    if (cells == null || cells.isEmpty) {
      return null;
    }
    for (final placed in cells) {
      if (frame < placed.cell.source.endFrameExclusive) {
        return placed;
      }
    }
    return cells.last;
  }
}
