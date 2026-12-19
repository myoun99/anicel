/// A version's notes as the stores show them, read off the app's own what's
/// new (`assets/launch/<language>/whats_new.md`) — card the-round-submits-to-
/// the-stores-itself (🗣️유저 12-14, release-train-after-launch-Q7 = submit:
/// the round submits each store's review itself, with 「이번 버전」 in five
/// languages; 관제: from whats_new.md, within each store's limit).
///
///   `dart tool/store_notes.dart <folder>`
///
/// writes `<folder>/<App Store locale>/release_notes.txt` for fastlane's
/// deliver, and `<folder>/microsoft/<language>.txt` for the Microsoft Store.
///
/// ⚖️THE SECTIONS' HEADS AND EACH ITEM'S OWN HEAD: what's new runs to 20–28
/// KB a language, the App Store takes 4000 characters and Partner Center
/// 1500. An item that opens on a bold head is that head; one without (the
/// fixes) is its first sentence. Items that do not fit are left for the
/// site's updates page, which the last line names.
///
/// ⚖️AN ITEM OF ANOTHER PLATFORM IS LEFT OUT ([WhatsNewPlatform], the rule
/// the app's own notice is told by). App Review
/// turns an app away whose metadata names another mobile platform or store
/// (App Review Guidelines 2.3.10, read 2026-12-19), and what's new tells
/// every platform's fixes in one list ("On Android, …") — true in the app
/// and on the updates page, and of no use to a store's own readers.
library;

import 'dart:io';

// By its path, not its package: the workflow that submits a build
// (store-submit.yml) runs this with no `pub get` before it, where no
// package has a place yet.
// ignore: avoid_relative_lib_imports
import '../lib/src/services/whats_new_text.dart';

// ignore: avoid_relative_lib_imports
export '../lib/src/services/whats_new_text.dart' show WhatsNewPlatform;

/// App Store Connect's 「What's New in This Version」, in characters.
const kAppStoreNotesLimit = 4000;

/// Partner Center's 「What's new in this version」, in characters.
const kMicrosoftStoreNotesLimit = 1500;

/// Where every change of a version is told in full.
const kUpdatesPage = 'https://myoun99.github.io/anicel-site/updates.html';

/// The app's languages: each one's App Store locale, and the line that
/// sends a reader to [kUpdatesPage].
const kStoreLanguages = {
  'ja': (appStore: 'ja', more: 'すべての変更点'),
  'ko': (appStore: 'ko', more: '바뀐 점 전체'),
  'en': (appStore: 'en-US', more: 'All changes'),
  'fr': (appStore: 'fr-FR', more: 'Toutes les modifications'),
  'zhHans': (appStore: 'zh-Hans', more: '全部变化'),
};

/// The longest an item's own head may run before it is cut.
const kItemHeadLimit = 160;

/// One section of what's new: its head and its items' heads.
typedef NotesSection = ({String head, List<String> items});

/// The sections of [whatsNew] — every `## ` head but the first (the
/// title), each with the heads of the `- ` items under it.
List<NotesSection> notesSections(String whatsNew) {
  final sections = <NotesSection>[];
  var titleSeen = false;
  for (final raw in whatsNew.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trimRight();
    if (line.startsWith('## ')) {
      if (titleSeen) sections.add((head: line.substring(3).trim(), items: []));
      titleSeen = true;
    } else if (line.startsWith('- ') && sections.isNotEmpty) {
      sections.last.items.add(itemHead(line.substring(2)));
    }
  }
  return [
    for (final section in sections)
      if (section.items.isNotEmpty) section,
  ];
}

/// [headOfItem], no longer than [kItemHeadLimit].
String itemHead(String item) {
  final head = headOfItem(item);
  return head.length <= kItemHeadLimit
      ? head
      : '${head.substring(0, kItemHeadLimit - 1).trimRight()}…';
}

/// [whatsNew] as the notes of [platform]'s store: each section's head, its
/// items one a line — those that name another platform left out — in
/// [limit] characters; when they do not all fit, the last line sends the
/// reader to [kUpdatesPage] under [more].
String storeNotes(
  String whatsNew, {
  required WhatsNewPlatform platform,
  required int limit,
  required String more,
}) {
  final tail = '\n\n$more: $kUpdatesPage';
  final lines = <String>[];
  var length = 0;
  var cut = false;
  for (final section in notesSections(platform.toldOf(whatsNew))) {
    final head = lines.isEmpty ? section.head : '\n${section.head}';
    for (final (index, item) in section.items.indexed) {
      final adding = [if (index == 0) head, '• $item'];
      final grows = adding.fold(0, (sum, line) => sum + line.length + 1);
      if (length + grows + tail.length > limit) {
        cut = true;
        break;
      }
      lines.addAll(adding);
      length += grows;
    }
    if (cut) break;
  }
  final notes = lines.join('\n');
  return cut ? '$notes$tail' : notes;
}

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/store_notes.dart <folder>');
    exitCode = 64;
    return;
  }
  writeStoreNotes(args.single);
}

/// Every store's notes of every language in [out], from the app's own
/// what's new — what the round's `dart tool/store_notes.dart` writes.
void writeStoreNotes(String out) {
  for (final MapEntry(key: language, value: store) in kStoreLanguages.entries) {
    final whatsNew =
        File('assets/launch/$language/whats_new.md').readAsStringSync();
    File('$out/${store.appStore}/release_notes.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        storeNotes(
          whatsNew,
          platform: WhatsNewPlatform.apple,
          limit: kAppStoreNotesLimit,
          more: store.more,
        ),
      );
    File('$out/microsoft/$language.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        storeNotes(
          whatsNew,
          platform: WhatsNewPlatform.windows,
          limit: kMicrosoftStoreNotesLimit,
          more: store.more,
        ),
      );
  }
}
