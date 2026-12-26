/// The release a bundle goes out as on a Google Play track, with what's new
/// in it told in each language the listing has — card play-shows-no-whats-
/// new (🗣️유저 2026-12-25: 「업데이트 내역, 스토어에 표시하는것들 알아서
/// 써주고있는건가?」 — the two other stores' were, Play's stood empty).
///
/// ```
/// dart tool/play_release.dart \
///   <listings.json> <out.json> <track> <number> <version> [<notes>]
/// ```
///
/// `<listings.json>` is what Play says the edit's listings are
/// (`edits.listings.list`), `<notes>` the folder of tool/store_notes.dart's
/// `google-play/<language>.txt` — none for a version whose big things are not
/// chosen yet, which goes out without. tool/play_upload.sh asks for both and
/// sends `<out.json>` on.
///
/// ⚖️ONLY A LANGUAGE THE LISTING HAS IS TOLD, read off Play each time rather
/// than kept here: the listing is written in Play Console, and a language
/// added there is told from the next build on.
library;

import 'dart:convert';
import 'dart:io';

import 'store_notes.dart';

/// Build [number] of [version] on [track], for everyone there, with [notes]
/// (by the app's language) in the languages [listings] holds.
Map<String, Object?> playRelease(
  Map<String, Object?> listings, {
  required String track,
  required String number,
  required String version,
  required Map<String, String> notes,
}) {
  final listed = [
    for (final listing in listings['listings'] as List? ?? const [])
      (listing as Map)['language'] as String,
  ];
  return {
    'track': track,
    'releases': [
      {
        'name': '$number ($version)',
        'versionCodes': [number],
        'status': 'completed',
        'releaseNotes': [
          for (final code in listed)
            if (notes[languageOfListing(code)] case final text?)
              {'language': code, 'text': text},
        ],
      },
    ],
  };
}

void main(List<String> args) {
  if (args.length != 5 && args.length != 6) {
    stderr.writeln(
      'usage: dart tool/play_release.dart <listings.json> <out.json> <track> '
      '<number> <version> [<notes>]',
    );
    exitCode = 64;
    return;
  }
  final [listings, out, track, number, version, ...folder] = args;
  final release = playRelease(
    (jsonDecode(File(listings).readAsStringSync()) as Map).cast(),
    track: track,
    number: number,
    version: version,
    notes: folder.isEmpty ? const {} : notesIn(folder.single),
  );
  File(out).writeAsStringSync(jsonEncode(release));
}
