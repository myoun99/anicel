part of 'import_dialog.dart';

/// WHAT IS WRITTEN ON THE SHEETS COMING IN, for the pictures coming in with
/// them — read once a look ([_SheetRowsOfTheWindow.look]).
class _WrittenOnSheets {
  _WrittenOnSheets(this._its);

  final _SheetRowsOfTheWindow _its;

  void forget() {
    _columnsRead.clear();
    _blocks = BlocksOfRuns();
  }

  /// Whether a sheet coming in with the row at [path] has every one of
  /// [pictures] on a column called [name] — by the frame each is, however the
  /// file and the sheet spell it ([frameNameOnColumn]).
  ///
  /// ⚠️Asked by the answer the person gave, not by where the sheet goes of
  /// itself ([_SheetsSeats.plan]), which asks in turn which pictures are
  /// placed.
  bool draws(String path, String name, List<RunPicture> pictures) =>
      _columnsWith(path).any(
        (column) =>
            sameRowName(column.name, name) &&
            pictures.every((picture) => column.drawn.contains(picture.frame)),
      );

  /// Whether a sheet coming in with the row at [path] has any of [frames] on a
  /// column called [name].
  bool drawsSomeOf(String path, String name, List<String> frames) =>
      _columnsWith(path).any(
        (column) =>
            sameRowName(column.name, name) &&
            frames.any(column.drawn.contains),
      );

  /// Whether a sheet coming in with the row at [path] has a column called
  /// [name]: the pictures of a row called so are found by their numbers.
  bool hasAColumn(String path, String name) =>
      _columnsWith(path).any((column) => sameRowName(column.name, name));

  /// The columns of the sheets coming in with the row at [path], each with
  /// the frames drawn on it — read once a look, as [_blocks] is: every
  /// picture's row is asked of them for every cell the table shows of it.
  List<({String name, Set<String> drawn})> _columnsWith(String path) {
    final bundle = _its.bundles.of(path);
    return _columnsRead[bundle?.id] ??= [
      for (final sheet in _its._comingToLayIn(bundle))
        for (final column in sheet.celRows)
          (name: column.name, drawn: framesOnColumn(column)),
    ];
  }

  final Map<int?, List<({String name, Set<String> drawn})>> _columnsRead = {};

  /// The block each run asked of is of ([blockOf]).
  BlocksOfRuns _blocks = BlocksOfRuns();

  /// The sheets coming in that the pictures at [path] came with: their
  /// bundle's, or — in none — every cut of a 겸용 ([sheetSets]).
  Iterable<DigitalSheet> _sheetsWith(String path) {
    if (_its.bundles.of(path) case final bundle?) {
      return _its._comingToLayIn(bundle);
    }
    final keys = _its._keysIn(null).toList();
    if (keys.isEmpty) {
      return const [];
    }
    final its = _its.seats.folders.ofAPicture(path);
    final sets = sheetSets(_its._filesOf(keys), [its]);
    return [
      for (final (index, key) in keys.indexed)
        if (sets[index] == sets[its.first] && _its._laid(key))
          _its._sheetOf(key),
    ];
  }

  /// The block of the sheets the pictures at [path] came with whose columns
  /// called [name] write the more of [pictures], its run's ([BlocksOfRuns]).
  DigitalSheetBlock? blockOf(
    String path,
    String name,
    List<RunPicture> pictures,
  ) => _blocks.of(
    _its.bundles.of(path) ?? _its.seats.folders.ofAPicture(path),
    name,
    pictures,
    () => _sheetsWith(path),
  );
}

/// WHERE THE SHEETS COMING IN GO OF THEMSELVES, and the cut each bundle is —
/// read once a look ([_SheetRowsOfTheWindow.look]).
class _SheetsSeats {
  _SheetsSeats(this._its);

  final _SheetRowsOfTheWindow _its;

  void forget() {
    _planned = null;
    _inFolders = null;
    _cutsRead = null;
    _bundlesCuts.clear();
  }

  /// The sheets in no bundle by the folders they are in.
  SheetsInFolders get folders => _inFolders ??= SheetsInFolders(
    _its._filesOf(_its._keysIn(null)),
    numbers: [for (final key in _its._keysIn(null)) _its._sheetOf(key).cut],
  );

  /// The project's cuts by their numbers.
  /// [cut] as a bundle's line names it: which one it is, where others are
  /// called the same (판단 = 관제 2026-12-23).
  String existing(Cut cut) {
    final (:place, :count) = _cuts.amongItsNamesakes(cut);
    return count > 1
        ? AppText.strings.imIntoOneOfThoseCuts(cut.name, place, count)
        : AppText.strings.imIntoThatCut(cut.name);
  }

  CutsByNumber get _cuts => _cutsRead ??= CutsByNumber(
    _its.session.repository.requireProject().tracks.expand(
      (track) => track.cuts,
    ),
  );
  CutsByNumber? _cutsRead;
  SheetsInFolders? _inFolders;
  _SheetsPlan? _planned;

  /// The cut the rows in [bundle] go in: of the number it has, or its sheets
  /// say ([ImportBundle.numberWith]) — none there, for one in a new project,
  /// or where a drop said a new cut is made.
  _BundlesOwnCut cutOfBundle(ImportBundle bundle) =>
      _bundlesCuts[bundle.id] ??= _readCutOf(bundle);
  final Map<int, _BundlesOwnCut> _bundlesCuts = {};

  _BundlesOwnCut _readCutOf(ImportBundle bundle) {
    final sheets = _its._keysIn(bundle).map(_its._sheetOf).toList();
    final written = [for (final sheet in sheets) sheet.cut];
    final number = bundle.numberWith(written);
    final name = bundle.cutNameWith(written);
    final scene =
        sheets
            .where((sheet) => sameCutNumber(sheet.cut, number))
            .firstOrNull
            ?.scene ??
        '';
    final makesIts =
        bundle.kind == ImportBundleKind.newProject || _its.spot is NewCutSpot;
    return (
      number: number,
      name: name,
      own: makesIts
          ? null
          : _cuts.numbered(
              name,
              scene: scene,
              open: _its.session.activeCutOrNull,
            ),
      place: cutNumberAsOne(name, scene: scene) ?? 'bundle ${bundle.id}',
    );
  }

  /// Where the sheets go of themselves as the window stands, read once for
  /// everything it shows of them: every cell of the table asks, and the
  /// answer is of every sheet, every row of pictures and every cut together.
  _SheetsPlan get plan => _planned ??= {
    for (final (:bundle, :rows) in _its.bundles.laidOut(_its._rows.keys))
      if (rows.isNotEmpty)
        if (bundle == null) ..._planOf(rows) else ..._planIn(bundle, rows),
  };

  String _numberOf(String key) =>
      sheetNumberOf(_its._sheetOf(key), place: _its._rows[key]!.place);

  /// The set the sheets in [bundle] are ([SheetComingIn.set]): none of those
  /// in none, which count from nought.
  static int _setOf(ImportBundle bundle) => -bundle.id;

  static SheetsOwnCut _whereIs(Cut? own, {required Cut? open}) =>
      switch (own?.id) {
        null => SheetsOwnCut.none,
        final id when id == open?.id => SheetsOwnCut.open,
        _ => SheetsOwnCut.another,
      };

  /// [keys], the sheets in [bundle], as it has them go ([seatsInABundle]).
  _SheetsPlan _planIn(ImportBundle bundle, List<String> keys) {
    final open = _its.session.activeCutOrNull;
    final (:number, name: _, :own, :place) = cutOfBundle(bundle);
    final its = sheetsOfItsCut([
      for (final key in keys) _its._sheetOf(key).cut,
    ], number: number);
    final owns = [
      for (final (index, key) in keys.indexed)
        if (its[index]) own else _cuts.of(_its._sheetOf(key), open: open),
    ];
    final seats = seatsInABundle(bundle.kind, [
      for (final (index, cut) in owns.indexed)
        (its: its[index], own: _whereIs(cut, open: open)),
    ]);
    return {
      for (final (index, key) in keys.indexed)
        key: (
          sheet: (
            number: its[index] ? place : _numberOf(key),
            own: _whereIs(owns[index], open: open),
            set: _setOf(bundle),
            pictures: PicturesBeside.none,
            comes: _its._laid(key),
          ),
          own: owns[index],
          seat: seats[index],
          its: its[index],
        ),
    };
  }

  /// [keys], the sheets in no bundle, by the law of which cut
  /// ([seatsOfSheets]).
  _SheetsPlan _planOf(List<String> keys) {
    final placed = [
      for (final (:path, :here) in _its.pictures())
        (sheets: folders.ofAPicture(path), here: here),
    ];
    final sets = sheetSets(_its._filesOf(keys), {
      for (final (:sheets, here: _) in placed) sheets,
    });
    final beside = _picturesBeside([
      for (final (:sheets, :here) in placed)
        (set: sets[sheets.first], here: here),
    ]);
    final open = _its.session.activeCutOrNull;
    final owns = [
      for (final key in keys) _cuts.of(_its._sheetOf(key), open: open),
    ];
    final coming = [
      for (final (index, key) in keys.indexed)
        (
          number: _numberOf(key),
          own: _whereIs(owns[index], open: open),
          set: sets[index],
          pictures: beside[sets[index]] ?? PicturesBeside.none,
          comes: _its._laid(key),
        ),
    ];
    final seats = seatsOfSheets(coming, aCutIsOpen: open != null);
    return {
      for (final (index, key) in keys.indexed)
        key: (
          sheet: coming[index],
          own: owns[index],
          seat: seats[index],
          its: false,
        ),
    };
  }

  /// Where the [pictures] that came with each set go: here, where any does.
  static Map<int, PicturesBeside> _picturesBeside(
    Iterable<({int set, bool here})> pictures,
  ) => {
    for (final (:set, here: _) in pictures) set: PicturesBeside.elsewhere,
    for (final (:set, :here) in pictures)
      if (here) set: PicturesBeside.here,
  };
}
