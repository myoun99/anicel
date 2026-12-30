import 'dart:io';

import '../../models/import/cut_folder_parse.dart';
import '../../models/import/picture_run.dart';
import '../../models/layer_mark.dart';
import '../../models/media_asset.dart';
import '../../models/revise_letters.dart';
import '../persistence/session_scratch.dart';

/// THE FILES HANDED IN, BY WHAT THEIR NAMES SAY: each one's own
/// ([PickedFileNames]), a picture's among the ones it can run with.
///
/// ⚠️ONE OBJECT FOR ALL OF THEM, made anew when a file is handed in: which
/// stand beside which is worked out once a folder. 🐛Each picture was held
/// against every other handed in, and 1300 took the window 16 s to stand
/// (2026-12-23, before it was in any build).
final class NamesHandedIn {
  /// Of the files at [paths], in a work that reads a correction by [work]'s
  /// letters — [listedIn] the names of the files in a folder, null where they
  /// are not to come along.
  NamesHandedIn(
    Iterable<String> paths, {
    required this.work,
    required List<String>? Function(String folder) listedIn,
  }) : _listedIn = listedIn {
    for (final path in paths) {
      final name = mediaFileName(path);
      final its = SessionScratch.isOpenedCopy(path)
          ? _copies
          : _inFolders[_folderOf(path)] ??= {};
      its.putIfAbsent(name, () => path);
      _all.putIfAbsent(name, () => path);
    }
  }

  final ReviseLetters work;
  final List<String>? Function(String folder) _listedIn;

  /// The files handed in at their paths by their names: every one, the app's
  /// own copies ([SessionScratch.isOpenedCopy]), and the rest by their folder.
  final Map<String, String> _all = {};
  final Map<String, String> _copies = {};
  final Map<String, Map<String, String>> _inFolders = {};

  final Map<String, PickedFileNames> _names = {};
  final Map<String, PicturesTogether> _together = {};

  late final PicturesTogether _none = PicturesTogether(const {}, work: work);

  static String _folderOf(String path) =>
      normalizedMediaPath(File(path).parent.path);

  /// What [path]'s names say.
  PickedFileNames of(String path) =>
      _names[normalizedMediaPath(path)] ??= PickedFileNames(
        path,
        among: mediaAssetKindForPath(path) == MediaAssetKind.image
            ? _amongWhich(path)
            : _none,
      );

  /// The pictures [path] can run with: the files of its folder, and the files
  /// handed in that can be of one folder with it whose name its folder has
  /// none of — those of the same, and the app's own copies, whose folder says
  /// nothing of where they are from: to one of those, every file.
  ///
  /// 🗣️H71 (유저 2026-11-24): 「안드 파일임포트시 a1만열리고 그 뒤
  /// a2부터 a18까지 연결임포트가 안됨 … 이는 전플랫폼 통일」 — a document
  /// a provider hands over (Drive on Android) is read through a copy of
  /// its own, each in a folder of its own ([ProviderDocuments.copyIn]), so
  /// its folder lists it alone: the pictures picked with it are its run's
  /// as a folder's are.
  ///
  /// 🐛F-741 (2026-12-22, Clip Studio's own files): it writes a layer a
  /// folder, `A/1.png` · `A/2.png` and `B/1.png`, and B's row took A's 2 —
  /// every file handed in stood beside every other, by its name alone.
  PicturesTogether _amongWhich(String path) {
    if (!SessionScratch.isOpenedCopy(path)) {
      final folder = _folderOf(path);
      return _together[folder] ??= _amongIn(path, [
        ...?_inFolders[folder]?.entries,
        ..._copies.entries,
      ]);
    }
    // Every copy among the same, but one another of its name stands for.
    return _all[mediaFileName(path)] == path
        ? _together[''] ??= PicturesTogether(_all, work: work)
        : _together[path] ??= _amongIn(path, _all.entries);
  }

  /// The files of [path]'s folder, and [handed] in with them.
  PicturesTogether _amongIn(
    String path,
    Iterable<MapEntry<String, String>> handed,
  ) {
    final folder = File(path).parent.path;
    final at = {
      for (final name in _listedIn(folder) ?? const <String>[])
        name: '$folder/$name',
    };
    for (final MapEntry(key: name, value: path) in handed) {
      at.putIfAbsent(name, () => path);
    }
    return PicturesTogether(at, work: work);
  }
}

/// What the names of the files handed in say, each read among those of the
/// bundle it stands in — or of the ones in none ([NamesHandedIn]). A picture
/// handed in that stands in another is not come along with, whatever its
/// folder lists: only what is in a bundle goes together (I-233).
///
/// 🐛A1 taken out of a media bundle brought the A2 and A3 left in it: they
/// were on the cut and in the bundle's folder both (검증/서피스 2026-12-24).
final class NamesByBundle {
  NamesByBundle(
    Iterable<String> paths, {
    required int? Function(String path) bundleOf,
    required this.work,
    required List<String>? Function(String folder) listedIn,
  }) : _listedIn = listedIn {
    for (final path in paths) {
      final bundle = bundleOf(path);
      (_handedIn[bundle] ??= []).add(path);
      _standsIn[normalizedMediaPath(path)] = bundle;
    }
  }

  final ReviseLetters work;
  final List<String>? Function(String folder) _listedIn;

  final Map<int?, List<String>> _handedIn = {};
  final Map<String, int?> _standsIn = {};
  final Map<int?, NamesHandedIn> _names = {};

  /// What the names of the file handed in at [path] say.
  PickedFileNames of(String path) {
    final bundle = _standsIn[normalizedMediaPath(path)];
    return (_names[bundle] ??= NamesHandedIn(
      _handedIn[bundle] ?? const [],
      work: work,
      listedIn: (folder) => _listedBeside(folder, bundle),
    )).of(path);
  }

  List<String>? _listedBeside(String folder, int? bundle) {
    final listed = _listedIn(folder);
    return listed == null || _handedIn.length < 2
        ? listed
        : [
            for (final name in listed)
              if (!_standsInAnother('$folder/$name', than: bundle)) name,
          ];
  }

  bool _standsInAnother(String path, {required int? than}) {
    final key = normalizedMediaPath(path);
    return _standsIn.containsKey(key) && _standsIn[key] != than;
  }
}

/// The pictures that can run together, each [at] its path by its name, and
/// what their names say of one another — in a work that reads a correction by
/// [work]'s letters.
final class PicturesTogether {
  PicturesTogether(this.at, {required this.work});

  final Map<String, String> at;
  final ReviseLetters work;

  late final PictureRunsAmong _runs = PictureRunsAmong(
    at.keys,
    letters: work,
  );

  /// The run the picture called [file] is part of ([PictureRunsAmong.of]).
  PictureRun? runOf(String file) => _runs.of(file);

  /// The pool keys of [run]'s pictures, in its order — spelled once a run:
  /// how far it is measured is asked for every picture read and by every cell
  /// of its row.
  List<String> keysOf(PictureRun run) => _keys[run] ??= [
    for (final picture in run.pictures) normalizedMediaPath(at[picture.file]!),
  ];

  final Expando<List<String>> _keys = Expando();

  final Map<ReviseLetters, ReviseLetters Function(String name)> _letters = {};

  /// The letters of [table] the picture called [file] is read by
  /// ([lettersAmong]).
  ReviseLetters lettersOf(String file, ReviseLetters table) =>
      (_letters[table] ??= lettersAmong(at.keys, table))(file);
}

/// What the NAMES of a file handed in say — its own, its folders' and those
/// of the pictures it stands [among] — before anything in it is read.
///
/// ⚠️EACH IS WORKED OUT ONCE. A window of rows asks all of it of every row
/// for every cell it shows, and a name takes a cut folder's whole grammar to
/// read: 🐛55 pictures of mixed sizes, 37 rows, came in in 104 s where the
/// same 55 of one size took 2.7 (검증/서피스 2026-12-22 — card
/// the-import-window-reads-every-name-again-for-every-row).
final class PickedFileNames {
  PickedFileNames(this.path, {required this.among});

  final String path;

  /// The pictures it can run with — none for a file that is no picture.
  final PicturesTogether among;

  /// The letters the work it comes into reads a correction by.
  ReviseLetters get work => among.work;

  late final String _file = mediaFileName(path);

  late final bool _isAPicture =
      mediaAssetKindForPath(path) == MediaAssetKind.image;

  late final PictureNamed _named = (
    name: mediaFileNameParts(path).name,
    folder: SessionScratch.personsFolderOf(path),
  );

  /// The letters its name is read by, among the pictures beside it
  /// ([lettersAmong]).
  late final ReviseLetters letters = lettersOf(work);

  /// Those of [table], where it comes into a work of another.
  ReviseLetters lettersOf(ReviseLetters table) => among.lettersOf(_file, table);

  /// The run the pictures beside it name it one of — null for a file that is
  /// no picture, or runs with none.
  late final PictureRun? run = _isAPicture ? among.runOf(_file) : null;

  /// It as the one picture of a run of its own ([pictureRunAlone]).
  late final PictureRun? alone = _isAPicture
      ? pictureRunAlone(_file, letters: letters)
      : null;

  /// The colour label its names say ([labelOfPickedPicture]), none where they
  /// say none.
  late final LayerMark label = _labelled(inARun: false);

  /// That, or the one a run is born with where they say none.
  late final LayerMark labelInARun = _labelled(inARun: true);

  LayerMark _labelled({required bool inARun}) => labelOfPickedPicture(
    _file,
    folders: SessionScratch.personsFoldersOf(path),
    letters: letters,
    inARun: inARun,
  );

  final Map<String, String> _rows = {};

  /// What the row of [run] — it, or one it is part of — is called by the
  /// names of the FILES, the letters of a correction in it.
  String rowOf(PictureRun run) => _rows.putIfAbsent(
    run.letters,
    () => inWork(work, mark: LayerMark.none, run: run).row,
  );

  /// The row it makes and the frame it is there ([pictureNamesOf]), wearing
  /// [mark], in a work that reads a correction by [table] — as one of [run],
  /// where it is.
  PictureNames inWork(
    ReviseLetters table, {
    required LayerMark mark,
    PictureRun? run,
  }) => pictureNamesOf(
    _named,
    mark: mark,
    letters: table == work ? letters : lettersOf(table),
    runLetters: run?.letters ?? '',
  );
}
