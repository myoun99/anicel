import '../../core/collection_equality.dart';
import '../../core/names_alike.dart' show halfWidthOf, sameRowName;
import '../../core/names_by_value.dart' show compareDigitsByValue;
import '../canvas_size.dart';
import '../layer_mark.dart';
import '../leading_zeros.dart';
import '../media_asset.dart';
import '../revise_letters.dart';
import 'cut_folder_parse.dart' show lettersAmong, pictureSuffixOf;

/// THE PICTURES A PICKED ONE COMES IN WITH — its NUMBERED RUN, one layer's
/// frames (I-76 → F-392).
///
/// 🗣️F-392 (유저 2026-10-17): 「1.jpg 2.jpg는 연속으로 안불러와지고 A1.jpg
/// A2.jpg여야 연속되는데, 그냥 A면 이라는거 없이 숫자면 연속되도록.
/// A1s.jpg일때 이런건 기존처럼 다르게 두되 … 숫자뒤 s가 붙은거끼리
/// 이어져야함. 그런식으로 규칙단순화하고 통일」 · 「숫자 연속된거라도 중간에
/// 해상도 다른거만나면 항목으로서 독립시키도록」.
///
/// ONE RULE: pictures whose names are the same but for the LAST number in
/// them run together, in that number's order — `1` · `2` · `3`, `A1` · `A2`,
/// and `A1s` · `A2s`, which is not `A1`'s run: what follows the number is
/// part of the name, and so is the extension. A run holds ONE size: where a
/// picture of another size stands in it, the run stops there
/// ([sameSizeRunOf]).
///
/// 🗣️유저 2026-12-22 (-Q3): 「A 레이어의 셀 3a 로」 — a cel slipped in between
/// two is one of theirs: `A3` · `A3a` · `A3b` · `A4` run together, its
/// letters read as the cut folder reads them ([pictureSuffixOf]), a
/// correction's never among them. But letters that EVERY number has say
/// another set of drawings, not one slipped in: `A1a` · `A2a` · `A3a` run
/// apart from `A1` · `A2` · `A3` ([letters]). And so do two letters or
/// more, on however many numbers ([_nameASet]). ↩️Whatever followed the
/// number was the run's, and `A3a` came in as a row called 「Aa」.
///
/// ↩️It was read with the cut folder's grammar (I-76): a layer symbol and a
/// cel number, so `1.jpg` was no cel, `A1s` was an insertion in `A1`'s run
/// and `A2_` folded into `A2` as its revision. The FOLDER import still reads
/// a cut folder that way (rule B · C · F) — a folder of cels is layers ×
/// cels, where a picked picture's run is one layer's frames.
///
/// ⛔A `_` name runs with nothing (rule E, the folders the user measured):
/// `_BOOK2` and `_BOOK3` are two books, and a timesheet's pages are no
/// frames.
class PictureRun {
  const PictureRun({required this.pictures, this.letters = ''});

  /// In the order of their numbers.
  final List<RunPicture> pictures;

  /// The letters every one of them has after its number, which are the
  /// row's and not a cel's ([pictureNamesOf]) — none for the run that holds
  /// the cels slipped in.
  final String letters;

  @override
  bool operator ==(Object other) =>
      other is PictureRun &&
      other.letters == letters &&
      listEquals(other.pictures, pictures);

  @override
  int get hashCode => Object.hash(letters, Object.hashAll(pictures));
}

/// What a placed picture's name says: the [row] it makes, and the [frame]
/// it is there — null for a name that says none, its frame as unnamed as a
/// drawn one's.
typedef PictureNames = ({String row, String? frame});

/// A picture as its name is read: its file's, without the extension, or the
/// pool's for it — and the folder it is in, null where that is none of the
/// person's.
typedef PictureNamed = ({String name, String? folder});

/// What [picture] names: its frame by the LAST number in its name, and its
/// row by what stands around that — `A` and `1` of `A1`, `shot` and `1` of
/// `shot_0001` — or, where nothing does (`1`), by its folder. A name with no
/// number, or a `_` name (rule E), is its row's whole.
///
/// The letters of a cel slipped in between two are the frame's: `3a` of
/// `A3a` (🗣️유저 2026-12-22: 「A 레이어의 셀 3a 로」) — but where they are
/// [runLetters], which every picture it runs with has too
/// ([PictureRun.letters]), or no cel's at all ([_nameASet]), they are the
/// row's.
///
/// The frame is the number without the zeros a file name pads it with
/// ([withoutLeadingZeros], I-206's law): 🗣️F-741 (유저 2026-12-21): 「셀
/// 이름이 A0001 일 경우도 프레임이름 1로서 인식하고 그거대로 배치되는지」 —
/// a sheet writes the cel `1`. ↩️It was the number as spelled, `0001`.
///
/// ONE rule for a picture alone and for the pictures of a run, whose row
/// the picked one names: 🗣️유저 2026-12-20 「B1.png라는 이름이면 B1이라는
/// 레이어가 되는거같은데, 숫자면 우리 규칙대로 프레임이름을 변경해야지.
/// 레이어이름 B 프레임이름 1 이런식으로 … 다른 연번소재 들어올때 프레임이름
/// 지정하는것이랑 같이 법 통일」. ↩️The name was read with the run
/// ([PictureRunsAmong]), which is null under two pictures, so one picture's row
/// took its file's whole name.
///
/// Letters that say whose correction it is (`s` of `A1s`) are no part of
/// the row's name where the row wears a correction's label — [mark]'s:
/// 🗣️유저 2026-12-20 「우리 앱은 수정할때 Ae라는 이름을 붙이는게 아니야 …
/// 그런건 라벨로 표시하는게 우리 컨셉이니 심플하게 A만 두는거야」. A row
/// that wears none keeps them: they are all that tells it from `A`.
/// ↩️`A1s` · `A2s` came in as 「As」 wearing 작감 (F-392). The two still run
/// apart from `A1` · `A2`.
PictureNames pictureNamesOf(
  PictureNamed picture, {
  required LayerMark mark,
  required ReviseLetters letters,
  String runLetters = '',
}) {
  final (:name, :folder) = picture;
  final read = _readName(name);
  if (read == null) {
    return (row: name, frame: null);
  }
  final (:before, :digits, :after) = read;
  final (:insertion, :correction, :rest) = pictureSuffixOf(after, letters);
  final ofTheRow = insertion == runLetters || _nameASet(insertion);
  final around = _trimmed(
    '$before'
    '${ofTheRow ? insertion : ''}'
    '${mark.revise == null ? correction : ''}'
    '$rest',
  );
  return (
    row: around.isNotEmpty ? around : (folder ?? name),
    frame: withoutLeadingZeros('$digits${ofTheRow ? '' : insertion}'),
  );
}

/// What a cel a timesheet calls [cel] on its column [column] is called as a
/// frame: the name without the column's own before its number
/// ([sameRowName]) — A's `A0001`, `0001` and `1` are each `1`, and its
/// `A0006a` is `6a`, as the picture of each name in the column's folder is
/// ([pictureNamesOf]). Any other name stays its own, short of its zeros:
/// A's `B1` is `B1`.
///
/// ⚠️A letter AFTER the number tells the cel from the one of the number
/// alone — `6a` stands between 6 and 7 — whatever the column is called: on a
/// column a it is still no 6. 🐛Read as the picture's row is, by what stands
/// on either side, a's `6a` was laid as a second 6 (검증 2026-12-22, before it
/// was in any build).
///
/// The Toei's program writes the column's name whole and the number in four
/// digits, in an XDTS of its CELL block (its own files, 검증/메인PC
/// 2026-12-22): `A_10001` is A_1's 1, its name ending in a number or not. Only
/// in four: column 1's `12` is 12.
///
/// 🗣️F-741 (유저 2026-12-21): 「셀 이름이 A0001 일 경우도 프레임이름 1로서
/// 인식하고 그거대로 배치되는지」 — a cel called A0001 in Clip Studio is
/// `A0001` in the XDTS it writes (its own file, read 2026-12-22). ↩️Only the
/// zeros were taken off, and `A1` met no frame `1`.
String frameNameOnColumn(String cel, {required String column}) {
  final name = cel.trim();
  final row = column.trim();
  final ofTheToeis = name.length - _toeiDigits;
  if (ofTheToeis >= 0 &&
      _digitsAlone.hasMatch(name.substring(ofTheToeis)) &&
      sameRowName(name.substring(0, ofTheToeis), row)) {
    return withoutLeadingZeros(name.substring(ofTheToeis));
  }
  final before = _readName(name)?.before ?? '';
  return withoutLeadingZeros(
    sameRowName(_trimmed(before), row) ? name.substring(before.length) : name,
  );
}

/// How many digits the Toei's program writes a cel's number in.
const int _toeiDigits = 4;

final RegExp _digitsAlone = RegExp(r'^\d+$');

/// One picture of a [PictureRun].
class RunPicture {
  const RunPicture({required this.file, required this.number});

  /// The file's name in its folder.
  final String file;

  /// The number as the name spells it — the file's, `0001` of `A0001` — and
  /// the letters of a cel slipped in after it, `0003a` of `A0003a`.
  final String number;

  /// What the picture's frame is called: its number without the zeros
  /// before it, as one picked alone names its own ([pictureNamesOf]).
  String get frame => withoutLeadingZeros(number);

  /// The name it is shown by: the file's, without its extension.
  String get shown => mediaFileNameParts(file).name;

  @override
  bool operator ==(Object other) =>
      other is RunPicture && other.file == file && other.number == number;

  @override
  int get hashCode => Object.hash(file, number);
}

/// The runs the pictures of a folder make, by the file names in it.
///
/// ⚠️WORKED OUT ONCE for them all: each asked of answers with the one run it
/// shares with the rest. 🐛Every picture read all the names for itself, and a
/// folder of 800 took 8 GB to open (2026-12-23).
final class PictureRunsAmong {
  PictureRunsAmong(Iterable<String> names, {required ReviseLetters letters})
    : _lettersOf = lettersAmong(names, letters) {
    for (final name in names) {
      if (_keyOf(name) case final key?) {
        (_named[key.around] ??= []).add((file: name, key: key));
      }
    }
  }

  final ReviseLetters Function(String name) _lettersOf;

  /// The pictures named the same but for their numbers, by what they share.
  final Map<_Around, List<_Numbered>> _named = {};

  /// The runs those make, by the letters each is of ([PictureRun.letters]).
  final Map<_Around, Map<String, PictureRun?>> _runs = {};

  _RunKey? _keyOf(String file) => _runKeyOf(file, _lettersOf(file));

  /// The run [picked] is part of — null when no other picture runs with it.
  PictureRun? of(String picked) {
    final key = _keyOf(picked);
    if (key == null) {
      return null;
    }
    final runs = _runs[key.around] ??= _runsOf(_named[key.around] ?? const []);
    return runs[runs.containsKey(key.insertion) ? key.insertion : ''];
  }

  static Map<String, PictureRun?> _runsOf(List<_Numbered> around) {
    final sets = _lettersOfSets([
      for (final (file: _, :key) in around) key,
    ]);
    return {
      for (final letters in {'', ...sets})
        letters: _runOf([
          for (final each in around)
            if (letters.isEmpty
                ? !sets.contains(each.key.insertion)
                : each.key.insertion == letters)
              each,
        ], letters: letters),
    };
  }

  static PictureRun? _runOf(List<_Numbered> run, {required String letters}) {
    run.sort((a, b) => a.key.compareTo(b.key, a.file, b.file));
    return run.length < 2
        ? null
        : PictureRun(
            letters: letters,
            pictures: [
              for (final (:file, :key) in run) key.pictureOf(file, letters),
            ],
          );
  }
}

/// A picture of a folder, by its name.
typedef _Numbered = ({String file, _RunKey key});

/// Whether [letters] after a number, a correction's to nobody, name a set of
/// pictures whatever their numbers, and no cel slipped in: two or more.
///
/// 🗣️(판단 = 관제 2026-12-22) 「모르는 글자가 두 자 이상이면 낀 셀이 아니라 제
/// 줄로 선다」 — a suffix some studio writes a correction by (`en`, `dir`),
/// on the few numbers it corrects: read as A's 1en it left no row to say in
/// whose it is (a-correction-is-known-by-more-than-one-suffix). Of the 191
/// cels with letters after their number on 113 digital sheets, every one has
/// a single letter.
bool _nameASet(String letters) => letters.length > 1;

/// The letters after a number that say another set of [pictures], not cels
/// slipped in ([PictureRun]): the ones every number has a picture with — one
/// number says nothing of that: `A1` and `A1a` are A's 1 and its 1a — and
/// the ones that do of themselves ([_nameASet]).
Set<String> _lettersOfSets(List<_RunKey> pictures) {
  final numbersOf = <String, Set<String>>{};
  for (final picture in pictures) {
    (numbersOf[picture.insertion] ??= {}).add(
      withoutLeadingZeros(picture.digits),
    );
  }
  final numbers = numbersOf.values.expand((each) => each).toSet();
  final everyNumber = numbers.length > 1 ? numbers.length : null;
  return {
    for (final MapEntry(key: letters, value: theirs) in numbersOf.entries)
      if (letters.isNotEmpty &&
          (theirs.length == everyNumber || _nameASet(letters)))
        letters,
  };
}

/// [picked] as the one picture of a run of its own, numbered as a run's are
/// — null for a name with no number, or a `_` name. A digital timesheet that
/// comes in with it says whether it is one: a column of one drawing is drawn
/// on one file.
PictureRun? pictureRunAlone(String picked, {required ReviseLetters letters}) {
  final key = _runKeyOf(picked, letters);
  if (key == null) {
    return null;
  }
  final runs = _nameASet(key.insertion) ? key.insertion : '';
  return PictureRun(letters: runs, pictures: [key.pictureOf(picked, runs)]);
}

/// [run] as far as [picked]'s size holds on either side of it — [sizeOf]
/// each picture's size, null for one that cannot be read, which holds no
/// size — or null when that leaves [picked] alone.
PictureRun? sameSizeRunOf(
  PictureRun run,
  String picked,
  CanvasSize? Function(String file) sizeOf,
) {
  final at = run.pictures.indexWhere((picture) => picture.file == picked);
  final size = at < 0 ? null : sizeOf(picked);
  if (size == null) {
    return null;
  }
  bool holds(int index) => sizeOf(run.pictures[index].file) == size;
  var first = at;
  while (first > 0 && holds(first - 1)) {
    first -= 1;
  }
  var last = at;
  while (last < run.pictures.length - 1 && holds(last + 1)) {
    last += 1;
  }
  return last == first
      ? null
      : PictureRun(
          letters: run.letters,
          pictures: run.pictures.sublist(first, last + 1),
        );
}

/// [name], a picture's without its extension, read in either width: what
/// stands before its last number, the number — in digits a frame is called
/// by — and what stands after, or null for a name with no number, or a `_`
/// name.
({String before, String digits, String after})? _readName(String name) {
  final read = halfWidthOf(name);
  final match = read.startsWith('_') ? null : _lastNumber.firstMatch(read);
  if (match == null) {
    return null;
  }
  final digits = match.group(2)!;
  final at = match.group(1)!.length;
  return (
    before: name.substring(0, at),
    digits: digits,
    after: name.substring(at + digits.length),
  );
}

/// The file called [fileName] as a picture of a run: its name read
/// ([_readName] · [pictureSuffixOf], a correction by [letters]), and its
/// extension apart.
_RunKey? _runKeyOf(String fileName, ReviseLetters letters) {
  final (:name, :extension) = mediaFileNameParts(fileName);
  final read = _readName(name);
  if (read == null) {
    return null;
  }
  final (:insertion, :correction, :rest) = pictureSuffixOf(
    read.after,
    letters,
  );
  return _RunKey(
    before: read.before,
    digits: read.digits,
    insertion: insertion,
    after: '$correction$rest',
    extension: extension.toLowerCase(),
  );
}

/// A name's LAST number, and what stands either side of it.
final RegExp _lastNumber = RegExp(r'^(.*?)(\d+)(\D*)$');

/// [text] without the separators that only stood between it and a number, in
/// either width.
String _trimmed(String text) => text.replaceAll(_separatorsAround, '');

final RegExp _separatorsAround = RegExp(r'^[\s._＿．－-]+|[\s._＿．－-]+$');

/// What stands around the numbers of a run's names, and their extension.
typedef _Around = ({String before, String after, String extension});

class _RunKey {
  const _RunKey({
    required this.before,
    required this.digits,
    required this.insertion,
    required this.after,
    required this.extension,
  });

  final String before;
  final String digits;

  /// The letters of a cel slipped in between two, and [after] what is left
  /// of the name past them.
  final String insertion;
  final String after;
  final String extension;

  /// [file] as a picture of the run whose letters are [runs]
  /// ([PictureRun.letters]).
  RunPicture pictureOf(String file, String runs) => RunPicture(
    file: file,
    number: '$digits${insertion == runs ? '' : insertion}',
  );

  /// The name but for its number and the letters of a cel slipped in.
  _Around get around => (before: before, after: after, extension: extension);

  /// By the number's value — `2` before `10` — then by the letters slipped
  /// in, then by how the number is spelled, then by [file] against
  /// [otherFile], `3` before `3a` before `3b`.
  int compareTo(_RunKey other, String file, String otherFile) => [
    compareDigitsByValue(digits, other.digits),
    digits.compareTo(other.digits),
    file.compareTo(otherFile),
  ].firstWhere((order) => order != 0, orElse: () => 0);
}
