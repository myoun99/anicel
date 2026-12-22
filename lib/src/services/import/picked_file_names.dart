import '../../models/import/cut_folder_parse.dart';
import '../../models/import/picture_run.dart';
import '../../models/layer_mark.dart';
import '../../models/media_asset.dart';
import '../../models/revise_letters.dart';
import '../persistence/session_scratch.dart';

/// What the NAMES of a file handed in say — its own, its folders' and those
/// of the pictures [beside] it — before anything in it is read.
///
/// ⚠️EACH IS WORKED OUT ONCE. A window of rows asks all of it of every row
/// for every cell it shows, and a name takes a cut folder's whole grammar to
/// read: 🐛55 pictures of mixed sizes, 37 rows, came in in 104 s where the
/// same 55 of one size took 2.7 (검증/서피스 2026-12-22 — card
/// the-import-window-reads-every-name-again-for-every-row).
final class PickedFileNames {
  PickedFileNames(this.path, {required this.beside, required this.work});

  final String path;

  /// The pictures it can run with, each at its path by its name — none for a
  /// file that is no picture.
  final Map<String, String> beside;

  /// The letters the work it comes into reads a correction by.
  final ReviseLetters work;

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
  ReviseLetters lettersOf(ReviseLetters table) =>
      lettersAmong(_file, beside.keys, table);

  /// The run the pictures beside it name it one of ([pictureRunOf]) — null
  /// for a file that is no picture, or runs with none.
  late final PictureRun? run = _isAPicture
      ? pictureRunOf(_file, beside.keys, letters: work)
      : null;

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
