part of 'import_dialog.dart';

/// The Into answers of a digital timesheet's sheet, with 「새 컷」 and
/// 「제외」: the cut that is open once the pictures beside it are in, and the
/// cut that has the sheet's own number.
enum _OntoACut { open, numbered }

/// A sheet a digital timesheet brought: the file at [path], and what the
/// row is called.
typedef _HeldSheet = ({String path, String name, DigitalSheet sheet});

/// What a press asks of the sheets coming in ([_SheetRowsOfTheWindow.asked]):
/// each row's answers, and every row of the project as it was pressed.
typedef _SheetsAsked = ({
  List<({String key, Object into, RowsNotOnSheet others})> sheets,
  Set<LayerId> rows,
});

/// What digital timesheets bring to the import window — a row for each
/// sheet a file holds, laid on the cut its row says
/// ([DigitalSheetLaying]), its 「옵션」 what becomes of the rows the sheet
/// does not name.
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
    required this.besidePictures,
    required this.registering,
  });

  /// The window's own redraw, around a change an answer makes.
  final void Function(VoidCallback change) _changed;

  final EditorSessionManager session;

  /// Where a drop put the files, which a new cut lands at.
  final ImportLayerSpot? spot;

  /// Whether a picture is placed by the same press.
  final bool Function() besidePictures;

  /// Whether the window was opened to register files for later: what it
  /// brings touches no cut until the person says so.
  final bool registering;

  final Map<String, _HeldSheet> _rows = {};

  /// The answers the person gave.
  final Map<String, Object> _into = {};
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
    for (final (index, sheet) in sheets.indexed) {
      _rows['$path#sheet-${index + 1}'] = (
        path: path,
        name: sheets.length == 1
            ? stem
            : '$stem · ${sheet.cut.isEmpty ? index + 1 : sheet.cut}',
        sheet: sheet,
      );
    }
    return sheets.isNotEmpty;
  }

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
  /// itself ([_seedOf]), which asks in turn whether a picture is placed.
  bool draws(String name, List<RunPicture> pictures) => _comingToLay
      .expand((sheet) => sheet.celRows)
      .where((column) => sameRowName(column.name, name))
      .map(framesOnColumn)
      .any(
        (drawn) => pictures.every((picture) => drawn.contains(picture.frame)),
      );

  Iterable<DigitalSheet> get _comingToLay => _rows.entries
      .where((row) => _into[row.key] is! _LeftOut)
      .map((row) => row.value.sheet);

  /// The block of the sheets coming in whose column called [name] writes the
  /// more of [pictures], a run's: the one they are the drawings of. Null where
  /// no column of either writes one; of two that write as many, the 원화's.
  ///
  /// 🗣️(판단 = 관제 2026-12-22, 유저께 알림) 「시트가 그 그림이 어느 칸의 것인지
  /// 말해 준다」 — a studio's TDTS has the timing of both, 원화 A to its 8 and
  /// 동화 A to its 15, and fifteen drawings came in on the 원화's (검증/서피스,
  /// 27 cuts of 27).
  DigitalSheetBlock? blockOf(String name, List<RunPicture> pictures) {
    final frames = {for (final picture in pictures) picture.frame};
    int written(DigitalSheetBlock block) => [
      0,
      for (final sheet in _comingToLay)
        for (final said in celBlocksSaid(sheet))
          if (said.of == block)
            for (final column in said.columns)
              if (sameRowName(column.name, name))
                framesOnColumn(column).intersection(frames).length,
    ].reduce(math.max);
    final action = written(DigitalSheetBlock.action);
    final cell = written(DigitalSheetBlock.cell);
    return cell > action
        ? DigitalSheetBlock.cell
        : action > 0
        ? DigitalSheetBlock.action
        : null;
  }

  /// The cut [key]'s sheet is of by its number, where that is not the open
  /// one — the first of the name.
  Cut? _numberedCut(String key) {
    final number = _rows[key]!.sheet.cut.trim();
    final open = session.activeCutOrNull;
    if (number.isEmpty || open?.name.trim() == number) {
      return null;
    }
    return session.repository
        .requireProject()
        .tracks
        .expand((track) => track.cuts)
        .where((cut) => cut.name.trim() == number)
        .firstOrNull;
  }

  bool get _newCutHasAPlace =>
      session.importLanding.newCutLanding(spot) != null;

  /// Where [key]'s sheet goes until the person says otherwise: with the
  /// pictures beside it; else on the cut of its number; else on the open
  /// cut, where it is its file's only sheet — and on a cut of its own where
  /// nothing of that is there.
  Object _seedOf(String key) {
    final held = _rows[key]!;
    final alone = _rows.values.where((row) => row.path == held.path).length;
    final open = session.activeCutOrNull;
    if (registering) {
      return const _LeftOut();
    }
    if (alone == 1 && besidePictures()) {
      return _OntoACut.open;
    }
    if (_numberedCut(key) != null) {
      return _OntoACut.numbered;
    }
    if (open != null &&
        (alone == 1 || open.name.trim() == held.sheet.cut.trim())) {
      return _OntoACut.open;
    }
    return _newCutHasAPlace ? ImportDestination.newCut : const _LeftOut();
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
    _OntoACut.open => session.activeCutOrNull,
    _OntoACut.numbered => _numberedCut(key),
    _ => null,
  };

  /// The rows of its cut [key]'s sheet does not name.
  ({Cut cut, List<LayerId> rows})? _notOnSheet(String key) {
    final cut = _cutOf(key);
    if (cut == null) {
      return null;
    }
    final rows = session.digitalSheets.rowsNotOn(
      _rows[key]!.sheet,
      cutId: cut.id,
    );
    return rows.isEmpty ? null : (cut: cut, rows: rows);
  }

  @override
  List<Object> answersFor(String column, String key) => switch (column) {
    _intoColumnId => [
      _OntoACut.open,
      if (_numberedCut(key) != null) _OntoACut.numbered,
      ImportDestination.newCut,
      const _LeftOut(),
    ],
    // Asked only where there is a row to ask it of, as Clip Studio asks it.
    _optionColumnId when _notOnSheet(key) != null => RowsNotOnSheet.values,
    _ => const [],
  };

  @override
  List<Object> ownAnswersOf(String column) => switch (column) {
    _intoColumnId => _OntoACut.values,
    _optionColumnId => RowsNotOnSheet.values,
    _ => const [],
  };

  @override
  String? labelOf(Object? value) => switch (value) {
    _OntoACut.open => AppText.strings.imOntoOpenCut,
    _OntoACut.numbered => AppText.strings.imOntoNumberedCut,
    RowsNotOnSheet.leave => AppText.strings.imRowsNotOnSheetLeave,
    RowsNotOnSheet.hide => AppText.strings.imRowsNotOnSheetHide,
    RowsNotOnSheet.delete => AppText.strings.imRowsNotOnSheetDelete,
    _ => null,
  };

  @override
  Object? answerOf(String column, String key) => switch (column) {
    _intoColumnId => _intoOf(key),
    _optionColumnId => _othersOf(key),
    _ => null,
  };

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
    _OntoACut.open => session.activeCutOrNull != null || besidePictures(),
    _OntoACut.numbered => _numberedCut(key) != null,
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
    _OntoACut.numbered => switch (_numberedCut(key)) {
      final cut? => AppText.strings.imOntoCutNamed(cut.name),
      null => null,
    },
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
    _LeftOut() when canAnswer(_intoColumnId, key, _OntoACut.open) =>
      _OntoACut.open,
    _LeftOut() => ImportDestination.newCut,
    final seed => seed,
  };

  @override
  List<String> get comingIn => [
    for (final key in _rows.keys)
      if (_intoOf(key) is! _LeftOut) key,
  ];

  /// What the press asks of the sheets coming in, as it is pressed: each
  /// row's answers, and every row of the project — read before the pictures
  /// beside them land, whose rows nobody was asked about.
  _SheetsAsked get asked => (
    sheets: [
      for (final key in comingIn)
        (key: key, into: _intoOf(key), others: _othersOf(key)),
    ],
    rows: {
      for (final track in session.repository.requireProject().tracks)
        for (final cut in track.cuts)
          for (final layer in cut.layers) layer.id,
    },
  );

  /// Lays the sheets [asked] for, into [tally] — after the pictures, whose
  /// rows are the ones that were not there: a column goes to one of those
  /// first.
  ///
  /// The open cut is the one open as the sheets are reached — the one the
  /// pictures landed in — whatever cut a sheet makes after it.
  void lay(_SheetsAsked asked, _ImportTally tally) {
    final open = session.activeCutOrNull;
    // Each cut as the pictures left it: what a sheet laid before makes there
    // came in with none.
    final onto = {
      for (final (:key, :into, others: _) in asked.sheets)
        key: switch (into) {
          _OntoACut.open => open,
          _OntoACut.numbered => _numberedCut(key),
          _ => null,
        },
    };
    for (final (:key, into: _, :others) in asked.sheets) {
      final held = _rows[key]!;
      final cut = onto[key];
      try {
        final laid = _layOne(
          held.sheet,
          others: others,
          onto: cut,
          together: (
            rows: {
              for (final layer in [...?cut?.layers])
                if (!asked.rows.contains(layer.id)) layer.id,
            },
            sheets: [
              for (final MapEntry(key: other, value: its) in onto.entries)
                if (its?.id == cut?.id) _rows[other]!.sheet,
            ],
          ),
        );
        if (laid == null) {
          continue;
        }
        tally
          ..imported += 1
          ..done.add(key);
        if (laid.soundsLost.isNotEmpty) {
          tally.warnOf(
            held.name,
            AppText.strings.imSheetSoundsLost(
              held.name,
              laid.soundsLost.map(mediaFileName).join(', '),
            ),
          );
        }
      } on Object catch (error) {
        tally.warnOf(held.name, '$error');
      }
    }
  }

  /// [sheet] laid on the cut [onto], or on a new one where it is none — null
  /// where a new cut has no place.
  DigitalSheetLaid? _layOne(
    DigitalSheet sheet, {
    required Cut? onto,
    required RowsNotOnSheet others,
    required BroughtTogether together,
  }) {
    final door = session.digitalSheets;
    if (onto != null) {
      return door.lay(
        sheet,
        cutId: onto.id,
        others: others,
        together: together,
      );
    }
    final landing = session.importLanding.newCutLanding(spot);
    return landing == null ? null : door.layOnANewCut(sheet, landing: landing);
  }

  @override
  void landed(Iterable<String> done) {
    _rows.removeWhere((key, _) => done.contains(key));
    _into.removeWhere((key, _) => done.contains(key));
    _others.removeWhere((key, _) => done.contains(key));
  }
}
