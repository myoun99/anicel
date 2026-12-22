import '../../core/names_alike.dart';
import '../../models/frame_id.dart';
import '../../models/import/picture_run.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_mark.dart';

/// THE BLANK CELS OF A ROW ARE DRAWN BY PICTURES BROUGHT AFTER THEM — a
/// timesheet laid with none makes a cel for each of its numbers, and the
/// pictures of a row called so are those cels' drawings: each in its cel,
/// wherever that stands, the timing as it was.
///
/// 🗣️유저 2026-12-22 (a-digital-sheet-is-checked-from-every-side-Q2): 「빈
/// 셀에 채운다」 · 「클튜동작 확인하면서. 이게 좋아보이긴함.」 — Clip Studio
/// shows a cel folder's picture at every frame its cel stands on, the moment
/// it is in the folder, and one the timeline has no cel of stays in the
/// folder (its own window, 검증/메인PC 2026-12-22).

/// The cel of [row] each of [pictures] — frames of a row called as it is
/// (`pictureNamesOf`) — is the drawing of, by its place; null where the row
/// has none.
List<FrameId?> celsDrawnBy(List<String> pictures, {required Layer row}) {
  final cels = {
    // Of two of a number the first is the row's.
    for (final cel in row.frames.reversed)
      if (cel.celNumber case final number?)
        halfWidthOf(frameNameOnColumn(number, column: row.name)): cel.id,
  };
  return [for (final picture in pictures) cels[picture]];
}

/// The pictures a file brings, as their names have them (`pictureNamesOf`):
/// the row they are called as, and the frame each is there.
typedef PicturesOfARow = ({String row, List<String> frames});

/// The row of [rows] whose blank cels [pictures] are the drawings of: one
/// called as theirs is, as the label their names [said] has it, with a cel
/// that stands on its timeline for one of them — of several, the one with a
/// cel for the most, and of two alike the 원화's. Null where there is none,
/// and they are a row of their own.
///
/// 🗣️(판단 = 관제 2026-12-22) 「그림이 있는 셀은 덮지 않고, 하나라도 겹치면 새
/// 레이어」 — asked of every row of the name: pictures of a 원화 that is drawn
/// already are none of the 동화's blank cels beside it.
Layer? rowOfTheBlankCelsOf(
  PicturesOfARow pictures, {
  required LayerMark said,
  required Iterable<Layer> rows,
  required bool Function(LayerId row, FrameId cel) holdsAPicture,
}) {
  bool isTheirs(Layer row) =>
      sameRowName(row.name, pictures.row) &&
      row.mark.revise == said.revise &&
      (said == LayerMark.none ||
          layerTakesTheCelBlock(row) ==
              layerTakesTheCelBlock(row.copyWith(mark: said)));

  final theirs = [
    for (final row in rows.where(isTheirs))
      (
        row: row,
        cels: celsDrawnBy(pictures.frames, row: row).nonNulls.toList(),
      ),
  ];
  if (theirs.any(
    (each) =>
        each.cels.toSet().length < each.cels.length ||
        each.cels.any((cel) => holdsAPicture(each.row.id, cel)),
  )) {
    return null;
  }
  ({Layer row, List<FrameId> cels})? best;
  for (final ofTheCelBlock in const [false, true]) {
    for (final each in theirs) {
      if (layerTakesTheCelBlock(each.row) == ofTheCelBlock &&
          each.cels.length > (best?.cels.length ?? 0) &&
          each.row.timeline.values.any(
            (block) => each.cels.contains(block.frameId),
          )) {
        best = each;
      }
    }
  }
  return best?.row;
}
