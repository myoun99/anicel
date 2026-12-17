import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/store_notes.dart';
import '../helpers/project_scratch_folder.dart';

/// Card the-round-submits-to-the-stores-itself (🗣️유저 12-14 Q7 = submit):
/// the round hands each store a version's notes in five languages, read off
/// the app's what's new and fitted to each store's limit
/// (tool/store_notes.dart says how).
void main() {
  const sample = '''
## What's new in this version

## New

- **A keyboard in the window** — A drawing of a keyboard now stands.
- **Folders in the media pool** — The files can be put in folders.

## Fixed

- Saving after deleting a cut now writes only what changed. It used to write more.
- `Undo` on a **band** no longer moves it。Second sentence.
''';

  test("the sections are what's new's heads after its title, each item its "
      'bold head or its first sentence', () {
    final sections = notesSections(sample);
    expect([for (final s in sections) s.head], ['New', 'Fixed']);
    expect(sections.first.items, [
      'A keyboard in the window',
      'Folders in the media pool',
    ]);
    expect(sections.last.items, [
      'Saving after deleting a cut now writes only what changed.',
      'Undo on a band no longer moves it。',
    ]);
  });

  test('an item head past its limit is cut with an ellipsis', () {
    final long = 'x' * (kItemHeadLimit + 20);
    final head = itemHead('**$long**');
    expect(head.length, kItemHeadLimit);
    expect(head, endsWith('…'));
  });

  test('notes that fit are every head and item, with no pointer to the '
      'updates page', () {
    final notes = storeNotes(sample, limit: 4000, more: 'All changes');
    expect(
      notes,
      'New\n'
      '• A keyboard in the window\n'
      '• Folders in the media pool\n'
      '\n'
      'Fixed\n'
      '• Saving after deleting a cut now writes only what changed.\n'
      '• Undo on a band no longer moves it。',
    );
  });

  test('notes that do not fit stop at the last item that does, and send '
      'the reader to the updates page — within the limit', () {
    final notes = storeNotes(sample, limit: 120, more: 'All changes');
    expect(notes.length, lessThanOrEqualTo(120));
    expect(notes, startsWith('New\n• A keyboard in the window\n'));
    expect(notes, endsWith('\n\nAll changes: $kUpdatesPage'));
    expect(notes, isNot(contains('Fixed')));
  });

  test("what the round writes from every language's own what's new fits "
      "each store — by the stores' own numbers", () {
    final launch = Directory('assets/launch').listSync();
    expect(
      kStoreLanguages.keys.toSet(),
      {
        for (final dir in launch.whereType<Directory>())
          dir.uri.pathSegments.where((s) => s.isNotEmpty).last,
      },
      reason: 'a language of the app with no store locale, or the reverse',
    );
    // ⚖️The stores' numbers, written out rather than read off the tool's
    // constants (검증/메인PC 12-16: 1500 → 15000 stayed green, and every
    // language's notes at the App Store's limit run past Partner Center's):
    // App Store Connect's What's New takes 4000 characters, Partner
    // Center's What's new in this version 1500.
    const appStore = 4000;
    const partnerCenter = 1500;
    const paths = {
      'ja': 'assets/launch/ja/whats_new.md',
      'ko': 'assets/launch/ko/whats_new.md',
      'en': 'assets/launch/en/whats_new.md',
      'fr': 'assets/launch/fr/whats_new.md',
      'zhHans': 'assets/launch/zhHans/whats_new.md',
    };
    final out = Directory.systemTemp.createTempSync('store-notes');
    deleteAfterSessionEnds(out);
    writeStoreNotes(out.path);
    for (final MapEntry(key: language, value: path) in paths.entries) {
      final head = notesSections(File(path).readAsStringSync()).first.head;
      final store = kStoreLanguages[language]!.appStore;
      for (final (file, limit) in [
        ('${out.path}/$store/release_notes.txt', appStore),
        ('${out.path}/microsoft/$language.txt', partnerCenter),
      ]) {
        final notes = File(file).readAsStringSync();
        expect(notes.length, lessThanOrEqualTo(limit), reason: file);
        expect(notes, isNot(contains('**')), reason: file);
        expect(notes.split('\n').first, head, reason: file);
      }
    }
  });
}
