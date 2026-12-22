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
/// ([_SheetRowsOfTheWindow._plan]).
typedef _SheetsPlan = ({
  Map<String, ({SheetComingIn sheet, Cut? own, SheetSeat seat})> sheets,
  List<int> sets,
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
    required this.pictures,
    required this.registering,
  });

  /// The window's own redraw, around a change an answer makes.
  final void Function(VoidCallback change) _changed;

  final EditorSessionManager session;

  /// Where a drop put the files, which a new cut lands at.
  final ImportLayerSpot? spot;

  /// The rows of pictures the same press places, by a file of each — and
  /// whether in this project, rather than each in a new one.
  final List<({String path, bool here})> Function() pictures;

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

  /// Takes the timesheet at [path], holding [text], as its sheets' rows —
  /// false where it brings none.
  bool take(String path, String text) {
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

  /// Whether a sheet coming in has every one of [pictures] on a column called
  /// [name] — by the frame each is, however the file and the sheet spell it
  /// ([frameNameOnColumn]).
  ///
  /// ⚠️Asked by the answer the person gave, not by where the sheet goes of
  /// itself ([_seedOf]), which asks in turn which pictures are placed.
  bool draws(String name, List<RunPicture> pictures) => _columns.any(
    (column) =>
        sameRowName(column.name, name) &&
        pictures.every((picture) => column.drawn.contains(picture.frame)),
  );

  /// Whether any sheet is to be laid — by the answer the person gave, as
  /// [draws] asks it.
  bool get anyToLay => _comingToLay.isNotEmpty;

  /// Whether a sheet coming in has a column called [name]: the pictures of a
  /// row called so are found by their numbers.
  bool hasAColumn(String name) =>
      _columns.any((column) => sameRowName(column.name, name));

  /// The columns of the sheets coming in, each with the frames drawn on it —
  /// read once a [look], as [_blocks] is: every picture's row is asked of
  /// them for every cell the table shows of it.
  List<({String name, Set<String> drawn})> get _columns => _columnsRead ??= [
    for (final sheet in _comingToLay)
      for (final column in sheet.celRows)
        (name: column.name, drawn: framesOnColumn(column)),
  ];
  List<({String name, Set<String> drawn})>? _columnsRead;

  /// The block each run asked of is of ([blockOf]).
  final Map<(String, String, List<RunPicture>), DigitalSheetBlock?> _blocks =
      {};

  Iterable<DigitalSheet> get _comingToLay =>
      _rows.keys.where(_laid).map(_sheetOf);

  bool _laid(String key) => _into[key] is! _LeftOut;

  /// The sheets coming in that the pictures at [path] came with, every cut of
  /// a 겸용 ([sheetSets]).
  Iterable<DigitalSheet> _sheetsWith(String path) {
    final its = _folders.ofAPicture(path);
    final sets = sheetSets(_files, [its]);
    return [
      for (final (index, key) in _rows.keys.indexed)
        if (sets[index] == sets[its.first] && _laid(key)) _sheetOf(key),
    ];
  }

  /// The block whose columns called [name], on the sheets the pictures at
  /// [path] came with, write the more of [pictures], its run's: the one they
  /// are the drawings of. Null where no column of either writes one; of two
  /// that write as many, the 원화's.
  ///
  /// 🗣️(판단 = 관제 2026-12-22, 유저께 알림) 「시트가 그 그림이 어느 칸의 것인지
  /// 말해 준다」 — a studio's TDTS has the timing of both, 원화 A to its 8 and
  /// 동화 A to its 15, and fifteen drawings came in on the 원화's (검증/서피스,
  /// 27 cuts of 27). The cuts of a 겸용 write their drawings between them:
  /// 🐛counted a cut at a time, a 원화 C of 14 on one and 4 on the other lost
  /// its eighteen to the one 동화 of 18 (검증/서피스 2026-12-22, before it was
  /// in any build).
  DigitalSheetBlock? blockOf(
    String path,
    String name,
    List<RunPicture> pictures,
  ) => _blocks.putIfAbsent((
    path,
    name,
    pictures,
  ), () => _blockWriting(path, name, pictures));

  DigitalSheetBlock? _blockWriting(
    String path,
    String name,
    List<RunPicture> pictures,
  ) {
    final frames = {for (final picture in pictures) picture.frame};
    final sheets = _sheetsWith(path);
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

  _SheetsPlan? _planned;

  /// Lets go of what was read of the sheets — where they went ([_plan]), what
  /// is on them ([_columns], [_blocks]): the window is about to show them, or
  /// something it is asked of has changed.
  void look() {
    _planned = null;
    _inFolders = null;
    _columnsRead = null;
    _blocks.clear();
  }

  SheetsInFolders? _inFolders;

  /// The files of the sheets, a sheet each.
  List<String> get _files => [for (final key in _rows.keys) fileOf(key)];

  SheetsInFolders get _folders => _inFolders ??= SheetsInFolders(
    _files,
    numbers: [for (final key in _rows.keys) _sheetOf(key).cut],
  );

  /// Where the sheets go of themselves as the window stands, read once for
  /// everything it shows of them: every cell of the table asks, and the
  /// answer is of every sheet, every row of pictures and every cut together.
  _SheetsPlan get _plan => _planned ??= _planOf(_rows.keys.toList());

  _SheetsPlan _planOf(List<String> keys) {
    final placed = [
      if (keys.isNotEmpty)
        for (final (:path, :here) in pictures())
          (sheets: _folders.ofAPicture(path), here: here),
    ];
    final sets = sheetSets(_files, {
      for (final (:sheets, here: _) in placed) sheets,
    });
    final beside = _picturesBeside([
      for (final (:sheets, :here) in placed) (set: sets[sheets.first], here: here),
    ]);
    final cuts = CutsByNumber(
      session.repository.requireProject().tracks.expand((track) => track.cuts),
    );
    final open = session.activeCutOrNull;
    final owns = [
      for (final key in keys) cuts.of(_sheetOf(key), open: open),
    ];
    final coming = [
      for (final (index, key) in keys.indexed)
        (
          number: sheetNumberOf(_sheetOf(key), place: _rows[key]!.place),
          own: switch (owns[index]?.id) {
            null => SheetsOwnCut.none,
            final id when id == open?.id => SheetsOwnCut.open,
            _ => SheetsOwnCut.another,
          },
          set: sets[index],
          pictures: beside[sets[index]] ?? PicturesBeside.none,
          comes: _into[key] is! _LeftOut,
        ),
    ];
    final seats = seatsOfSheets(coming, aCutIsOpen: open != null);
    return (
      sheets: {
        for (final (index, key) in keys.indexed)
          key: (sheet: coming[index], own: owns[index], seat: seats[index]),
      },
      sets: sets,
    );
  }

  /// Where the [pictures] that came with each set go: here, where any does.
  static Map<int, PicturesBeside> _picturesBeside(
    Iterable<({int set, bool here})> pictures,
  ) => {
    for (final (:set, here: _) in pictures) set: PicturesBeside.elsewhere,
    for (final (:set, :here) in pictures)
      if (here) set: PicturesBeside.here,
  };

  /// The cut [key]'s sheet is of by its number, where that is not the open
  /// one.
  Cut? _numberedCut(String key) {
    final own = _plan.sheets[key]!.own;
    return own?.id == session.activeCutOrNull?.id ? null : own;
  }

  bool get _newCutHasAPlace =>
      session.importLanding.newCutLanding(spot) != null;

  /// Where [key]'s sheet goes until the person says otherwise
  /// ([seatsOfSheets]).
  Object _seedOf(String key) => registering
      ? const _LeftOut()
      : switch (_plan.sheets[key]!.seat) {
          SheetSeat.nowhere => const _LeftOut(),
          SheetSeat.newCut =>
            _newCutHasAPlace ? ImportDestination.newCut : const _LeftOut(),
          final seat => seat,
        };

  /// The first sheet of [set] that comes in on a cut of its own right — the
  /// one the pictures that came with them go into, and the others are 겸용
  /// of. [but] is not asked.
  String? _firstOf(int set, {String? but}) => _rows.keys
      .where((key) => key != but && _plan.sheets[key]!.sheet.set == set)
      .where(
        (key) => switch (_into[key] ?? _seedOf(key)) {
          SheetSeat.linked || _LeftOut() => false,
          _ => true,
        },
      )
      .firstOrNull;

  /// The set the pictures at [path] came with — null where no sheet came.
  int? _setOfPictures(String path, _SheetsPlan plan) =>
      plan.sets.isEmpty ? null : plan.sets[_folders.ofAPicture(path).first];

  /// The sheet whose cut the pictures that came with [set] go into — null
  /// where that is the open one, or none of it comes in.
  String? _homeOfSet(int set) {
    final first = _firstOf(set);
    return first == null || _intoOf(first) == SheetSeat.open ? null : first;
  }

  /// The cut the pictures at [path] come into with their sheet, by its name —
  /// null where that is the open one, or one of no name yet.
  String? cutOfPictures(String path) {
    final set = _setOfPictures(path, _plan);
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
    return said != null && canAnswer(_intoColumnId, key, said)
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
    _intoColumnId => [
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
    final its = _plan.sheets[key]!.sheet;
    return _plan.sheets.values.any(
      (each) => each.sheet.set == its.set && each.sheet.number != its.number,
    );
  }

  @override
  List<Object> ownAnswersOf(String column) => switch (column) {
    _intoColumnId => const [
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
    _intoColumnId => _intoOf(key),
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
          _plan.sheets[key]!.sheet.pictures == PicturesBeside.here,
    SheetSeat.numbered => _numberedCut(key) != null,
    SheetSeat.linked =>
      _firstOf(_plan.sheets[key]!.sheet.set, but: key) != null,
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
    SheetSeat.numbered => switch (_numberedCut(key)) {
      final cut? => AppText.strings.imOntoCutNamed(cut.name),
      null => null,
    },
    SheetSeat.linked => switch (_firstOf(_plan.sheets[key]!.sheet.set, but: key)) {
      final first? when _sheetOf(first).cut.isNotEmpty =>
        AppText.strings.imOntoLinkedTo(_sheetOf(first).cut),
      _ => null,
    },
    final _SheetOptions options => _optionWords(
      options.tab.name,
      options.others,
    ),
    RowsNotOnSheet.delete when !canAnswer(column, key, value) =>
      AppText.strings.imRowsNotOnSheetHoldPictures,
    _ => null,
  };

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

  @override
  ImportRowSwitch switchOf(String key) =>
      (on: _intoOf(key) is! _LeftOut, locked: false);

  /// On is where it goes of itself; a sheet that goes nowhere of itself goes
  /// on the open cut, or on one of its own.
  @override
  void switchRows(Iterable<String> keys, bool on) => _changed(() {
    for (final key in keys) {
      _into[key] = on ? _onOf(key) : const _LeftOut();
    }
  });

  Object _onOf(String key) => switch (_seedOf(key)) {
    _LeftOut() when canAnswer(_intoColumnId, key, SheetSeat.open) =>
      SheetSeat.open,
    _LeftOut() => ImportDestination.newCut,
    final seed => seed,
  };

  @override
  List<String> get comingIn => [
    for (final key in _rows.keys)
      if (_intoOf(key) is! _LeftOut) key,
  ];

  /// The press of Import as the sheets coming in see it, made as it is
  /// pressed: each row's answers, and where the pictures beside them go.
  _SheetsPress get press {
    look();
    final plan = _plan;
    // Which sheet's cut each set's pictures go in, as it is pressed: the
    // cuts made after are not to be found by it.
    final homes = {for (final set in plan.sets) set: _homeOfSet(set)};
    return _SheetsPress(
      session,
      spot: spot,
      sheets: [
        for (final key in comingIn)
          (
            key: key,
            name: _rows[key]!.name,
            sheet: _sheetOf(key),
            into: _intoOf(key),
            own: plan.sheets[key]!.own?.id,
            set: plan.sheets[key]!.sheet.set,
            number: plan.sheets[key]!.sheet.number,
            others: (
              become: _othersOf(key),
              rows: _notOnSheet(key)?.rows ?? const [],
            ),
          ),
      ],
      homeOf: (path) => homes[_setOfPictures(path, plan)],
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
