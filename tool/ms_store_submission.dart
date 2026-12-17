/// The Microsoft Store submission a promoted build makes, from the one
/// Partner Center clones off the last published (tool/ms_store_submit.sh
/// asks for it and sends this back) — card the-round-submits-to-the-stores-
/// itself (🗣️유저 12-14 Q7 = submit: the round submits the review, the user
/// presses 「지금 게시」).
///
/// ```
/// dart tool/ms_store_submission.dart \
///   <cloned.json> <out.json> <notes> <package>…
/// ```
///
/// `<notes>` is the folder of tool/store_notes.dart's
/// `microsoft/<language>.txt`.
///
/// What changes, and nothing else (유저 12-14 실측: a submission that only
/// swaps its packages keeps the listing — screenshots and words): the
/// packages before go, the round's come in; each listing's 「what's new」
/// is the version's notes in its language; and it waits for the user's
/// hand once certified (`targetPublishMode: Manual`).
library;

import 'dart:convert';
import 'dart:io';

/// The app's languages by the first part of a Partner Center listing's
/// code (`en-us`, `zh-hans-cn` …), as tool/store_notes.dart names them.
const kListingLanguages = {
  'ja': 'ja',
  'ko': 'ko',
  'en': 'en',
  'fr': 'fr',
  'zh': 'zhHans',
};

/// [cloned] made the round's submission: [packages] (file names) in place
/// of its packages, each listing's notes from [notes] by its language —
/// one with no notes of its language is left as it was — and published by
/// hand.
Map<String, Object?> nextSubmission(
  Map<String, Object?> cloned, {
  required List<String> packages,
  required Map<String, String> notes,
}) {
  final next = jsonDecode(jsonEncode(cloned)) as Map<String, Object?>;
  final before = (next['applicationPackages'] as List? ?? const [])
      .cast<Map<String, Object?>>();
  next['applicationPackages'] = [
    for (final package in before) {...package, 'fileStatus': 'PendingDelete'},
    for (final name in packages)
      {
        'fileName': name,
        'fileStatus': 'PendingUpload',
        'minimumDirectXVersion': 'None',
        'minimumSystemRam': 'None',
      },
  ];
  final listings = (next['listings'] as Map? ?? const {})
      .cast<String, Object?>();
  for (final MapEntry(key: code, value: listing) in listings.entries) {
    final language = kListingLanguages[code.split('-').first.toLowerCase()];
    final said = notes[language];
    if (said == null) continue;
    final base = ((listing as Map?)?['baseListing'] as Map?)
        ?.cast<String, Object?>();
    if (base != null) base['releaseNotes'] = said;
  }
  next['targetPublishMode'] = 'Manual';
  return next;
}

void main(List<String> args) {
  if (args.length < 4) {
    stderr.writeln(
      'usage: dart tool/ms_store_submission.dart <cloned.json> <out.json> '
      '<notes> <package>…',
    );
    exitCode = 64;
    return;
  }
  final [cloned, out, folder, ...packages] = args;
  writeNextSubmission(cloned, out, folder, packages);
}

/// The submission at [out] that the one Partner Center cloned at [cloned]
/// makes — [folder]'s notes, [packages] by path — what the round's
/// `dart tool/ms_store_submission.dart` writes for its PUT.
void writeNextSubmission(
  String cloned,
  String out,
  String folder,
  List<String> packages,
) {
  final notes = {
    for (final language in kListingLanguages.values)
      if (File('$folder/$language.txt').existsSync())
        language: File('$folder/$language.txt').readAsStringSync(),
  };
  final next = nextSubmission(
    (jsonDecode(File(cloned).readAsStringSync()) as Map).cast(),
    packages: [for (final path in packages) path.split(RegExp(r'[\\/]')).last],
    notes: notes,
  );
  File(out).writeAsStringSync(jsonEncode(next));
}
