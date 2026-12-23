part of 'import_dialog.dart';

/// Rows of the table that are no file's — the settings a settings file
/// holds, the sheets a digital timesheet does — each kind with answers of
/// its own in the columns every file is asked ([_askedOfOwnRows]).
///
/// ↩️The settings were the only such rows (I-142-Q6), and the wrap was
/// theirs.
abstract base class _RowsOfTheirOwn {
  /// Every row's key, in the order the table lists them.
  Iterable<String> get keys;

  bool holds(String key) => keys.contains(key);

  /// The file [key]'s row came in.
  String fileOf(String key);

  /// The files the rows came in, each once.
  Iterable<String> get files => {for (final key in keys) fileOf(key)};

  /// What [key]'s row is listed as: its name, and the extension of a file
  /// that is one row.
  ({String name, String extension}) listedAs(String key);

  /// [key]'s row as the table lists it, from its file of [modified] day: it
  /// is no file, so it has no size and no pixels.
  ImportFileRow tableRow(String key, String modified) {
    final (:name, :extension) = listedAs(key);
    return ImportFileRow(
      path: key,
      name: name,
      extension: extension,
      modified: modified,
      size: '',
      resolution: '',
    );
  }

  /// The answers the [column] column asks [key]'s row — none where it is a
  /// dash on it.
  List<Object> answersFor(String column, String key);

  /// The answers of the [column] column that are these rows' alone, for its
  /// header, which speaks for every row.
  List<Object> ownAnswersOf(String column);

  /// What an answer of these rows' own is called — null for one that is not.
  String? labelOf(Object? value);

  Object? answerOf(String column, String key);

  /// Whether [value] is an answer [key]'s row gives in the [column] column —
  /// the one it is asked for, or one of several ([ImportColumn.gave]).
  bool gave(String column, String key, Object? value) =>
      value == answerOf(column, key);

  /// The words the [column] column keeps room for while these rows are in it
  /// ([ImportColumn.keepsRoomFor]) — null where theirs are no longer than
  /// they are said.
  List<String>? roomFor(String column) => null;

  /// Whether [key]'s row can give [value], one of its answers.
  bool canAnswer(String column, String key, Object? value) => true;

  /// What [key]'s row says for [value] where it has more to say than its
  /// label.
  String? wordOf(String column, String key, Object? value) => null;

  void pick(String column, Iterable<String> keys, Object? value);

  /// [key]'s switch before its name: on while the row comes in —
  /// 「제외」 is it off, one answer its switch and its Into column both say
  /// (F-595 ②).
  ImportRowSwitch switchOf(String key);

  /// [keys] switched [on], each that can be.
  void switchRows(Iterable<String> keys, bool on);

  /// The rows a run brings in.
  Iterable<String> get comingIn;

  /// The rows [done] leave the table, as a file that landed leaves it.
  void landed(Iterable<String> done);

  /// Whether [key]'s row takes [value] in the [column] column.
  bool gives(String column, String key, Object? value) =>
      answersFor(column, key).contains(value) && canAnswer(column, key, value);
}

/// The Into column's id and the 「옵션」 column's, which the rows of their
/// own are asked by ([_RowsOfTheirOwn.answersFor]).
const String _intoColumnId = 'into';
const String _optionColumnId = 'option';

/// The words the [column] column keeps room for on account of [kinds]
/// ([_RowsOfTheirOwn.roomFor]).
List<String>? _roomOf(String column, List<_RowsOfTheirOwn> kinds) => kinds
    .where((rows) => rows.keys.isNotEmpty)
    .map((rows) => rows.roomFor(column))
    .nonNulls
    .firstOrNull;

/// [column], which asks the files, as the rows of every one of [kinds]
/// answer it too. A press speaks for the selection of every kind.
ImportColumn<Object?> _askedOfOwnRows(
  ImportColumn<Object?> column,
  List<_RowsOfTheirOwn> kinds,
) {
  final id = column.id;
  _RowsOfTheirOwn? kindOf(String key) =>
      kinds.where((rows) => rows.holds(key)).firstOrNull;
  return ImportColumn<Object?>(
    id: id,
    label: column.label,
    help: column.help,
    style: column.style,
    values: [
      ...column.values,
      for (final rows in kinds)
        if (rows.keys.isNotEmpty) ...rows.ownAnswersOf(id),
    ],
    labelOf: (value) =>
        kinds.map((rows) => rows.labelOf(value)).nonNulls.firstOrNull ??
        column.labelOf(value),
    valuesFor: (key) =>
        kindOf(key)?.answersFor(id, key) ?? column.answersFor(key),
    wordOf: (key, value) => switch (kindOf(key)) {
      final rows? => rows.wordOf(id, key, value),
      null => column.wordOf?.call(key, value),
    },
    keepsRoomFor: column.keepsRoomFor ?? _roomOf(id, kinds),
    gave: (key, value) =>
        kindOf(key)?.gave(id, key, value) ?? column.hasGiven(key, value),
    opensAQuestion: column.opensAQuestion,
    valueOf: (key) => switch (kindOf(key)) {
      final rows? => rows.answerOf(id, key),
      null => column.valueOf(key),
    },
    appliesTo: (key) =>
        kindOf(key)?.answersFor(id, key).isNotEmpty ?? column.appliesTo(key),
    enabledFor: (key, value) =>
        kindOf(key)?.gives(id, key, value) ?? column.enabledFor(key, value),
    whyLocked: (key) =>
        kindOf(key) == null ? column.whyLocked?.call(key) : null,
    onPick: (keys, value) {
      // An answer the files are never asked — these rows' own — is not
      // theirs to take; what they take of the rest is [column]'s to say.
      // ↩️The cut folder's wrap held this filter until H93.
      if (column.values.contains(value)) {
        column.onPick([
          for (final key in keys)
            if (kindOf(key) == null) key,
        ], value);
      }
      for (final rows in kinds) {
        rows.pick(id, [
          for (final key in keys)
            if (rows.holds(key) && rows.gives(id, key, value)) key,
        ], value);
      }
    },
  );
}
