part of 'import_dialog.dart';

/// A sheet a digital timesheet brought — one cut's: the file at [path], what
/// the row is called, where in the file it is ([place], which it goes by
/// where it writes no number), and its timetables, a tab each.
typedef _HeldSheet = ({
  String path,
  String name,
  String place,
  List<DigitalSheet> tabs,
});

/// One of a sheet's tabs, as its row's 「옵션」 answers it.
@immutable
final class _SheetTab {
  const _SheetTab(this.index, this.name);

  final int index;

  /// What the tab is called — its number, where the file gives it no name.
  final String name;

  @override
  bool operator ==(Object other) =>
      other is _SheetTab && other.index == index && other.name == name;

  @override
  int get hashCode => Object.hash(index, name);

  @override
  String toString() => 'tab-$index';
}

/// What a sheet's 「옵션」 cell says: the tab laid, and what becomes of the
/// rows it does not name — null where it names them all.
typedef _SheetOptions = ({_SheetTab tab, RowsNotOnSheet? others});

/// Where the sheets go of themselves, as the window stands
/// ([_SheetRowsOfTheWindow._plan]) — `its`, whether one is of its bundle's
/// own cut ([sheetsOfItsCut]).
typedef _SheetsPlan = Map<
  String,
  ({SheetComingIn sheet, Cut? own, SheetSeat seat, bool its})
>;

/// The cut a bundle's rows go in: its number, what it is called
/// ([ImportBundle.cutNameWith]), and the cut there is of that — [place], the
/// word one to be made is known by ([sheetNumberOf]).
typedef _BundlesOwnCut = ({
  String number,
  String name,
  Cut? own,
  String place,
});

/// What digital timesheets bring to the import window — a row for each cut a
/// file holds the sheet of, laid on the cut its row says
/// ([DigitalSheetLaying]), its 「옵션」 which of the sheet's tabs is laid and
/// what becomes of the rows it does not name.
///
/// 🗣️유저 2026-12-19: 「xdts같은 디지털 타임시트 포맷은 임포트시 같이있으면
/// 반영 옵션항목 두고 기본값 반영」 — so a sheet's row comes in until it is
/// switched off, as a picture's does. The sheet file opened by itself is
/// the same row: one code for both (🗣️유저 2026-12-19: 「통일해서
/// 할수있게」).
final class _SheetRowsOfTheWindow extends _RowsOfTheirOwn {
  _SheetRowsOfTheWindow(
    this._changed, {
    required this.session,
    required this.spot,
    required this.bundles,
    required this.pictures,
    required this.cutSizeOf,
    required this.registering,
  });

  /// The window's own redraw, around a change an answer makes.
  final void Function(VoidCallback change) _changed;

  final EditorSessionManager session;

  /// Where a drop put the files, which a new cut lands at.
  final ImportLayerSpot? spot;

  /// Which rows stand in which bundle: a sheet and the pictures in one came
  /// together, and with nothing outside it.
  final ImportBundles bundles;

  /// The rows of pictures in no bundle the same press places, by a file of
  /// each — and whether in this project, rather than each in a new one.
  final List<({String path, bool here})> Function() pictures;

  /// The size of the cut a bundle makes
  /// ([_BundleRowsOfTheWindow.cutSizeOf]).
  final CanvasSize? Function(ImportBundle bundle) cutSizeOf;

  /// Whether the window was opened to register files for later: what it
  /// brings touches no cut until the person says so.
  final bool registering;

  final Map<String, _HeldSheet> _rows = {};

  /// The answers the person gave.
  final Map<String, Object> _into = {};
  final Map<String, int> _tabs = {};
  final Map<String, RowsNotOnSheet> _others = {};

  @override
  Iterable<String> get keys => _rows.keys;

  /// Takes the timesheet at [path], holding [text], as its sheets' rows, in
  /// the bundle [into] — false where it brings none.
  bool take(String path, String text, {int? into}) {
    final file = mediaFileName(path);
    final sheets =
        readDigitalSheets(text, half: xdtsHalfNamed(file)) ?? const [];
    final stem = mediaFileNameParts(file).name;
    for (final (index, tabs) in sheets.indexed) {
      final cut = tabs.first.cut;
      _rows['$path#sheet-${index + 1}'] = (
        path: path,
        name: sheets.length == 1
            ? stem
            : '$stem · ${cut.isEmpty ? index + 1 : cut}',
        place: '${XdtsSheetHalf.nameWithoutMark(stem)}#${index + 1}',
        tabs: tabs,
      );
      bundles.put(['$path#sheet-${index + 1}'], into);
    }
    look();
    return sheets.isNotEmpty;
  }

  /// The tabs of [key]'s sheet.
  List<_SheetTab> _tabsOf(String key) => [
    for (final (index, tab) in _rows[key]!.tabs.indexed)
      _SheetTab(index, tab.tab.trim().isEmpty ? '${index + 1}' : tab.tab),
  ];

  /// The tab of [key]'s sheet that is laid: the one the person said, else the
  /// last anything is written on.
  ///
  /// 🗣️유저 2026-12-22: 「기본값은 마지막탭 둠」 — 🗣️(판단 = 관제, on what
  /// the studios' own files hold): a cut's tabs are its stages in their order,
  /// and one just made is blank.
  int _tabOf(String key) {
    final tabs = _rows[key]!.tabs;
    final written = tabs.lastIndexWhere((tab) => tab.isWrittenOn);
    return _tabs[key] ?? (written < 0 ? tabs.length - 1 : written);
  }

  /// The sheet [key]'s row lays.
  DigitalSheet _sheetOf(String key) => _rows[key]!.tabs[_tabOf(key)];

  @override
  String fileOf(String key) => _rows[key]!.path;

  @override
  ({String name, String extension}) listedAs(String key) {
    final held = _rows[key]!;
    return (
      name: held.name,
      extension: mediaFileNameParts(held.path).extension,
    );
  }

  /// Whether any sheet is to be laid with the row at [path] — by the answer
  /// the person gave, as [draws] asks it.
  bool anyToLayWith(String path) => _comingToLayIn(bundles.of(path)).isNotEmpty;

  /// The sheets to be laid of those in [bundle] — null, of those in none.
  Iterable<DigitalSheet> _comingToLayIn(ImportBundle? bundle) =>
      bundle?.kind == ImportBundleKind.media
      ? const []
      : _keysIn(bundle).where(_laid).map(_sheetOf);

  /// The rows in [bundle], or in none.
  Iterable<String> _keysIn(ImportBundle? bundle) =>
      _rows.keys.where((key) => bundles.of(key)?.id == bundle?.id);

  bool _laid(String key) => _into[key] is! _LeftOut;

  /// What is written on them, for the pictures coming in with them.
  late final _WrittenOnSheets written = _WrittenOnSheets(this);

  /// Where they go of themselves.
  late final _SheetsSeats seats = _SheetsSeats(this);

  _SheetsPlan get _plan => seats.plan;

  /// Lets go of what was read of the sheets: the window is about to show
  /// them, or something it is asked of has changed.
  void look() {
    written.forget();
    seats.forget();
  }

  /// The files of the sheets at [keys], a sheet each.
  List<String> _filesOf(Iterable<String> keys) => [
    for (final key in keys) fileOf(key),
  ];

  /// The cut [key]'s sheet is of by its number, where that is not the open
  /// one.
  Cut? _numberedCut(String key) {
    final own = _plan[key]!.own;
    return own?.id == session.activeCutOrNull?.id ? null : own;
  }

  bool get _newCutHasAPlace =>
      session.importLanding.newCutLanding(spot) != null;

  /// Where [key]'s sheet goes until the person says otherwise
  /// ([seatsOfSheets], [seatsInABundle]).
  Object _seedOf(String key) => registering
      ? const _LeftOut()
      : switch (_plan[key]!.seat) {
          SheetSeat.nowhere => const _LeftOut(),
          SheetSeat.newCut =>
            _newCutHasAPlace ? ImportDestination.newCut : const _LeftOut(),
          final seat => seat,
        };

  /// The first sheet of [set] that comes in on a cut of its own right — the
  /// one the pictures that came with them go into, and the others are 겸용
  /// of. [but] is not asked.
  String? _firstOf(int set, {String? but}) => _rows.keys
      .where((key) => key != but && _plan[key]!.sheet.set == set)
      .where(
        (key) => switch (_into[key] ?? _seedOf(key)) {
          SheetSeat.linked || _LeftOut() => false,
          _ => true,
        },
      )
      .firstOrNull;

  /// The set the pictures at [path], in no bundle, came with — null where no
  /// sheet came, or the pictures are in one.
  int? _setOfPictures(String path) {
    final keys = _keysIn(null).toList();
    return keys.isEmpty || bundles.of(path) != null
        ? null
        : _plan[keys[seats.folders.ofAPicture(path).first]]!.sheet.set;
  }

  /// The sheet whose cut the pictures that came with [set] go into — null
  /// where that is the open one, or none of it comes in.
  String? _homeOfSet(int set) {
    final first = _firstOf(set);
    return first == null || _intoOf(first) == SheetSeat.open ? null : first;
  }

  /// The cut the pictures at [path], in no bundle, come into with their sheet,
  /// by its name — null where that is the open one, or one of no name yet.
  String? cutOfPictures(String path) {
    final set = _setOfPictures(path);
    final home = set == null ? null : _homeOfSet(set);
    final name = home == null
        ? null
        : (_intoOf(home) == SheetSeat.numbered ? _numberedCut(home) : null)
                  ?.name ??
              _sheetOf(home).cut;
    return name == null || name.isEmpty
        ? null
        : AppText.strings.imOntoCutNamed(name);
  }

  Object _intoOf(String key) {
    final said = _into[key];
    return said != null && gives(importIntoColumnId, key, said)
        ? said
        : _seedOf(key);
  }

  /// The cut [key]'s sheet is laid on that is there now — null for one of
  /// its own, or none.
  Cut? _cutOf(String key) => switch (_intoOf(key)) {
    SheetSeat.open => session.activeCutOrNull,
    SheetSeat.numbered => _numberedCut(key),
    _ => null,
  };

  /// The rows of its cut [key]'s sheet does not name.
  ({Cut cut, List<LayerId> rows})? _notOnSheet(String key) {
    final cut = _cutOf(key);
    if (cut == null) {
      return null;
    }
    final rows = session.digitalSheets.rowsNotOn(
      _sheetOf(key),
      cutId: cut.id,
    );
    return rows.isEmpty ? null : (cut: cut, rows: rows);
  }

  @override
  List<Object> answersFor(String column, String key) => switch (column) {
    // Its bundle's to say, but for whether it comes at all.
    importIntoColumnId when bundles.of(key) != null => [
      if (_seedOf(key) case final seat when seat is! _LeftOut) seat,
      const _LeftOut(),
    ],
    importIntoColumnId => [
      SheetSeat.open,
      if (_numberedCut(key) != null) SheetSeat.numbered,
      if (_hasOthersInItsSet(key)) SheetSeat.linked,
      ImportDestination.newCut,
      const _LeftOut(),
    ],
    _optionColumnId => [
      ..._tabsOf(key),
      // Asked only where there is a row to ask it of, as Clip Studio asks it.
      if (_notOnSheet(key) != null) ...RowsNotOnSheet.values,
    ],
    _ => const [],
  };

  bool _hasOthersInItsSet(String key) {
    final its = _plan[key]!.sheet;
    return _plan.values.any(
      (each) => each.sheet.set == its.set && each.sheet.number != its.number,
    );
  }

  @override
  List<Object> ownAnswersOf(String column) => switch (column) {
    importIntoColumnId => const [
      SheetSeat.open,
      SheetSeat.numbered,
      SheetSeat.linked,
    ],
    _optionColumnId => RowsNotOnSheet.values,
    _ => const [],
  };

  /// A tab's name is the person's, and as long as they made it (F-582).
  @override
  List<String>? roomFor(String column) => column == _optionColumnId
      ? [
          for (final others in RowsNotOnSheet.values)
            _optionWords('ABCDEFGH', others),
        ]
      : null;

  String _optionWords(String tab, RowsNotOnSheet? others) => [
    tab,
    if (others != null) labelOf(others)!,
  ].join(' · ');

  @override
  String? labelOf(Object? value) => switch (value) {
    SheetSeat.open => AppText.strings.imOntoOpenCut,
    SheetSeat.numbered => AppText.strings.imOntoNumberedCut,
    SheetSeat.linked => AppText.strings.imOntoLinkedCut,
    _SheetTab(:final name) => name,
    RowsNotOnSheet.leave => AppText.strings.imRowsNotOnSheetLeave,
    RowsNotOnSheet.hide => AppText.strings.imRowsNotOnSheetHide,
    RowsNotOnSheet.delete => AppText.strings.imRowsNotOnSheetDelete,
    _ => null,
  };

  @override
  Object? answerOf(String column, String key) => switch (column) {
    importIntoColumnId => _intoOf(key),
    _optionColumnId => _optionsOf(key),
    _ => null,
  };

  _SheetOptions _optionsOf(String key) => (
    tab: _tabsOf(key)[_tabOf(key)],
    others: _notOnSheet(key) == null ? null : _othersOf(key),
  );

  @override
  bool gave(String column, String key, Object? value) {
    if (column != _optionColumnId) {
      return super.gave(column, key, value);
    }
    final (:tab, :others) = _optionsOf(key);
    return value == tab || value == others;
  }

  /// What becomes of the rows [key]'s sheet does not name: what the person
  /// said, or said last ([SheetLayingSettings]) — left alone where that
  /// cannot be given here.
  RowsNotOnSheet _othersOf(String key) {
    final said =
        _others[key] ?? SheetLayingSettings.settings.value.rowsNotOnSheet;
    return canAnswer(_optionColumnId, key, said) ? said : RowsNotOnSheet.leave;
  }

  @override
  bool canAnswer(String column, String key, Object? value) => switch (value) {
    SheetSeat.open =>
      session.activeCutOrNull != null ||
          _plan[key]!.sheet.pictures == PicturesBeside.here,
    SheetSeat.numbered => _numberedCut(key) != null,
    // In a bundle it is 겸용 of the bundle's own cut, sheet or none.
    SheetSeat.linked =>
      bundles.of(key) != null ||
          _firstOf(_plan[key]!.sheet.set, but: key) != null,
    ImportDestination.newCut => _newCutHasAPlace,
    RowsNotOnSheet.delete => !_holdsAPicture(_notOnSheet(key)),
    _ => true,
  };

  /// Whether deleting the rows a sheet does not name would take a picture:
  /// one of theirs, or of a row riding one, which goes with it.
  ///
  /// 🐛2026-12-22 (캔버스 베이스 패널): only the rows themselves were asked, so
  /// a blank B went with what was drawn on its B+1 — and the answer is
  /// remembered, for every sheet after.
  bool _holdsAPicture(({Cut cut, List<LayerId> rows})? notOnSheet) =>
      notOnSheet != null &&
      notOnSheet.rows
          .expand((row) => attachedGroupMembers(row, notOnSheet.cut.layers))
          .any(
            (row) => session.layerStack.rowHoldsAPicture(notOnSheet.cut, row),
          );

  /// The cut by its name, and why a row with a picture is not deleted.
  @override
  String? wordOf(String column, String key, Object? value) => switch (value) {
    // The cut its bundle's line names: what it brings there.
    SheetSeat() || ImportDestination() when _plan[key]!.its =>
      AppText.strings.panelTimesheet,
    SheetSeat.numbered => switch (_numberedCut(key)) {
      final cut? => AppText.strings.imOntoCutNamed(cut.name),
      null => null,
    },
    SheetSeat.linked => switch (_linkedTo(key)) {
      '' => null,
      final number => AppText.strings.imOntoLinkedTo(number),
    },
    final _SheetOptions options => _optionWords(
      options.tab.name,
      options.others,
    ),
    RowsNotOnSheet.delete when !canAnswer(column, key, value) =>
      AppText.strings.imRowsNotOnSheetHoldPictures,
    _ => null,
  };

  /// The number of the cut [key]'s sheet is laid 겸용 of — empty where it has
  /// none.
  String _linkedTo(String key) {
    if (bundles.of(key) case final bundle?) {
      return seats.cutOfBundle(bundle).number;
    }
    final first = _firstOf(_plan[key]!.sheet.set, but: key);
    return first == null ? '' : _sheetOf(first).cut;
  }

  @override
  void pick(String column, Iterable<String> keys, Object? value) {
    if (value is RowsNotOnSheet && keys.isNotEmpty) {
      session.appSettings.setSheetLayingSettings(
        SheetLayingSettings(rowsNotOnSheet: value),
      );
    }
    _changed(() {
      for (final key in keys) {
        switch (value) {
          case final RowsNotOnSheet others:
            _others[key] = others;
          case _SheetTab(:final index):
            _tabs[key] = index;
          case final Object into:
            _into[key] = into;
          case null:
            break;
        }
      }
    });
  }

  /// Locked off where its bundle has nowhere for it: the media pool's.
  @override
  ImportRowSwitch switchOf(String key) =>
      (on: _intoOf(key) is! _LeftOut, locked: !_canComeIn(key));

  bool _canComeIn(String key) => answersFor(
    importIntoColumnId,
    key,
  ).any((answer) => answer is! _LeftOut);

  /// On is where it goes of itself; a sheet that goes nowhere of itself goes
  /// on the open cut, or on one of its own.
  @override
  void switchRows(Iterable<String> keys, bool on) => _changed(() {
    for (final key in keys.where(_canComeIn)) {
      _into[key] = on ? _onOf(key) : const _LeftOut();
    }
  });

  Object _onOf(String key) => switch (_seedOf(key)) {
    _LeftOut() when canAnswer(importIntoColumnId, key, SheetSeat.open) =>
      SheetSeat.open,
    _LeftOut() => ImportDestination.newCut,
    final seed => seed,
  };

  @override
  List<String> get comingIn => [
    for (final key in _rows.keys)
      if (_intoOf(key) is! _LeftOut) key,
  ];

  /// The press of Import as the sheets and the bundles see it, made as it is
  /// pressed: each row's answers, and where the pictures beside them go. The
  /// ones in a bundle that comes in as a new project are its own press's
  /// ([pressOf]).
  _Press get press {
    look();
    // Which sheet's cut each set's pictures go in, as it is pressed: the
    // cuts made after are not to be found by it.
    final homes = {
      for (final (:sheet, own: _, seat: _, its: _) in _plan.values)
        if (sheet.set >= 0) sheet.set: _homeOfSet(sheet.set),
    };
    final sets = <String, int?>{};
    return _Press(
      session,
      spot: spot,
      sheets: [
        for (final key in comingIn)
          if (bundles.of(key)?.kind != ImportBundleKind.newProject)
            _asked(key),
      ],
      bundles: [
        for (final bundle in bundles.all)
          if (bundle.kind != ImportBundleKind.newProject) _askedBundle(bundle),
      ],
      sizeOf: cutSizeOf,
      sheetOf: (path) => homes[sets[path] ??= _setOfPictures(path)],
    );
  }

  /// The press of [bundle], a new project's, in the [project] made for it.
  _Press pressOf(ImportBundle bundle, EditorSessionManager project) => _Press(
    project,
    spot: null,
    sheets: [
      for (final key in comingIn)
        if (bundles.of(key)?.id == bundle.id) _asked(key),
    ],
    bundles: [_askedBundle(bundle)],
    sizeOf: cutSizeOf,
    sheetOf: (_) => null,
  );

  _AskedBundle _askedBundle(ImportBundle bundle) {
    final (number: _, :name, :own, :place) = seats.cutOfBundle(bundle);
    return (bundle: bundle, name: name, own: own?.id, place: place);
  }

  _AskedSheet _asked(String key) {
    final (:sheet, :own, seat: _, :its) = _plan[key]!;
    final bundle = bundles.of(key);
    final written = _sheetOf(key);
    // A sheet of the bundle's cut is laid as of the number the bundle has: the
    // one it writes may be another, where the person typed one.
    final number = its && bundle != null
        ? seats.cutOfBundle(bundle).number
        : '';
    return (
      key: key,
      name: _rows[key]!.name,
      sheet: number.isEmpty || sameCutNumber(written.cut, number)
          ? written
          : written.ofCut(number),
      into: _intoOf(key),
      own: own?.id,
      set: sheet.set,
      number: sheet.number,
      bundle: bundle,
      its: its,
      others: (
        become: _othersOf(key),
        rows: _notOnSheet(key)?.rows ?? const [],
      ),
    );
  }

  @override
  void landed(Iterable<String> done) {
    _rows.removeWhere((key, _) => done.contains(key));
    _into.removeWhere((key, _) => done.contains(key));
    _tabs.removeWhere((key, _) => done.contains(key));
    _others.removeWhere((key, _) => done.contains(key));
    look();
  }
}
