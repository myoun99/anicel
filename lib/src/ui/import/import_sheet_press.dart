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

  /// The bundle it stands in, and whether it is of that one's own cut
  /// ([sheetsOfItsCut]).
  ImportBundle? bundle,
  bool its,
  RowsLeftOver others,
});

/// A bundle as a press brings it: what its cut is called — empty for the next
/// name — and the cut there is of it, or the word the one to be made is known
/// by ([_BundlesOwnCut]).
typedef _AskedBundle = ({
  ImportBundle bundle,
  String name,
  CutId? own,
  String place,
});

/// Whose cut the rows of a file go in.
sealed class _Home {
  const _Home();
}

/// The cut stood in as Import was pressed.
final class _StoodIn extends _Home {
  const _StoodIn();
}

/// A cut of the row's own.
final class _ItsOwn extends _Home {
  const _ItsOwn();
}

/// The cut of the sheet that came with it.
final class _WithItsSheet extends _Home {
  const _WithItsSheet(this.sheet);

  final _AskedSheet sheet;
}

/// Its bundle's: the cut, or the folder in the one stood in.
final class _InItsBundle extends _Home {
  const _InItsBundle(this.asked);

  final _AskedBundle asked;
}

/// ONE PRESS OF IMPORT AS THE CUTS OF A PROJECT SEE IT: the cuts the sheets
/// are laid on and the bundles are of — found, or made as the press reaches
/// them — and the pictures that come with a sheet put in its cut before it is
/// laid there.
///
/// A picture's door lands it in the cut that is open, so the one it goes in is
/// opened for it (판단 = 관제 2026-12-22: 「창이 그림을 안 열린 컷에 못
/// 놓으면 그 컷을 열고 놓는다」).
final class _Press {
  _Press(
    this._session, {
    required this.spot,
    required List<_AskedSheet> sheets,
    required List<_AskedBundle> bundles,
    required CanvasSize? Function(ImportBundle bundle) sizeOf,
    required String? Function(String path) sheetOf,
  }) : _sheets = sheets,
       _sizeOf = sizeOf,
       _bundles = {for (final asked in bundles) asked.bundle.id: asked},
       _sheetOf = sheetOf,
       _stoodIn = _session.activeCutOrNull?.id,
       _stoodInSize = _session.activeCutOrNull?.canvasSize {
    for (final cut in _cuts) {
      _there.add(cut.id);
      _hadLines.add(cut.id);
      _rowsBefore.addAll([for (final row in cut.layers) row.id]);
    }
  }

  final EditorSessionManager _session;

  /// The project it brings into.
  EditorSessionManager get session => _session;

  /// Where a drop put the files: a new cut lands there, and the next after it.
  ImportLayerSpot? spot;

  final List<_AskedSheet> _sheets;
  final Map<int, _AskedBundle> _bundles;

  /// The size of the cut a bundle makes ([sizeOfABundlesCut]) — asked as it is
  /// made, the pictures all measured by then.
  final CanvasSize? Function(ImportBundle bundle) _sizeOf;

  /// The sheet whose cut the pictures at a path, in no bundle, come into —
  /// null where that is the open one.
  final String? Function(String path) _sheetOf;

  /// The cut open as Import was pressed.
  ///
  /// 🗣️I-233 (유저 2026-12-21): 「새 레이어로 한 항목은 현재 임포트 하던
  /// 당시의 컷의 새 레이어로 들어가야함 … 컷2에 서있는상태에서 항목들 불러오고,
  /// 컷3의 BG를 새 컷으로 하고, 이후 항목을 새 레이어로 하면 이후 항목은 컷2에
  /// 들어가고 컷3엔 BG만 생기는게 동작의 일관성임」. ↩️They followed the last cut
  /// a row before them had made.
  final CutId? _stoodIn;

  /// Its size, which a cut made for a bundle with no picture in it has.
  final CanvasSize? _stoodInSize;

  /// The last cut a picture row in no bundle made for itself: the one the
  /// sheets beside it are laid on.
  CutId? _picturesMade;

  /// The last cut the press made: the next stands after it.
  CutId? _lastMade;

  /// Every cut there was as it was pressed, or that the press has made since.
  final Set<CutId> _there = {};

  /// Every row of the project as it was pressed.
  final Set<LayerId> _rowsBefore = {};

  /// Every cut of the project as it was pressed, and each a sheet was laid on
  /// since: the lines its track has under any other are other cuts'.
  final Set<CutId> _hadLines = {};

  /// The cuts made for the sheets of an answer ([_placeOf]) and the bundles
  /// ([_newOf]) — one for all of a number: a folder of it opened after another
  /// finds the cut the first made.
  final Map<String, CutId?> _made = {};

  /// The folder each bundle of that kind made.
  final Map<int, LayerId?> _folders = {};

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

  /// Opens [cut] now, for what goes in it next.
  ///
  /// 🚨Not a hand's way there (`EditorSessionManager.selectCut`), which
  /// waits for the cut's picture: the rows went in the cut still open. The
  /// random hand on the inner layers met it (2026-12-31).
  void _show(CutId? cut) {
    if (cut != null && _session.activeCutOrNull?.id != cut) {
      _session.standing.selectCut(cut);
    }
  }

  /// Whose cut the row of the file at [path] goes in, [settings] its answers —
  /// a sound's as well: it lies under the cut the rest of its bundle is in.
  _Home homeOf(
    String path,
    ImportFileSettings settings, {
    required ImportBundle? bundle,
    required bool followsItsSheet,
  }) {
    if (_bundles[bundle?.id] case final asked?) {
      return _InItsBundle(asked);
    }
    if (settings.into.makesItsCut) {
      return const _ItsOwn();
    }
    final its = followsItsSheet ? _sheetOf(path) : null;
    final sheet = _sheets.where((sheet) => sheet.key == its).firstOrNull;
    return sheet == null ? const _StoodIn() : _WithItsSheet(sheet);
  }

  /// Opens [home] for a row of it to come in — answering where in it, and
  /// whether the row is to make the cut: the first of a bundle whose cut is
  /// not there yet.
  ({ImportLayerSpot? spot, bool makesTheCut}) open(_Home home) {
    switch (home) {
      case _StoodIn():
        _show(_stoodIn);
        return (spot: spot, makesTheCut: false);
      case _ItsOwn():
        _showWhereACutGoes();
        return (spot: spot, makesTheCut: false);
      case _WithItsSheet(:final sheet):
        _show(_cutOf(sheet));
        return (spot: null, makesTheCut: false);
      case _InItsBundle(:final asked)
          when asked.bundle.kind == ImportBundleKind.folder:
        _show(_stoodIn);
        final folder = _folders[asked.bundle.id] ??= _session.importLanding
            .makeFolder(asked.bundle.name);
        return (
          spot: folder == null ? null : InFolderSpot(folder),
          makesTheCut: false,
        );
      case _InItsBundle(:final asked):
        if (_cutOfBundle(asked) case final cut?) {
          _show(cut);
          return (spot: null, makesTheCut: false);
        }
        _showWhereACutGoes();
        return (spot: spot, makesTheCut: true);
    }
  }

  /// Where the first row of [home] makes the cut of its bundle: at the size
  /// that is of, wherever a new one goes.
  ImportLayerSpot? spotOfTheCutOf(_Home home) => switch (home) {
    _InItsBundle(:final asked) => switch (_sizeOf(asked.bundle)) {
      final size? => NewCutOfASizeSpot(size, at: spot),
      null => spot,
    },
    _ => spot,
  };

  /// Opens the cut a new one is to stand after: the last the press made, or
  /// the one stood in — not one a row before it opened for itself.
  void _showWhereACutGoes() => _show(_lastMade ?? _stoodIn);

  /// A row of [home] is in, or did not come: the cut it made is known by it.
  void landed(_Home home) {
    final open = _session.activeCutOrNull?.id;
    if (open == null || _there.contains(open)) {
      return;
    }
    if (home case _InItsBundle(:final asked)) {
      // The door called it by its one file.
      final after = _lastMade ?? _stoodIn;
      _session.cutVerbs.renameCut(
        open,
        asked.name.isNotEmpty
            ? asked.name
            : CutCommandCoordinator.nextCutNameAfter(
                _session.repository.requireProject(),
                after == null ? null : _cutAt(after).name,
              ),
      );
    }
    _isOf(home, _madeNow(open));
  }

  /// [cut], just made, is [home]'s.
  void _isOf(_Home home, CutId cut) {
    switch (home) {
      case _InItsBundle(:final asked):
        _made[_newOf(asked.place)] = cut;
      case _ItsOwn():
        _picturesMade = cut;
      case _StoodIn() || _WithItsSheet():
        break;
    }
  }

  /// The rows of the cut that is open.
  Set<LayerId> get rowsNow => {
    for (final row in [...?_session.activeCutOrNull?.layers]) row.id,
  };

  /// The row of pictures that came into the open cut since it had [before] —
  /// null where none did.
  LayerId? rowOfPicturesSince(Set<LayerId> before) =>
      _session.activeCutOrNull?.layers
          .where(
            (row) => !before.contains(row.id) && layerTakesPlacedFrames(row),
          )
          .firstOrNull
          ?.id;

  /// A cut made for the first row of [home], a bundle's, to lie under where
  /// that makes none of its own — a sound's.
  void makeTheCutOf(_Home home) {
    final name = home is _InItsBundle ? home.asked.name : '';
    _session.cutVerbs.createCut(
      name: name.isEmpty ? null : name,
      canvasSize: _stoodInSize,
    );
    final open = _session.activeCutOrNull?.id;
    if (open != null && !_there.contains(open)) {
      _isOf(home, _madeNow(open));
    }
  }

  /// The cut [asked]'s rows go in — made for its first sheet, where it has
  /// one; null while it is a new one no row has made yet.
  CutId? _cutOfBundle(_AskedBundle asked) {
    final place = _newOf(asked.place);
    if (asked.own ?? _made[place] case final cut?) {
      return cut;
    }
    final sheet = _sheets
        .where((sheet) => sheet.its && sheet.bundle?.id == asked.bundle.id)
        .firstOrNull;
    final made = sheet == null
        ? null
        : _make(sheet.sheet, size: _sizeOf(asked.bundle) ?? _stoodInSize);
    if (made != null && asked.name.isNotEmpty) {
      _session.cutVerbs.renameCut(made, asked.name);
    }
    return _made[place] = made;
  }

  /// The new cut of [number] ([sheetNumberOf]).
  static String _newOf(String number) => 'new $number';

  /// The cut [asked]'s sheet is laid on, made where it is one to make — null
  /// where a new cut has no place.
  CutId? _cutOf(_AskedSheet asked) {
    if (_bundles[asked.bundle?.id] case final its?
        when asked.its && its.bundle.kind != ImportBundleKind.folder) {
      return _cutOfBundle(its);
    }
    return switch (asked.into) {
      SheetSeat.open when _openFor(asked) != null => _openFor(asked),
      SheetSeat.numbered => asked.own,
      SheetSeat.linked => _made[_placeOf(asked)] ??= _makeLinked(asked),
      _ => _made[_placeOf(asked)] ??= _make(asked.sheet),
    };
  }

  /// The cuts the sheets in [bundle] — null, in none — are laid on, made in its
  /// turn: after its pictures, and before the next one's. ⛔Not one to be 겸용:
  /// which of its rows came in is read off its first ([_brought]), known once
  /// every picture is in ([lay]) — and it stands beside that one whenever it
  /// is made.
  ///
  /// 🐛They were made as the sheets were laid, past every picture: the cut of
  /// a folder with a sheet alone in it stood after those of the folders below
  /// it (검증/서피스 2026-12-24 on I-233).
  void makeTheCutsIn(ImportBundle? bundle) => _sheets
      .where((asked) => asked.bundle?.id == bundle?.id)
      .where((asked) => asked.into != SheetSeat.linked)
      .forEach(_cutOf);

  /// The cut 「열린 컷」 is for [asked]: the one the pictures beside it made for
  /// themselves, or the one stood in.
  CutId? _openFor(_AskedSheet asked) =>
      asked.bundle == null ? _picturesMade ?? _stoodIn : _stoodIn;

  /// The cut made for [asked]'s sheet, as a word two of one share: the sheets
  /// of one number are laid on one cut.
  static String _placeOf(_AskedSheet asked) => asked.into == SheetSeat.linked
      ? 'linked ${asked.set} ${asked.number}'
      : _newOf(asked.number);

  /// A cut of [size] — null, of the one before it — made for [sheet], which is
  /// open then: the next one's place is right after it.
  CutId? _make(DigitalSheet sheet, {CanvasSize? size}) {
    _showWhereACutGoes();
    final landing = _session.importLanding.newCutLanding(spot);
    if (landing == null) {
      return null;
    }
    if (spot case final NewCutSpot at) {
      spot = at.following(sheet.duration);
    }
    return _madeNow(
      _session.digitalSheets.makeCutFor(
        sheet,
        landing: landing,
        canvasSize: size,
      ),
    );
  }

  CutId _madeNow(CutId cut) {
    _there.add(cut);
    return _lastMade = cut;
  }

  /// The cut the 겸용 ones of [asked]'s set are of, where it is not one of
  /// them: its bundle's, or the first's of its set that is laid on its own.
  CutId? _firstOfItsSet(_AskedSheet asked) {
    if (_bundles[asked.bundle?.id] case final its?) {
      return its.bundle.kind == ImportBundleKind.folder
          ? _stoodIn
          : _cutOfBundle(its);
    }
    final first = _sheets
        .where((sheet) => sheet.set == asked.set)
        .where((sheet) => sheet.into != SheetSeat.linked)
        .firstOrNull;
    return first == null ? null : _cutOf(first);
  }

  CutId? _makeLinked(_AskedSheet asked) {
    final of = _lastLinked[asked.set] ?? _firstOfItsSet(asked);
    if (of == null) {
      return null;
    }
    final made = _madeNow(_session.digitalSheets.makeLinkedCut(of: of));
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
    final came = <({_AskedSheet sheet, DigitalSheetLaid laid})>[];
    for (final asked in _sheets) {
      try {
        if (_layOne(asked) case final laid?) {
          tally
            ..imported += 1
            ..done.add(asked.key);
          came.add((sheet: asked, laid: laid));
        }
      } on Object catch (error) {
        tally.warnAll([ImportWarning.fileUnreadable(asked.name, '$error')]);
      }
    }
    for (final (:sheet, :laid) in came) {
      _sayWhatCameOff(laid, sheet, tally);
    }
  }

  /// What [asked] could not keep, [laid] with every other of its press.
  void _sayWhatCameOff(
    DigitalSheetLaid laid,
    _AskedSheet asked,
    _ImportTally tally,
  ) {
    final name = asked.name;
    if (laid.soundsLost.isNotEmpty) {
      tally.warnOf(
        name,
        AppText.strings.imSheetSoundsLost(
          name,
          laid.soundsLost.map(mediaFileName).join(', '),
        ),
      );
    }
    final off = _session.digitalSheets.picturesOnNoFrame(
      _cutOf(asked)!,
      laid.picturesOff,
    );
    if (off.isNotEmpty) {
      tally.warnOf(
        name,
        AppText.strings.imSheetPicturesOff(name, [
          for (final (:row, :count) in off)
            '$row ${AppText.strings.exCelCount(count)}',
        ].join(', ')),
      );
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
            if (_cutOf(each) == cut) each.sheet,
        ],
        cutIsNew: _hadLines.add(cut),
      ),
    );
  }
}
