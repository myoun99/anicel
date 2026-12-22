import 'dart:math' as math;

import '../../core/names_alike.dart';
import '../../models/cut.dart';
import '../../models/import/digital_sheet.dart';
import '../../models/leading_zeros.dart';

/// WHICH CUT A DIGITAL TIMESHEET IS LAID ON until the person says otherwise —
/// one law for a sheet by itself, several at once, and one beside its
/// pictures (판단 = 관제 2026-12-22, on what 캔버스 베이스 패널 found of the
/// window's doors):
///
/// 1. the cut of its own number ([CutsByNumber]), open or not;
/// 2. where there is none and pictures came with it, the cut they come into;
/// 3. where neither, and every sheet brought is one cut's, the open cut;
/// 4. a cut of its own.
///
/// Two sheets of different numbers never start on one cut. Of a SET — the
/// cuts of one file, or the sheets one set of pictures came with
/// ([sheetSets]) — the ones past the first are 겸용 of it (🗣️유저
/// 2026-12-22: 「겸용컷 제대로 들어오는지도 확인했는지. tdts등으로 겸용이면
/// 알아서」).
///
/// ↩️Three answers, each of its own condition: with two XDTS files beside one
/// folder of pictures both started on the open cut, the second over the
/// first, and a file of five cuts made five that shared no drawing.
enum SheetSeat {
  /// The open cut — the one the pictures beside it land in, where they make
  /// one of their own.
  open,

  /// The cut of its own number, which is not the open one.
  numbered,

  /// A cut of its own.
  newCut,

  /// A cut of its own, 겸용 of the one its set's first is on.
  linked,

  /// None.
  nowhere,
}

/// Where the cut of a sheet's own number is.
enum SheetsOwnCut { none, open, another }

/// Where the pictures that came with a sheet go: into this project, or each
/// into a new one, where no sheet follows it.
enum PicturesBeside { none, here, elsewhere }

/// A sheet as [seatsOfSheets] asks of it.
typedef SheetComingIn = ({
  /// The cut it is of ([sheetNumberOf]): two of one number are one cut's
  /// share, as the 원화's file and the 동화's are.
  String number,
  SheetsOwnCut own,

  /// The set it is of ([sheetSets]).
  int set,
  PicturesBeside pictures,

  /// Whether it comes in: one left out has no cut, and still says that the
  /// others' is not the only one brought.
  bool comes,
});

/// Where each of [sheets] goes, in their order — one left out, where it would
/// if it came. [aCutIsOpen] or none is.
List<SheetSeat> seatsOfSheets(
  List<SheetComingIn> sheets, {
  required bool aCutIsOpen,
}) {
  List<SheetSeat> seatsWith(int? leftOut) => _seatsOf(
    sheets,
    comes: (index) => sheets[index].comes || index == leftOut,
    forTheOpenCut:
        aCutIsOpen && {for (final sheet in sheets) sheet.number}.length == 1,
  );
  final seats = seatsWith(null);
  return [
    for (final (index, sheet) in sheets.indexed)
      if (sheet.comes) seats[index] else seatsWith(index)[index],
  ];
}

List<SheetSeat> _seatsOf(
  List<SheetComingIn> sheets, {
  required bool Function(int index) comes,
  required bool forTheOpenCut,
}) {
  // The number each set's first cut is of: one there already before one that
  // is to be made.
  final firsts = <int, String>{};
  String? onTheOpenCut;
  for (final (index, sheet) in sheets.indexed) {
    if (comes(index) && sheet.own != SheetsOwnCut.none) {
      firsts.putIfAbsent(sheet.set, () => sheet.number);
      if (sheet.own == SheetsOwnCut.open) {
        onTheOpenCut = sheet.number;
      }
    }
  }
  SheetSeat seatOf(SheetComingIn sheet) {
    if (sheet.own != SheetsOwnCut.none) {
      return sheet.own == SheetsOwnCut.open
          ? SheetSeat.open
          : SheetSeat.numbered;
    }
    if (sheet.pictures == PicturesBeside.elsewhere) {
      return SheetSeat.nowhere;
    }
    if (firsts.putIfAbsent(sheet.set, () => sheet.number) != sheet.number) {
      return SheetSeat.linked;
    }
    return (forTheOpenCut || sheet.pictures == PicturesBeside.here) &&
            (onTheOpenCut ??= sheet.number) == sheet.number
        ? SheetSeat.open
        : SheetSeat.newCut;
  }

  return [
    for (final (index, sheet) in sheets.indexed)
      if (comes(index)) seatOf(sheet) else SheetSeat.nowhere,
  ];
}

/// The cuts of a project by their numbers, for the sheets brought to find
/// their own in ([of]).
final class CutsByNumber {
  CutsByNumber(Iterable<Cut> cuts) {
    for (final cut in cuts) {
      (_cuts[_asOne(cut.name)] ??= []).add(cut);
    }
  }

  final Map<String, List<Cut>> _cuts = {};

  /// The cut [sheet] is of ([numbered]).
  Cut? of(DigitalSheet sheet, {required Cut? open}) =>
      numbered(sheet.cut, scene: sheet.scene, open: open);

  /// The cut of [number] in [scene] — one of the same scene before one that
  /// writes none, where neither it nor the cut has none written; the [open]
  /// one before another. Null where there is none, or [number] is empty.
  Cut? numbered(String number, {String scene = '', required Cut? open}) {
    final written = _asOne(number);
    final its = written.isEmpty ? const <Cut>[] : _cuts[written] ?? const [];
    bool ofItsScene(Cut cut) => sameCutNumber(cut.metadata.scene, scene);
    bool ofNoOther(Cut cut) =>
        scene.trim().isEmpty || cut.metadata.scene.trim().isEmpty;
    for (final fits in [ofItsScene, ofNoOther]) {
      final found = its.where(fits);
      if (found.isNotEmpty) {
        return found.where((cut) => cut.id == open?.id).firstOrNull ??
            found.first;
      }
    }
    return null;
  }

  /// Which of the cuts called just as [cut] is it is, from the first, and how
  /// many there are of them.
  ({int place, int count}) amongItsNamesakes(Cut cut) {
    final its = [
      for (final each in _cuts[_asOne(cut.name)] ?? const <Cut>[])
        if (each.name == cut.name) each.id,
    ];
    return (place: its.indexOf(cut.id) + 1, count: its.length);
  }
}

/// Whether [a] and [b] are one cut's number, or one scene's, however each is
/// written: `012` is `12`, as a cel's is ([withoutLeadingZeros]).
bool sameCutNumber(String a, String b) => _asOne(a) == _asOne(b);

String _asOne(String written) =>
    withoutLeadingZeros(nameAsCompared(written));

/// The cut [sheet] is of, as a word two sheets of one cut write alike — of
/// one that writes no number, its [place]: the file's name and where in the
/// file it is.
String sheetNumberOf(DigitalSheet sheet, {required String place}) =>
    cutNumberAsOne(sheet.cut, scene: sheet.scene) ?? place;

/// The cut of [number] in [scene], as a word every way of writing it comes to
/// — null for no number.
String? cutNumberAsOne(String number, {String scene = ''}) =>
    number.trim().isEmpty ? null : '${_asOne(scene)}/${_asOne(number)}';

/// The files of the sheets brought by the folders they are in, for the
/// pictures brought with them to find theirs in ([ofAPicture]).
final class SheetsInFolders {
  /// Of the sheets the files at [paths] hold, each of the cut [numbers] says.
  SheetsInFolders(List<String> paths, {required List<String> numbers})
    : _folders = [for (final path in paths) _foldersOf(path)],
      _numbers = [for (final number in numbers) _asOne(number)];

  final List<List<String>> _folders;
  final List<String> _numbers;
  final Map<String, List<int>> _found = {};

  /// Which of the sheets the picture at [path] came with: those of the
  /// nearest files — the ones it shares the deepest folder with. Of several
  /// as near, the ones whose number a folder below that says (`c012` beside a
  /// `c013`); all of them where none does, for they share it.
  List<int> ofAPicture(String path) {
    final folders = _foldersOf(path);
    return _found[folders.join('/')] ??= _nearest(folders);
  }

  List<int> _nearest(List<String> folders) {
    final shared = [
      for (final its in _folders) _sharedDepth(folders, its),
    ];
    final depth = shared.fold(0, math.max);
    final nearest = [
      for (final (index, at) in shared.indexed)
        if (at == depth) index,
    ];
    for (final folder in folders.skip(depth)) {
      final said = {
        for (final number in _digits.allMatches(folder)) _asOne(number[0]!),
      };
      final its = [
        for (final index in nearest)
          if (said.contains(_numbers[index])) index,
      ];
      if (its.isNotEmpty) {
        return its;
      }
    }
    return nearest;
  }

  static final RegExp _digits = RegExp(r'\d+');

  static List<String> _foldersOf(String path) =>
      path.replaceAll(r'\', '/').toLowerCase().split('/')..removeLast();

  static int _sharedDepth(List<String> a, List<String> b) {
    final most = math.min(a.length, b.length);
    var depth = 0;
    while (depth < most && a[depth] == b[depth]) {
      depth += 1;
    }
    return depth;
  }
}

/// The set each of the sheets the files [sheets] hold is of, by a number a
/// set: those of one file, and those one picture came with — each of
/// [pictures] the ones it came with ([SheetsInFolders.ofAPicture]).
List<int> sheetSets(List<String> sheets, Iterable<List<int>> pictures) {
  final sets = [for (final sheet in sheets) sheets.indexOf(sheet)];
  for (final together in pictures) {
    final its = {for (final index in together) sets[index]};
    for (final (index, set) in sets.indexed) {
      if (its.contains(set)) {
        sets[index] = its.first;
      }
    }
  }
  return sets;
}
