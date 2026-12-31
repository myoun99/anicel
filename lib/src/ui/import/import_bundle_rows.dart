part of 'import_dialog.dart';

/// The bundles of the window as lines of its table, each over the rows that
/// stand in it (🗣️I-233-Q1 = 가, 유저 2026-12-22: 「목록 안에 폴더처럼」).
///
/// A line is no file's and asks nothing in the columns: what the rows in it
/// answer it says for them all ([ImportBundleLine]).
final class _BundleRowsOfTheWindow extends _RowsOfTheirOwn {
  _BundleRowsOfTheWindow(this._window);

  final _ImportDialogState _window;

  final ImportBundles bundles = ImportBundles();

  static const String _mark = 'bundle#';

  static String keyOf(ImportBundle bundle) => '$_mark${bundle.id}';

  ImportBundle? at(String? key) => key != null && key.startsWith(_mark)
      ? bundles.byId(int.parse(key.substring(_mark.length)))
      : null;

  /// The key of the line the row at [key] stands under — null in no bundle.
  String? lineOver(String key) => switch (bundles.of(key)) {
    final bundle? => keyOf(bundle),
    null => null,
  };

  /// The rows of each bundle by its id, folded or not — read once a [look],
  /// for every line asks it several times over.
  Map<int?, List<String>> get _rows => _rowsRead ??= {
    for (final (:bundle, :rows) in bundles.laidOut(_window._keysOfRows))
      bundle?.id: rows,
  };
  Map<int?, List<String>>? _rowsRead;

  /// The rows are asked anew: the window is about to show them, or something
  /// they are has changed.
  void look() => _rowsRead = null;

  /// The keys of the rows in [bundle], folded or not.
  List<String> rowsIn(ImportBundle bundle) => _rows[bundle.id] ?? const [];

  /// Every line of the table by its key, in its order: the rows in no bundle,
  /// then each bundle's line and — unless it is folded — the rows in it.
  List<String> get lines => [
    ...?_rows[null],
    for (final bundle in bundles.all) ...[
      keyOf(bundle),
      if (!bundle.folded) ...rowsIn(bundle),
    ],
  ];

  // -- what a bundle can be ------------------------------------------------

  /// Whether a bundle here can be of [kind]: a window that only registers
  /// has the media pool's alone, and one a drop said a new cut in, a cut's.
  bool _canBe(ImportBundleKind kind) => switch (kind) {
    _ when _window.widget.poolOnly => kind == ImportBundleKind.media,
    _ when _window._answeredSpot != null => kind == ImportBundleKind.cut,
    ImportBundleKind.folder => _window._hasCutToPlaceIn,
    ImportBundleKind.newProject => _window.widget.projects != null,
    ImportBundleKind.cut || ImportBundleKind.media => true,
  };

  /// A bundle made last, of the disk's [folder] or of none, of the first
  /// kind it can be here — a cut's, where it can (유저 2026-12-21: 「폴더타입
  /// 기본값은 만들면 컷임」).
  ImportBundle add({String folder = ''}) {
    final bundle = bundles.add(folder: folder);
    bundles.change(
      bundle.id,
      (it) => it.copyWith(kind: ImportBundleKind.values.firstWhere(_canBe)),
    );
    return bundle;
  }

  /// One with nothing in it, to drag rows into (관제 2026-12-22: 「폴더
  /// 추가」 opens a folder of the disk as one filled) — stood on, as a row
  /// just made is.
  void addEmpty() => _window._answering(
    const [],
    () => _window._standing = keyOf(add()),
  );

  /// Whether [kind]'s bundles are called by a cut's number — the others by
  /// the name of the folder they make.
  static bool _byNumber(ImportBundleKind kind) => switch (kind) {
    ImportBundleKind.cut || ImportBundleKind.newProject => true,
    ImportBundleKind.folder || ImportBundleKind.media => false,
  };

  static String _kindLabel(ImportBundleKind kind) => switch (kind) {
    ImportBundleKind.cut => AppText.strings.tlCut,
    ImportBundleKind.folder => layerKindDisplayName(LayerKind.folder),
    ImportBundleKind.newProject => importIntoLabel(
      ImportDestination.newProject,
    ),
    ImportBundleKind.media => AppText.strings.panelMedia,
  };

  /// The size of the cut [bundle] makes: the one the person gave it, else its
  /// pictures' ([sizeOfABundlesCut]), as far as they are measured.
  CanvasSize? cutSizeOf(ImportBundle bundle) =>
      bundle.sizeSaid ??
      sizeOfABundlesCut(
        rowsIn(bundle).map(_window._bundledPicturesOf).nonNulls,
      );

  // -- what its line says and does -----------------------------------------

  /// [newCut], with the size it is made at once each of [bundle]'s pictures
  /// is measured — a word that changed as they are would say sizes the cut
  /// does not get.
  String _ofItsSize(ImportBundle bundle, String newCut) {
    final measured =
        bundle.sizeSaid != null ||
        rowsIn(bundle).every(
          (key) =>
              _window._bundledPicturesOf(key) == null ||
              _window._pictureSizeRead(normalizedMediaPath(key)),
        );
    final size = measured ? cutSizeOf(bundle) : null;
    return size == null ? newCut : madeAt(newCut, size);
  }

  static String madeAt(String newCut, CanvasSize size) =>
      '$newCut · ${pixelSizeLabel(size.width, size.height)}';

  String _intoOf(ImportBundle bundle, _BundlesOwnCut cut) {
    final strings = AppText.strings;
    return switch (bundle.kind) {
      ImportBundleKind.cut => switch (cut.own) {
        final there? => _window._sheetRows.seats.existing(there),
        null => _ofItsSize(
          bundle,
          cut.name.isEmpty
              ? strings.imIntoNewCut
              : strings.imIntoNewCutOf(cut.name),
        ),
      },
      ImportBundleKind.newProject => _ofItsSize(
        bundle,
        _kindLabel(bundle.kind),
      ),
      // Its line says the folder's name. ↩️Said here too, the word was cut
      // short in every language, however wide the window (검증/메인PC
      // 2026-12-24 on I-233).
      ImportBundleKind.folder => strings.imIntoCutsNewFolder,
      ImportBundleKind.media => strings.imIntoMediaNewFolder,
    };
  }

  ImportBundleLine _lineOf(ImportBundle bundle) {
    final cut = _window._sheetRows.seats.cutOfBundle(bundle);
    final byNumber = _byNumber(bundle.kind);
    return ImportBundleLine(
      name: byNumber ? cut.number : bundle.name,
      hint: byNumber
          ? AppText.strings.imBundleNumber
          : AppText.strings.commonNameField,
      note: byNumber ? bundle.folder : '',
      count: AppText.strings.imBundleRows(rowsIn(bundle).length),
      into: _intoOf(bundle, cut),
      makesACut: byNumber && cut.own == null,
      folded: bundle.folded,
    );
  }

  /// [change] made to each bundle of the lines at [keys], by its id, the rows
  /// in them answering anew.
  void _ofEach(Iterable<String> keys, void Function(int id) change) {
    final each = keys.map(at).nonNulls.toList();
    _window._answering(
      each.expand(rowsIn),
      () => [for (final bundle in each) bundle.id].forEach(change),
    );
  }

  void _change(
    Iterable<String> keys,
    ImportBundle Function(ImportBundle bundle) edit,
  ) => _ofEach(keys, (id) => bundles.change(id, edit));

  /// The number or the name of the bundle at [key], asked and given.
  Future<void> _rename(String key) async {
    final bundle = at(key);
    if (bundle == null) {
      return;
    }
    final byNumber = _byNumber(bundle.kind);
    final line = _lineOf(bundle);
    await askThenCommit<String>(
      _window.context,
      dialog: (_) => AppPromptDialog.keyed(
        keyPrefix: 'import-bundle-name',
        title: _kindLabel(bundle.kind),
        titleIcon: Icons.drive_file_rename_outline,
        fieldLabel: line.hint,
        initialValue: line.name,
        confirmLabel: AppText.strings.commonRename,
      ),
      commit: (said) => _change(
        [key],
        (it) => byNumber
            ? it.copyWith(numberSaid: said.trim())
            : it.copyWith(nameSaid: said.trim()),
      ),
    );
  }

  /// The size of the cuts the bundles at [keys] make, asked and given —
  /// opened on the size the first of them is made at now.
  Future<void> _resize(Iterable<String> keys) async {
    final first = keys.map(at).nonNulls.firstOrNull;
    if (first == null) {
      return;
    }
    await askThenCommit<CanvasSize>(
      _window.context,
      dialog: (context) => SizeWindow(
        keyPrefix: 'import-bundle-size',
        windowKey: const ValueKey<String>('import-bundle-size-dialog'),
        actionKeys: (
          cancel: const ValueKey<String>('import-bundle-size-cancel'),
          submit: const ValueKey<String>('import-bundle-size-apply'),
        ),
        title: AppText.strings.canvasSizeTitle,
        titleIcon: Icons.crop_outlined,
        initialSize:
            cutSizeOf(first) ??
            _window.widget.session.activeCutOrNull?.canvasSize ??
            defaultCutCanvasSize,
        presets: canvasSizePresetGroups,
        submitLabel: AppText.strings.commonApply,
        onSubmit: (size) => Navigator.of(context).pop(size),
      ),
      commit: (size) => _change(keys, (it) => it.copyWith(sizeSaid: size)),
    );
  }

  /// [rows] as a drag of them moves them: the settings are this device's, and
  /// go in no cut and no folder.
  Iterable<String> _movable(List<String> rows) =>
      rows.where((key) => !holds(key) && !_window._settingsRows.holds(key));

  bool _takes(List<String> rows, String? into) =>
      _movable(rows).any((key) => lineOver(key) != into);

  /// [rows] put in the bundle at [into] — null, in none — each with the
  /// files it brings.
  void _move(List<String> rows, String? into) {
    final brought = _window._fileRows;
    final moving = [
      for (final key in _movable(rows)) ...[key, ...?brought[key]],
    ];
    _window._answering(moving, () => bundles.put(moving, at(into)?.id));
  }

  DragChipItem _chipOf(String key) {
    final row = _window._tableRowOf(key);
    return (
      icon: Icon(
        _window._ownKindOf(key) == null
            ? mediaAssetKindIcon(
                mediaAssetKindForPath(key) ?? MediaAssetKind.image,
                path: key,
              )
            : DrawnIcons.timesheet,
      ),
      label: '${row.name}${row.extension}',
    );
  }

  late final ImportBundleVerbs verbs = ImportBundleVerbs(
    kind: ImportColumn<Object?>(
      id: 'bundle-kind',
      label: AppText.strings.imBundle,
      values: ImportBundleKind.values,
      labelOf: (value) => _kindLabel(value! as ImportBundleKind),
      valueOf: (key) => at(key)?.kind,
      appliesTo: holds,
      enabledFor: (_, value) => _canBe(value! as ImportBundleKind),
      onPick: (keys, value) =>
          _change(keys, (it) => it.copyWith(kind: value! as ImportBundleKind)),
    ),
    onFolded: (keys, folded) =>
        _change(keys, (it) => it.copyWith(folded: folded)),
    onRename: (key) => unawaited(_rename(key)),
    onSize: (keys) => unawaited(_resize(keys)),
    onLetOut: (keys) => _ofEach(keys, bundles.dissolve),
    takes: _takes,
    onMoved: _move,
    chipOf: _chipOf,
  );

  // -- as rows of the table ------------------------------------------------

  @override
  Iterable<String> get keys => bundles.all.map(keyOf);

  @override
  bool holds(String key) => at(key) != null;

  @override
  String fileOf(String key) => '';

  /// Its rows' files are theirs.
  @override
  Iterable<String> get files => const [];

  @override
  ({String name, String extension}) listedAs(String key) =>
      (name: key, extension: '');

  @override
  ImportFileRow tableRow(String key, String modified) => ImportFileRow(
    path: key,
    name: key,
    extension: '',
    modified: '',
    size: '',
    resolution: '',
    bundle: _lineOf(at(key)!),
  );

  @override
  List<Object> answersFor(String column, String key) => const [];

  @override
  List<Object> ownAnswersOf(String column) => const [];

  @override
  String? labelOf(Object? value) => null;

  @override
  Object? answerOf(String column, String key) => null;

  @override
  void pick(String column, Iterable<String> keys, Object? value) {}

  /// On while any row in it comes in.
  @override
  ImportRowSwitch switchOf(String key) {
    final rows = rowsIn(
      at(key)!,
    ).map(_window._rowSwitch).where((row) => !row.locked);
    return (on: rows.any((row) => row.on), locked: rows.isEmpty);
  }

  @override
  void switchRows(Iterable<String> keys, bool on) {
    for (final bundle in keys.map(at).nonNulls) {
      _window._switchRows(rowsIn(bundle), on);
    }
  }

  /// The rows in it are what comes in.
  @override
  List<String> get comingIn => const [];

  /// It goes with the last of its rows ([ImportBundles.landed]).
  @override
  void landed(Iterable<String> done) {}
}
