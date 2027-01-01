@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/affected_tests.dart' show bundleFor;
import '../../tool/process_tree.dart' show classFor, kLandsTurn;
import '../../tool/test_results.dart';
import '../../tool/whole_run.dart';
import '../helpers/temp_dir.dart';

/// 🗣️유저 2027-01-01 「착지때문에 계속 병목발생하고있으니까 … 최대한 다
/// 도구로 강제하고싶어」 (관제's law, card bundles-leave-by-the-clock): what
/// a lane may start, how a run compiles, which greens answer it, and the
/// class a landing runs at.
void main() {
  group('🚨a whole run is refused until the one who asks writes why', () {
    List<String> structure(int count) => [
      for (var i = 0; i < count; i++) 'test/architecture/a${i}_test.dart',
    ];

    test('the structure tests are whole from a hundred on, and a flag that '
        'asks for everything is whole by itself', () {
      expect(wholeBecause(structure(99)), isNull);
      expect(wholeBecause(structure(100)), contains('100'));
      expect(wholeBecause(const ['test/a_test.dart'], asked: '--all'), '--all');
    });

    test('a reason opens it, a word of nothing does not, and GitHub is never '
        'asked', () {
      expect(wholeRunRefusal(null, const {}), isNull);
      final said = wholeRunRefusal('--all', const {})!;
      expect(said, allOf(contains('--all'), contains(kWholeReason)));
      expect(wholeRunRefusal('--all', {kWholeReason: ' ok '}), isNotNull);
      expect(wholeRunRefusal('--all', {kWholeReason: '묶음 끝 325ce3'}), isNull);
      expect(wholeRunRefusal('--all', {'GITHUB_ACTIONS': 'true'}), isNull);
    });

    test('the reason is kept, a line a run', () {
      final folder = Directory.systemTemp.createTempSync('whole_fx');
      addTearDown(() => deleteTempQuietly(folder));
      final machine = {
        'LOCALAPPDATA': folder.path,
        'HOME': folder.path,
        'XDG_CACHE_HOME': folder.path,
        kWholeReason: '묶음 끝 325ce3',
      };
      keepWholeReason(null, machine);
      keepWholeReason('--all', machine);
      final kept = folder
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith(kWholeRuns))
          .single
          .readAsLinesSync();
      expect(kept, hasLength(1));
      expect(kept.single, endsWith('\t--all\t묶음 끝 325ce3'));
    });

    test('⚠️the engine\'s own door says the same: one variable, one record, '
        'one length', () {
      final shell = File('tool/whole_run.sh').readAsStringSync();
      expect(shell, contains('\${$kWholeReason:-}'));
      expect(shell, contains('/$kWholeRuns'));
      expect(shell, contains('-ge $kLeastReason ]'));
    });
  });

  test('🚨a run of more files than one bundle holds is bundled unasked, and '
      'a small one tells of each file alone', () {
    expect(bundleFor(const [], 10), isNull);
    expect(bundleFor(const [], 11), (reversed: false));
    expect(bundleFor(const ['--bundle'], 2), (reversed: false));
    expect(bundleFor(const ['--no-bundle'], 300), isNull);
    expect(bundleFor(const ['--bundle-reversed'], 2), (reversed: true));
  });

  test('🚨a landing that holds its turn runs above Idle, and nothing else '
      'does', () {
    const idle = 0x40;
    const belowNormal = 0x4000;
    expect(classFor(const {}), idle);
    expect(classFor(const {kLandsTurn: ''}), idle);
    expect(classFor(const {kLandsTurn: 'C:/turn'}), belowNormal);
    final shell = File('tool/at_idle.sh').readAsStringSync();
    expect(shell, contains('\${$kLandsTurn:-}'), reason: 'and the shells');
  }, testOn: 'windows');

  // 관제 2026-11-20, the fake green: a file that leans on what the one before
  // it left is green in a bundle and red alone.
  test('🚨a green seen in a bundle answers a bundled run and no other', () {
    final folder = Directory.systemTemp.createTempSync('company_fx');
    addTearDown(() => deleteTempQuietly(folder));
    const file = 'test/tool/a_whole_run_says_why_and_a_big_one_is_bundled_'
        'test.dart';
    final cache = ResultCache.open(
      Directory.current.path,
      {
        ...Platform.environment,
        'LOCALAPPDATA': folder.path,
        'HOME': folder.path,
        'XDG_CACHE_HOME': folder.path,
      },
      const {},
      unread: (what) => fail('$what was not read'),
    )!;
    const files = [file];
    cache.keep(const [(path: file, ms: 1, green: true)], bundled: true);
    expect(cache.stillGreenAmong(files), isEmpty);
    expect(cache.stillGreenAmong(files, bundled: true), {file});
    cache.keep(const [(path: file, ms: 1, green: true)]);
    expect(cache.stillGreenAmong(files), {file});
    cache.keep(const [(path: file, ms: 1, green: false)], bundled: true);
    expect(
      cache.stillGreenAmong(files),
      {file},
      reason: 'red in company says nothing of the file alone',
    );
  });
}
