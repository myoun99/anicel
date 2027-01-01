import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/apple_answer.dart';

/// Card the-rounds-apple-tests-run-on-the-users-mac (🗣️유저 2026-12-29 「깃
/// 맥 6개제한때문에 기다리는거라던가 그런거 해결안되나」): the steps a round
/// asked of GitHub's Mac are asked of the user's, whose green the builds take
/// — of the very files it ran, and of every step.
void main() {
  const tree = '1111111111111111111111111111111111111111';
  const other = '2222222222222222222222222222222222222222';

  Map<String, dynamic> told(
    String word, {
    String of = tree,
    String rest = ' steps=6/6 files=501 · ✅ mac 28s',
  }) => {'id': 'a-card', 'note': 'apple-tests $word tree=$of commit=abc$rest'};

  AppleAnswer answerOf(List<Map<String, dynamic>> records) =>
      appleAnswerOf(records, tree: tree, files: 501).answer;

  test('a green of these files is a green', () {
    expect(
      answerOf([told('begun', rest: ''), told('green')]),
      AppleAnswer.green,
    );
  });

  test('what was told last is what holds', () {
    expect(answerOf([told('red'), told('begun')]), AppleAnswer.begun);
    expect(answerOf([told('green'), told('red')]), AppleAnswer.red);
    expect(
      answerOf([told('begun'), told('unmeasured')]),
      AppleAnswer.unmeasured,
    );
  });

  test('another tree answers nothing for this one, nor does a line that '
      'only speaks of it', () {
    expect(answerOf([]), AppleAnswer.nothing);
    expect(answerOf([told('green', of: other)]), AppleAnswer.nothing);
    expect(
      answerOf([
        {'id': 'a-card', 'note': '관제: apple-tests green tree=$tree steps=6/6 '},
        {'id': 'a-card', 'at': '완료'},
      ]),
      AppleAnswer.nothing,
    );
  });

  test('a green with a step not passed, or over other test files than the '
      'commit has, is none', () {
    for (final rest in [
      ' steps=5/6 files=501 · ',
      ' steps=0/0 files=501 · ',
      ' files=501 · ',
      ' steps=6/6 files=500 · ',
      ' steps=6/6 · ',
    ]) {
      expect(
        answerOf([told('green', rest: rest)]),
        AppleAnswer.unmeasured,
        reason: rest,
      );
    }
  });

  test('each answer ends the tool its own way', () {
    final codes = {for (final answer in AppleAnswer.values) answer.code};
    expect(codes, hasLength(AppleAnswer.values.length));
    expect(codes, isNot(contains(2)), reason: 'could not ask');
    expect(AppleAnswer.green.code, 0);
  });

  test('the board\'s lines are read one by one, and a picture\'s is none', () {
    expect(
      recordsIn(
        '{"id":"a"}\n\n{"id":"b"}\n📎 /shot/a-1798559227023.png\n',
      ).map((one) => one['id']),
      ['a', 'b'],
    );
  });

  test('🚨the board\'s own answer, as it stood with pictures on it', () {
    // Its words, 2027-01-02 02:24: the tool died on the last two lines.
    const said =
        '{"id":"bundles-leave-by-the-clock","from":"검증/맥","to":"관제",'
        '"note":"apple-tests green '
        'tree=d0a219d4f747bf73b1e4490106599deced142a0f '
        'commit=b7deefac5fe631054d78835aee4160f00d9c1e45 steps=6/6 files=529 '
        '· ✅ mac 75s · ✅ ipad 82s · ✅ names 21s · ✅ oldest 268s · ✅ pen '
        '57s · ✅ engine 859s · left out: points_through_a_busy_app · Xcode '
        '27.3 Build version 27C47  · macOS 27.2  · rustc 1.99.1 (58cf8f9c3 '
        '2026-10-13) ","ts":"2027-01-02T02:24:20.972024"}\n'
        '{"id":"bundles-leave-by-the-clock","at":"읽음",'
        '"ref":"2027-01-02T02:24:20.972024","from":"관제",'
        '"ts":"2027-01-02T02:24:41.301658"}\n'
        '📎 /shot/a-plugin-may-draw-with-floats-and-the-devices-limits-'
        '1798596010203.png\n'
        '📎 /shot/the-tablets-have-a-screen-beneath-too-1798185673918.png\n';
    final records = recordsIn(said).toList();
    expect(
      appleAnswerOf(
        records,
        tree: 'd0a219d4f747bf73b1e4490106599deced142a0f',
        files: 529,
      ).answer,
      AppleAnswer.green,
    );
    expect(commitsTold(records).values, [
      'b7deefac5fe631054d78835aee4160f00d9c1e45',
    ]);
  });

  test('the commits a Mac told a green of, each by its tree', () {
    final commit = '3' * 40;
    Map<String, dynamic> line(String word, String of, {String by = ''}) => {
      'note': '${by}apple-tests $word tree=$of commit=$commit steps=6/6 ',
    };
    expect(
      commitsTold([
        line('green', tree),
        line('red', other),
        line('green', other, by: '관제: '),
        {'at': '완료'},
      ]),
      {tree: commit},
    );
  });

  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test("GitHub's Mac asks every step of the script the user's does, in its "
      'order', () {
    final script = read('tool/apple_tests.sh');
    final steps = RegExp('^STEPS="(.+)"\$', multiLine: true)
        .firstMatch(script)![1]!
        .split(' ');
    for (final step in steps) {
      expect(script, contains('\nstep_$step() {'), reason: step);
    }
    final workflow = read('.github/workflows/apple-engine-tests.yml');
    // The last is the action the Apple builds ask as well.
    expect(steps.last, 'engine');
    expect(
      [
        for (final asked in RegExp(
          r'run: /bin/bash tool/apple_tests\.sh (\S+)\n',
        ).allMatches(workflow))
          asked[1],
        if (workflow.contains('uses: ./.github/actions/engine-tests\n'))
          'engine',
      ],
      steps,
    );
    for (final asker in [
      'tool/apple_tests.sh',
      '.github/actions/engine-tests/action.yml',
    ]) {
      expect(
        read(asker),
        contains('bash tool/engine_tests.sh '),
        reason: asker,
      );
    }
  });

  test('the script tells what the reader reads', () {
    final script = read('tool/apple_tests.sh');
    expect(script, contains(r'head="tree=$tree commit=$commit"'));
    expect(script, contains(r'"apple-tests begun $head"'));
    expect(script, contains(r'"apple-tests unmeasured $head — $1"'));
    expect(
      script,
      contains(
        r'"apple-tests $answer $head steps=$passed/$count files=$files$said ',
      ),
    );
  });
}
