import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/project_scratch_folder.dart';
import '../helpers/source_ledger.dart';

/// 🚨**A TEST KEEPS A CEL THROUGH ONE HELPER** — in a file, `keepInAFile`
/// (`test/helpers/cels_kept_in_a_file.dart`); parked cold in RAM, `parkCold`
/// (`test/helpers/cels_parked_cold.dart`).
///
/// Keeping a cel as an opened project keeps it — a stretch of a saved file,
/// cold until it is read — is one algorithm: the surface encoded, written
/// to a file, named by the ref its head reads into, handed to
/// `BrushFrameStore.restoreFromFile`. Thirteen tests wrote it, each with a
/// temp folder and a cleanup of its own (board
/// test-cels-kept-in-a-file-by-hand, 2026-10-16), and one of them read the
/// photo index off the head where the others named none.
///
/// Parking one as a cooled cel is parked — the surface encoded to the blob
/// it cools into, handed to `BrushFrameStore.restoreBaked` — is its
/// neighbour, and fifteen tests wrote that one, four through a `blobOf` of
/// their own (board test-cels-parked-cold-by-hand, 2026-10-17).
///
/// ⛔**A test that measures the ENTRANCE ITSELF is not a copy**: refs at
/// offsets it chose, what a real save wrote and an open read back, bytes no
/// cel encodes to, a landing timed on its own, an empty open. Those call
/// the store themselves, on purpose, and stand in the ledgers below with
/// the reason and how many calls they make — a hand copy added beside them
/// is one more than the ledger says.
///
/// A behaviour test cannot hold this — every copy passes on its own — so the
/// ratchet is a source scan, and it proves it can see what it forbids.
void main() {
  /// ⚠️Exempt from its own scan: the files it plants are STRINGS holding
  /// the very calls the scan counts.
  const itself =
      'test/architecture/a_test_keeps_a_cel_through_one_helper_test.dart';

  /// The files that call the store's FILE entrance themselves, how many
  /// times, and why.
  const keptLedger = <String, (int, String)>{
    'test/helpers/a_file_a_public_release_saved.dart': (
      1,
      'opens what a public release saved, the way the app opens a file',
    ),
    'test/helpers/cels_kept_in_a_file.dart': (1, 'the helper'),
    'test/services/a_cleared_cel_reads_empty_in_every_tier_test.dart': (
      1,
      'opens what a real save of a cleared cel wrote',
    ),
    'test/services/a_moved_entry_takes_its_refs_along_test.dart': (
      4,
      'refs at offsets it chose, in a file that is never written — what it '
          'measures is where each stretch lies after a move, and what each '
          'still says of its picture',
    ),
    'test/services/a_picture_laid_over_steps_aside_test.dart': (
      2,
      'opens what a real save wrote, before a picture was laid over and '
          'after the undo',
    ),
    'test/services/brush_frame_store_400cut_test.dart': (
      1,
      'opens what a real save of 400 cels wrote',
    ),
    'test/services/brush_frame_store_tiering_test.dart': (
      5,
      'opens what real saves wrote (four), and an empty open that clears '
          'every tier (one)',
    ),
    'test/services/keys_as_saved_test.dart': (
      1,
      'an empty open, which hands a store another file\'s cels',
    ),
    // The save lane's (another machine's session) — read, not changed.
    'test/services/persistence/'
            'a_compacting_save_keeps_every_cel_readable_test.dart':
        (1, 'opens what a compacting save wrote'),
    'test/services/persistence/a_cel_moved_while_a_whole_save_runs_test.dart':
        (2, 'opens what a real save wrote, before the move and after it'),
    'test/services/persistence/a_cels_layers_are_saved_and_opened_test.dart': (
      3,
      'opens what real saves of cels holding layers wrote — two where the '
          'project was opened, one into the session that goes on',
    ),
    'test/services/persistence/a_parked_cel_is_saved_as_its_park_test.dart': (
      1,
      'opens what a real save of a parked cel wrote',
    ),
    'test/services/persistence/a_picture_left_out_keeps_its_bytes_test.dart': (
      1,
      'opens what a save that left a picture out wrote',
    ),
    'test/services/persistence/'
            'a_save_goes_without_a_picture_that_would_not_read_test.dart':
        (
          5,
          'opens what saves made without a picture wrote (three), a file a '
              'public release saved and what a real save of the cel wrote',
        ),
    'test/services/persistence/a_photo_index_survives_every_save_test.dart': (
      2,
      'opens what each save wrote',
    ),
    'test/services/persistence/'
            'an_in_place_save_keeps_the_cels_a_whole_one_would_test.dart':
        (
          3,
          'opens what real saves wrote — once less a cel, as an open lets '
              'go of what nothing owns, and twice as it is',
        ),
    'test/services/persistence/anicel_recovery_test.dart': (
      1,
      'opens what a recovery wrote',
    ),
    'test/services/persistence/a_torn_picture_stops_no_save_test.dart': (
      5,
      'opens what a real save wrote, one cel of it torn since or changed',
    ),
    'test/services/persistence/the_project_file_disappeared_test.dart': (
      1,
      'an empty open that clears every tier',
    ),
    'test/services/two_cels_show_one_picture_test.dart': (
      2,
      'names a cel by bytes torn on purpose, written beside the ones it was '
          'kept in',
    ),
    'test/ui/brush/'
            'an_edit_stands_on_the_picture_of_a_cel_just_read_again_test.dart':
        (1, 'opens what a real save of the edited cels wrote'),
    'test/services/persistence/what_comes_out_of_a_file_is_out_before_it_is_'
        'written_over_test.dart': (
      2,
      'opens what a real save wrote over a hole, and names a cel in a stray '
          'left beside the project',
    ),
    'test/ui/session/a_left_save_goes_once_its_work_is_settled_test.dart': (
      1,
      'opens what the session\'s own save wrote, in a second store closed '
          'at once',
    ),
    'test/ui/session/the_opened_project_is_held_test.dart': (
      1,
      'opens what the session\'s own save wrote, in a second store',
    ),
  };

  /// The files that call the store's COLD entrance themselves, how many
  /// times, and why.
  const coldLedger = <String, (int, String)>{
    'test/helpers/cels_parked_cold.dart': (1, 'the helper'),
    'test/services/a_cel_thaws_ahead_off_the_ui_thread_test.dart': (
      2,
      'parks bytes no cel encodes to — ones that will not decode, and the '
          'read here refusing them too',
    ),
    'test/services/brush_frame_store_400cut_test.dart': (
      1,
      'times the landing of 400 blobs alone — the encode has a stopwatch of '
          'its own',
    ),
  };

  /// Each entrance, the helper that owns it, and its ledger.
  const families = [
    (
      call: 'restoreFromFile(',
      helper: 'keepInAFile(store, {key: surface})',
      ledger: keptLedger,
    ),
    (
      call: 'restoreBaked(',
      helper: 'parkCold(store, {key: surface})',
      ledger: coldLedger,
    ),
  ];

  /// How many times each file under [root] — itself a folder named `test` —
  /// makes [call], for the files that do, by their path from `test/` on.
  ///
  /// ⛔THE WALK IS NOT WRITTEN HERE: `dartFilesUnder` is the one walk every
  /// source scan asks, and it fails on a folder that is not there.
  Map<String, int> callsUnder(String root, String call) {
    final from = root.replaceAll(r'\', '/').length + 1;
    final calls = <String, int>{};
    for (final file in dartFilesUnder(root)) {
      final path = 'test/${file.path.replaceAll(r'\', '/').substring(from)}';
      if (path == itself) {
        continue;
      }
      final count = call.allMatches(file.readAsStringSync()).length;
      if (count > 0) {
        calls[path] = count;
      }
    }
    return calls;
  }

  /// Fails unless [calls] are as many as [allowed] says, file by file — a
  /// copy beside a counted call is one more, and a call that went to the
  /// helper is one fewer.
  void expectAsLedgered(
    Map<String, int> calls,
    Map<String, (int, String)> allowed, {
    required String helper,
  }) => expectCountsMatchLedger(
    calls,
    {
      for (final MapEntry(key: path, value: (count, _)) in allowed.entries)
        path: count,
    },
    grew: 'keep the cel with $helper — it answers what it handed the store, '
        'for a test that needs it',
    paidOff: 'a call that went to the helper takes its line out of the '
        'ledger, so the ceiling never stands above what is there',
  );

  for (final (:call, :helper, :ledger) in families) {
    test('a test reaches $call through $helper, or the ledger says why it '
        'calls the store itself — exactly as many times as it says', () {
      expectAsLedgered(callsUnder('test', call), ledger, helper: helper);
    });
  }

  test('the scan sees what it forbids, each entrance on its own, and lets '
      'through only what the ledger counts', () {
    final planted = Directory.systemTemp.createTempSync('kept-cel-ratchet');
    deleteAfterSessionEnds(planted);
    final folder = Directory('${planted.path}/test')..createSync();
    File('${folder.path}/kept_test.dart').writeAsStringSync(
      'void main() {\n'
      '  keepInAFile(store, {key: surface});\n'
      '  parkCold(store, {key: surface});\n'
      '}\n',
    );
    File('${folder.path}/by_hand_test.dart').writeAsStringSync(
      'void main() {\n'
      '  store.restoreFromFile({key: ref});\n'
      '  other.restoreFromFile(const {});\n'
      '  store.restoreBaked({key: blob});\n'
      '}\n',
    );

    final calls = callsUnder(folder.path, 'restoreFromFile(');
    expect(calls, {'test/by_hand_test.dart': 2});
    expect(
      callsUnder(folder.path, 'restoreBaked('),
      {'test/by_hand_test.dart': 1},
      reason: 'each entrance is counted on its own — the other one in the '
          'same file is no part of its count',
    );
    void asLedgered(Map<String, (int, String)> allowed) =>
        expectAsLedgered(calls, allowed, helper: 'keepInAFile');
    final overBy = throwsA(
      isA<TestFailure>().having(
        (failure) => failure.message,
        'message',
        contains('test/by_hand_test.dart: found 2'),
      ),
    );
    expect(
      () => asLedgered(const {}),
      overBy,
      reason: 'the scan reads files and counts the call, so an empty answer '
          'above means there is none',
    );
    expect(
      () => asLedgered(const {'test/by_hand_test.dart': (1, 'one')}),
      overBy,
      reason: 'a copy beside a counted call is one more than the ledger says',
    );
    asLedgered(const {'test/by_hand_test.dart': (2, 'two')});
  });
}
