import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/test_queue.dart';
import '../helpers/temp_dir.dart';

/// 🗣️유저 10-22, tests-crowd-the-machine-Q18 「빌드는 애초에 대기열 끝에 안
/// 서고 제일 앞으로 끼워넣게」 — and 관제 12-14 (card a-build-round-spends-
/// hours-waiting-not-building ①): the law reached the build's wide check
/// alone, and round 1109's Windows build, eight minutes, then waited some
/// seventy for its DXIL bake's turns in the line. A release build lays a
/// mark in its checkout while it runs; the line and the shared cargo
/// target's turn put that checkout's runs at their head. How the cargo turn
/// orders them is driven by hand (tool/cargo_turn_test.sh, 8b).
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  group('aReleaseBuildRunsIn', () {
    late Directory checkout;
    setUp(() => checkout = Directory.systemTemp.createTempSync('a_build'));
    tearDown(() => deleteTempQuietly(checkout));

    final now = DateTime(2026, 12, 15, 14);
    File mark() => File('${checkout.path}/$kReleaseBuildMark')
      ..createSync(recursive: true);

    test('no mark: no build runs there', () {
      expect(aReleaseBuildRunsIn(checkout.path, now), isFalse);
    });

    test('a mark laid within three hours: a build runs there', () {
      mark().setLastModifiedSync(now.subtract(const Duration(minutes: 179)));
      expect(aReleaseBuildRunsIn(checkout.path, now), isTrue);
    });

    test('a mark three hours old, as a killed build leaves it: no longer',
        () {
      mark().setLastModifiedSync(now.subtract(const Duration(minutes: 181)));
      expect(aReleaseBuildRunsIn(checkout.path, now), isFalse);
    });
  });

  test('the build lays the mark both lines read, and takes it away when it '
      'ends — one name, one age, in all three', () {
    expect(kReleaseBuildMark, 'build/.release-build');
    expect(kReleaseBuildMarkLasts, const Duration(minutes: 180));
    final build = read('tool/release_build.sh');
    expect(
      build,
      contains(
        'mkdir -p build && date +%s > build/.release-build\n'
        "trap 'rm -f build/.release-build' EXIT\n",
      ),
    );
    expect(
      build.indexOf('build/.release-build'),
      lessThan(build.indexOf('flutter build "\$platform"')),
      reason: 'laid before the build, so its every run stands first',
    );
    final cargo = read('tool/cargo_turn.sh');
    expect(
      cargo,
      contains(
        r'[ -n "$(find "$CHECKOUT/build/.release-build" -mmin -180 '
        '2>/dev/null)" ] \\\n    && first=0-\n'
        r'  TICKET="$first$(date +%s)-$$"',
      ),
    );
  });

  // 관제 12-22, card a-releases-bake-stands-behind-every-test: round 1113's
  // bake stood first for twenty-eight minutes while the runs beside it held
  // every suite in long batches.
  group('a run of one file the build asks for', () {
    Standing run(
      String name, {
      int? suites,
      int? files,
      bool first = false,
    }) => (
      name: name,
      suites: suites,
      files: files,
      work: null,
      since: null,
      longest: null,
      takesWhatIsLeft: true,
      lands: false,
      first: first,
      last: false,
      analyzes: false,
    );
    final full = [
      run('1.ticket', suites: 6, files: 300),
      run('2.ticket', suites: 6, files: 400),
    ];
    int? given(Standing mine, [List<Standing> others = const []]) =>
        suitesToRun(
          mine.name,
          [...full, ...others, mine],
          now: DateTime(2026, 12, 22, 18, 15),
          machine: 12,
        );

    test('takes its suite though none stands free', () {
      expect(given(run('3.ticket', files: 1, first: true)), 1);
    });

    test('and beside another that waits first', () {
      expect(
        given(run('4.ticket', files: 1, first: true), [
          run('3.ticket', files: 900, first: true),
        ]),
        1,
      );
    });

    test('a lane of one file waits for a suite, and so does a build of '
        'more', () {
      expect(given(run('3.ticket', files: 1)), isNull);
      expect(given(run('3.ticket', files: 2, first: true)), isNull);
      expect(given(run('3.ticket', first: true)), isNull);
    });
  });

  test("the line's own command asks the mark where it runs", () {
    expect(
      read('tool/test_queue.dart'),
      contains(
        'first: aReleaseBuildRunsIn(Directory.current.path, DateTime.now()),',
      ),
    );
  });
}
