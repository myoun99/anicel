part of 'import_dialog.dart';

/// The Into answer that puts a settings file's row in place: the settings,
/// in place of what is there (🗣️I-142-Q3: 「전부 갈아끼운다」 · Q7:
/// 「남기지 않는다」).
final class _IntoTheSettings {
  const _IntoTheSettings();

  /// What its popup row is keyed by.
  @override
  String toString() => 'settings';
}

/// A row a settings file brought: the file at [path], what it holds, and
/// which row of it.
typedef _HeldSettingsRow = ({String path, SettingsFile file, SettingsRow row});

/// What settings files bring to the import window — a row for each setting
/// a file holds ([settingsRows]), asked one question: the settings, or
/// nowhere.
///
/// 🗣️I-142-Q6 (유저 2026-10-29): 「임포트 창에 설정 파일의 행으로」 —
/// 「옵션같은게 있을테니 사용가능해질거고 최대한 통일하고싶은게 이유」. The
/// rows ride the columns every file is asked ([_askedOfOwnRows]).
final class _SettingsRowsOfTheWindow extends _RowsOfTheirOwn {
  _SettingsRowsOfTheWindow(this._changed);

  /// The window's own redraw, around a change an answer makes.
  final void Function(VoidCallback change) _changed;

  final Map<String, _HeldSettingsRow> _rows = {};

  /// The rows answered 「제외」.
  final Set<String> _leftOut = {};

  @override
  Iterable<String> get keys => _rows.keys;

  /// Takes the settings file at [path], holding [text], as its rows — false
  /// where it brings none: no settings file this build reads, or one that
  /// holds no setting of a row.
  bool take(String path, String text) {
    final file = readSettingsFile(text);
    if (file == null) {
      return false;
    }
    final held = [
      for (final row in settingsRows)
        if (row.heldBy(file)) row,
    ];
    for (final row in held) {
      _rows['$path#${row.id}'] = (path: path, file: file, row: row);
    }
    return held.isNotEmpty;
  }

  /// The one question they are asked is where they go: the settings, or
  /// nowhere — nowhere alone, locked, for a row this build cannot read.
  @override
  List<Object> answersFor(String column, String key) => [
    if (column == _intoColumnId) ...[
      if (_reads(key)) const _IntoTheSettings(),
      const _LeftOut(),
    ],
  ];

  @override
  List<Object> ownAnswersOf(String column) => [
    if (column == _intoColumnId) const _IntoTheSettings(),
  ];

  @override
  String? labelOf(Object? value) =>
      value is _IntoTheSettings ? AppText.strings.imIntoSettings : null;

  @override
  Object answerOf(String column, String key) =>
      _reads(key) && !_leftOut.contains(key)
          ? const _IntoTheSettings()
          : const _LeftOut();

  /// Why it goes nowhere, where it cannot be read.
  @override
  String? wordOf(String column, String key, Object? value) =>
      value is _LeftOut && !_reads(key)
          ? AppText.strings.imSettingsUnreadable
          : null;

  @override
  void pick(String column, Iterable<String> keys, Object? value) =>
      _changed(() {
        for (final key in keys) {
          if (value is _LeftOut) {
            _leftOut.add(key);
          } else if (value is _IntoTheSettings) {
            _leftOut.remove(key);
          }
        }
      });

  /// Locked where this build cannot read the row, which goes nowhere
  /// whatever is pressed.
  @override
  ImportRowSwitch switchOf(String key) => (
    on: answerOf(_intoColumnId, key) is _IntoTheSettings,
    locked: !_reads(key),
  );

  @override
  void switchRows(Iterable<String> keys, bool on) => pick(_intoColumnId, [
    for (final key in keys)
      if (_reads(key)) key,
  ], on ? const _IntoTheSettings() : const _LeftOut());

  bool _reads(String key) {
    final held = _rows[key]!;
    return held.row.readsIn(held.file);
  }

  @override
  List<String> get comingIn => [
    for (final key in _rows.keys)
      if (answerOf(_intoColumnId, key) is _IntoTheSettings) key,
  ];

  /// The setting by its name — a row of the file, as a folder's are, so no
  /// extension of its own.
  @override
  ImportFileRow tableRow(String key, String modified) {
    final held = _rows[key]!;
    return ImportFileRow(
      path: key,
      name: held.row.label(AppText.strings),
      extension: '',
      modified: modified,
      size: '',
      resolution: '',
    );
  }

  @override
  String fileOf(String key) => _rows[key]!.path;

  /// Puts the rows answered the settings in place by [put], file by file,
  /// into [tally] — each row done, or the file's failure said of it.
  Future<void> putInPlace(
    Future<void> Function(SettingsFile file, List<SettingsRow> rows) put,
    _ImportTally tally,
  ) async {
    final byFile = <String, List<String>>{};
    for (final key in comingIn) {
      (byFile[_rows[key]!.path] ??= []).add(key);
    }
    for (final MapEntry(key: path, value: keys) in byFile.entries) {
      try {
        await put(_rows[keys.first]!.file, [
          for (final key in keys) _rows[key]!.row,
        ]);
        tally
          ..imported += keys.length
          ..done.addAll(keys);
      } on Object catch (error) {
        tally.warnOf(mediaFileName(path), '$error');
      }
    }
  }

  @override
  void landed(Iterable<String> done) {
    _rows.removeWhere((key, _) => done.contains(key));
    _leftOut.removeWhere(done.contains);
  }
}
