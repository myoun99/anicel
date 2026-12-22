import 'dart:collection';

import '../../core/collection_equality.dart';
import '../../models/attached_layer_resolve.dart' show attachedGroupEndIndex;
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/import/digital_sheet.dart';
import '../../models/import/picture_run.dart' show frameNameOnColumn;
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../../models/layer_process.dart';
import '../../models/new_row_placement.dart';
import '../../models/sheet_sources.dart'
    show SheetBooks, sheetBookNameOf, sheetBookTag;
import '../../models/timeline_exposure.dart';
import '../../models/timeline_run_behavior.dart' show TimelineRunEdgeMark;
import 'digital_sheet_reader.dart' show celsOnSheetOf;

/// The two blocks of cel columns a sheet has: the ACTION block's rows
/// (원화) and the CELL block's (동화).
enum DigitalSheetBlock {
  action,
  cell;

  /// Whether [row] is of this block's — one [layerTakesSheetCelColumn]
  /// answers for, whether its sheet switch is on or off.
  bool holds(Layer row) =>
      layerTakesSheetCelColumn(row.copyWith(onTimesheet: true)) &&
      layerTakesTheCelBlock(row) == (this == cell);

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
/// which are the ones [brought] in with the sheet, its pictures, and which
/// have a picture on any of their cels ([pictured]).
typedef RowsUnderASheet = ({
  List<Layer> layers,
  Set<LayerId> brought,
  Set<LayerId> pictured,
});

/// The row of [rows] each of [names] is, by its place among them — one row
/// no more than one name's. ⚠️As Clip Studio finds them (관제 2026-12-19,
/// the program itself), whatever their orders.
Map<int, Layer> rowsByName(Iterable<String> names, Iterable<Layer> rows) {
  final free = [...rows];
  final rowOf = <int, Layer>{};
  for (final (index, name) in names.indexed) {
    final named = free
        .where((row) => row.name.trim() == name.trim())
        .firstOrNull;
    if (named != null) {
      free.remove(named);
      rowOf[index] = named;
    }
  }
  return rowOf;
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
  final names = {for (final column in columns) column.name.trim()};
  final theirs = _placesOf(columns, said: block, on: on).block;
  return [
    for (final row in on.layers)
      if (row.onTimesheet &&
          theirs.holds(row) &&
          !names.contains(row.name.trim()))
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
      row,
      duration: drawnFrameCount,
      playbackFrameCount: playbackFrameCount,
      unnamedMark: unnamedMark,
    );
    return _sameOnSheet(shown, cels) ? row : _withCels(row, cels, nextFrameId);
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
({DigitalSheetBlock block, Map<int, LayerId> rowOf}) _placesOf(
  List<DigitalSheetCelRow> columns, {
  required DigitalSheetBlock? said,
  required RowsUnderASheet on,
}) {
  final names = [for (final column in columns) column.name.trim()];
  final found = rowsByName(names, _rowsForColumns(names, said, on));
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

/// The rows [on] a sheet is laid that its columns called [names] can be, as
/// they look through them: the ones brought in with it before the rest, each
/// in their own order — and the rows that correct another's drawings, as
/// their label says, after all of those. `A1` · `A2` and `A1s` · `A2s` come
/// in as two rows called A (`pictureNamesOf`), and the sheet's A is the one
/// corrected.
///
/// Where more rows of a name are alike in that than there are columns of it,
/// the ones with a picture are the ones: 🗣️유저 2026-12-22 (F-741) 「xdts같은거만
/// 하나만 임포트해서 타임라인 바꾸는것도 포함된거지」 — a new project's own A,
/// blank, took the sheet from the A the pictures had come in as. ⚠️Which of
/// them there is a column for, not whose the first column is: a sheet of ours
/// has a column for the blank one too, and laid again it changes nothing.
///
/// They are the rows of the block the file [said] they are of. Where it says
/// neither they are both blocks', and of a 원화 A and a 동화 A alike in all
/// that, the 원화 one is the one (판단 = 관제, 유저가 맡김 2026-12-20:
/// 「없으면 원화」).
List<Layer> _rowsForColumns(
  List<String> names,
  DigitalSheetBlock? said,
  RowsUnderASheet on,
) {
  final blocks = said == null ? DigitalSheetBlock.values : [said];
  final rows = on.layers.where((row) => blocks.any((of) => of.holds(row)));
  final alike = [
    for (final corrects in [false, true])
      for (final cameWithIt in [true, false])
        [
          for (final row in rows)
            if ((row.mark.revise != null) == corrects &&
                on.brought.contains(row.id) == cameWithIt)
              row,
        ],
  ];
  final asSought = [
    for (final group in alike)
      for (final hasAPicture in [true, false])
        for (final block in blocks)
          ...group.where(
            (row) =>
                on.pictured.contains(row.id) == hasAPicture && block.holds(row),
          ),
  ];
  final columnsLeft = [...names];
  final taken = <LayerId>{};
  for (final row in asSought) {
    if (columnsLeft.remove(row.name.trim())) {
      taken.add(row.id);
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

/// Where in [stack] the row for column [index] goes: right above the row of
/// the nearest column before it, the rows riding that one with it; where
/// none has a row, right under the nearest after it; and on top where no
/// column has.
int _seatOf(int index, Map<int, LayerId> rowOf, List<Layer> stack) {
  final columns = rowOf.keys.toList()..sort();
  final below = columns.where((column) => column < index).lastOrNull;
  final above = columns.where((column) => column > index).firstOrNull;
  return below != null
      ? attachedGroupEndIndex(rowOf[below]!, stack)
      : above != null
      ? stack.indexWhere((layer) => layer.id == rowOf[above])
      : stack.length;
}

/// [cels] by the names [row] has for them: the frame that is spelled as the
/// sheet spells it, else the one that is the same frame of the row
/// ([frameNameOnColumn]) — a sheet's `1` is the row's `0001`, its `A0001` the
/// row's `1` — and what a frame of its own is called where the row has none.
List<DigitalSheetCel> _asTheRowCallsThem(
  Layer row,
  List<DigitalSheetCel> cels,
) {
  final spelled = {for (final frame in row.frames) ?frame.celNumber};
  final byFrame = {
    for (final name in spelled.toList().reversed)
      frameNameOnColumn(name, column: row.name): name,
  };
  String called(String number) {
    final frame = frameNameOnColumn(number, column: row.name);
    return spelled.contains(number) ? number : byFrame[frame] ?? frame;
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
