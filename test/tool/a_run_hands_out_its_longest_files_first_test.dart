@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/test_seconds.dart';
import '../helpers/dart_sources.dart';

/// 🆕2026-10-18 (card tests-crowd-the-machine): a batch ends when its
/// slowest file ends, so `affected_tests` hands its files out longest first,
/// by the times this machine's earlier runs left — 60 timeline files at four
/// at a time took 205s where their work was 174s a slot, because the 75s
/// file started near the end and ran alone.
void main() {
  group('longest first', () {
    test('the longer a file took, the earlier it goes', () {
      expect(
        longestFirst(
          ['a_test.dart', 'b_test.dart', 'c_test.dart'],
          {'a_test.dart': 10, 'b_test.dart': 75000, 'c_test.dart': 4000},
        ),
        ['b_test.dart', 'c_test.dart', 'a_test.dart'],
      );
    });

    test('a file never timed goes ahead of every timed one', () {
      expect(
        longestFirst(['a_test.dart', 'new_test.dart'], {'a_test.dart': 9}),
        ['new_test.dart', 'a_test.dart'],
      );
    });

    test('equal times keep the order they came in', () {
      expect(
        longestFirst(['z_test.dart', 'a_test.dart'], const {}),
        ['z_test.dart', 'a_test.dart'],
      );
    });
  });

  /// 🆕10-20 (유저 tests-crowd-the-machine-Q6 「전부」): a batch is how long
  /// the machine's line goes without deciding again, so a run is cut into
  /// batches of minutes of work, not of whatever the command line holds.
  group('batches of minutes', () {
    test('the work of files is what each took, ten seconds for one never '
        'timed', () {
      expect(workOf(['a', 'b'], {'a': 1500, 'b': 2600}), 4);
      expect(workOf(['a', 'new'], {'a': 1500}), 11);
      expect(workOf(const [], const {}), 0);
    });

    test('and the longest of them, counted the same way', () {
      expect(longestOf(['a', 'b'], {'a': 1500, 'b': 2600}), 2);
      expect(longestOf(['a', 'new'], {'a': 1500}), 10);
      expect(longestOf(['a', 'new'], {'a': 15000}), 15);
      expect(longestOf(const [], const {}), 0);
    });

    test('a batch is as near the work asked as a whole number of them comes',
        () {
      final files = [for (var i = 0; i < 14; i++) 'f$i'];
      List<int> cut(int work) => [
        for (final batch in timedBatches(files, const {}, work: work))
          batch.length,
      ];
      // Fourteen files of ten seconds. ↩️Work for one batch and two fifths
      // went as two, each seven tenths full.
      expect(cut(100), [14]);
      expect(cut(90), [7, 7]);
      expect(cut(1000), [14]);
    });

    test('files are dealt longest first to the batch that holds least, in '
        'as many batches as their work needs', () {
      final known = {
        'a': 50000, 'b': 40000, 'c': 30000, 'd': 20000, 'e': 10000, //
      };
      // 150s of work in batches of 100s: two, of 80s and 70s.
      expect(timedBatches(['e', 'd', 'c', 'b', 'a'], known, work: 100), [
        ['a', 'd', 'e'],
        ['b', 'c'],
      ]);
      // A file never timed goes first, and weighs ten seconds.
      expect(
        timedBatches(['b', 'a', 'new'], {'a': 25000, 'b': 5000}, work: 20),
        [
          ['new', 'b'],
          ['a'],
        ],
      );
    });

    test('work that fits one batch is one batch, and no files are none', () {
      expect(
        timedBatches(['a', 'b'], {'a': 1000, 'b': 2000}, work: 100),
        [
          ['b', 'a'],
        ],
      );
      expect(timedBatches(const [], const {}, work: 100), isEmpty);
    });

    test('a batch past what fits is cut again, into more', () {
      expect(
        timedBatches(
          ['a', 'b', 'c', 'd'],
          {'a': 1000, 'b': 1000, 'c': 1000, 'd': 1000},
          work: 100,
          fits: (batch) => batch.length <= 2,
        ),
        [
          ['a', 'c'],
          ['b', 'd'],
        ],
      );
    });

    test('⛔a file past what fits still goes, alone', () {
      expect(
        timedBatches(['a', 'b'], const {}, work: 100, fits: (_) => false),
        [
          ['a'],
          ['b'],
        ],
      );
    });
  });

  group("a batch's report", () {
    String event(Map<String, Object> e) => jsonEncode(e);
    const root = r'C:\repo\lane';

    test('a file takes from its loading to its last test, keyed from the '
        'root with /', () {
      final report = [
        event({
          'type': 'suite',
          'suite': {'id': 0, 'path': r'C:\repo\lane\test\ui\a_test.dart'},
          'time': 5,
        }),
        event({
          'type': 'testStart',
          'test': {'id': 1, 'suiteID': 0, 'name': 'loading a_test.dart'},
          'time': 100,
        }),
        event({'type': 'testDone', 'testID': 1, 'time': 900}),
        event({
          'type': 'testStart',
          'test': {'id': 2, 'suiteID': 0, 'name': 'it draws'},
          'time': 900,
        }),
        event({'type': 'testDone', 'testID': 2, 'time': 4100}),
        'not json at all',
      ].join('\n');
      expect(timesOf(suiteRuns(report, root: root)), {
        'test/ui/a_test.dart': 4000,
      });
    });

    test("a root spelled in another case is the same root — Windows' drive "
        'letter', () {
      final report = [
        event({
          'type': 'suite',
          'suite': {'id': 0, 'path': r'C:\repo\lane\test\a_test.dart'},
          'time': 0,
        }),
        event({
          'type': 'testStart',
          'test': {'id': 1, 'suiteID': 0, 'name': 'it draws'},
          'time': 10,
        }),
        event({'type': 'testDone', 'testID': 1, 'time': 30}),
      ].join('\n');
      expect(timesOf(suiteRuns(report, root: r'c:\repo\lane')), {
        'test/a_test.dart': 20,
      });
    });

    test('⛔a file that never started a test has no time', () {
      final report = event({
        'type': 'suite',
        'suite': {'id': 0, 'path': r'C:\repo\lane\test\b_test.dart'},
        'time': 5,
      });
      expect(timesOf(suiteRuns(report, root: root)), isEmpty);
    });
  });

  group('the record', () {
    test('reads what it writes, sorted, and skips a line that is not one', () {
      final text = writePairs({'b_test.dart': 2, 'a_test.dart': 1});
      expect(text, 'a_test.dart\t1\nb_test.dart\t2\n');
      expect(readTimes('${text}half a line\nc_test.dart\tx\n'), {
        'a_test.dart': 1,
        'b_test.dart': 2,
      });
    });

    test('a file measured again keeps the mean of the two', () {
      expect(
        merged({'a_test.dart': 1000, 'b_test.dart': 7}, {'a_test.dart': 3000}),
        {'a_test.dart': 2000, 'b_test.dart': 7},
      );
      expect(merged(const {}, {'n_test.dart': 5}), {'n_test.dart': 5});
    });
  });

  group("the machine's folder", () {
    test("Windows' local app data, else the cache folder, else none", () {
      expect(
        machineCacheFolder({'LOCALAPPDATA': r'C:\Users\u\AppData\Local'}),
        'C:/Users/u/AppData/Local/anicel',
      );
      expect(
        machineCacheFolder({'XDG_CACHE_HOME': '/c', 'HOME': '/h'}),
        '/c/anicel',
      );
      expect(machineCacheFolder({'HOME': '/h'}), '/h/.cache/anicel');
      expect(machineCacheFolder(const {}), isNull);
    });

    test('⛔the same folder as the shell\'s one spelling of it', () {
      // Two spellings of one place (this file and the shell's): change both
      // or neither.
      final shell = File('tool/machine_folder.sh').readAsStringSync();
      expect(shell, contains(r'MACHINE_FOLDER="${LOCALAPPDATA//\\//}/anicel"'));
      expect(
        shell,
        contains(r'MACHINE_FOLDER="${XDG_CACHE_HOME:-$HOME/.cache}/anicel"'),
      );
    });

    test('⛔which the launcher builds its exes under, and the lanes keep '
        'their crate greens in — no shell spells it again', () {
      final launcher = File('tool/run.sh').readAsStringSync();
      expect(launcher, contains(r'. "$TOOL_DIR/machine_folder.sh"'));
      expect(launcher, contains(r'CACHE="$MACHINE_FOLDER/tools"'));
      final lanes = File('tool/lane.sh').readAsStringSync();
      expect(lanes, contains(r'. "$ROOT/tool/machine_folder.sh"'));
      final spelt = [
        for (final file in filesUnder('tool'))
          if (file.path.endsWith('.sh') &&
              !file.path.endsWith('machine_folder.sh') &&
              file.readAsStringSync().contains(
                RegExp(r'\$\{?LOCALAPPDATA[^\n]*/anicel'),
              ))
            file.path,
      ];
      expect(spelt, isEmpty);
    });
  });
}
