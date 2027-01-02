@TestOn('vm')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/process_tree.dart' show classFor, runAtIdle;

/// 🗣️유저 2026-09-24 「PC 굳히지 말 것」: every suite `affected_tests` and
/// `test_queue` launch runs at Idle, however the tool itself was launched.
/// 🔬2026-10-15: two runs started straight from a shell, at Normal, starved
/// the user's release build of its AOT compile for five minutes. 2026-12-25:
/// a suite given to the line by hand ran at Normal beside the Idle ones.
///
/// Windows gives an Idle parent's class to everything it launches, so the
/// tool lowering ITSELF before it launches anything is the whole of it.
/// ⛔Not pinned by launching the tool: no test spawns a process
/// (`tests_do_not_race_the_code_test`). What the asking does is pinned here
/// on the test's own process, and where each asks is read off its source.
void main() {
  test('a process that asks runs at the class it is due from then on', () {
    // Off that class first: this suite is run at it already, and a call
    // that asks for nothing would pass. ↩️It expected Idle, whoever ran it:
    // under a land, which runs its gates one class up, that was red by
    // itself (2027-01-01). Which class is due when is pinned in
    // `a_whole_run_says_why_and_a_big_one_is_bundled_test`.
    const idle = 0x40;
    const belowNormal = 0x4000;
    final due = classFor(Platform.environment);
    final other = due == idle ? belowNormal : idle;
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final classOf = kernel32
        .lookupFunction<Uint32 Function(IntPtr), int Function(int)>(
          'GetPriorityClass',
        );
    kernel32
        .lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>(
          'SetPriorityClass',
        )(-1, other);
    expect(classOf(-1), other, reason: 'off the class it is due');

    expect(runAtIdle(), isTrue);
    expect(classOf(-1), due, reason: 'the class it is due');
  }, testOn: 'windows');

  for (final (tool, first, why) in [
    (
      'tool/affected_tests.dart',
      '_repoRoot()',
      'git is the first process the tool starts, and every suite comes '
          'after it',
    ),
    (
      'tool/test_queue.dart',
      'await inTurn(',
      'what the line is given is started in its turn',
    ),
  ]) {
    test('🚨$tool asks it for itself, before the first process it starts', () {
      final source = File(tool).readAsStringSync();
      final start = source.indexOf('Future<void> main(');
      final firstProcess = source.indexOf(first, start);
      expect(start, isNonNegative);
      expect(firstProcess, greaterThan(start));
      expect(
        source.substring(start, firstProcess),
        contains('\n  runAtIdle();'),
        reason: why,
      );
    });
  }
}
