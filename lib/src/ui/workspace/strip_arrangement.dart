import '../widgets/strip_pill.dart';

/// Which of the pills beside the tools stand on another strip: undo's
/// cluster on the top one, the panels' buttons on the one across.
typedef StripArrangement = ({bool historyOnTop, bool panelsAcross});

/// Where the pills stand, in a window whose [room] is what a side strip has
/// for its own, down it, and what the top one has left over.
///
/// 🗣️F-750-Q2 (유저 2026-12-25, 「띠는 가로 만들고」): its drawings of a
/// tablet and of a phone on its side — a strip too short for all of its
/// pills gives the undo cluster to the top strip first, and then the panels'
/// buttons to the strip across. ↩️The tools gave way alone: their column
/// scrolled, and on a tablet the last of them stood out of sight.
///
/// Each pill by the buttons it holds: undo's [history] (0 where it is not
/// worn), the [tools], and the [panels]' — those beside the tools, and all
/// the strip across would hold with them among its own. A pill goes only
/// where it fits; what fits nowhere stays, and the tools scroll.
StripArrangement arrangeStrips({
  required ({double down, double top}) room,
  required int history,
  required int tools,
  required ({List<int> beside, List<int> across}) panels,
}) {
  final (:down, :top) = room;
  final (:beside, :across) = panels;
  final historyOnTop =
      history > 0 &&
      StripPill.runOf([history, tools, ...beside]) > down &&
      StripPill.gap + StripPill.extentOf(history) <= top;
  final stays = StripPill.runOf([
    if (history > 0 && !historyOnTop) history,
    tools,
    ...beside,
  ]);
  return (
    historyOnTop: historyOnTop,
    panelsAcross:
        beside.isNotEmpty && stays > down && StripPill.runOf(across) <= down,
  );
}
