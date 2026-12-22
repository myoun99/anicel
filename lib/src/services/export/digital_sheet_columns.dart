import '../../core/names_alike.dart' show nameAsCompared;

/// A column of a digital sheet's field, by the name its header writes: the
/// row that stands in it, or none — a column the sheet has all the same.
typedef DigitalSheetColumn<T> = ({String name, T? row});

/// The cel columns of a block that names [letters]: its [rows] in their
/// order, and every letter none of them is called by in a column of its own
/// with nothing on it — before the first row of a later letter, and at the
/// end where there is none.
///
/// 🗣️F-730 (유저 2026-12-20): 「지금 셀 갯수만큼만 딱 만들어지는데, TDTS 기본
/// 상태처럼 A셀만 있더라도 G셀까지 목록 존재하도록」. 🔎Every sheet of the
/// user's nine holds its seven, written on or not, and a block's letters are
/// all capitals or all small (a probe of their shapes, 2026-12-20): a letter
/// added is written as the rows' own are, [letters] as they come where no
/// row is one. 🐛2026-12-22 (상담): a row called Ａ had a blank A beside it.
List<DigitalSheetColumn<T>> digitalSheetCelColumns<T>(
  List<T> rows, {
  required String Function(T row) nameOf,
  required List<String> letters,
}) {
  final columns = <DigitalSheetColumn<T>>[
    for (final row in rows) (name: nameOf(row), row: row),
  ];
  final places = [for (final letter in letters) nameAsCompared(letter)];
  int placeOf(DigitalSheetColumn<T> column) =>
      places.indexOf(nameAsCompared(column.name));
  final own = columns.where((column) => placeOf(column) >= 0).firstOrNull;
  String spelled(String letter) => switch (own?.name) {
    null => letter,
    final name when name == name.toUpperCase() => letter.toUpperCase(),
    _ => letter.toLowerCase(),
  };
  for (final (place, letter) in letters.indexed) {
    if (columns.any((column) => placeOf(column) == place)) {
      continue;
    }
    final later = columns.indexWhere((column) => placeOf(column) > place);
    columns.insert(
      later < 0 ? columns.length : later,
      (name: spelled(letter), row: null),
    );
  }
  return columns;
}

/// The columns of a field that has as many as [names] at the least — its
/// dialog and its camerawork: its [rows], and after them a column with
/// nothing on it for each place they leave, by the name of its place.
///
/// 🗣️F-730 (유저 2026-12-20): 「CAM도 2까지 있고 SE도 2까지 있음」.
List<DigitalSheetColumn<T>> digitalSheetColumnsAtLeast<T>(
  List<T> rows, {
  required String Function(T row) nameOf,
  required List<String> names,
}) {
  final columns = <DigitalSheetColumn<T>>[
    for (final row in rows) (name: nameOf(row), row: row),
  ];
  while (columns.length < names.length) {
    final free = [
      for (final name in names)
        if (!columns.any((column) => column.name == name)) name,
    ];
    final here = names[columns.length];
    columns.add((name: free.contains(here) ? here : free.first, row: null));
  }
  return columns;
}

/// The column the row at [boundary] of the rows alone stands in front of, in
/// [columns]: right over the row under it, whatever was added after that.
int digitalSheetColumnAt<T>(
  List<DigitalSheetColumn<T>> columns,
  int boundary,
) {
  if (boundary == 0) {
    return 0;
  }
  var rows = 0;
  for (final (at, column) in columns.indexed) {
    if (column.row != null && ++rows == boundary) {
      return at + 1;
    }
  }
  return columns.length;
}
