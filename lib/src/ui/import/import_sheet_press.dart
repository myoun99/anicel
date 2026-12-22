part of 'import_dialog.dart';

/// A sheet a press lays: what its row answered as it was pressed.
typedef _AskedSheet = ({
  String key,
  String name,
  DigitalSheet sheet,
  Object into,

  /// The cut of its number, where there is one.
  CutId? own,

  /// The set it is of, and its number in it ([SheetComingIn]).
  int set,
  String number,
  RowsLeftOver others,
});

/// ONE PRESS OF IMPORT AS ITS SHEETS SEE IT: the cuts they are laid on —
/// found, or made as the press reaches them — and the pictures that come with
/// a sheet put in its cut before it is laid there.
///
/// A picture's door lands it in the cut that is open, so its sheet's is
/// opened for it (판단 = 관제 2026-12-22: 「창이 그림을 안 열린 컷에 못
/// 놓으면 그 컷을 열고 놓는다」).
final class _SheetsPress {
  _SheetsPress(
    this._session, {
    required this.spot,
    required List<_AskedSheet> sheets,
    required String? Function(String path) homeOf,
  }) : _sheets = sheets,
       _homeOf = homeOf,
       _open = _session.activeCutOrNull?.id {
    for (final cut in _cuts) {
      _hadLines.add(cut.id);
      _rowsBefore.addAll([for (final row in cut.layers) row.id]);
    }
  }

  final EditorSessionManager _session;

  /// Where a drop put the files: a new cut lands there, and the next after it.
  ImportLayerSpot? spot;

  final List<_AskedSheet> _sheets;

  /// The sheet whose cut the pictures at a path come into — null where that
  /// is the open one.
  final String? Function(String path) _homeOf;

  /// The cut the sheets of the open cut are laid on: the one open as Import
  /// was pressed, or the one the pictures beside them made.
  CutId? _open;

  /// Every row of the project as it was pressed.
  final Set<LayerId> _rowsBefore = {};

  /// Every cut of the project as it was pressed, and each a sheet was laid on
  /// since: the lines its track has under any other are other cuts'.
  final Set<CutId> _hadLines = {};

  /// The cuts made for the sheets of an answer ([_placeOf]).
  final Map<String, CutId?> _made = {};

  /// The last cut made 겸용 of each set's first.
  final Map<int, CutId> _lastLinked = {};

  /// The rows that came into each cut before any sheet was laid — and in one
  /// made 겸용, the copies of those.
  final Map<CutId, Set<LayerId>> _brought = {};

  Iterable<Cut> get _cuts => _session.repository
      .requireProject()
      .tracks
      .expand((track) => track.cuts);

  Cut _cutAt(CutId id) => _cuts.firstWhere((cut) => cut.id == id);

  void _show(CutId? cut) {
    if (cut != null && _session.activeCutOrNull?.id != cut) {
      _session.selectCut(cut);
    }
  }

  /// Opens the cut the pictures at [path] come into — answering whether it is
  /// their sheet's, rather than the one the press found open.
  bool openCutOf(String path) {
    final home = _homeOf(path);
    final sheet = _sheets.where((sheet) => sheet.key == home).firstOrNull;
    _show(sheet == null ? _open : _cutOf(sheet));
    return sheet != null;
  }

  /// The pictures of a row are in — [onTheirSheets] cut, or the open one, or
  /// one of their own.
  void landed({required bool onTheirSheets}) {
    if (!onTheirSheets) {
      _open = _session.activeCutOrNull?.id;
    }
  }

  /// The cut [asked]'s sheet is laid on, made where it is one to make — null
  /// where a new cut has no place.
  CutId? _cutOf(_AskedSheet asked) => switch (asked.into) {
    SheetSeat.open when _open != null => _open,
    SheetSeat.numbered => asked.own,
    SheetSeat.linked => _made[_placeOf(asked)] ??= _makeLinked(asked),
    _ => _made[_placeOf(asked)] ??= _make(asked.sheet),
  };

  /// Where [asked]'s sheet is laid, as a word two of one cut share: the
  /// sheets of one number are laid on one cut, made for them or there.
  static String _placeOf(_AskedSheet asked) => switch (asked.into) {
    SheetSeat.open => 'open',
    SheetSeat.numbered => 'cut ${asked.own!.value}',
    SheetSeat.linked => 'linked ${asked.set} ${asked.number}',
    _ => 'new ${asked.number}',
  };

  /// A cut made for [sheet], which is open then: the next one's place is
  /// right after it.
  CutId? _make(DigitalSheet sheet) {
    final landing = _session.importLanding.newCutLanding(spot);
    if (landing == null) {
      return null;
    }
    if (spot case final NewCutSpot at) {
      spot = at.following(sheet.duration);
    }
    return _session.digitalSheets.makeCutFor(sheet, landing: landing);
  }

  CutId? _makeLinked(_AskedSheet asked) {
    final first = _sheets
        .where((sheet) => sheet.set == asked.set)
        .where((sheet) => sheet.into != SheetSeat.linked)
        .firstOrNull;
    final of =
        _lastLinked[asked.set] ?? (first == null ? null : _cutOf(first));
    if (of == null) {
      return null;
    }
    final made = _session.digitalSheets.makeLinkedCut(of: of);
    final links = _session.repository.requireProject().linkRegistry;
    final brought = _brought[of] ?? const {};
    _brought[made] = {
      for (final row in _cutAt(made).layers)
        if (links.groupOf(cutId: made, layerId: row.id) case final its?
            when its.members.any((row) => brought.contains(row.layerId)))
          row.id,
    };
    return _lastLinked[asked.set] = made;
  }

  /// Lays the sheets, into [tally] — after the pictures, whose rows are the
  /// ones that were not there: a column goes to one of those first.
  void lay(_ImportTally tally) {
    // Each cut as the pictures left it, before a sheet makes a row in it, or
    // in one it is 겸용 of.
    for (final asked in _sheets) {
      _takeStock(_cutOf(asked));
    }
    for (final asked in _sheets) {
      try {
        if (_layOne(asked) case final laid?) {
          tally
            ..imported += 1
            ..done.add(asked.key);
          if (laid.soundsLost.isNotEmpty) {
            tally.warnOf(
              asked.name,
              AppText.strings.imSheetSoundsLost(
                asked.name,
                laid.soundsLost.map(mediaFileName).join(', '),
              ),
            );
          }
        }
      } on Object catch (error) {
        tally.warnAll([ImportWarning.fileUnreadable(asked.name, '$error')]);
      }
    }
  }

  void _takeStock(CutId? cut) {
    if (cut != null) {
      _brought[cut] ??= {
        for (final row in _cutAt(cut).layers)
          if (!_rowsBefore.contains(row.id)) row.id,
      };
    }
  }

  DigitalSheetLaid? _layOne(_AskedSheet asked) {
    final cut = _cutOf(asked);
    if (cut == null) {
      return null;
    }
    return _session.digitalSheets.lay(
      asked.sheet,
      cutId: cut,
      others: asked.others,
      together: (
        rows: _brought[cut]!,
        sheets: [
          for (final each in _sheets)
            if (_placeOf(each) == _placeOf(asked)) each.sheet,
        ],
        cutIsNew: _hadLines.add(cut),
      ),
    );
  }
}
