import 'package:flutter/foundation.dart' show immutable;

import '../../models/canvas_size.dart';
import '../../models/import/cut_folder_parse.dart' show cutNumberInFolderName;
import '../../models/leading_zeros.dart';
import 'digital_sheet_cuts.dart'
    show SheetSeat, SheetsOwnCut, sameCutNumber;

/// What the rows in a bundle come in as — the bundle says it for them all.
///
/// 🗣️I-233 (유저 2026-12-21): 「컷이 아니라 폴더를 만들도록 … 폴더타입에 따라
/// 내부가 고정되는」, 「폴더타입 기본값은 만들면 컷임」.
enum ImportBundleKind {
  /// Layers of ONE cut: the one of its number, or a new one.
  cut,

  /// Layers in a folder of its name, in the cut stood in.
  folder,

  /// Layers of one cut, in a new project.
  newProject,

  /// Files of a folder of its name, in the media pool.
  media,
}

/// A bundle of rows in the import window.
@immutable
final class ImportBundle {
  const ImportBundle(
    this.id, {
    this.folder = '',
    this.kind = ImportBundleKind.cut,
    this.numberSaid,
    this.nameSaid,
    this.sizeSaid,
    this.folded = false,
  });

  final int id;

  /// The folder of the disk it was opened from, by its name — empty for one
  /// made in the window.
  final String folder;

  final ImportBundleKind kind;

  /// The cut's number and the folder's name the person gave — null until they
  /// do. ⛔Two, not one word for both: a number typed for a cut is no name for
  /// the folder the bundle is turned into.
  final String? numberSaid;
  final String? nameSaid;

  /// The size of the cut it makes the person gave — null until they do: its
  /// pictures' then ([sizeOfABundlesCut]).
  ///
  /// 🗣️F-429-Q6 (유저 2026-10-22): 「컷 이름 옆에 캔버스 크기도 둠 … 첫 스캔
  /// 크기로 캔버스 크기 적어두지만 사용자가 변경가능」.
  final CanvasSize? sizeSaid;

  /// Whether only its own line shows.
  final bool folded;

  /// What the folder it makes is called.
  String get name => nameSaid ?? folder;

  /// The number of its cut: what the person said, else the one its folder's
  /// name says ([cutNumberInFolderName]) — unless the timesheets in it, whose
  /// cuts are [onSheets], say others: then the first of theirs, for a sheet
  /// has a place to write its cut in and a folder's name is read by a guess.
  /// Empty where nothing says one.
  String numberWith(Iterable<String> onSheets) {
    if (numberSaid case final said?) {
      return said;
    }
    final named = withoutLeadingZeros(cutNumberInFolderName(folder) ?? '');
    final written = [
      for (final number in onSheets)
        if (number.trim().isNotEmpty) withoutLeadingZeros(number.trim()),
    ];
    return written.isEmpty || written.contains(named) ? named : written.first;
  }

  /// What its cut is called: its number, as [numberWith] — or by the folder
  /// it was opened from, where nothing says one.
  String cutNameWith(Iterable<String> onSheets) {
    final number = numberWith(onSheets);
    return number.isEmpty && numberSaid == null ? folder : number;
  }

  ImportBundle copyWith({
    ImportBundleKind? kind,
    String? numberSaid,
    String? nameSaid,
    CanvasSize? sizeSaid,
    bool? folded,
  }) => ImportBundle(
    id,
    folder: folder,
    kind: kind ?? this.kind,
    numberSaid: numberSaid ?? this.numberSaid,
    nameSaid: nameSaid ?? this.nameSaid,
    sizeSaid: sizeSaid ?? this.sizeSaid,
    folded: folded ?? this.folded,
  );
}

/// Which of the sheets in a bundle — each by the cut it writes, [cuts] — are
/// of the bundle's own cut, [number]: the ones that write it or none, and
/// where not one does, the first's, for the person gave the bundle another.
List<bool> sheetsOfItsCut(List<String> cuts, {required String number}) {
  List<bool> ofCut(String its) => [
    for (final cut in cuts) cut.trim().isEmpty || sameCutNumber(cut, its),
  ];
  final its = ofCut(number);
  return cuts.isEmpty || its.contains(true) ? its : ofCut(cuts.first);
}

/// Where the timesheets in a bundle of [kind] go: the ones of its own cut
/// (`its`, [sheetsOfItsCut]) where the bundle does, and the others — the rest
/// of a file of several cuts — on the cuts of their own numbers, else 겸용 of
/// it. [SheetSeat.open] is the cut stood in, whatever comes with them.
///
/// Each sheet's `own` is where the cut of its number is — of one of the
/// bundle's cut, where the bundle's is.
List<SheetSeat> seatsInABundle(
  ImportBundleKind kind,
  List<({bool its, SheetsOwnCut own})> sheets,
) {
  SheetSeat onItsNumber(SheetsOwnCut own, {required SheetSeat orElse}) =>
      switch (own) {
        SheetsOwnCut.open => SheetSeat.open,
        SheetsOwnCut.another => SheetSeat.numbered,
        SheetsOwnCut.none => orElse,
      };
  return [
    for (final (:its, :own) in sheets)
      switch (kind) {
        ImportBundleKind.media => SheetSeat.nowhere,
        ImportBundleKind.newProject => its
            ? SheetSeat.newCut
            : SheetSeat.linked,
        ImportBundleKind.folder when its => SheetSeat.open,
        ImportBundleKind.cut when its => onItsNumber(
          own,
          orElse: SheetSeat.newCut,
        ),
        ImportBundleKind.folder || ImportBundleKind.cut => onItsNumber(
          own,
          orElse: SheetSeat.linked,
        ),
      },
  ];
}

/// A row of a bundle that comes in as pictures, as the size of the bundle's
/// cut is asked ([sizeOfABundlesCut]).
typedef BundledPictures = ({
  /// How many of a number it has — none for one whose name has no number.
  int numbered,

  /// Whether a sheet in the bundle has any of them on a column.
  bool onASheet,

  /// The pixels of each — null where they could not be read.
  CanvasSize? size,
});

/// The size of the cut a bundle makes, of its [rows] in their order: its
/// CELS' — the first numbered row a sheet of it calls, or the first run of
/// numbered pictures, or the first numbered one alone. With none, its first
/// picture's, as of every cut a file makes; with no picture either, null —
/// the size of the cut stood in.
///
/// 🗣️관제 2026-12-24 on I-233: 「묶음이 새로 만드는 컷의 크기 = 그 묶음에서
/// 셀이 되는 연번 그림(시트가 부르는 줄이 있으면 그 줄)의 크기 … 시트가 있든
/// 없든 같다」 — a background is often wider than the cels, for a pan, and a
/// correction drawn in the cut goes back at the cut's size. ↩️The bundle's
/// first row made it at its own: `_BG` stands before `A`, so the cut was the
/// background's size — and one a sheet made, the size of the cut stood in
/// (보드/인프라 the same day).
CanvasSize? sizeOfABundlesCut(Iterable<BundledPictures> rows) {
  final read = [
    for (final row in rows)
      if (row.size != null) row,
  ];
  CanvasSize? ofTheFirst(bool Function(BundledPictures row) test) =>
      read.where(test).firstOrNull?.size;
  return ofTheFirst((row) => row.numbered > 0 && row.onASheet) ??
      ofTheFirst((row) => row.numbered > 1) ??
      ofTheFirst((row) => row.numbered > 0) ??
      read.firstOrNull?.size;
}

/// The bundles of the import window, and which rows stand in which — a row by
/// its key, in one of them or in none.
final class ImportBundles {
  final Map<int, ImportBundle> _bundles = {};
  final Map<String, int> _in = {};
  int _made = 0;

  /// How many times rows were put in a bundle or out of one: what is read by
  /// which stand together is read anew when it has moved on.
  int get moves => _moves;
  int _moves = 0;

  /// Every bundle, in the order they were made.
  Iterable<ImportBundle> get all => _bundles.values;

  /// A bundle made last, of the disk's [folder] or of none.
  ImportBundle add({String folder = ''}) {
    final bundle = ImportBundle(_made += 1, folder: folder);
    return _bundles[bundle.id] = bundle;
  }

  ImportBundle? byId(int? id) => _bundles[id];

  /// The bundle the row at [key] stands in.
  ImportBundle? of(String key) => _bundles[_in[key]];

  /// The rows at [keys] put in [bundle] — null, out of any.
  void put(Iterable<String> keys, int? bundle) {
    _moves += 1;
    for (final key in keys) {
      if (bundle == null || !_bundles.containsKey(bundle)) {
        _in.remove(key);
      } else {
        _in[key] = bundle;
      }
    }
  }

  void change(int id, ImportBundle Function(ImportBundle bundle) edit) {
    if (_bundles[id] case final bundle?) {
      _bundles[id] = edit(bundle);
    }
  }

  /// [id]'s rows let out of it, and it gone.
  void dissolve(int id) {
    _bundles.remove(id);
    put(_in.keys.where((key) => _in[key] == id).toList(), null);
  }

  /// The rows at [keys] gone from the window, and with them the bundles they
  /// were the last of.
  void landed(Iterable<String> keys) {
    final left = {for (final key in keys) ?_in.remove(key)};
    left.where((id) => !_in.containsValue(id)).toList().forEach(dissolve);
  }

  /// [keys] by the bundle they stand in — null, none — each in its order: the
  /// rows in none first, then every bundle's, one with no row among them.
  List<({ImportBundle? bundle, List<String> rows})> laidOut(
    Iterable<String> keys,
  ) {
    final byBundle = <int?, List<String>>{};
    for (final key in keys) {
      (byBundle[of(key)?.id] ??= []).add(key);
    }
    return [
      (bundle: null, rows: byBundle[null] ?? const []),
      for (final bundle in all)
        (bundle: bundle, rows: byBundle[bundle.id] ?? const []),
    ];
  }
}
