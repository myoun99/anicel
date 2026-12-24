import 'dart:collection';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/collection_equality.dart';
import '../../core/names_alike.dart';
import '../../models/attached_layer_resolve.dart' show attachedGroupEndIndex;
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/import/digital_sheet.dart';
import '../../models/import/picture_run.dart'
    show RunPicture, frameNameOnColumn;
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../../models/layer_process.dart';
import '../../models/leading_zeros.dart';
import '../../models/new_row_placement.dart';
import '../../models/sheet_sources.dart'
    show SheetBooks, sheetBookNameOf, sheetBookTag;
import '../../models/timeline_exposure.dart';
import '../../models/timeline_run_behavior.dart' show TimelineRunEdgeMark;
import '../export/xdts_builder.dart' show withoutUnsaidDrawings;
import 'digital_sheet_reader.dart' show celsOnSheetOf;

/// The two blocks of cel columns a sheet has: the ACTION block's rows
/// (원화) and the CELL block's (동화).
enum DigitalSheetBlock {
  action,
  cell;

  /// The block a cel row called as a column of either is of.
  static DigitalSheetBlock of(Layer row) =>
      layerTakesTheCelBlock(row) ? cell : action;

  /// Whether [row] is of this block's — one [layerTakesSheetCelColumn]
  /// answers for, whether its sheet switch is on or off.
  bool holds(Layer row) =>
      layerTakesSheetCelColumn(row.copyWith(onTimesheet: true)) &&
      of(row) == this;

  /// The label a row made for the block is born with: the one that puts it
  /// there ([layerTakesTheCelBlock]).
  LayerMark get bornLabel => LayerMark(
    process: switch (this) {
      action => LayerProcess.key,
      cell => LayerProcess.inbetween,
    },
  );
}

/// The rows of a cut a sheet is laid on, and what they do not say themselves:
/// which are the ones [brought] in with the sheet, its pictures, which of
/// their cels have a picture, and which are not to be had — [spokenFor],
/// another block's ([broughtForAnother]).
typedef RowsUnderASheet = ({
  List<Layer> layers,
  Set<LayerId> brought,
  bool Function(LayerId row, FrameId cel) holdsAPicture,
  Set<LayerId> spokenFor,
});

/// The cel columns a sheet says something in, of one block — [of] none where
/// the file does not say which of the two they are.
typedef CelBlockSaid = ({
  DigitalSheetBlock? of,
  List<DigitalSheetCelRow> columns,
});

/// The cel blocks [sheet] says something in. A block with nothing on it is
/// how a blank sheet is printed — a 原画 sheet's CELL block is — and lays
/// nothing over the rows of the cut.
List<CelBlockSaid> celBlocksSaid(DigitalSheet sheet) => [
  for (final (of, columns) in [
    (DigitalSheetBlock.action, sheet.action),
    (DigitalSheetBlock.cell, sheet.cell),
    (null, sheet.eitherBlock),
  ])
    if (columns != null && columns.any((column) => column.cels.isNotEmpty))
      (of: of, columns: columns),
];

/// Of [rows], which came in with the sheets being laid on one cut, the ones
/// [said] leaves to another of [all] that writes on a column of the name:
/// the ones of that block's label and not of its own, and the ones it writes
/// nothing on itself.
///
/// A row that came in is had by a column of either block (판단 = 관제
/// 2026-12-22: 「함께 온 행 — 라벨을 묻지 않는다」), so without this the first
/// block laid would have them all. A row that was there is had by its label
/// alone, which is one block's: no two are ever laid on one.
///
/// ⛔Not kept from another of the SAME block: two sheets of a cut that say it
/// — our TDTS and the 원화 half of our XDTS, opened together — are laid on
/// the same rows, the later over the former, and one that does not say its
/// block may be either's. ↩️(Not landed) the rows a sheet was on were kept
/// from every sheet after it, and each made a row of its own of every name
/// (캔버스 베이스 패널 2026-12-22).
Set<LayerId> broughtForAnother(
  CelBlockSaid said, {
  required Iterable<CelBlockSaid> all,
  required Iterable<Layer> rows,
}) {
  bool writesOn(CelBlockSaid block, Layer row) => block.columns.any(
    (column) => column.cels.isNotEmpty && sameRowName(column.name, row.name),
  );
  // Whether [row] is of [other]'s label and not of [said]'s, which says one.
  bool isOthers(CelBlockSaid other, Layer row) =>
      said.of?.holds(row) == false && (other.of?.holds(row) ?? false);
  return {
    for (final row in rows)
      if (all.any(
        (other) =>
            writesOn(other, row) &&
            (!writesOn(said, row) || isOthers(other, row)),
      ))
        row.id,
  };
}

/// What a name is met by, each before the next: the name as it is spelled,
/// then in either case and width ([sameRowName]).
const List<bool Function(String name, String other)> _sameNames = [
  _spelledTheSame,
  sameRowName,
];

bool _spelledTheSame(String name, String other) => name.trim() == other.trim();

/// The row of [rows] each of [names] is, by its place among them — one row
/// no more than one name's, and none a null's. ⚠️As Clip Studio finds them
/// (관제 2026-12-19, the program itself), whatever their orders.
Map<int, Layer> rowsByName(Iterable<String?> names, Iterable<Layer> rows) {
  final free = [...rows];
  final rowOf = <int, Layer>{};
  for (final same in _sameNames) {
    for (final (index, name) in names.indexed) {
      final named = name == null || rowOf.containsKey(index)
          ? null
          : free.where((row) => same(row.name, name)).firstOrNull;
      if (named != null) {
        free.remove(named);
        rowOf[index] = named;
      }
    }
  }
  return rowOf;
}

/// What the cels on [column] are called as frames of its row
/// ([frameNameOnColumn]), in the width they are compared in.
Set<String> framesOnColumn(DigitalSheetCelRow column) => {
  for (final cel in column.cels)
    if (cel.number case final number?)
      halfWidthOf(frameNameOnColumn(number, column: column.name)),
};

/// Which block's columns write the drawings of a run, by the sheets that came
/// with it — WORKED OUT ONCE for all the pictures of the run, for as long as
/// the sheets are as they were read.
///
/// 🐛Each picture had an answer of its own, and read the numbers of its whole
/// run for it: a window of one run of 800 kept a core busy for most of a
/// minute, a sheet beside it or none (검증/서피스 2026-12-23).
final class BlocksOfRuns {
  /// How many were worked out, for a test of that.
  @visibleForTesting
  static int debugWorkedOut = 0;

  final Map<(Object, String, List<RunPicture>), DigitalSheetBlock?> _found =
      {};

  /// The block whose columns called [name], on [sheets], write the more of
  /// [pictures], a run's: the one they are the drawings of. Null where no
  /// column of either writes one; of two that write as many, the 원화's.
  /// [cameWith] is the one object for all that [sheets] answers the same.
  ///
  /// 🗣️(판단 = 관제 2026-12-22, 유저께 알림) 「시트가 그 그림이 어느 칸의 것인지
  /// 말해 준다」 — a studio's TDTS has the timing of both, 원화 A to its 8 and
  /// 동화 A to its 15, and fifteen drawings came in on the 원화's (검증/서피스,
  /// 27 cuts of 27). The cuts of a 겸용 write their drawings between them:
  /// 🐛counted a cut at a time, a 원화 C of 14 on one and 4 on the other lost
  /// its eighteen to the one 동화 of 18 (검증/서피스 2026-12-22, before it was
  /// in any build).
  DigitalSheetBlock? of(
    Object cameWith,
    String name,
    List<RunPicture> pictures,
    Iterable<DigitalSheet> Function() sheets,
  ) => _found.putIfAbsent(
    (cameWith, name, pictures),
    () => _writing(name, pictures, sheets()),
  );

  static DigitalSheetBlock? _writing(
    String name,
    List<RunPicture> pictures,
    Iterable<DigitalSheet> sheets,
  ) {
    debugWorkedOut += 1;
    late final frames = {for (final picture in pictures) picture.frame};
    int written(DigitalSheetBlock block) => {
      for (final sheet in sheets)
        for (final said in celBlocksSaid(sheet))
          if (said.of == block)
            for (final column in said.columns)
              if (sameRowName(column.name, name))
                ...framesOnColumn(column).intersection(frames),
    }.length;
    final action = written(DigitalSheetBlock.action);
    final cell = written(DigitalSheetBlock.cell);
    return cell > action
        ? DigitalSheetBlock.cell
        : action > 0
        ? DigitalSheetBlock.action
        : null;
  }
}

/// Whether a column with nothing on it says of [row], found by its name,
/// that it has nothing: of one the cut's own sheet prints.
///
/// 🚨A sheet has its seven cel columns and its two of camerawork whatever the
/// cut has (F-730), so one we wrote names `B` of a cut whose B is switched
/// off — laid back on that cut, it took every block off the row.
bool emptyColumnSaysOf(Layer row) => row.onTimesheet;

/// The rows of a cut, [on], its own sheet prints in the block of [columns]
/// whose name is none of theirs — [block], or the one they lie in where the
/// file does not say ([_placesOf]).
List<LayerId> rowsNotNamed(
  List<DigitalSheetCelRow> columns, {
  required DigitalSheetBlock? block,
  required RowsUnderASheet on,
}) {
  final theirs = _placesOf(columns, said: block, on: on).block;
  return [
    for (final row in on.layers)
      if (row.onTimesheet &&
          theirs.holds(row) &&
          !columns.any((column) => sameRowName(column.name, row.name)))
        row.id,
  ];
}

/// [columns] — a sheet's [block], null where the file does not say which of
/// the two they are — laid on a cut's rows, [on].
///
/// 🗣️유저 2026-12-19: 「기본적으론 다 클튜대로야」 — as Clip Studio lays one
/// (관제 2026-12-19, the program itself): a row is found BY ITS NAME
/// wherever it stands, and the rows there keep their order; a name no row
/// has is a new row, at its place in the sheet's order — but for an empty
/// column, which is how a blank sheet is printed; what a row held is
/// replaced whole by the sheet's; a number none of its cels has is a cel
/// with the name alone. ⚠️Not as it does in one thing: a row switched off is
/// found too — Clip Studio makes a second of its name (판단 = 관제, 유저가
/// 맡김 2026-12-20) — where the sheet has something for it: an empty column
/// is a blank sheet's there as well ([emptyColumnSaysOf]).
///
/// A cel the sheet does not place stays in its row's bank, its picture
/// with it ([CelBankLanes]'s law).
///
/// A row that shows what the sheet says already ([celsOnSheetOf], a nameless
/// drawing of it wearing [unnamedMark]) is left as it is, with its holds and
/// the notes on its blocks: a sheet of ours laid again changes nothing. One
/// that is changed loses its holds and repeats: the sheet says every frame,
/// and one it leaves empty is empty.
///
/// Of several rows of its name a column is the one that came in with the
/// sheet, and the one with a picture ([_rowsForColumns]).
///
/// A row nobody has touched ([_isAsItWasBorn]) is labelled as one made for
/// the sheet is.
///
/// An IMAGE row holds one picture to its cut's end, whatever its timeline is
/// made (D22): one the sheet says more of is an animation row. 🐛2026-12-22
/// (캔버스 베이스 패널): a picture brought in by itself is an image row, and a
/// sheet laid on it after changed nothing.
///
/// The cut is [playbackFrameCount] long and drawn for [drawnFrameCount] with
/// the sheet on it, the sheet's own length.
List<Layer> layCelColumns(
  List<DigitalSheetCelRow> columns, {
  required DigitalSheetBlock? block,
  required RowsUnderASheet on,
  required int playbackFrameCount,
  required int drawnFrameCount,
  required InbetweenMark unnamedMark,
  required LayerId Function() nextLayerId,
  required FrameId Function(LayerId layerId) nextFrameId,
}) {
  final laid = [...on.layers];
  // Every column's row is found before one is made: a made row stands by
  // the rows its neighbours in the sheet are.
  final (block: theirs, :rowOf) = _placesOf(columns, said: block, on: on);

  Layer relaid(Layer row, List<DigitalSheetCel> written) {
    final cels = _asTheRowCallsThem(row, written);
    final shown = celsOnSheetOf(
      _asPrinted(row, on),
      duration: drawnFrameCount,
      playbackFrameCount: playbackFrameCount,
      unnamedMark: unnamedMark,
    );
    if (_sameOnSheet(shown, cels)) {
      return row;
    }
    final laid = _withCels(
      _isAsItWasBorn(row, on) ? row.copyWith(mark: theirs.bornLabel) : row,
      cels,
      nextFrameId,
    );
    final onePicture = cels.every(
      (cel) => cel.start == 0 && cel.length >= drawnFrameCount,
    );
    return row.kind.holdsSingleCel && !onePicture
        ? laid.copyWith(kind: LayerKind.animation)
        : laid;
  }

  for (final (index, (:name, :cels)) in columns.indexed) {
    if (rowOf[index] case final found?) {
      final at = laid.indexWhere((row) => row.id == found);
      if (cels.isNotEmpty || emptyColumnSaysOf(laid[at])) {
        laid[at] = relaid(laid[at], cels);
      }
      continue;
    }
    // The columns a blank sheet is printed with hold nothing to make a row
    // for.
    if (cels.isEmpty) {
      continue;
    }
    final place = newRowPlacement(laid, _seatOf(index, rowOf, laid));
    final id = nextLayerId();
    rowOf[index] = id;
    laid.insert(
      place.index,
      relaid(
        Layer(
          id: id,
          name: name,
          mark: theirs.bornLabel,
          frames: const [],
          timeline: const {},
          folderId: place.folderId,
        ),
        cels,
      ),
    );
  }

  return laid;
}

/// Whether [row], one of [on]'s, is as a row made from nothing is born: its
/// kind's label on it ([LayerMark.bornOfKind]), nothing its sheet would print,
/// and no cel in its bank with a name or a picture — a row of a 겸용 cut shows
/// none of the cels the others do.
///
/// 🐛2026-12-22 (상담): a new project's own A stayed an LO under a 원화 sheet,
/// beside the 원화 B the sheet made. ⚠️One the person called LO reads the same,
/// and is the sheet's as well (판단 = 관제 2026-12-22).
bool _isAsItWasBorn(Layer row, RowsUnderASheet on) =>
    row.mark == LayerMark.bornOfKind(row.kind) &&
    _asPrinted(row, on).timeline.isEmpty &&
    row.frames.every(
      (cel) => celNumberOf(cel.name) == null && !on.holdsAPicture(row.id, cel.id),
    );

/// [row], one of [on]'s, as the cut's own sheet has it
/// ([withoutUnsaidDrawings]).
Layer _asPrinted(Layer row, RowsUnderASheet on) => withoutUnsaidDrawings(
  row,
  holdsAPicture: (cel) => on.holdsAPicture(row.id, cel),
);

/// The rows [on], with one for each of [sheet]'s books they have none for: a
/// 美術 row of no picture, by the book's name, standing over the column the
/// sheet marks it over, in its ACTION block.
///
/// A book is there where a picture row prints as it does, or is named it
/// ([sheetBookNameOf]), and every book of a tag the cut's own sheet prints
/// ([marked]) is: a sheet of ours laid again makes none.
///
/// 🗣️(판단 = 관제, 유저가 맡김 2026-12-20): books are in the first version.
/// Clip Studio has none to follow: an XDTS has no place for one.
List<Layer> layBooks(
  DigitalSheet sheet, {
  required List<SheetBooks> marked,
  required RowsUnderASheet on,
  required LayerId Function() nextLayerId,
}) {
  final laid = [...on.layers];
  final printed = {
    for (final (boundary: _, :books) in marked)
      for (final shortened in const [true, false])
        sheetBookTag(books, shortened: shortened),
  };
  final rowOf = _placesOf(
    sheet.action ?? const [],
    said: DigitalSheetBlock.action,
    on: on,
  ).rowOf;
  for (final (:boundary, :label) in sheet.books) {
    if (printed.contains(label)) {
      continue;
    }
    var seat = _seatOf(boundary, rowOf, laid);
    for (final name in bookNamesIn(label)) {
      final there = laid.indexWhere((row) => _printsAsBook(row, name));
      if (there < 0) {
        final place = newRowPlacement(laid, seat);
        laid.insert(
          place.index,
          Layer(
            id: nextLayerId(),
            name: name,
            kind: LayerKind.image,
            mark: const LayerMark(process: LayerProcess.art),
            frames: const [],
            timeline: const {},
            folderId: place.folderId,
          ),
        );
        seat = place.index + 1;
      } else if (there >= seat) {
        seat = there + 1;
      }
    }
  }
  return laid;
}

bool _printsAsBook(Layer row, String name) {
  if (row.kind != LayerKind.image && row.kind != LayerKind.animation) {
    return false;
  }
  final (row: word, :picture) = sheetBookNameOf(row);
  return word.trim() == name || '$word${picture ?? ''}'.trim() == name;
}

/// The books a tag names: 「BOOK1,2,boo1」 is BOOK1, BOOK2 and boo1 — a
/// number alone has the word of the book before it, as [sheetBookTag]
/// leaves it out.
List<String> bookNamesIn(String label) {
  final names = <String>[];
  var word = '';
  for (final part in label.split(RegExp('[,、，]'))) {
    final written = part.trim();
    if (written.isEmpty) {
      continue;
    }
    final number = _numberAlone.hasMatch(written);
    names.add(number ? '$word$written' : written);
    if (!number) {
      word = written.replaceFirst(_numberAtTheEnd, '');
    }
  }
  return names;
}

final RegExp _numberAlone = RegExp(r'^\d+$');
final RegExp _numberAtTheEnd = RegExp(r'\d+$');

/// Where a sheet's [columns] lie on a cut: the block they are of, and the row
/// each is, by its place among them.
///
/// The block is the one the file [said]. One that says neither is found by
/// its names in both — 🗣️(판단 = 관제 2026-12-22) 「이름이 먼저다. A 가
/// 하나뿐이면 라벨이 무엇이든 그 A 가 받는다」 — and is of the CELL block
/// where every row it writes on is: a row made for it is born there, and the
/// rows it does not name are that block's. ⚠️A column with nothing on it is
/// one of that block's rows or none: a sheet prints its seven columns whatever
/// the cut has (F-730), so a blank B there is no word of the other block's.
/// Nor has it a row one written on is called as: 🐛2026-12-22 (상담) of a
/// sheet's Ａ and a blank A beside it, the pictures' A was the blank one's,
/// and Ａ a row of its own with none.
({DigitalSheetBlock block, Map<int, LayerId> rowOf}) _placesOf(
  List<DigitalSheetCelRow> columns, {
  required DigitalSheetBlock? said,
  required RowsUnderASheet on,
}) {
  final rows = _rowsForColumns(
    [for (final column in columns) column.name.trim()],
    said,
    on,
  );
  Map<int, Layer> ofThose(Iterable<Layer> rows, {required bool written}) =>
      rowsByName(
        columns.map(
          (column) => column.cels.isNotEmpty == written ? column.name : null,
        ),
        rows,
      );
  final had = ofThose(rows, written: true);
  final found = {
    ...had,
    ...ofThose(rows.where((row) => !had.containsValue(row)), written: false),
  };
  final writtenOn = [
    for (final MapEntry(key: index, value: row) in found.entries)
      if (columns[index].cels.isNotEmpty) row,
  ];
  final block =
      said ??
      (writtenOn.isNotEmpty && writtenOn.every(DigitalSheetBlock.cell.holds)
          ? DigitalSheetBlock.cell
          : DigitalSheetBlock.action);
  return (
    block: block,
    rowOf: {
      for (final MapEntry(key: index, value: row) in found.entries)
        if (columns[index].cels.isNotEmpty || block.holds(row)) index: row.id,
    },
  );
}

/// THE ROWS A SHEET'S COLUMNS, called [names], ARE LAID ON — the one place
/// that says which, of those [on] the cut. They are looked through as they
/// come here: the ones brought in with it before the rest, each in their own
/// order — and the rows that correct another's drawings, as their label says,
/// after all of those. `A1` · `A2` and `A1s` · `A2s` come in as two rows
/// called A (`pictureNamesOf`), and the sheet's A is the one corrected.
///
/// Among the rows of either, the ones spelled as the column is come before
/// the ones of its name in another case or width ([_sameNames]).
///
/// Where more rows of a name are alike in that than there are columns of it,
/// the ones with a picture are the ones: 🗣️유저 2026-12-22 (F-741) 「xdts같은거만
/// 하나만 임포트해서 타임라인 바꾸는것도 포함된거지」 — a new project's own A,
/// blank, took the sheet from the A the pictures had come in as. ⚠️Which of
/// them there is a column for, not whose the first column is: a sheet of ours
/// has a column for the blank one too, and laid again it changes nothing.
///
/// Of those, the ones of the stage the block is a sheet of ([bornLabel]: 원화,
/// 동화) are before the block's other rows: 🐛2026-12-22 (상담) the LO and the
/// 원화 of a cut brought with its sheet, and the LO took the timing — it
/// stands first, as `01_LO` does before `02_原画`; 18 of 60 real cuts have
/// both.
///
/// They are the rows of the block the file [said] they are of. Where it says
/// neither they are both blocks', and of a 원화 A and a 동화 A alike in all
/// that, the 원화 one is the one (판단 = 관제, 유저가 맡김 2026-12-20:
/// 「없으면 원화」).
///
/// But a row that came in with the sheet is a column's whichever its label is
/// (판단 = 관제 2026-12-22), one of the block's label before the other's: A1 ·
/// A2 beside our own file of the 동화 came in as LO, and the sheet's A was a
/// blank row beside theirs. What another column is to have ([broughtForAnother],
/// one of a sheet laid before) is no one's ([RowsUnderASheet]).
List<Layer> _rowsForColumns(
  List<String> names,
  DigitalSheetBlock? said,
  RowsUnderASheet on,
) {
  final theirs = said == null ? DigitalSheetBlock.values : [said];
  final blocks = {...theirs, ...DigitalSheetBlock.values};
  final free = on.layers.where((row) => !on.spokenFor.contains(row.id));
  final pictured = {
    for (final row in free)
      if (row.frames.any((cel) => on.holdsAPicture(row.id, cel.id))) row.id,
  };
  final alike = [
    for (final corrects in [false, true])
      for (final cameWithIt in [true, false])
        [
          for (final row in free)
            if ((row.mark.revise != null) == corrects &&
                on.brought.contains(row.id) == cameWithIt &&
                (cameWithIt ? blocks : theirs).any((of) => of.holds(row)))
              row,
        ],
  ];
  final columnsLeft = [...names];
  final taken = <LayerId>{};
  void take(Iterable<Layer> rows, bool Function(String, String) same) {
    for (final row in rows) {
      final at = taken.contains(row.id)
          ? -1
          : columnsLeft.indexWhere((name) => same(name, row.name));
      if (at >= 0) {
        columnsLeft.removeAt(at);
        taken.add(row.id);
      }
    }
  }

  for (final group in alike) {
    final asSought = [
      for (final hasAPicture in [true, false])
        for (final block in blocks)
          for (final ofItsStage in [true, false])
            ...group.where(
              (row) =>
                  pictured.contains(row.id) == hasAPicture &&
                  block.holds(row) &&
                  (row.mark.process == block.bornLabel.process) == ofItsStage,
            ),
    ];
    for (final same in _sameNames) {
      take(asSought, same);
    }
  }
  return [
    for (final row in alike.expand((group) => group))
      if (taken.contains(row.id)) row,
  ];
}

/// Whether a row showing [shown] shows what a sheet says, [said] — a ring
/// the sheet does not draw asked of nobody.
bool _sameOnSheet(List<DigitalSheetCel> shown, List<DigitalSheetCel> said) =>
    shown.length == said.length &&
    shown.indexed.every((entry) {
      final (at, cel) = entry;
      final other = said[at];
      return cel.start == other.start &&
          cel.length == other.length &&
          cel.number == other.number &&
          (other.headMark == null || cel.headMark == other.headMark) &&
          mapEquals(cel.marks, other.marks);
    });

/// Where in [stack] the row for column [index], or a book before that column,
/// goes: right above the row of the nearest column before it, the rows riding
/// that one with it; where none has a row, right under the first there is;
/// and on top where no column has.
///
/// 🐛2026-12-22 (상담): a book under the first column went over it — the
/// column it stands before was not asked for.
int _seatOf(int index, Map<int, LayerId> rowOf, List<Layer> stack) {
  final columns = rowOf.keys.toList()..sort();
  final below = columns.where((column) => column < index).lastOrNull;
  final above = columns.where((column) => column >= index).firstOrNull;
  return below != null
      ? attachedGroupEndIndex(rowOf[below]!, stack)
      : above != null
      ? stack.indexWhere((layer) => layer.id == rowOf[above])
      : stack.length;
}

/// [cels] by the names [row] has for them: the frame that is spelled as the
/// sheet spells it, else the one that is the same frame of the row
/// ([frameNameOnColumn]), in either width — a sheet's `1` is the row's
/// `0001`, its `A0001` and its `１` the row's `1` — and what a frame of its
/// own is called where the row has none.
///
/// ⚠️A column with both `A2` and `2` on it says two drawings: each is called
/// as it is written. Clip Studio writes such a one (its own file, 검증/메인PC
/// 2026-12-22), and the two came in as one cel.
List<DigitalSheetCel> _asTheRowCallsThem(
  Layer row,
  List<DigitalSheetCel> cels,
) {
  String frameOf(String name) => frameNameOnColumn(name, column: row.name);
  final spelled = {for (final frame in row.frames) ?frame.celNumber};
  Map<String, String> theRowsBy(String Function(String name) called) => {
    for (final name in spelled.toList().reversed)
      halfWidthOf(called(name)): name,
  };
  final byFrame = theRowsBy(frameOf);
  final asWritten = theRowsBy(withoutLeadingZeros);
  final writtenOf = <String, Set<String>>{};
  for (final cel in cels) {
    if (cel.number?.trim() case final number?) {
      (writtenOf[frameOf(number)] ??= {}).add(withoutLeadingZeros(number));
    }
  }
  String called(String number) {
    if (spelled.contains(number)) {
      return number;
    }
    final frame = frameOf(number);
    if (writtenOf[frame]!.length > 1) {
      final written = withoutLeadingZeros(number);
      return asWritten[halfWidthOf(written)] ?? written;
    }
    return byFrame[halfWidthOf(frame)] ?? frame;
  }

  return [
    for (final (:start, :length, :number, :headMark, :marks) in cels)
      (
        start: start,
        length: length,
        number: number == null ? null : called(number.trim()),
        headMark: headMark,
        marks: marks,
      ),
  ];
}

/// The cels of a row with a picture that a sheet laid on it has none of its
/// own for: on the row's timeline until then, and in the row still.
typedef PicturesTakenOff = ({LayerId row, Set<FrameId> cels});

/// The cels [row] shows.
Set<FrameId> celsShownOn(Layer row) => {
  for (final exposure in row.timeline.values)
    if (exposure.isDrawing) ?exposure.frameId,
};

/// The pictures that came off the rows [on] as they are [laid] — of a row
/// that came in with the sheet as well, which was timed a frame a picture.
List<PicturesTakenOff> picturesTakenOff(
  RowsUnderASheet on,
  List<Layer> laid,
) => [
  for (final was in on.layers)
    if ({
          for (final cel in celsShownOn(was).difference(
            celsShownOn(laid.byId(was.id)!),
          ))
            if (on.holdsAPicture(was.id, cel)) cel,
        }
        case final cels when cels.isNotEmpty)
      (row: was.id, cels: cels),
];

/// [row] holding [cels] and nothing it held: each on the cel of its number —
/// one made where it has none. A drawing with no number is the row's own
/// nameless ones in the order its blocks showed them — a sheet cannot say
/// which — and a new one past them.
Layer _withCels(
  Layer row,
  List<DigitalSheetCel> cels,
  FrameId Function(LayerId layerId) nextFrameId,
) {
  final bank = [...row.frames];
  final byNumber = <String, int>{
    for (final (at, cel) in bank.indexed.toList().reversed)
      ?cel.celNumber: at,
  };
  final nameless = Queue.of({
    for (final exposure in row.timeline.values)
      if (exposure.isDrawing && !exposure.ghost)
        for (final (at, cel) in bank.indexed)
          if (cel.id == exposure.frameId && cel.celNumber == null) at,
  });

  int celOf(DigitalSheetCel cel) {
    final number = cel.number;
    final known = number == null
        ? (nameless.isEmpty ? null : nameless.removeFirst())
        : byNumber[number];
    final at = known ?? bank.length;
    if (known == null) {
      bank.add(Frame(id: nextFrameId(row.id), duration: 1, name: number));
      if (number != null) {
        byNumber[number] = at;
      }
    }
    // A ring the sheet draws is the cel's; one it does not draw says
    // nothing — Clip Studio's has none to draw.
    if (cel.headMark case final mark?) {
      bank[at] = bank[at].copyWith(headMark: mark);
    }
    return at;
  }

  // A block the sheet leaves as it was keeps the note it wears — but not the
  // hold or the repeat at its run's ends, which would fill again the frames
  // the sheet leaves empty.
  TimelineExposure blockOf(DigitalSheetCel cel) {
    final frameId = bank[celOf(cel)].id;
    final there = row.timeline[cel.start];
    return there != null &&
            !there.ghost &&
            there.frameId == frameId &&
            there.length == cel.length
        ? there.copyWith(
            breakdownMarks: cel.marks,
            startEdge: TimelineRunEdgeMark.none,
            endEdge: TimelineRunEdgeMark.none,
          )
        : TimelineExposure.drawing(
            frameId,
            length: cel.length,
            breakdownMarks: cel.marks,
          );
  }

  // Every cel is found before the bank is handed on: one made is in it.
  final timeline = {for (final cel in cels) cel.start: blockOf(cel)};
  return row.copyWith(timeline: timeline, frames: bank);
}
