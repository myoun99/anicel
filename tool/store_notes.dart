/// A version's notes as the stores show them: its few big things, a line
/// each, and where the rest is told — card the-round-submits-to-the-stores-
/// itself (🗣️유저 12-14, release-train-after-launch-Q7 = submit: the round
/// submits each store's review itself, with 「이번 버전」 in the app's
/// languages; 관제: from the app's own what's new,
/// `assets/launch/<language>/whats_new.md`) and card play-shows-no-whats-new.
///
///   `dart tool/store_notes.dart <folder> <build number>`
///
/// writes `<folder>/app-store/<platform>/<App Store locale>/release_notes.txt`
/// for fastlane's deliver, with what the listing has to have put right beside
/// it ([kListingFolder]), and `<folder>/microsoft/<language>.txt` and
/// `<folder>/google-play/<language>.txt` for the other two. Each store's
/// folder holds its own alone: deliver stops at a folder beside the languages
/// that is not one (`Loader.language_folders`, "Unsupported directory
/// name(s)", read 2026-12-23). ↩️The App Store's stood in `<folder>` itself,
/// `microsoft` beside them — before any was submitted.
///
/// 🗣️유저 2026-12-25: 「큰 것만 적고 나머지는 링크로」. A few items are chosen
/// by hand ([kHighlights]), every store is told the same ones, and the last
/// line leads to this version on the updates page. ↩️Till 1.0.1 every item's
/// head was listed as far as a store's limit went: over a hundred lines on
/// the App Store, whatever stood first on Microsoft's, and nothing at all on
/// Google Play.
///
/// ⚖️AN ITEM OF ANOTHER PLATFORM IS LEFT OUT ([WhatsNewPlatform], the rule
/// the app's own notice is told by). App Review
/// turns an app away whose metadata names another mobile platform or store
/// (App Review Guidelines 2.3.10, read 2026-12-19), and what's new tells
/// every platform's fixes in one list ("On Android, …") — true in the app
/// and on the updates page, and of no use to a store's own readers. A big
/// thing of one platform is chosen beside those all share.
///
/// ⛔NOTHING IS CUT TO FIT. A head the what's new does not say, four items
/// on some platform or eight, a language too long for Google Play, a number
/// still to come ([kNumberToCome]): each stops this ([kRefused]) with nothing
/// written, and is said.
library;

import 'dart:io';

// By its path, not its package: the workflow that submits a build
// (store-submit.yml) runs this with no `pub get` before it, where no
// package has a place yet.
// ignore: avoid_relative_lib_imports
import '../lib/src/services/whats_new_text.dart';

// ignore: avoid_relative_lib_imports
export '../lib/src/services/whats_new_text.dart' show WhatsNewPlatform;

/// What of this version the stores are told: an item a line, by its head as
/// [kHighlightsLanguage]'s what's new says it, in the order they are told; a
/// line that opens on `#` is none. The other languages' heads are read at the
/// same place in theirs, so an item is chosen in one place.
///
/// None chosen is a version still being made ([kNoneChosen]): its test
/// builds go out without notes, and it cannot be submitted.
const kHighlights = 'assets/launch/store_highlights.txt';

/// The language [kHighlights] names the items in.
const kHighlightsLanguage = 'ko';

/// How many items a store is told (관제 2026-12-25, of 「큰 것만」).
const kFewestHighlights = 5;
const kMostHighlights = 7;

/// The characters a store's notes may take: Google Play's 500, the fewest of
/// the three. The App Store takes 4000 and Partner Center 1500, and all three
/// are told the same.
const kStoreNotesLimit = 500;

/// What a what's new writes where a number is still to be measured.
///
/// 관제 2026-12-30 (the-news-says-how-much-quicker): how fast the brush
/// answers is measured on the build that goes out, so its place is written
/// first — and no version is submitted, nor its news landed, with one empty.
const kNumberToCome = '○';

/// The exit code of notes that were refused, and of none chosen yet.
const kRefused = 65;
const kNoneChosen = 66;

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
/// sends a reader to the updates page.
///
/// ⚖️[appStore] is null where the App Store listing has no such language:
/// deliver adds a language it finds notes in to the version
/// (`verify_available_version_languages!`), with no description and no
/// screenshots — nothing to send to review. A listing in Traditional Chinese
/// is written first, then its locale here ('zh-Hant'). The other two stores
/// need no such word: only a listing they have is told ([languageOfListing]).
const Map<String, ({String? appStore, String more})> kStoreLanguages = {
  'ja': (appStore: 'ja', more: 'すべての変更点'),
  'ko': (appStore: 'ko', more: '바뀐 점 전체'),
  'en': (appStore: 'en-US', more: 'All changes'),
  'fr': (appStore: 'fr-FR', more: 'Toutes les modifications'),
  'zhHans': (appStore: 'zh-Hans', more: '全部变化'),
  'zhHant': (appStore: null, more: '全部變更'),
};

/// What a listing's code starts with, by the language of the app's it is in
/// — the longer start first: a Chinese is asked its script, or a place that
/// writes the traditional one, before it is any Chinese.
const _listingLanguages = {
  'ja': 'ja',
  'ko': 'ko',
  'en': 'en',
  'fr': 'fr',
  'zh-hant': 'zhHant',
  'zh-tw': 'zhHant',
  'zh-hk': 'zhHant',
  'zh': 'zhHans',
};

/// The app's language of a store listing's own [code] — Partner Center's
/// `en-us`, `zh-hans-cn`, `zh-hant-tw`; Google Play's `ko-KR`, `zh-CN`,
/// `zh-TW` —, null where the app does not speak it.
String? languageOfListing(String code) => _listingLanguages.entries
    .where((it) => '${code.toLowerCase()}-'.startsWith('${it.key}-'))
    .firstOrNull
    ?.value;

/// The notes in [folder], a file a language, as [writeStoreNotes] left them.
Map<String, String> notesIn(String folder) => {
  for (final language in kStoreLanguages.keys)
    if (File('$folder/$language.txt').existsSync())
      language: File('$folder/$language.txt').readAsStringSync(),
};

/// Why the notes were not made, in words for whoever chose them.
class NotesRefused implements Exception {
  const NotesRefused(this.why);

  final String why;

  @override
  String toString() => why;
}

/// One section of what's new: its head and its items' heads.
typedef NotesSection = ({String head, List<String> items});

/// An item's place in a what's new: which section, and which of its items.
typedef ItemPlace = ({int section, int item});

/// A version's notes, by the app's language and the platform they are told
/// on.
typedef StoreNotes = Map<String, Map<WhatsNewPlatform, String>>;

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
      sections.last.items.add(headOfItem(line.substring(2)));
    }
  }
  return [
    for (final section in sections)
      if (section.items.isNotEmpty) section,
  ];
}

/// The heads [highlights] names, in its order.
List<String> chosenHeads(String highlights) => [
  for (final line in highlights.split('\n').map((line) => line.trim()))
    if (line.isNotEmpty && !line.startsWith('#')) line,
];

/// Where each of [chosen] stands in [sections].
List<ItemPlace> placesOf(List<String> chosen, List<NotesSection> sections) {
  final places = <ItemPlace>[];
  for (final head in chosen) {
    final found = [
      for (final (s, section) in sections.indexed)
        for (final (i, item) in section.items.indexed)
          if (item == head) (section: s, item: i),
    ];
    if (found.length != 1) {
      throw NotesRefused(
        "${found.length} items of the what's new have the head: $head",
      );
    }
    if (places.contains(found.single)) {
      throw NotesRefused('chosen twice: $head');
    }
    places.add(found.single);
  }
  return places;
}

/// [heads] as the notes of [platform]'s store in [language]: those that name
/// no other platform, a line each, and the line that leads to build [number]
/// on the updates page.
String storeNotes(
  List<String> heads, {
  required WhatsNewPlatform platform,
  required String language,
  required String number,
}) {
  final told = heads.where(platform.tells).toList();
  if (told.length < kFewestHighlights || told.length > kMostHighlights) {
    throw NotesRefused(
      '${told.length} of the chosen are told on ${platform.name}: '
      '$kFewestHighlights to $kMostHighlights are to be',
    );
  }
  final more = kStoreLanguages[language]!.more;
  final notes = [
    for (final head in told) '• $head',
    '',
    '$more: ${updatesPageOf(language, number)}',
  ].join('\n');
  if (notes.length > kStoreNotesLimit) {
    throw NotesRefused(
      '$language on ${platform.name} takes ${notes.length} characters of the '
      '$kStoreNotesLimit there are',
    );
  }
  return notes;
}

/// Every platform's notes in every language of [whatsNews], for build
/// [number]: [chosen], found in [kHighlightsLanguage]'s and read at the same
/// places in the others.
///
/// ⚠️What says that a place is the same item in each is that they stand item
/// for item: a language a section or an item short is refused.
StoreNotes notesOf(
  List<String> chosen, {
  required Map<String, String> whatsNews,
  required String number,
}) {
  final sections = whatsNews.map((l, text) => MapEntry(l, notesSections(text)));
  String shapeOf(String language) =>
      [for (final section in sections[language]!) section.items.length]
          .join(' · ');
  final places = placesOf(chosen, sections[kHighlightsLanguage]!);
  final refused = <String>{};
  final notes = StoreNotes();
  for (final MapEntry(key: language, value: text) in whatsNews.entries) {
    final toCome = kNumberToCome.allMatches(text).length;
    if (toCome > 0) {
      refused.add("$language's what's new has $toCome numbers still to come");
    }
  }
  for (final MapEntry(key: language, value: own) in sections.entries) {
    if (shapeOf(language) != shapeOf(kHighlightsLanguage)) {
      refused.add(
        "$language's what's new holds ${shapeOf(language)} items, "
        "$kHighlightsLanguage's ${shapeOf(kHighlightsLanguage)}",
      );
      continue;
    }
    final heads = [for (final at in places) own[at.section].items[at.item]];
    for (final platform in _stores.keys) {
      try {
        (notes[language] ??= {})[platform] = storeNotes(
          heads,
          platform: platform,
          language: language,
          number: number,
        );
      } on NotesRefused catch (one) {
        refused.add(one.why);
      }
    }
  }
  if (refused.isNotEmpty) throw NotesRefused(refused.join('\n'));
  return notes;
}

/// Each store's folder, by the platform whose notes it is told.
const _stores = {
  WhatsNewPlatform.apple: 'app-store',
  WhatsNewPlatform.windows: 'microsoft',
  WhatsNewPlatform.android: 'google-play',
};

void main(List<String> args) {
  if (args.length != 2 || !RegExp(r'^\d+$').hasMatch(args.last)) {
    stderr.writeln('usage: dart tool/store_notes.dart <folder> <build number>');
    exitCode = 64;
    return;
  }
  final [out, number] = args;
  try {
    if (notesOfThisVersion(number) case final notes?) {
      writeStoreNotes(out, notes);
    } else {
      stderr.writeln('store_notes: $kHighlights chooses none yet');
      exitCode = kNoneChosen;
    }
  } on NotesRefused catch (refused) {
    stderr.writeln('store_notes: $kHighlights — $refused');
    exitCode = kRefused;
  }
}

/// The notes of the version in this folder, for build [number]: null where
/// [kHighlights] chooses none.
StoreNotes? notesOfThisVersion(String number) {
  final chosen = chosenHeads(File(kHighlights).readAsStringSync());
  if (chosen.isEmpty) return null;
  return notesOf(
    chosen,
    whatsNews: {
      for (final language in kStoreLanguages.keys)
        language:
            File('assets/launch/$language/whats_new.md').readAsStringSync(),
    },
    number: number,
  );
}

/// [notes] in [out], a folder a store — what the round's `dart
/// tool/store_notes.dart` writes.
void writeStoreNotes(String out, StoreNotes notes) {
  for (final MapEntry(key: language, value: told) in notes.entries) {
    for (final MapEntry(key: platform, value: text) in told.entries) {
      final folder = '$out/${_stores[platform]}';
      if (platform == WhatsNewPlatform.apple) {
        _writeForDeliver(folder, kStoreLanguages[language]!.appStore, text);
      } else {
        _write('$folder/$language.txt', text);
      }
    }
  }
}

/// [notes] and what [kListingFolder] puts right, for each submission to
/// Apple, where its listing has the language ([locale]).
void _writeForDeliver(String folder, String? locale, String notes) {
  if (locale == null) return;
  for (final platform in kAppStorePlatforms) {
    _write('$folder/$platform/$locale/release_notes.txt', notes);
    final listing = Directory('$kListingFolder/$platform/$locale');
    if (!listing.existsSync()) continue;
    for (final field in listing.listSync().whereType<File>()) {
      _write(
        '$folder/$platform/$locale/${field.uri.pathSegments.last}',
        field.readAsStringSync().replaceAll('\r\n', '\n').trimRight(),
      );
    }
  }
}

void _write(String path, String text) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(text);
