import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/affected_tests.dart';
import '../../tool/test_seconds.dart';

/// 관제 2027-01-02: a gate ended 「FAILED — batch(es) 1, 2 of 5」 with four
/// files still red among the thirty-three asked again. Two were read, the rest
/// taken for the crowd's, and a real red cost the night an hour.
void main() {
  const root = 'C:/repo';

  /// A report of [tests], each in the file it names: its events as the `json`
  /// reporter writes them.
  String reportOf(
    List<({String file, String name, String? error, String? print})> tests,
  ) => [
    for (final (i, test) in tests.indexed) ...[
      {
        'type': 'suite',
        'time': i * 10,
        'suite': {'id': i, 'path': '$root/${test.file}'},
      },
      {
        'type': 'testStart',
        'time': i * 10 + 1,
        'test': {'id': i, 'name': test.name, 'suiteID': i},
      },
      if (test.print case final said?)
        {'type': 'print', 'time': i * 10 + 2, 'testID': i, 'message': said},
      if (test.error case final error?)
        {'type': 'error', 'time': i * 10 + 3, 'testID': i, 'error': error},
      {
        'type': 'testDone',
        'time': i * 10 + 4,
        'testID': i,
        'result': test.error == null ? 'success' : 'failure',
      },
    ],
    {'type': 'done', 'time': 999, 'success': false},
  ].map(jsonEncode).join('\n');

  test('a red file is told with its first red test and the first of its '
      'reason, on one line', () {
    final words = redWords(
      reportOf([
        (file: 'test/a_test.dart', name: 'holds', error: null, print: null),
        (
          file: 'test/b_test.dart',
          name: 'no record is asked',
          error: "Expected: empty\n  Actual: ['lib/x.dart:111']\n\nmore",
          print: null,
        ),
        (
          file: 'test/b_test.dart',
          name: 'red after it',
          error: 'late',
          print: null,
        ),
      ]),
      root: root,
    );
    const first =
        "no record is asked — Expected: empty Actual: ['lib/x.dart:111']";
    expect(whyRed(words), {'test/b_test.dart': first});
    expect(
      words,
      {
        'test/b_test.dart': [first, 'red after it — late'],
      },
      reason: 'and every red test of it is known, for master to be asked',
    );
    expect(
      wordsRead(wordsSaid(words)),
      {
        'test/b_test.dart': {first, 'red after it — late'},
      },
      reason: 'what one run writes another reads',
    );
  });

  test("a widget test's is what flutter wrote out, and not 「see above」", () {
    final words = redWords(
      reportOf([
        (
          file: 'test/c_test.dart',
          name: 'test/c_test.dart it comes',
          error: 'Test failed. See exception logs above.\nThe test '
              'description was: it comes',
          print: '══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞══\n'
              'The following TimeoutException was thrown while running async '
              'test code:\nTimeoutException after 0:01:00: never came\n\n'
              'When the exception was thrown, this was the stack:',
        ),
      ]),
      root: root,
    );
    expect(whyRed(words), {
      'test/c_test.dart':
          'it comes — TimeoutException after 0:01:00: never came',
    });
  });

  test('a run ends on each file whose red holds the verdict back, and no '
      'other', () {
    final lines = redsAtTheEnd(
      [
        (path: 'test/b_test.dart', ms: 1, green: false),
        (path: 'test/green_test.dart', ms: 1, green: true),
        (path: 'test/flaky_test.dart', ms: 1, green: false),
        (path: 'test/a_test.dart', ms: null, green: null),
      ],
      (file) => file == 'test/flaky_test.dart',
      {'test/b_test.dart': 'holds — Expected: true'},
    );
    expect(lines, [
      startsWith('RED test/a_test.dart · the report says nothing of it'),
      'RED test/b_test.dart · holds — Expected: true',
    ]);
  });
}
