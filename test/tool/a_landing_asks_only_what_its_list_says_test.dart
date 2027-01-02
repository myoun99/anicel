@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2027-01-01 「항목별로 필요없는거 정리하고싶은데」 · 「이런거 다
/// 도구로 강제하고」 (card bundles-leave-by-the-clock): the checks before a
/// landing had only ever grown, each for a red of one day, and nobody had
/// their sum before them. tool/landing_steps.tsv is that list, and this
/// holds it to the scripts both ways: a step that is not on it is red here,
/// and so is a line no script runs.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  final steps = [
    for (final line in read('tool/landing_steps.tsv').split('\n'))
      if (line.isNotEmpty && !line.startsWith('#')) line.split('\t'),
  ];
  Iterable<List<String>> asked(String when) =>
      steps.where((step) => step[1] == when);

  test('🚨each step says when, of which lane, who runs it, its minutes, who '
      'asked for it and why', () {
    expect(steps, isNotEmpty);
    expect({for (final step in steps) step.first}, hasLength(steps.length));
    for (final step in steps) {
      expect(step, hasLength(7), reason: '$step');
      final [_, asked, touched, who, minutes, by, why] = step;
      expect(asked, isIn(['before', 'after']), reason: '$step');
      expect(touched, isNotEmpty);
      expect(who, isNotEmpty);
      expect(double.tryParse(minutes), isNotNull, reason: 'measured: $step');
      expect(by, matches(r'^(유저|관제) 20\d\d-\d\d(-\d\d)?$'));
      expect(why.length, greaterThan(40), reason: 'a reason, not a word');
    }
  });

  test('🚨a landing runs every step listed before it, and none that is not',
      () {
    final lane = read('tool/lane.sh');
    final run = {
      for (final call in RegExp(
        '(?:^|[ (;|&])step ([a-z-]+) ',
        multiLine: true,
      ).allMatches([
        for (final line in lane.split('\n'))
          if (!line.trimLeft().startsWith('#')) line,
      ].join('\n')))
        call[1],
    };
    expect(run, {for (final step in asked('before')) step.first});
  });

  // ⛔THE CEILING COMES DOWN AND DOES NOT GO UP by a step's own author: what
  // stands before a landing is waited for by every lane behind it. A new
  // step is paid for by an old one, or goes after.
  // ↩️Twenty-two for a day's half, till the near tests a bundle's owner had
  // asked by hand came into the land (관제 2027-01-01).
  test('🚨what is asked before a landing stays under twenty-nine minutes', () {
    final minutes = [
      for (final step in asked('before')) double.parse(step[4]),
    ].reduce((a, b) => a + b);
    expect(minutes, lessThanOrEqualTo(29));
  });

  test('🚨one law for every platform: another than this machine is asked '
      'before a landing only of a lane that touched its own', () {
    final greens = read('tool/crate_greens.sh');
    final lane = read('tool/lane.sh');
    for (final platform in ['android', 'apple', 'linux']) {
      final its = steps.where((step) => step[2] == platform);
      expect(its, hasLength(1), reason: platform);
      expect(greens, contains('\n${platform}_touched() {\n'));
      expect(lane, contains('${platform}_touched "\$TRUNK" "\$head"'));
      expect(
        [for (final step in steps) if (step.first == platform) step[2]],
        anyOf(isEmpty, [platform]),
        reason: 'a step named for a platform is asked of its own alone',
      );
    }
  });

  test('what goes after is run by the one it names', () {
    final check = read('tool/master_check.dart');
    expect(check, contains("['tool/lane.sh', 'engine', 'android', sha]"));
    expect(check, contains("'--wide'"));
    expect(
      read('tool/lane.sh'),
      contains('case "\$what" in release | android | ahead) ;;'),
    );
  });
}
