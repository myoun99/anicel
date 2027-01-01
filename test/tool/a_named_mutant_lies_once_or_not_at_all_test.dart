@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/mutation_run.dart' show Verdict;
import '../../tool/named_mutants.dart';
import '../../tool/test_queue.dart' show kOutgrewMemory, kTimedOut;

/// `tool/named_mutants.dart`, by what it decides: which words of a set are a
/// mutant, where one lies, and what a run's end says of it. ⚠️The runs
/// themselves stand in the machine's line, which no test may.
void main() {
  Map<String, Object?> mutant({
    String name = 'one',
    Object? from = 'close();',
    Object? to = '',
    Object? tests,
  }) => {
    'name': name,
    'file': 'lib/door.dart',
    'from': from,
    'to': to,
    'tests': ?tests,
  };

  String set(List<Object?> mutants, {Object? tests = const ['test/a_test.dart']}) =>
      jsonEncode({'tests': tests, 'mutants': mutants});

  group('a set', () {
    test('words of several lines are the list of them, and the tests are the '
        "set's where the mutant names none of its own", () {
      final [one, two] = mutantsOf(
        set([
          mutant(from: ['a', 'b', ''], to: ['c', '']),
          mutant(name: 'two', tests: ['test/b_test.dart']),
        ]),
      );
      expect(one.from, 'a\nb\n');
      expect(one.to, 'c\n');
      expect(one.tests, ['test/a_test.dart']);
      expect(two.tests, ['test/b_test.dart']);
    });

    test('⛔one that would prove nothing is refused: no tests, no words, '
        'words that change nothing, a name twice', () {
      void refused(String json, String why) => expect(
        () => mutantsOf(json),
        throwsA(
          isA<FormatException>().having((e) => e.message, 'why', contains(why)),
        ),
      );
      refused(set([mutant()], tests: null), 'no tests');
      refused(set([mutant()], tests: const <String>[]), 'no tests');
      refused(set([mutant(from: '')]), 'words "from" and "to"');
      refused(set([mutant(to: null)]), 'words "from" and "to"');
      refused(set([mutant(to: 'close();')]), 'changes nothing');
      refused(set([mutant(), mutant()]), 'two mutants');
      refused('{}', 'no list');
    });

    test('🚨one that removes a folder whole is refused, and so is one that '
        'takes away the folder made for it', () {
      // 2027-01-01: a mutant was to put the first of these in tool/run.sh,
      // which this tool runs for real.
      for (final to in [
        r'rm -rf "$LOCALAPPDATA"',
        r'Remove-Item $d -Recurse',
        // In two, for the structure test that reads every delete of a test.
        'folder.deleteSync(' 'recursive: true);',
        r'find "$X" -type f -delete',
      ]) {
        expect(
          () => mutantsOf(set([mutant(to: to)])),
          throwsFormatException,
          reason: to,
        );
      }
      const makes = r'own=$(mktemp -d)';
      expect(
        () => mutantsOf(set([mutant(from: makes, to: r'own=$HOME')])),
        throwsFormatException,
      );
      expect(mutantsOf(set([mutant(from: makes, to: '$makes;')])), hasLength(1));
      expect(mutantsOf(set([mutant(to: r'rm -f "$one"')])), hasLength(1));
    });
  });

  group('where it lies', () {
    final [one] = mutantsOf(set([mutant(from: ['a();', 'b();'], to: 'b();')]));

    test('in the line ends its file has', () {
      expect(laidIn('x\na();\nb();\ny\n', one), 'x\nb();\ny\n');
      expect(laidIn('x\r\na();\r\nb();\r\ny\r\n', one), 'x\r\nb();\r\ny\r\n');
    });

    test('⛔nowhere where its words are not there, or are there twice', () {
      expect(laidIn('x\na();\ny\n', one), isNull);
      expect(laidIn('a();\nb();\na();\nb();\n', one), isNull);
    });
  });

  group("what a run's end says", () {
    test('⛔a run cut for its time or its memory is no kill', () {
      const red = '00:03 +1 -1: test/a_test.dart: x [E]';
      expect(verdictOf(exitCode: 1, output: red), Verdict.killed);
      for (final cut in [kTimedOut, kOutgrewMemory]) {
        expect(verdictOf(exitCode: cut, output: red), Verdict.timeout);
      }
      expect(verdictOf(exitCode: 0, output: ''), Verdict.survived);
      expect(
        verdictOf(exitCode: 1, output: 'Failed to load "a_test.dart"'),
        Verdict.unbuilt,
      );
    });

    test('names the tests that went red, each once, without the path', () {
      expect(
        redTestsIn(
          '00:01 +0: C:/x/test/a_test.dart: a door shuts\r'
          '00:03 +1 -1: C:/x/test/a_test.dart: a door shuts [E]\r\n'
          '  Expected: true\r\n'
          '00:04 +1 -2: a window: opens [E]\r\n'
          '00:09 +1 -2: C:/x/test/a_test.dart: a door shuts [E]\n'
          '00:09 +1 -2: Some tests failed.\n',
        ),
        ['a door shuts', 'a window: opens'],
      );
    });
  });

  test('🚨each mutant stands in the line by itself, as a flutter test', () {
    final source = File('tool/named_mutants.dart').readAsStringSync();
    expect(source, contains("'test_queue',"));
    expect(source, contains("'flutter',"));
  });
}
