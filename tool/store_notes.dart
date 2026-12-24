/// A version's notes as the stores show them, read off the app's own what's
/// new (`assets/launch/<language>/whats_new.md`) — card the-round-submits-to-
/// the-stores-itself (🗣️유저 12-14, release-train-after-launch-Q7 = submit:
/// the round submits each store's review itself, with 「이번 버전」 in five
/// languages; 관제: from whats_new.md, within each store's limit).
///
///   `dart tool/store_notes.dart <folder>`
///
/// writes `<folder>/app-store/<platform>/<App Store locale>/release_notes.txt`
/// for fastlane's deliver, with what the listing has to have put right beside
/// it ([kListingFolder]), and `<folder>/microsoft/<language>.txt` for the
/// Microsoft Store. Each store's folder holds its own alone: deliver stops at
/// a folder beside the languages that is not one (`Loader.language_folders`,
/// "Unsupported directory name(s)", read 2026-12-23). ↩️The App Store's stood
/// in `<folder>` itself, `microsoft` beside them — before any was submitted.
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
export '../lib/src/services/whats_new_text.dart'
    show WhatsNewPlatform, kUpdatesPage;

/// App Store Connect's 「What's New in This Version」, in characters.
const kAppStoreNotesLimit = 4000;

/// Partner Center's 「What's new in this version」, in characters.
const kMicrosoftStoreNotesLimit = 1500;

/// The two submissions to Apple, by the names store-submit.yml gives them.
const kAppStorePlatforms = ['ios', 'mac'];

/// `<platform>/<App Store locale>/<deliver's file>` under here goes with the
/// notes and takes that field's place in the listing.
///
/// ⚖️It holds only what the listing has wrong, never the whole of it: the
/// listing is written in App Store Connect, and a field sent from here goes
/// over whatever the user wrote there since. The iPhone and iPad app's Korean
/// description was pasted with the notes under it, 「[키워드] (100자 이내 …)」
/// to 「[지원 URL]」, and stood so in the store (유저 2026-12-24, card
/// the-korean-app-store-text-shows-our-notes; the Mac's was read clean that
/// day) — it goes with 1.0.2, its keywords in their own field, and is taken
/// out of here once that is public.
const kListingFolder = 'ios/fastlane/listing';

/// The app's languages: each one's App Store locale, and the line that
/// sends a reader to [kUpdatesPage].
///
/// ⚖️[appStore] is null where the App Store listing has no such language:
/// deliver adds a language it finds notes in to the version
/// (`verify_available_version_languages!`), with no description and no
/// screenshots — nothing to send to review. A listing in Traditional Chinese
/// is written first, then its locale here ('zh-Hant'). Partner Center needs
/// no such word: a listing it lacks is passed by (`nextSubmission`).
const Map<String, ({String? appStore, String more})> kStoreLanguages = {
  'ja': (appStore: 'ja', more: 'すべての変更点'),
  'ko': (appStore: 'ko', more: '바뀐 점 전체'),
  'en': (appStore: 'en-US', more: 'All changes'),
  'fr': (appStore: 'fr-FR', more: 'Toutes les modifications'),
  'zhHans': (appStore: 'zh-Hans', more: '全部变化'),
  'zhHant': (appStore: null, more: '全部變更'),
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
    if (store.appStore case final locale?) {
      final notes = storeNotes(
        whatsNew,
        platform: WhatsNewPlatform.apple,
        limit: kAppStoreNotesLimit,
        more: store.more,
      );
      for (final platform in kAppStorePlatforms) {
        final folder = '$out/app-store/$platform/$locale';
        File('$folder/release_notes.txt')
          ..createSync(recursive: true)
          ..writeAsStringSync(notes);
        final listing = Directory('$kListingFolder/$platform/$locale');
        if (!listing.existsSync()) continue;
        for (final field in listing.listSync().whereType<File>()) {
          File('$folder/${field.uri.pathSegments.last}').writeAsStringSync(
            field.readAsStringSync().replaceAll('\r\n', '\n').trimRight(),
          );
        }
      }
    }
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
