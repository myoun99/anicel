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
/// ⚠️AND ONLY THE SITE SHOWS THE PICTURES (유저 2026-12-20, the-news-shows-
/// pictures-and-a-draft-the-user-publishes): a line `![what it shows]
/// (name.png)` under an item is the site's — its `launch.js` draws it —,
/// the app and the stores are told the words.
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

  /// [whatsNew] with the pictures out, and the items of other platforms —
  /// and a section whose items all were, its heading with them, as a line
  /// that leads to such items alone goes with those.
  String toldOf(String whatsNew) => [
    for (final section in _sectionsOf(whatsNew)) ...?_toldOfSection(section),
  ].join('\n');

  /// [section]'s lines without the items of other platforms, null where
  /// that leaves none of the items it had — nor, of the parts a line leads
  /// ([_partsOf]), one it leaves none of.
  List<String>? _toldOfSection(List<String> section) {
    final parts = [for (final part in _partsOf(section)) _toldOfPart(part)];
    if (parts.any((part) => part.hadItems) &&
        !parts.any((part) => part.tellsOne)) {
      return null;
    }
    return [
      for (final (index, part) in parts.indexed)
        if (index == 0 || !part.hadItems || part.tellsOne) ...part.told,
    ];
  }

  /// [part]'s lines without the items of other platforms, and whether it had
  /// any item and has one still. An item runs to the next one or to a blank
  /// line. A part under another platform's own name ([_nameOver]) is told
  /// nothing of.
  ({List<String> told, bool hadItems, bool tellsOne}) _toldOfPart(
    List<String> part,
  ) {
    if (!tells(_nameOver(part))) {
      return (told: const [], hadItems: true, tellsOne: false);
    }
    final told = <String>[];
    var hadItems = false;
    var tellsOne = false;
    var leavingOut = false;
    for (final line in part) {
      if (line.startsWith('- ')) {
        hadItems = true;
        leavingOut = !tells(headOfItem(line.substring(2)));
        tellsOne = tellsOne || !leavingOut;
      } else if (line.trim().isEmpty) {
        leavingOut = false;
      }
      if (!leavingOut && !isPictureLine(line)) told.add(line);
    }
    return (told: told, hadItems: hadItems, tellsOne: tellsOne);
  }
}

/// Whether [line] is a picture's, which the site draws and the app leaves
/// out.
bool isPictureLine(String line) => line.trimLeft().startsWith('![');

/// Where every version's what's-new is told in full, its pictures with it:
/// the app's own site.
const kUpdatesPage = 'https://myoun99.github.io/anicel-site/updates.html';

/// [kUpdatesPage] in [language] — `AppLanguage.name`, which is the site's
/// own code for one —, at the build numbered [number].
Uri updatesPageOf(String language, String number) =>
    Uri.parse('$kUpdatesPage?lang=$language#build-$number');

/// [whatsNew]'s lines, a section at a time: each opens on its `## ` line,
/// and what stands before the first is one too.
List<List<String>> _sectionsOf(String whatsNew) {
  final sections = <List<String>>[[]];
  for (final line in whatsNew.split('\n')) {
    if (line.startsWith('## ')) sections.add([]);
    sections.last.add(line);
  }
  return sections;
}

/// [section]'s lines, a part at a time: what stands under its heading, and
/// each line that leads to items — 「we heard …」 — with those it leads to.
List<List<String>> _partsOf(List<String> section) {
  final parts = <List<String>>[[]];
  var leading = false;
  for (final line in section) {
    final leads = RegExp(r'^(?!- |## )\S').hasMatch(line);
    if (leads && !leading) parts.add([]);
    leading = leads;
    parts.last.add(line);
  }
  return parts;
}

/// The name [part]'s items stand under: its first line, where that is bold
/// from end to end — a device's, over what was measured on it —, else none.
///
/// ⚖️Not any line that leads to items: one that says what we heard may name a
/// platform, and what it leads to be told on every one.
String _nameOver(List<String> part) =>
    RegExp(r'^\*\*([^*]+)\*\*$').firstMatch(part.firstOrNull ?? '')?.group(1) ??
    '';

/// The heading each language's what's-new sets over what changed because
/// someone wrote to us.
const kChangedByFeedbackHeadings = {
  'お寄せいただいたご意見で変わったこと',
  '보내 주신 의견으로 바뀐 것',
  'Changed thanks to your feedback',
  'Changé grâce à vos retours',
  '根据大家的反馈作出的改变',
  '根據大家的意見作出的改變',
};

/// [whatsNew] in two: the section of what people's feedback changed, null
/// where it has none, and all the rest — told once each, by whoever shows
/// the two apart.
({String? byFeedback, String rest}) partedByFeedback(String whatsNew) {
  final byFeedback = <String>[];
  final rest = <String>[];
  for (final section in _sectionsOf(whatsNew)) {
    final head = section.firstOrNull ?? '';
    final isIt =
        head.startsWith('## ') &&
        kChangedByFeedbackHeadings.contains(head.substring(3).trim());
    (isIt ? byFeedback : rest).addAll(section);
  }
  return (
    byFeedback: byFeedback.isEmpty ? null : byFeedback.join('\n'),
    rest: rest.join('\n'),
  );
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
