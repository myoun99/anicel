/// How two runs of digits stand by the number they spell — `2` before `10`,
/// `007` beside `7` — where text order would put `10` first.
///
/// A numbered run of pictures orders its files by its number this way
/// (`picture_run.dart`), and the media pool's names sort by it (F-702-Q1:
/// 「숫자는 값으로 읽는 이름순(s2 < s10)」). ↩️It was the picture run's own.
int compareDigitsByValue(String a, String b) {
  final x = a.replaceFirst(_leadingZeros, '');
  final y = b.replaceFirst(_leadingZeros, '');
  return x.length != y.length ? x.length - y.length : x.compareTo(y);
}

final RegExp _leadingZeros = RegExp('^0+');

/// How two names stand as a person reads them: each run of digits by the
/// number it spells ([compareDigitsByValue]), the words between without
/// their case — and, where those are alike, by how each is spelled, so the
/// order is the same on every run.
int compareNamesByValue(String a, String b) {
  final left = _runs.allMatches(a).map((run) => run[0]!).toList();
  final right = _runs.allMatches(b).map((run) => run[0]!).toList();
  for (var index = 0; index < left.length && index < right.length; index++) {
    final x = left[index];
    final y = right[index];
    final byRun = _isDigits(x) && _isDigits(y)
        ? compareDigitsByValue(x, y)
        : x.toLowerCase().compareTo(y.toLowerCase());
    if (byRun != 0) {
      return byRun;
    }
  }
  final byLength = left.length - right.length;
  return byLength != 0 ? byLength : a.compareTo(b);
}

/// A name's runs: digits, and what stands between them.
final RegExp _runs = RegExp(r'\d+|\D+');

bool _isDigits(String run) {
  final first = run.codeUnitAt(0);
  return first >= 0x30 && first <= 0x39;
}
