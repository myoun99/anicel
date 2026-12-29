@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/affected_tests.dart' show codeSaid, endsSaid;
import '../../tool/process_tree.dart';
import '../helpers/poll_until.dart';

ProcessRow row(
  int pid, {
  int parent = 100,
  int born = 1,
  String name = 'flutter_tester.exe',
}) => (
  pid: pid,
  parent: parent,
  born: born,
  name: name,
  bytes: 0,
  cpu: 0,
  priority: 0,
);

/// Processes that end when a test says so, and what is held of them.
class Machine {
  Machine(this.table);

  List<ProcessRow> table;
  final codes = <int, int>{};
  final taken = <int>[];
  final letGo = <int>[];

  late final EndWatch watch = EndWatch(
    100,
    read: () => table,
    hold: (pid) {
      taken.add(pid);
      return (exitCode: () => codes[pid], letGo: () => letGo.add(pid));
    },
    every: const Duration(days: 1),
  );
}

/// Card a-tester-that-vanishes-leaves-its-exit-code: twice a tester was gone
/// in the middle of a test and nothing said how it had ended — `flutter test`
/// drops the code on Windows, and the batch's files were not to be had after.
void main() {
  final root = row(100, parent: 1, name: 'dart.exe');

  group('the watch', () {
    test('🚨tells the tester that ended by itself, by the code it left, from '
        'those the runner ended', () {
      final machine = Machine([root, row(300), row(301), row(302)]);
      machine.watch.look();
      machine
        ..table = [root]
        ..codes.addAll({300: -1, 301: -1073741819, 302: 0});

      final ends = machine.watch.stop();

      expect(ends.seen, 3);
      expect(
        [for (final end in ends.byThemselves) (end.pid, end.code)],
        [(301, -1073741819), (302, 0)],
      );
    });

    test('holds the run\'s own testers alone, each once, and lets go of each '
        'once', () {
      final machine = Machine([
        root,
        row(200, name: 'dartaotruntime.exe'),
        row(300, parent: 200),
        row(500, parent: 1),
      ]);
      machine.watch
        ..look()
        ..look();
      expect(machine.taken, [300]);
      expect(machine.letGo, isEmpty);

      machine.codes[300] = -1;
      machine.watch.look();
      expect(machine.letGo, [300]);

      machine.table = [root];
      expect(machine.watch.stop().seen, 1);
      expect(machine.letGo, [300]);
    });

    test('a number come round again is another tester', () {
      final machine = Machine([root, row(300)]);
      machine.watch.look();
      machine.codes[300] = -1;
      machine.watch.look();
      machine
        ..codes.remove(300)
        ..table = [root, row(300, born: 9)];
      machine.watch.look();
      machine
        ..table = [root]
        ..codes[300] = 0;

      final ends = machine.watch.stop();
      expect(ends.seen, 2);
      expect(ends.byThemselves.single.code, 0);
    });

    test('one that runs still as the watch stops ended in no way, and is let '
        'go of', () {
      final machine = Machine([root, row(300)]);
      machine.watch.look();

      final ends = machine.watch.stop();

      expect(ends.seen, 0);
      expect(ends.byThemselves, isEmpty);
      expect(machine.letGo, [300]);
    });

    test('one that cannot be held is not seen, and is asked for again', () {
      var asked = 0;
      final watch = EndWatch(
        100,
        read: () => [root, row(300)],
        hold: (_) {
          asked += 1;
          return null;
        },
        every: const Duration(days: 1),
      );
      watch
        ..look()
        ..look();
      expect(asked, 2);
      expect(watch.stop().seen, 0);
    });

    test('it looks by itself', () async {
      var looks = 0;
      final watch = EndWatch(
        100,
        read: () {
          looks += 1;
          return const [];
        },
        every: const Duration(milliseconds: 1),
      );
      addTearDown(watch.stop);
      expect(await pollUntil(() => looks > 1), isTrue);
    });
  });

  // ⛔How one ends is not asked here: that takes a process to end, and a test
  // starts none (tests_do_not_race_the_code_test). holdProcess says what was
  // measured.
  test('a process that runs still says nothing', () {
    final held = holdProcess(pid)!;
    addTearDown(held.letGo);
    expect(held.exitCode(), isNull);
  }, skip: Platform.isWindows ? false : 'flutter says it itself off Windows');

  group('what is said', () {
    final at = DateTime(2026, 12, 27, 12, 32, 55);
    final vanished = (pid: 301, code: -1073741819, at: at);

    test('🚨the code, the number, the moment, and every file of the batch', () {
      expect(
        endsSaid(
          (seen: 3, byThemselves: [vanished]),
          ['test/a_test.dart', 'test/b_test.dart', 'test/c_test.dart'],
          1,
        ),
        '3 tester(s) seen to end — 🚨pid 301 ended by itself with 0xc0000005, '
        'seen 12:32:55 — its 3 file(s): '
        'test/a_test.dart test/b_test.dart test/c_test.dart',
      );
    });

    test('a red batch says its files, with every tester well', () {
      expect(
        endsSaid((seen: 1, byThemselves: []), ['test/a_test.dart'], 1),
        '1 tester(s) seen to end — its 1 file(s): test/a_test.dart',
      );
    });

    test('a tester that ended by itself is said of a green batch too', () {
      expect(
        endsSaid((seen: 1, byThemselves: [vanished]), ['test/a_test.dart'], 0),
        contains('0xc0000005'),
      );
    });

    test('nothing, of a batch that ended well', () {
      expect(
        endsSaid((seen: 98, byThemselves: []), ['test/a_test.dart'], 0),
        isNull,
      );
    });

    test('a small code is said as it is', () {
      expect(codeSaid(0), '0');
      expect(codeSaid(259), '259');
      expect(codeSaid(-1), '-1');
    });
  });

  test('every batch is watched and says it — where they are said', () {
    final source = File('tool/affected_tests.dart').readAsStringSync();
    expect(source, contains('final ends = EndWatch(process.pid);'));
    expect(source, contains('final ended = ends.stop();'));
    expect(source, contains('ends: ended,'));
    expect(source, contains('endsSaid(result.ends, batch, result.exitCode)'));
    expect(
      source,
      contains(r"if (ends != null) _report('batch ${i + 1}: $ends');"),
    );
    // The wide check runs its batches through the same tool.
    expect(
      File('tool/master_check.dart').readAsStringSync(),
      contains("'affected_tests', kWideCheckStandsFirst"),
    );
  });
}
