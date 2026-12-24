@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/test_queue.dart';

/// 🗣️Card a-session-test-in-the-main-checkout-breaks-the-users-studio-build
/// (관제 2026-12-14): a session's `affected_tests` in the main checkout broke
/// the user's Android Studio build of it. The main checkout's flutter is the
/// user's; a session runs flutter from a worktree.
void main() {
  const repo = 'C:/Users/u/Documents/anicel/.git';

  String? asked({
    bool session = true,
    bool runsFlutter = true,
    String? gitDir = repo,
    String? commonDir = repo,
  }) => sessionInTheMainCheckout(
    session: session,
    runsFlutter: runsFlutter,
    gitDir: gitDir,
    commonDir: commonDir,
  );

  group('a session that runs flutter', () {
    test('is refused in the main checkout, and told the way round', () {
      final refusal = asked();
      expect(refusal, contains('main checkout'));
      expect(refusal, contains('git worktree add --detach'));
      expect(refusal, contains('bash tool/lane.sh furnish'));
    });

    test('runs in a worktree', () {
      expect(asked(gitDir: '$repo/worktrees/lane-a'), isNull);
    });

    test('runs where git says nothing', () {
      expect(asked(gitDir: null, commonDir: null), isNull);
    });
  });

  group('the main checkout stays open to', () {
    test('a run nobody\'s session asked for — CI, the user\'s terminal', () {
      expect(asked(session: false), isNull);
    });

    test('a session run that starts no flutter', () {
      expect(asked(runsFlutter: false), isNull);
    });
  });

  group('the line reads a flutter run', () {
    test('behind its time limit', () {
      expect(
        runsFlutterTest(['timeout', '600', 'flutter', 'test', 'a_test.dart']),
        isTrue,
      );
    });

    test('and not in a command that starts something else', () {
      expect(runsFlutterTest(['cmd', '//c', 'no_bash.bat']), isFalse);
    });
  });

  test('⛔both tools ask before they start anything', () {
    String mainOf(String path) {
      final text = File(path).readAsStringSync();
      return text.substring(text.indexOf('main(List<String> args) async {'));
    }

    final affected = mainOf('tool/affected_tests.dart');
    final asksAffected = affected.indexOf(
      'sessionInTheMainCheckoutHere(runsFlutter: !listOnly)',
    );
    expect(asksAffected, isNonNegative);
    expect(asksAffected, lessThan(affected.indexOf('runAtIdle();')));

    final queue = mainOf('tool/test_queue.dart');
    final asksQueue = queue.indexOf(
      'sessionInTheMainCheckoutHere(runsFlutter: runsFlutterTest(args))',
    );
    expect(asksQueue, isNonNegative);
    expect(asksQueue, lessThan(queue.indexOf('runAtIdle();')));
  });
}
