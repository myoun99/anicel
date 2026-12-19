/// What's new (`assets/launch/<language>/whats_new.md`) as each platform's
/// reader is told it: what holds everywhere, and what is of the platform
/// the reader is on.
///
/// 🗣️유저 2026-12-19 (whats-new-for-1-0-1-Q1): 「그 기기의 이야기만」 — the
/// app's own notice tells the device it opens on, by the one rule the
/// stores' notes are made with (`tool/store_notes.dart`). The site shows
/// the files whole. ↩️Till then the notice told every platform's news on
/// each of them: an iPad read "On Android, …".
///
/// Plain Dart: the tool reads it with no Flutter beside it.
library;

/// The platforms an item's head can name, by the words every language
/// writes them with.
///
/// ⚠️A head that says "Windows" of the app's windows reads as the platform:
/// English starts such a head "A window …".
enum WhatsNewPlatform {
  apple('iPhone|iPad|iOS|iPadOS|macOS|Mac|App Store'),
  windows('Windows|Microsoft'),
  android('Android|Galaxy|Google Play'),
  linux('Linux');

  const WhatsNewPlatform(this._words);

  final String _words;

  /// Whether [head] names this platform.
  bool isNamedIn(String head) =>
      RegExp('(?<![A-Za-z])(?:$_words)(?![A-Za-z])').hasMatch(head);

  /// Whether an item under [head] is told on this platform: its head names
  /// no other one.
  bool tells(String head) =>
      values.every((other) => other == this || !other.isNamedIn(head));

  /// [whatsNew] with the items of other platforms out — and a section whose
  /// items all were, its heading with them.
  String toldOf(String whatsNew) {
    final sections = <List<String>>[[]];
    for (final line in whatsNew.split('\n')) {
      if (line.startsWith('## ')) sections.add([]);
      sections.last.add(line);
    }
    return [
      for (final section in sections) ...?_toldOfSection(section),
    ].join('\n');
  }

  /// [section]'s lines without the items of other platforms, null where
  /// that leaves none of the items it had. An item runs to the next one or
  /// to a blank line.
  List<String>? _toldOfSection(List<String> section) {
    final told = <String>[];
    var hadItems = false;
    var tellsOne = false;
    var leavingOut = false;
    for (final line in section) {
      if (line.startsWith('- ')) {
        hadItems = true;
        leavingOut = !tells(headOfItem(line.substring(2)));
        tellsOne = tellsOne || !leavingOut;
      } else if (line.trim().isEmpty) {
        leavingOut = false;
      }
      if (!leavingOut) told.add(line);
    }
    return hadItems && !tellsOne ? null : told;
  }
}

/// An item's own head: its bold opening, else its first sentence.
String headOfItem(String item) =>
    RegExp(r'^\*\*(.+?)\*\*').firstMatch(item)?.group(1) ?? firstSentence(item);

/// [text] up to its first sentence's end (`. `, `。`, `！`, `？`), markdown
/// emphasis taken out.
String firstSentence(String text) {
  final plain = text.replaceAll('**', '').replaceAll('`', '');
  final end = RegExp(r'(\.\s|。|！|？)').firstMatch(plain);
  return end == null
      ? plain.trim()
      : plain.substring(0, end.start + end.group(0)!.trim().length).trim();
}
