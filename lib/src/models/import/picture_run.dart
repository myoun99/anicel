import '../../core/collection_equality.dart';
import '../../core/names_by_value.dart' show compareDigitsByValue;
import '../canvas_size.dart';
import '../layer_mark.dart';
import '../leading_zeros.dart';
import '../media_asset.dart';
import '../revise_letters.dart';
import 'cut_folder_parse.dart' show suffixWithoutCorrection;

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
  const PictureRun({required this.pictures});

  /// In the order of their numbers.
  final List<RunPicture> pictures;

  @override
  bool operator ==(Object other) =>
      other is PictureRun && listEquals(other.pictures, pictures);

  @override
  int get hashCode => Object.hashAll(pictures);
}

/// What a placed picture's name says: the [row] it makes, and the [frame]
/// it is there — null for a name that says none, its frame as unnamed as a
/// drawn one's.
typedef PictureNames = ({String row, String? frame});

/// What a picture called [name] — its file's name without the extension, or
/// the pool's for it — names: its frame by the LAST number in it, and its
/// row by what stands around that — `A` and `1` of `A1`, `shot` and `1` of
/// `shot_0001` — or, where nothing does (`1`), by [folderName], the folder
/// it is in. A name with no number, or a `_` name (rule E), is its row's
/// whole.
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
/// ([pictureRunOf]), which is null under two pictures, so one picture's row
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
  String name, {
  required String? folderName,
  required LayerMark mark,
  required ReviseLetters letters,
}) {
  final read = _readName(name);
  if (read == null) {
    return (row: name, frame: null);
  }
  final (:before, :digits, :after) = read;
  final unlabelled = mark.revise == null
      ? null
      : suffixWithoutCorrection(after, letters);
  final around = _trimmed('$before${unlabelled ?? after}');
  return (
    row: around.isNotEmpty ? around : (folderName ?? name),
    frame: withoutLeadingZeros(digits),
  );
}

/// What a cel a timesheet calls [cel] on its column [column] is called as a
/// frame: its number, where nothing stands around that but the column's own
/// name before it — A's `A0001`, `0001` and `1` are each `1`, as the picture
/// of each name in the column's folder is ([pictureNamesOf]). Any other name
/// stays its own, short of its zeros: A's `B1` is `B1`.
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
  if (name.startsWith(row)) {
    final rest = name.substring(row.length);
    if (_fourDigits.hasMatch(rest)) {
      return withoutLeadingZeros(rest);
    }
  }
  final read = _readName(name);
  final wearsTheColumns =
      read != null && read.after.isEmpty && _trimmed(read.before) == row;
  return withoutLeadingZeros(wearsTheColumns ? read.digits : name);
}

final RegExp _fourDigits = RegExp(r'^\d{4}$');

/// One picture of a [PictureRun].
class RunPicture {
  const RunPicture({required this.file, required this.number});

  /// The file's name in its folder.
  final String file;

  /// The number as the name spells it — the file's, `0001` of `A0001`.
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

/// The run [picked] is part of among [names] — the file names of the folder
/// it lives in — or null when no other picture runs with it.
PictureRun? pictureRunOf(String picked, Iterable<String> names) {
  final key = _runKeyOf(picked);
  if (key == null) {
    return null;
  }
  final pictures = [
    for (final name in names)
      if (_runKeyOf(name) case final other? when other.sameRunAs(key))
        (picture: RunPicture(file: name, number: other.digits), key: other),
  ]..sort((a, b) => a.key.compareTo(b.key, a.picture.file, b.picture.file));
  if (pictures.length < 2) {
    return null;
  }
  return PictureRun(pictures: [for (final entry in pictures) entry.picture]);
}

/// [picked] as the one picture of a run of its own, numbered as a run's are
/// — null for a name with no number, or a `_` name. A digital timesheet that
/// comes in with it says whether it is one: a column of one drawing is drawn
/// on one file.
PictureRun? pictureRunAlone(String picked) {
  final key = _runKeyOf(picked);
  return key == null
      ? null
      : PictureRun(pictures: [RunPicture(file: picked, number: key.digits)]);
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
      : PictureRun(pictures: run.pictures.sublist(first, last + 1));
}

/// [name], a picture's without its extension, read: what stands before its
/// last number, the number, and what stands after — or null for a name with
/// no number, or a `_` name.
({String before, String digits, String after})? _readName(String name) {
  if (name.startsWith('_')) {
    return null;
  }
  final match = _lastNumber.firstMatch(name);
  return match == null
      ? null
      : (
          before: match.group(1)!,
          digits: match.group(2)!,
          after: match.group(3)!,
        );
}

/// The file called [fileName] as a picture of a run: its name read
/// ([_readName]), and its extension apart.
_RunKey? _runKeyOf(String fileName) {
  final (:name, :extension) = mediaFileNameParts(fileName);
  final read = _readName(name);
  return read == null
      ? null
      : _RunKey(
          before: read.before,
          digits: read.digits,
          after: read.after,
          extension: extension.toLowerCase(),
        );
}

/// A name's LAST number, and what stands either side of it.
final RegExp _lastNumber = RegExp(r'^(.*?)(\d+)(\D*)$');

/// [text] without the separators that only stood between it and a number.
String _trimmed(String text) =>
    text.replaceAll(RegExp(r'^[\s._-]+|[\s._-]+$'), '');

class _RunKey {
  const _RunKey({
    required this.before,
    required this.digits,
    required this.after,
    required this.extension,
  });

  final String before;
  final String digits;
  final String after;
  final String extension;

  bool sameRunAs(_RunKey other) =>
      other.before == before &&
      other.after == after &&
      other.extension == extension;

  /// By the number's value — `2` before `10` — then by how it is spelled,
  /// then by [file] against [otherFile].
  int compareTo(_RunKey other, String file, String otherFile) {
    final value = compareDigitsByValue(digits, other.digits);
    if (value != 0) {
      return value;
    }
    final spelled = digits.compareTo(other.digits);
    return spelled != 0 ? spelled : file.compareTo(otherFile);
  }
}
