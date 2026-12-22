import '../../core/names_alike.dart';
import '../../models/frame_id.dart';
import '../../models/import/picture_run.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_mark.dart';
import 'digital_sheet_rows.dart' show DigitalSheetBlock;
import 'import_layer_spot.dart' show BlankCelsSpot;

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

/// Pictures that would fill the blank cels of a row ([rowOfTheBlankCelsOf]):
/// the frame each is there, and the label their names say.
typedef PicturesForBlankCels = ({List<String> frames, LayerMark said});

/// The pictures of a file, and the row whose blank cels they are the drawings
/// of ([rowOfTheBlankCelsOf]).
typedef PicturesOfBlankCels = ({Layer row, PicturesForBlankCels pictures});

/// WHO FILLS THE BLANK CELS THERE ARE, of the files that came together: each
/// by its key, as they are listed, that [_wants] a row's.
///
/// ⚠️Whether one comes in to fill them is asked of each ONCE, not once for
/// every other: a window shows the answer of every row it has, many times
/// over (card the-import-window-reads-every-name-again-for-every-row).
final class BlankCelsWanted<K> {
  BlankCelsWanted(this._wants, {required bool Function(K file) comesToFill})
    : _coming = {
        for (final file in _wants.keys)
          if (comesToFill(file)) file,
      };

  final Map<K, PicturesOfBlankCels> _wants;
  final Set<K> _coming;
  final Map<K, BlankCelsSpot?> _spots = {};

  /// The blank cels [file]'s pictures fill, were it to come in for them —
  /// null where it wants none, or others that do come in fill them
  /// ([fillersOf]).
  BlankCelsSpot? spotOf(K file) => _spots.putIfAbsent(file, () {
    final its = _wants[file];
    if (its == null) {
      return null;
    }
    final (:row, :pictures) = its;
    final fill = fillersOf(row, {
      for (final MapEntry(key: each, value: wants) in _wants.entries)
        if (wants.row.id == row.id && (each == file || _coming.contains(each)))
          each: wants.pictures,
    });
    return fill.contains(file) ? BlankCelsSpot(row.id, said: pictures.said) : null;
  });
}

/// Which of [all], each by its key and as they are listed, fill [row]'s blank
/// cels where all of them would: those of one stage — the one its block is a
/// sheet of, as of the rows a sheet comes in with
/// ([DigitalSheetBlock.bornLabel]), else the row's own, else the first
/// listed's — but one of a cel that another of them has.
///
/// 🐛2026-12-22 (상담): the LO and the 원화 of a cut brought after its sheet,
/// and the LO filled the 원화's cels. ⚠️Not by the row's label alone: a 원화
/// sheet is laid on an LO's row as well, where a hand has been on it — of 16
/// real cuts the A they had was the LO's and the sheet's B the 원화's
/// (검증/서피스). Nor one of them for the row: an A1 and a larger A2 are no run,
/// and each is its own cel's.
Set<K> fillersOf<K>(Layer row, Map<K, PicturesForBlankCels> all) {
  final stage = [
    for (final process in [
      DigitalSheetBlock.of(row).bornLabel.process,
      row.mark.process,
    ])
      ...all.values.where((each) => each.said.process == process),
    ...all.values,
  ].first.said;
  final drawn = <String>{};
  final fill = <K>{};
  for (final MapEntry(:key, value: each) in all.entries) {
    if (each.said == stage && !each.frames.any(drawn.contains)) {
      drawn.addAll(each.frames);
      fill.add(key);
    }
  }
  return fill;
}
