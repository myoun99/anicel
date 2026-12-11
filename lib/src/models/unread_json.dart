import 'dart:convert';

/// What a file wrote of an element of a kind this build has no word for —
/// an effect a newer Anicel has and this one has not: kept as it was
/// written, so the element stays where it stood, shown as a warning and
/// doing nothing, and goes back into a file as it came.
///
/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3): 「신 파일이어도 열 수는 있고 못 불러온 항목만 빨간색/경고 아이콘 —
/// fx 경고 UI 와 법 통일」.
///
/// Held as its text, so nothing can change what it says, and equal where
/// the text is — the way a plugin's description is (`FxPluginDescription`).
final class UnreadJson {
  UnreadJson(Map<String, dynamic> json, {required Object? kind})
    : _said = jsonEncode(json),
      kindWord = '$kind';

  final String _said;

  /// The kind the file named it by — what its warning calls it.
  final String kindWord;

  /// What the file wrote, read again: the caller's own to change.
  Map<String, dynamic> get json => jsonDecode(_said) as Map<String, dynamic>;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is UnreadJson && other._said == _said;

  @override
  int get hashCode => _said.hashCode;

  @override
  String toString() => 'UnreadJson($kindWord)';
}
