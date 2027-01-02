@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/flutter_room.dart' show FlutterRun;
import '../../tool/process_tree.dart' show freeDiskGb, freeMemoryMb;
import '../../tool/test_queue.dart';
import '../../tool/test_seconds.dart' show kUntimedFileMs;
import '../helpers/project_scratch_folder.dart';
import '../helpers/temp_dir.dart';

/// A file by its name alone: Windows lists a folder with `\`, and the
/// paths these tests build use `/`.
String nameOf(File file) => file.uri.pathSegments.last;

/// 🗣️유저 2026-10-18 (tests-crowd-the-machine-Q1 「b」 — 「②기계 하나의 테스트
/// 대기열」) · 10-19 (「일일이 감시로 손으로 확인하는거말고 ci로해서 자원
/// 안쓰게」 · 「최대가 10만되게 할수있나. 지금상태면 단독진행일때
/// 5개제한이잖아」 · Q3 「짧은 실행은 틈에 끼운다」) · 10-20 (Q6 「전부」 —
/// 「작은실행은 순서 앞당긴다거나 … 다 싹 개선해줘」): the machine's test runs
/// stand in one line, hold ten suites between them — all ten for a run
/// alone, five each beside another — the shortest and longest-waiting
/// first, and a run that waits launches nothing. And since 10-20 (「계속 10줄
/// 중 아까 낮처럼 2개쓴다거나 지금처럼 6개만쓴다거나 이런거 안일어나게」) none of
/// the ten stands free while a run waits: what the runs ahead leave goes to
/// the next, short of its share if that is all there is.
///
/// ⚠️WHAT THIS FILE CANNOT REACH: a ticket held by a DIFFERENT live process,
/// and two processes deciding under the line's lock at once. Both need a
/// second process, which this corpus forbids
/// (`tests_do_not_race_the_code_test`), and POSIX locks belong to the
/// process, so one taken here is re-takeable here. Which tickets are held
/// is therefore handed in ([inTurn]'s `ended`), and the probe itself is
/// pinned only for a ticket nobody holds — as
/// `a_run_that_ended_leaves_its_room_test` pins the same law for the app's
/// rooms.
void main() {
  // The moment every line below is decided at.
  final t0 = DateTime(2026, 10, 20, 14);
  DateTime ago(int seconds) => t0.subtract(Duration(seconds: seconds));
  // A run is named here as its ticket is: when it was asked, then who it is
  // — the line reads since when it stands off the name ([askedAt]).
  String askedAs(String who, int waited) =>
      '${ago(waited).microsecondsSinceEpoch.toString().padLeft(17, '0')}-$who';
  String whoOf(String name) => name.substring(name.indexOf('-') + 1);
  /// [old]: its tool is from before the line handed out what is left.
  /// [first]: it stands at the head of the line — the build's wide check.
  Standing waiting(
    String who, {
    int? files,
    int? work,
    int? longest,
    int waited = 0,
    bool old = false,
    bool first = false,
    bool last = false,
    bool lands = false,
    bool analyzes = false,
  }) => (
    name: askedAs(who, waited),
    suites: null,
    files: files,
    work: work,
    longest: longest,
    since: null,
    takesWhatIsLeft: !old,
    first: first,
    last: last,
    lands: lands,
    analyzes: analyzes,
  );
  Standing runningAt(
    String who,
    int suites, {
    int? files,
    int? work,
    int? longest,
    bool first = false,
    bool last = false,
    bool analyzes = false,
  }) => (
    name: askedAs(who, 0),
    suites: suites,
    files: files,
    work: work,
    longest: longest,
    since: null,
    takesWhatIsLeft: true,
    first: first,
    last: last,
    lands: false,
    analyzes: analyzes,
  );
  int? decide(
    String mine,
    List<Standing> line, {
    int? asked,
    int machine = kMachineSuites,
    int analyses = 1,
  }) => suitesToRun(
    [
      for (final s in line)
        if (whoOf(s.name) == mine) s.name,
    ].firstOrNull ?? mine,
    line,
    asked: asked,
    now: t0,
    machine: machine,
    analyses: analyses,
  );
  List<String> turnOrder(List<Standing> line) => [
    for (final s in waitingInTurn(line, t0)) whoOf(s.name),
  ];

  group('the line', () {
    test('a ticket asked for earlier sorts first, and says when it was asked',
        () {
      final names = [
        ticketName(1000000000000, 7),
        ticketName(40, 1),
        ticketName(5, 99),
      ]..sort();
      expect(names, [
        ticketName(5, 99),
        ticketName(40, 1),
        ticketName(1000000000000, 7),
      ]);
      expect(
        askedAt(ticketName(1000000000000, 7)),
        DateTime.fromMicrosecondsSinceEpoch(1000000000000),
      );
      expect(askedAt('deciding.lock'), isNull);
    });

    test('ten suites between every run; half each when two share', () {
      expect(kMachineSuites, 10);
      expect(decide('a', [waiting('a'), waiting('b')]), 5);
    });

    test('🗣️a machine whose line names its own number holds that many — '
        'all of them alone, half each beside another', () {
      // 유저 10-21: 「10줄이 진짜 괜찮나? … 12줄이나 15줄이나」.
      expect(decide('a', [waiting('a')], machine: 14), 14);
      expect(decide('a', [waiting('a'), waiting('b')], machine: 14), 7);
      expect(decide('b', [runningAt('a', 7), waiting('b')], machine: 14), 7);
      expect(decide('b', [runningAt('a', 10), waiting('b')], machine: 14), 4);
      expect(decide('b', [runningAt('a', 10), waiting('b')]), isNull);
    });

    test('the number is what the line folder\'s file says — ten when it '
        'says none', () {
      final line = Directory.systemTemp.createTempSync('queue_n');
      addTearDown(() => deleteAfterSessionEnds(line));
      expect(machineSuitesOf(line), kMachineSuites);
      final said = File('${line.path}/$kSuitesFile');
      said.writeAsStringSync('14\n');
      expect(machineSuitesOf(line), 14);
      for (final none in ['0', '-3', 'twelve', '']) {
        said.writeAsStringSync(none);
        expect(machineSuitesOf(line), kMachineSuites, reason: none);
      }
    });

    test('🚨what a run outside the line holds is taken off the line\'s — and '
        'is the line\'s again once it puts it down', () async {
      // 관제 2027-01-02: a land\'s ten stood on top of the line\'s eighteen.
      final line = Directory.systemTemp.createTempSync('queue_beside');
      addTearDown(() => deleteAfterSessionEnds(line));
      File('${line.path}/$kSuitesFile').writeAsStringSync('18');
      await outsideTheLine('gates', beside: line, free: () => null, (turn) async {
        expect(machineSuitesOf(line), 18, reason: 'it holds nothing yet');
        expect(await turn.take(files: 325), 10);
        expect(machineSuitesOf(line), 8);
        expect(heldTickets(line, mine: '', ended: runHasEnded), isEmpty);
        turn.putDown();
        expect(machineSuitesOf(line), 18, reason: 'between its batches');
        expect(await turn.take(files: 2), 2);
        expect(machineSuitesOf(line), 16);
        // ⛔The line never stands still for one.
        File('${line.path}/$kSuitesFile').writeAsStringSync('2');
        expect(machineSuitesOf(line), 1);
        File('${line.path}/$kSuitesFile').writeAsStringSync('18');
      });
      expect(machineSuitesOf(line), 18);
      expect(
        line.listSync().where((e) => e.path.contains(kBeside)),
        isEmpty,
      );
      expect(
        File('tool/affected_tests.dart').readAsStringSync(),
        matches(
          RegExp(
            r'outsideTheLine\([^;]*beside: queueFolder\(Platform\.environment\)',
          ),
        ),
        reason: 'the run a land starts says it',
      );
    });

    test('🆕a land\'s gate holds all but four of the machine\'s, as its memory '
        'has room', () async {
      // 유저 2027-01-02: 「병목안생기게 가장 빠르게 착지하는걸 최우선으로」.
      final line = Directory.systemTemp.createTempSync('queue_gate');
      addTearDown(() => deleteAfterSessionEnds(line));
      final named = File('${line.path}/$kSuitesFile')..writeAsStringSync('18');
      int of(int suites) => kLeastOfMemory + memoryOfARun(suites);
      Future<(int, int)> takes(int? freeMb) => outsideTheLine(
        'gates',
        beside: line,
        free: () => freeMb,
        waits: Duration.zero,
        (turn) async => (await turn.take(files: 325), machineSuitesOf(line)),
      );
      expect(await takes(of(30)), (14, 4));
      expect(await takes(of(12)), (12, 6));
      expect(await takes(of(2)), (4, 14), reason: 'no fewer than it leaves');
      expect(await takes(null), (10, 8), reason: 'no memory to read');
      named.writeAsStringSync('8');
      expect(await takes(of(30)), (5, 3));
      expect(
        await outsideTheLine('a shard', free: () => of(30), (turn) => turn.take()),
        kMachineSuites,
        reason: 'no line on its machine',
      );
    });

    test('🚨what runs in the line already is counted in it: a gate lays its '
        'claim, waits for the line\'s to end, and begins with what is free',
        () async {
      // 관제 2027-01-02: ten began beside sixteen, and the memory was gone.
      final line = Directory.systemTemp.createTempSync('queue_within');
      addTearDown(() => deleteAfterSessionEnds(line));
      File('${line.path}/$kSuitesFile').writeAsStringSync('18');
      final runs = [
        Ticket.take(line, 'one')..running(10, 50),
        Ticket.take(line, 'another')..running(6, 50),
      ];
      var looks = 0;
      final claimed = <int>[];
      Future<int> begins({Duration waits = const Duration(minutes: 1)}) =>
          outsideTheLine(
            'gates',
            beside: line,
            waits: waits,
            lookAgain: Duration.zero,
            say: (_) {},
            free: () {
              claimed.add(machineSuitesOf(line));
              if (++looks == 3) runs.first.giveBack();
              return 60000;
            },
            (turn) => turn.take(files: 325),
          );
      expect(await begins(waits: Duration.zero), 4, reason: 'it waited enough');
      expect(await begins(), 12, reason: 'eighteen, but the six that run');
      expect(looks, 3);
      expect(claimed, everyElement(4), reason: 'nothing begins meanwhile');
      runs.last.giveBack();
      expect(await begins(), 14);
    });

    test('🆕a gate keeps what it holds from one batch to the next', () async {
      final line = Directory.systemTemp.createTempSync('queue_batches');
      addTearDown(() => deleteAfterSessionEnds(line));
      File('${line.path}/$kSuitesFile').writeAsStringSync('18');
      await outsideTheLine('gates', beside: line, free: () => 60000, (
        turn,
      ) async {
        expect(await turn.take(files: 325), 14);
        turn
          ..moreToCome = true
          ..keep(2);
        expect(machineSuitesOf(line), 4, reason: 'the next batch wants them');
        turn.putDown();
        expect(machineSuitesOf(line), 4);
        expect(await turn.take(files: 20), 14);
        turn
          ..moreToCome = false
          ..keep(2);
        expect(machineSuitesOf(line), 16, reason: 'its last is thinning out');
        turn.putDown();
        expect(machineSuitesOf(line), 18);
      });
    });

    test('🆕nor does a gate begin a batch on a drive that is full', () async {
      // 관제 2027-01-02: C: went from 14 GB to five by noon.
      final line = Directory.systemTemp.createTempSync('queue_full');
      addTearDown(() => deleteAfterSessionEnds(line));
      final answers = [false, false, true];
      final said = <String>[];
      expect(
        await outsideTheLine(
          'gates',
          beside: line,
          free: () => null,
          room: () async => answers.removeAt(0),
          askAgain: Duration.zero,
          say: said.add,
          (turn) => turn.take(files: 3),
        ),
        3,
      );
      expect(answers, isEmpty);
      expect(said, hasLength(1));
    });

    test('⛔one that was killed outside the line holds nothing of it', () {
      final line = Directory.systemTemp.createTempSync('queue_gone');
      addTearDown(() => deleteAfterSessionEnds(line));
      final note = File('${line.path}/${ticketName(1, 1)}$kBeside')
        ..writeAsStringSync('1\n');
      File('${note.path}.json').writeAsStringSync(
        '{"state":"running","suites":6,"what":"gates"}',
      );
      expect(suitesBeside(line), 6, reason: 'not locked yet, maybe');
      note.setLastModifiedSync(DateTime(2027));
      expect(machineSuitesOf(line), kMachineSuites);
      expect(note.existsSync(), isFalse);
    });

    test('🚨a flutter test that says only its files is the record\'s to run '
        '— its greens are kept, and none that is green is run again', () {
      List<String>? named(String command) => namedForTheRecord(
        command.split(' '),
        testsIn: (word) => word == 'test/ui' ? ['test/ui/b_test.dart'] : null,
      );
      expect(named('flutter test test/a_test.dart'), ['test/a_test.dart']);
      expect(
        named(
          'timeout 900 flutter test --no-pub -r expanded -j 2 '
          './test/a_test.dart test/ui test/a_test.dart',
        ),
        ['test/a_test.dart', 'test/ui/b_test.dart'],
      );
      for (final typed in [
        'flutter test',
        'flutter test --no-pub',
        'flutter test test/a_test.dart --plain-name one',
        'flutter test --name one test/a_test.dart',
        'flutter test --enable-impeller test/a_test.dart',
        'flutter test -t gpu test/a_test.dart',
        'flutter test --tags gpu test/a_test.dart',
        'flutter test --exclude-tags gpu test/a_test.dart',
        'flutter test --tags=gpu test/a_test.dart',
        'flutter test --timeout 2x test/a_test.dart',
        'flutter test --dart-define=A=1 test/a_test.dart',
        'flutter test tool/bake_dxil_test.dart',
        'flutter test test/../packages/x/test/a_test.dart',
        'flutter test test/helpers/poll_until.dart',
        'flutter test test/a_test.dart test/nowhere',
        'bash x.sh flutter test test/a_test.dart',
        'flutter analyze',
      ]) {
        expect(named(typed), isNull, reason: typed);
      }
      // ⛔No word of it goes unsaid (관제 2027-01-02): how many at once is
      // asked on, and a time limit that is not kept is named.
      for (final asked in ['-j 2', '-j2', '--concurrency=2']) {
        expect(
          askedOfTheRecord(
            'timeout 9 flutter test $asked test/a_test.dart'.split(' '),
            'l.txt',
          ),
          ['--files-from', 'l.txt', '--concurrency', '2'],
        );
      }
      final plain = 'flutter test test/a_test.dart'.split(' ');
      expect(askedOfTheRecord(plain, 'l.txt'), ['--files-from', 'l.txt']);
      expect(
        askedOfTheRecord(plain, 'l.txt', suites: 3),
        ['--files-from', 'l.txt', '--concurrency', '3'],
      );
      expect(handedOver(plain, ['a']), isNot(contains('timeout')));
      expect(
        handedOver(['timeout', '15m', ...plain], ['a']),
        contains('timeout of 900 s is not kept'),
      );
      // What reads a run's own words has it as typed.
      expect(
        File('tool/named_mutants.dart').readAsStringSync(),
        contains("environment: {kAsTyped: '1'}"),
      );
    });

    test('a run alone in the line takes the machine — or what it asked for',
        () {
      expect(decide('a', [waiting('a')]), 10);
      expect(decide('a', [waiting('a')], asked: 4), 4);
      expect(decide('a', [waiting('a')], asked: 20), 10);
    });

    test('with another long run in line, ahead or behind, a run takes half',
        () {
      expect(decide('a', [waiting('a'), waiting('b')]), 5);
      expect(decide('b', [runningAt('a', 5), waiting('b')]), 5);
    });

    test('⛔a run holding all ten is waited out, not joined', () {
      expect(decide('b', [runningAt('a', 10), waiting('b')]), isNull);
      // …though one that asked for fewer leaves the rest.
      expect(decide('b', [runningAt('a', 3), waiting('b')]), 5);
    });

    test('🆕but two places of one run keep nothing for each other: what one '
        'holds no more, the other takes', () {
      final [one, two, other] = [
        ticketName(1, 77), ticketName(2, 77), ticketName(3, 78), //
      ];
      expect(decide(two, [runningAt(one, 1), waiting(two)]), 9);
      expect(decide(two, [waiting(one), waiting(two)]), 5);
      expect(decide(other, [runningAt(one, 1), waiting(other)]), 5);
    });

    test('⛔a third waits while two hold the ten, and a run not in line '
        'takes nothing', () {
      expect(
        decide('c', [runningAt('a', 5), runningAt('b', 5), waiting('c')]),
        isNull,
      );
      expect(decide('gone', [waiting('a')]), isNull);
    });

    test('a run is charged no more suites than the files it names', () {
      expect(decide('a', [waiting('a', files: 1)]), 1);
      expect(decide('a', [waiting('a', files: 2)], asked: 1), 1);
      // A long run's last batch of three takes three.
      expect(decide('a', [waiting('a', files: 3)]), 3);
    });

    // Card a-batchs-last-long-file-holds-its-places-idle (관제 12-20): a last
    // batch held five suites for twenty-one minutes on one file.
    test('🚨a run is given no more suites than its longest file leaves work '
        'for, and the rest are the other runs\'', () {
      Standing tail({required int longest, bool first = false}) => waiting(
        'a',
        files: 40,
        work: 1600,
        longest: longest,
        first: first,
      );
      expect(decide('a', [tail(longest: 800)]), 2);
      expect(decide('a', [tail(longest: 799)]), 3);
      expect(decide('a', [tail(longest: 1600)]), 1);
      expect(decide('a', [tail(longest: 20)]), 10);
      // Beside it, one that would have had half.
      expect(decide('b', [tail(longest: 800), waiting('b')]), 8);
      // The build's wide check at its own end: its two thirds go on.
      final wide = [tail(longest: 800, first: true), waiting('b')];
      expect(decide('a', wide), 2);
      expect(decide('b', wide), 8);
      // A tool from before says no such thing, and files that round to no
      // seconds are held to their number alone.
      expect(decide('a', [waiting('a', files: 40, work: 1600)]), 10);
      expect(decide('a', [waiting('a', files: 3, work: 1, longest: 0)]), 3);
    });

    test('of runs that waited alike, the shortest is first in line — and the '
        'longer takes what it leaves', () {
      final line = [
        waiting('long', work: 3600, waited: 60),
        waiting('short', work: 300, waited: 60),
      ];
      expect(turnOrder(line), ['short', 'long']);
      expect(decide('short', line), 5);
      expect(decide('long', line), 5);
    });

    test('a long run comes forward as it waits, so none waits for ever', () {
      final line = [
        waiting('long', work: 3600, waited: 3600),
        waiting('short', work: 300, waited: 60),
      ];
      expect(turnOrder(line), ['long', 'short']);
      expect(decide('long', line), 10);
      expect(decide('short', line), isNull);
    });

    test('runs alike keep the order they asked in', () {
      expect(turnOrder([waiting('b', waited: 10), waiting('a', waited: 5)]), [
        'b', 'a', //
      ]);
      expect(turnOrder([waiting('b'), waiting('a')]), ['a', 'b']);
    });

    test('⚠️a run of a tool from before stands from when it says it began '
        'to wait — as it reads its own turn', () {
      // Runs that each read the others as first held no suite at all, with
      // fifteen waiting, the night the run kept its place (Q15).
      final old = (
        name: askedAs('old', 1000),
        suites: null,
        files: null,
        work: null,
        longest: null,
        since: ago(10),
        takesWhatIsLeft: true,
        first: false,
        last: false,
        lands: false,
        analyzes: false,
      );
      expect(turnOrder([old, waiting('new', waited: 100)]), ['new', 'old']);
      expect(turnOrder([waiting('new', waited: 5), old]), ['old', 'new']);
    });

    test('🆕what the check at the head has not filled of its side is filled by '
        'a run of a minute or two, and by no longer one', () {
      // 2027-01-02 14:06: two of eight stood free, and fifteen runs waited.
      final check = runningAt('check', 3, work: 4000, first: true);
      final lane = runningAt('lane', 3, work: 4000);
      int? of(int work) => decide(
        'mine',
        [check, lane, waiting('mine', files: 1, work: work)],
        machine: 8,
      );
      expect(of(kFillsAGap), 1);
      expect(of(kFillsAGap + 1), isNull);
      expect(
        decide(
          'mine',
          [
            runningAt('check', 5, work: 4000, first: true),
            lane,
            waiting('mine', files: 1, work: 30),
          ],
          machine: 8,
        ),
        isNull,
        reason: 'nothing stands free',
      );
    });

    test('🆕what a lane waits for to land goes before the rest — and the rest '
        'do not wait for ever', () {
      // 관제 2027-01-02: the turn to land stood empty nine hours that day.
      final near = waiting('near', work: 12000, waited: 1, lands: true);
      expect(
        turnOrder([waiting('mutant', work: 300, waited: 120), near]),
        ['near', 'mutant'],
      );
      expect(
        turnOrder([waiting('measure', work: 12000, waited: 3600), near]),
        ['near', 'measure'],
      );
      expect(
        turnOrder([
          waiting('rest', waited: 60),
          waiting('analysis', work: kAnalysisWork, files: 1, analyzes: true),
        ]),
        ['analysis', 'rest'],
      );
      expect(
        turnOrder([waiting('mutant', work: 300, waited: 3600), near]),
        ['mutant', 'near'],
      );
      expect(
        turnOrder([near, waiting('check', waited: 1, first: true)]),
        ['check', 'near'],
      );
    });

    test("🗣️the build's wide check stands at the head, however long the "
        'others waited and however short they are', () {
      // 유저 10-22, tests-crowd-the-machine-Q18 「맨 앞에 세우고, 칸 몫은 지금
      // 법대로」: that morning it stood seventeenth after four hours.
      final line = [
        waiting('lane', work: 20000, waited: 4 * 3600),
        waiting('short', files: 1, work: 30, waited: 600),
        waiting('wide', work: 44000, first: true),
      ];
      expect(turnOrder(line), ['wide', 'short', 'lane']);
    });

    test("🗣️…takes no running batch's suites — what stands free — at two "
        'thirds beside another run, and the rest goes on down the line', () {
      final busy = [
        runningAt('r', 6, work: 3000),
        runningAt('q', 3),
        waiting('s', files: 1, work: 30, waited: 600),
        waiting('wide', work: 44000, first: true),
      ];
      expect(decide('wide', busy), 1);
      expect(decide('s', busy), isNull);
      // 유저 11-20, the-wide-check-takes-five-hours-Q1 「c 3분의 2」:
      // ↩️half beside another long run until then — 5 here, and 3 for 'a'.
      final freed = [
        runningAt('r', 2, work: 3000),
        waiting('wide', work: 44000, first: true),
        waiting('a', waited: 600),
      ];
      expect(decide('wide', freed), 6);
      expect(decide('a', freed), 2);
      // Alone, the whole machine.
      expect(decide('wide', [waiting('wide', work: 44000, first: true)]), 10);
    });

    test("🗣️on the main PC's eighteen: twelve for the wide check, six for "
        'the runs beside it between them — and half the machine each again '
        'once it is gone', () {
      final line = [
        waiting('wide', work: 44000, first: true),
        waiting('a', waited: 600),
        waiting('b', waited: 300),
      ];
      expect(decide('wide', line, machine: 18), 12);
      // ↩️Six for 'a' and none for 'b' till 12-26: the third is shared by the
      // law the whole machine is, half beside another long run.
      expect(decide('a', line, machine: 18), 3);
      expect(decide('b', line, machine: 18), 3);
      // A run beside it takes its third, not half, however much stands
      // free while the check's own batch holds few.
      final small = [
        runningAt('wide', 3, work: 40000, first: true),
        waiting('a', waited: 600),
      ];
      expect(decide('a', small, machine: 18), 6);
      // As it runs: what its batch holds is held; the next run takes six.
      final running = [
        runningAt('wide', 12, work: 40000, first: true),
        runningAt('a', 6),
        waiting('b', waited: 300),
      ];
      expect(decide('b', running, machine: 18), isNull);
      // Down to a short run's work, it holds no one to a third: the rest
      // goes down the line.
      final ending = [
        waiting('wide', files: 3, work: 90, first: true),
        waiting('a', waited: 600),
      ];
      expect(decide('wide', ending, machine: 18), 3);
      expect(decide('a', ending, machine: 18), 15);
      final gone = [waiting('a', waited: 600), waiting('b', waited: 300)];
      expect(decide('a', gone, machine: 18), 9);
      expect(decide('b', gone, machine: 18), 9);
      expect(wideCheckShare(18), 12);
      expect(wideCheckShare(8), 5);
    });

    test('🚨the runs beside the wide check hold the third between them, '
        'however many they are and however few its own batch holds', () {
      // 12-25 22:56, card the-wide-check-gets-two-of-ten-beside-four-long-
      // runs: the check stood at two of ten for fifty minutes beside lanes
      // that held eight — what a lane put down while its batch ran, a lane
      // took again.
      Standing check(int holds) =>
          runningAt('wide', holds, files: 3900, work: 70000, first: true);
      final starved = [
        check(2),
        runningAt('a', 3, work: 9000),
        runningAt('b', 1, work: 9000),
        waiting('c', waited: 900),
        waiting('d', waited: 60),
      ];
      expect(decide('c', starved), isNull);
      expect(decide('d', starved), isNull);
      // They still held more than their third as it came: nobody takes what
      // the next puts down till they hold less.
      final over = [
        check(1),
        runningAt('a', 5, work: 9000),
        waiting('c', waited: 900),
      ];
      expect(decide('c', over), isNull);
      // A suite of their own put down goes to the first of them in turn —
      // and one that comes to the one behind it.
      final down = [
        check(2),
        runningAt('a', 2, work: 9000),
        waiting('c', waited: 900),
        waiting('d', waited: 60),
      ];
      expect(decide('c', down), 2);
      expect(decide('d', down), isNull);
      // What stood free meanwhile is the check's as its batch ends.
      final boundary = [
        waiting('wide', files: 3900, work: 70000, first: true),
        runningAt('a', 3, work: 9000),
        runningAt('b', 1, work: 9000),
        waiting('c', waited: 900),
      ];
      expect(decide('wide', boundary), 6);
      expect(decide('c', boundary), isNull);
      // A small run takes its turn from the third too, ahead of a long one.
      final small = [
        check(6),
        runningAt('a', 3, work: 9000),
        waiting('c', waited: 60),
        waiting('one', files: 1, work: 30, waited: 60),
      ];
      expect(decide('one', small), 1);
      expect(decide('c', small), isNull);
    });

    test('a run that stands first keeps no more from the others than the '
        'files it names', () {
      // A release build's bake names one file; the lanes keep the rest.
      final bake = [
        runningAt('bake', 1, files: 1, work: 150, first: true),
        runningAt('a', 4, work: 9000),
        waiting('b', waited: 60),
      ];
      expect(decide('b', bake), 5);
      // It is a small run, so the check beside it keeps its two thirds, and
      // the lanes have what the two leave of their third.
      final both = [
        runningAt('bake', 1, files: 1, work: 150, first: true),
        waiting('wide', files: 3900, work: 70000, first: true),
        waiting('b', waited: 60),
      ];
      expect(decide('wide', both), 6);
      expect(decide('b', both), 3);
    });

    test('🚨one analysis at a time, and the runs behind the one that waits '
        'take what stands free', () {
      // 관제 2027-01-01: six at once, a land among them.
      final runs = runningAt('runs', 1, files: 1, analyzes: true);
      final waits = waiting('waits', files: 1, waited: 900, analyzes: true);
      expect(decide('waits', [runs, waits]), isNull);
      expect(decide('a', [runs, waits, waiting('a')]), 9);
      expect(
        decide('waits', [waits, waiting('later', files: 1, analyzes: true)]),
        1,
      );
      expect(
        decide('later', [waits, waiting('later', files: 1, analyzes: true)]),
        isNull,
        reason: 'the first of two takes it, though nine stand free',
      );
    });

    test('🆕and a second beside it where the memory holds it, the third not',
        () {
      // 관제 2027-01-02: a bundle's stood behind three, 9.8 GB free.
      final runs = runningAt('runs', 1, files: 1, analyzes: true);
      final next = waiting('next', files: 1, waited: 900, analyzes: true);
      final third = waiting('third', files: 1, analyzes: true);
      int? of(String mine, List<Standing> line) =>
          decide(mine, line, analyses: 2);
      expect(of('next', [runs, next, third]), 1);
      expect(of('third', [runs, next, third]), isNull);
      expect(of('third', [next, third]), 1, reason: 'neither runs yet');
      expect(
        of('third', [runs, runningAt('also', 1, files: 1, analyzes: true), third]),
        isNull,
      );
    });

    test('🆕the check nobody asked for takes what nobody wants: nothing '
        'while another waits, and never the last places beside one', () {
      // 관제 2027-01-01: asked at the head, it held six suites that evening
      // while every session's tests stood behind it.
      final check = waiting('check', work: 120000, waited: 90000, last: true);
      expect(decide('check', [check]), kMachineSuites, reason: 'the night');
      expect(
        decide('check', [check, runningAt('a', 3)]),
        kMachineSuites - 3 - kLeftForWhoComes,
      );
      expect(
        decide('check', [check, runningAt('a', 1)], machine: 14),
        9,
        reason: 'two thirds beside another, as the build\'s check has',
      );
      expect(decide('check', [check, runningAt('a', 9)]), isNull);
      expect(decide('check', [check, waiting('a', files: 1)]), isNull);
      expect(decide('check', [check, waiting('a')], asked: 4), isNull);
      expect(turnOrder([check, waiting('a', waited: 1)]), ['a', 'check']);
    });

    test('🆕what lands next, then a lane\'s run, then the check — however long '
        'each has waited', () {
      // 관제 2026-12-30, card a-stacks-run-and-the-wide-check-wear-one-flag.
      expect(
        turnOrder([
          waiting('check', waited: 90000, last: true),
          waiting('a lane', waited: 9000),
          waiting('what lands next', waited: 1, first: true),
        ]),
        ['what lands next', 'a lane', 'check'],
      );
    });

    test('🚨and no run is halved for it, nor waits for more than it holds',
        () {
      final holds = runningAt('check', 6, work: 120000, last: true);
      expect(decide('a', [waiting('a'), holds]), kMachineSuites - 6);
      expect(
        decide('a', [waiting('a'), waiting('check', last: true)]),
        kMachineSuites,
      );
      expect(decide('a', [waiting('a'), waiting('b'), holds], machine: 18), 9);
    });

    test('on a machine of one suite two runs take turns at it', () {
      final line = [waiting('a', waited: 60), waiting('b')];
      expect(decide('a', line, machine: 1), 1);
      expect(decide('b', line, machine: 1), isNull);
    });

    test('🚨a small run beside the wide check takes from the third — the '
        'check leaves it its suite, not all eighteen, at each batch boundary',
        () {
      // 타임라인/콘티 11-21 01:51: a one-file run stood from 01:34 while the
      // check took eighteen back two seconds after each boundary.
      final boundary = [
        waiting('wide', work: 44000, first: true),
        waiting('one', files: 1, work: 30, waited: 600),
      ];
      // 관제 11-30: ↩️twelve here till 12-02, and five stood free beside the
      // one.
      expect(decide('wide', boundary, machine: 18), 17);
      expect(decide('one', boundary, machine: 18), 1);
      // While its batch holds the eighteen, the small run waits for the
      // boundary — the check takes no running batch's suites, nor gives.
      final holding = [
        runningAt('wide', 18, work: 40000, first: true),
        waiting('one', files: 1, work: 30, waited: 600),
      ];
      expect(decide('one', holding, machine: 18), isNull);
      // A small run still halves no long run that is not the check.
      expect(
        decide('a', [waiting('a'), runningAt('s', 1, files: 1, work: 600)]),
        9,
      );
    });

    test('a run takes what the others cannot — the wide check beside a '
        'one-suite bench takes seventeen, and a run that comes waits one '
        'batch at most', () {
      // 관제 11-30 18:00: the check ran at eleven beside 타임라인's bench of
      // one file, and five suites stood free for its two hours.
      final bench = [
        waiting('wide', work: 44000, first: true),
        runningAt('bench', 1, files: 1, work: 3000),
      ];
      expect(decide('wide', bench, machine: 18), 17);
      // A run that comes while the two hold the eighteen waits for the
      // check's boundary — and there the check takes its twelve again.
      final held = [
        runningAt('wide', 17, work: 40000, first: true),
        runningAt('bench', 1, files: 1, work: 3000),
        waiting('a', waited: 60),
      ];
      expect(decide('a', held, machine: 18), isNull);
      final boundary = [
        waiting('wide', work: 40000, first: true),
        runningAt('bench', 1, files: 1, work: 3000),
        waiting('a', waited: 60),
      ];
      expect(decide('wide', boundary, machine: 18), 12);
      expect(decide('a', boundary, machine: 18), 5);
      // Two long runs, one naming three files: the other takes fifteen,
      // where half left six standing free.
      final three = [
        waiting('a', waited: 600),
        waiting('b', files: 3, waited: 300),
      ];
      expect(decide('a', three, machine: 18), 15);
      expect(decide('b', three, machine: 18), 3);
    });

    test('beside the first in line a run starts when both fit now — and '
        'takes what is left after the first', () {
      expect(decide('b', [waiting('a'), waiting('b')]), 5);
      final line = [runningAt('r', 2), waiting('a'), waiting('b')];
      expect(decide('a', line), 5);
      expect(decide('b', line), 3);
    });

    test('🚨the first in line takes what stands free, short of its share — '
        'none is kept idle for it', () {
      // 유저 10-20: 「계속 10줄 중 아까 낮처럼 2개쓴다거나 지금처럼 6개만쓴다거나
      // 이런거 안일어나게 하고싶어」. ↩️It waited for its five while the two
      // stood free, and a run behind it took them only if the line could
      // tell it would end in time.
      final line = [
        runningAt('r', 5, work: 3000),
        runningAt('q', 3),
        waiting('first', waited: 1000),
        waiting('s', files: 2, work: 60),
      ];
      expect(turnOrder(line).first, 'first');
      expect(decide('first', line), 2);
      expect(decide('s', line), isNull);
    });

    test('what the runs ahead take goes down the line in turn, until the ten '
        'are held', () {
      final line = [
        runningAt('r', 2),
        waiting('short', files: 3, work: 60, waited: 60),
        waiting('a', waited: 10),
        waiting('b'),
      ];
      expect(turnOrder(line), ['short', 'a', 'b']);
      expect(decide('short', line), 3);
      expect(decide('a', line), 5);
      expect(decide('b', line), isNull);
    });

    test('⚠️a run of a tool from before takes all of its share or waits — '
        'so what it would not take now is not kept for it', () {
      final line = [
        runningAt('r', 7),
        waiting('old', waited: 1000, old: true),
        waiting('s', files: 2, work: 60),
      ];
      expect(turnOrder(line).first, 'old');
      expect(decide('s', line), 2);
      // When its share does stand free, it takes it first.
      line[0] = runningAt('r', 5);
      expect(decide('s', line), isNull);
    });

    test('⛔small runs do not halve a long run — it takes all they leave', () {
      expect(
        decide('a', [waiting('a'), runningAt('s', 1, files: 1, work: 600)]),
        9,
      );
      // One machine-second more is a long run. ↩️It named one file till
      // 12-02; now a run that names one file is held to it, and what it
      // cannot take is the other's (`a run takes what the others cannot`).
      expect(decide('a', [waiting('a'), runningAt('s', 1, work: 601)]), 5);
    });

    test('a run that cannot say its work is a long one: an hour of one '
        "suite's time", () {
      expect(decide('a', [waiting('a'), runningAt('s', 1)]), 5);
      expect(
        turnOrder([
          waiting('u', waited: 100),
          waiting('k', work: 3599, waited: 100),
        ]),
        ['k', 'u'],
      );
      expect(
        turnOrder([
          waiting('u', waited: 100),
          waiting('k', work: 3601, waited: 100),
        ]),
        ['u', 'k'],
      );
    });

    test('the line stands in the machine folder the test times are kept in',
        () {
      expect(
        queueFolder({'LOCALAPPDATA': r'C:\Users\u\AppData\Local'})!.path,
        'C:/Users/u/AppData/Local/anicel/test_queue',
      );
      expect(queueFolder(const {}), isNull);
    });
  });

  group('a command', () {
    test('a flutter test says how many suites it asks for, in any spelling',
        () {
      expect(askedSuites(['flutter', 'test', 'a_test.dart']), isNull);
      expect(askedSuites(['flutter', 'test', '-j', '2']), 2);
      expect(askedSuites(['flutter', 'test', '-j12', '--no-pub']), 12);
      expect(askedSuites(['flutter', 'test', '--concurrency=20']), 20);
      expect(askedSuites(['flutter', 'test', '--concurrency', '3']), 3);
    });

    test('🚨what the line can read nothing of says how many it fills, or is '
        'refused', () {
      const script = ['timeout', '9', 'bash', 'x.sh', '-j', '9'];
      expect(askedSuites(script), isNull);
      expect(sizeRefusal(script, null), contains('suites <how many>'));
      final said = suitesSaid(['timeout', '9', 'suites', '2', ...script.skip(2)]);
      expect(said.command, script);
      expect(said.suites, 2);
      expect(sizeRefusal(said.command, said.suites), isNull);
      expect(suitesSaid(['suites', '3', 'bash', 'x.sh']).suites, 3);
      for (final none in [
        ['suites', '0', 'bash', 'x.sh'],
        ['suites', 'bash', 'x.sh'],
      ]) {
        expect(suitesSaid(none).suites, isNull, reason: '$none');
        expect(sizeRefusal(suitesSaid(none).command, null), isNotNull);
      }
      for (final read in [
        ['flutter', 'test', 'a_test.dart'],
        ['bash', 'wrap.sh', 'flutter', 'test', '-j', '2'],
        ['timeout', '9', 'flutter', 'analyze'],
        ['dart', 'analyze', 'lib'],
      ]) {
        expect(sizeRefusal(read, null), isNull, reason: '$read');
      }
    });

    test('a flutter test says how many test files it names, a folder by '
        'what lies in it — none for the whole suite', () {
      List<String>? testsIn(String word) => word == 'test/tool'
          ? [r'test/tool\c_test.dart', 'test/tool/d_test.dart']
          : null;
      expect(
        filesAsked(['flutter', 'test', 'a_test.dart', 'b_test.dart']),
        2,
      );
      expect(
        filesAsked(
          ['timeout', '300', 'flutter', 'test', '-r', 'expanded', 'a_test.dart'],
          testsIn: testsIn,
        ),
        1,
      );
      expect(filesAsked(['flutter', 'test'], testsIn: testsIn), isNull);
      expect(
        filesAsked(
          ['flutter', 'test', 'test/tool', 'a_test.dart'],
          testsIn: testsIn,
        ),
        3,
      );
      expect(filesAsked(['dart', 'run', 'x.dart']), isNull);
      // A batch of affected_tests: its files, or the whole suite.
      expect(filesNamed(['--exclude-tags', 'gc'], testsIn: testsIn), isNull);
      expect(filesNamed(const []), isNull);
      // What an option takes is no folder, though one of its name stands.
      for (final option in ['--name', '--plain-name', '-t', '-x']) {
        expect(
          filesNamed([option, 'test/tool', 'a_test.dart'], testsIn: testsIn),
          ['a_test.dart'],
          reason: option,
        );
      }

      final command = ['flutter', 'test', './test/tool'];
      const known = {'test/tool/c_test.dart': 4000, 'test/tool/d_test.dart': 9000};
      List<String>? named(String word) => testsIn(word.substring(2));
      expect(workAsked(command, known, testsIn: named), 13);
      expect(longestAsked(command, known, testsIn: named), 9);
    });

    test('a folder is read as it lies: the test files at every level under '
        'it, and nothing else', () {
      expect(testFilesIn('test/no_such_folder'), isNull);
      // A path Windows throws at, not one it says is not there.
      expect(testFilesIn('^(?!.*by the engine)'), isNull);
      final here = testFilesIn('test/tool')!;
      expect(
        here.map((path) => path.replaceAll(r'\', '/')),
        contains('test/tool/a_test_run_waits_its_turn_in_the_machines_line_test.dart'),
      );
      // Helpers and tests in one folder.
      expect(File('test/helpers/temp_dir.dart').existsSync(), isTrue);
      final beside = testFilesIn('test/helpers')!;
      expect(beside, isNotEmpty);
      expect(beside.where((path) => !path.endsWith('_test.dart')), isEmpty);
    });

    test('a flutter test says the work of the files it names, by this '
        "machine's times, in either slash", () {
      final known = {'test/a_test.dart': 3000, 'test/b_test.dart': 7000};
      expect(
        workAsked(
          ['flutter', 'test', './test/a_test.dart', r'test\b_test.dart'],
          known,
        ),
        10,
      );
      expect(
        workAsked(
          ['timeout', '300', 'flutter', 'test', 'test/c_test.dart'],
          known,
        ),
        kUntimedFileMs ~/ 1000,
      );
      expect(workAsked(['flutter', 'test'], known), isNull);
      expect(workAsked(['dart', 'run', 'x.dart'], known), isNull);
    });

    test('and the longest of them', () {
      final known = {'test/a_test.dart': 3000, 'test/b_test.dart': 17000};
      int? of(List<String> command) => longestAsked(command, known);
      expect(of(['flutter', 'test', 'test/a_test.dart']), 3);
      expect(
        of(['flutter', 'test', 'test/a_test.dart', r'test\b_test.dart']),
        17,
      );
      expect(of(['flutter', 'test']), isNull);
      expect(of(['dart', 'run', 'x.dart']), isNull);
      expect(of(['flutter', 'analyze']), isNull);
    });

    test('an analysis is one thing to do: one place, and not an hour of the '
        'line', () {
      for (final command in [
        ['dart', 'analyze'],
        ['flutter', 'analyze', '--no-pub'],
        ['timeout', '900', 'flutter', 'analyze'],
        [r'C:\flutter\bin\flutter.bat', 'analyze'],
      ]) {
        expect(filesAsked(command), 1, reason: '$command');
        expect(workAsked(command, const {}), kAnalysisWork);
        expect(placed(command, 1), command, reason: 'run as it was given');
      }
      expect(kAnalysisWork, lessThan(kUnknownWork));
    });

    test('🆕an analysis of the files it names is a minute\'s, and stands beside '
        'any other', () {
      // 관제 2027-01-02: what a lane changed, before it is firm.
      for (final command in [
        ['dart', 'analyze', '--fatal-infos', 'lib/a.dart'],
        ['timeout', '9', 'dart', 'analyze', 'lib/a.dart', 'test/a_test.dart'],
      ]) {
        expect(filesAsked(command), 1, reason: '$command');
        expect(workAsked(command, const {}), kNearAnalysisWork);
        expect(placed(command, 1), command);
        expect(sizeRefusal(command, null), isNull);
      }
      final line = Directory.systemTemp.createTempSync('queue_near');
      addTearDown(() => deleteAfterSessionEnds(line));
      Standing said(String what) {
        final ticket = Ticket.take(line, what, lands: true);
        addTearDown(ticket.giveBack);
        return standingOf(line, ticket.name);
      }

      expect(said('dart analyze').analyzes, isTrue);
      expect(said('dart analyze').lands, isTrue);
      expect(said('dart analyze lib/a.dart').analyzes, isFalse);
      final many = 'dart analyze ${'lib/a_file.dart ' * 300}';
      expect(said(many).analyzes, isFalse);
      expect(
        line.listSync().whereType<File>().map((file) => file.lengthSync()),
        everyElement(lessThan(1000)),
        reason: 'read at every look',
      );
    });

    test('its turn runs it at the suites the line gave, whatever it said', () {
      expect(placed(['flutter', 'test', 'a_test.dart'], 10), [
        'flutter', 'test', '--concurrency=10', 'a_test.dart', //
      ]);
      expect(placed(['flutter', 'test', '-j', '9', '--no-pub'], 5), [
        'flutter', 'test', '--concurrency=5', '--no-pub', //
      ]);
      expect(placed(['flutter', 'test', '-j12', '--concurrency=3'], 3), [
        'flutter', 'test', '--concurrency=3', //
      ]);
    });

    test('🚨a time limit stands INSIDE the turn, and its flutter test is '
        'still placed', () {
      // A limit put around test_queue counted the wait in line, and a mutant
      // that only waited read as killed (브러시/렌더링, 10-19).
      final command = [
        'timeout', '300', 'flutter', 'test', '-j', '9', 'a_test.dart', //
      ];
      expect(askedSuites(command), 9);
      expect(placed(command, 5), [
        'timeout', '300', 'flutter', 'test', '--concurrency=5', //
        'a_test.dart',
      ]);
    });

    test('any other command runs as it was given', () {
      expect(placed(['flutter', 'analyze'], 5), ['flutter', 'analyze']);
      expect(placed(['bash', 'x.sh', '-j', '9'], 5), [
        'bash', 'x.sh', '-j', '9', //
      ]);
    });
  });

  group("a run's own time limit", () {
    test('the line keeps it: the words go, the seconds stay', () {
      final (:command, :limit) = timeLimitOf([
        'timeout', '300', 'flutter', 'test', 'a_test.dart', //
      ]);
      expect(command, ['flutter', 'test', 'a_test.dart']);
      expect(limit, const Duration(seconds: 300));
      expect(
        timeLimitOf(['timeout', '45s', 'x']).limit,
        const Duration(seconds: 45),
      );
      expect(
        timeLimitOf(['timeout', '5m', 'x']).limit,
        const Duration(minutes: 5),
      );
      expect(
        timeLimitOf(['timeout', '2h', 'x']).limit,
        const Duration(hours: 2),
      );
    });

    test('any other spelling stays the command it was', () {
      for (final command in [
        ['timeout', '-k', '5', '300', 'flutter', 'test'],
        ['timeout', '1.5m', 'x'],
        ['timeout', '0', 'x'],
        ['timeout', '300'],
        ['flutter', 'test'],
      ]) {
        final kept = timeLimitOf(command);
        expect(kept.command, command);
        expect(kept.limit, isNull);
      }
    });

    test('a run past its limit is cut, and answers as `timeout` did', () async {
      final exit = Completer<int>();
      var cuts = 0;
      final answer = withinLimit(exit.future, Duration.zero, () {
        cuts++;
        exit.complete(1);
      });
      expect(await answer, kTimedOut);
      expect(cuts, 1);
    });

    test('a run inside its limit answers for itself and is not cut', () async {
      var cuts = 0;
      final answer = withinLimit(Future.value(3), Duration.zero, () => cuts++);
      expect(await answer, 3);
      await pumpEventQueue();
      expect(cuts, 0);
    });

    test('⛔every tool that ends a test run ends all that stands under it', () {
      // `flutter test` runs its testers two and three processes down, and
      // the test no test may spawn (`tests_do_not_race_the_code_test`) would
      // be the only other way to see a kill that stops at the shell.
      for (final tool in [
        'tool/test_queue.dart',
        'tool/affected_tests.dart',
        'tool/mutation_run.dart',
      ]) {
        final source = File(tool).readAsStringSync();
        expect(source, contains('cutTree('), reason: tool);
        expect(source, isNot(contains('.kill(')), reason: tool);
      }
    });
  });

  // ⚠️A lock ANOTHER process holds needs a second process, which no test
  // may spawn: here the sweep is pinned to ask `ended`, and the lock itself
  // was measured (11-05, flutter-test-temp-left-behind — a PowerShell
  // holding one folder's lock kept it while the dead run's beside it went).
  group("a run's temp goes with it", () {
    late Directory parent;
    setUp(() => parent = Directory.systemTemp.createTempSync('queue_tmp'));
    tearDown(() => deleteTempQuietly(parent));
    final later = DateTime.now().add(const Duration(hours: 1));

    Directory leftBy(String name, {bool locked = true}) {
      final folder = Directory('${parent.path}/$name/flutter_tools.x')
        ..createSync(recursive: true);
      if (locked) {
        File('${parent.path}/$name/$kRunTempLock').writeAsStringSync('1\n');
      }
      return folder.parent;
    }

    String checkout(String name) =>
        (Directory('${parent.path}/$name')..createSync()).path;

    test("🚨the child is started in its checkout's folder — the same one "
        'each run, as the hooks runner keys its builds on it — and what it '
        'made goes when it ends', () {
      final lane = checkout('lane-a');
      final temp = RunTemp.take(parent: parent, where: lane);
      expect(temp.folder.parent.path, parent.path);
      expect(temp.environment, {
        'TMP': temp.folder.path,
        'TEMP': temp.folder.path,
        'TMPDIR': temp.folder.path,
      });
      final made = Directory('${temp.folder.path}/flutter_tools.x')
        ..createSync(recursive: true);
      Directory('${made.path}/flutter_test_compiler.y').createSync();
      temp.end();
      expect(made.existsSync(), isFalse);
      final next = RunTemp.take(parent: parent, where: lane);
      expect(next.folder.path, temp.folder.path);
      next.end();
    });

    test('two runs of one checkout at once take two folders, and another '
        'checkout its own', () {
      final lane = checkout('lane-a');
      final first = RunTemp.take(parent: parent, where: lane);
      final second = RunTemp.take(parent: parent, where: lane);
      final other = RunTemp.take(parent: parent, where: checkout('lane-b'));
      final taken = [first, second, other];
      expect({for (final temp in taken) temp.folder.path}, hasLength(3));
      for (final temp in taken) {
        temp.end();
      }
    });

    test("what a killed run left goes when its checkout's next run takes the "
        'folder', () {
      final lane = checkout('lane-a');
      final left = leftBy(runTempName(lane, 0));
      File('${left.path}/$kRunTempWhere').writeAsStringSync(lane);
      final temp = RunTemp.take(parent: parent, now: later, where: lane);
      addTearDown(temp.end);
      expect(temp.folder.uri, left.uri);
      expect(Directory('${left.path}/flutter_tools.x').existsSync(), isFalse);
    });

    test('a folder whose run ended and whose checkout is gone goes with the '
        'next run to take one — its lock free, or never taken', () {
      final freed = leftBy('${kRunTempPrefix}1_1');
      final neverLocked = leftBy('${kRunTempPrefix}2_1', locked: false);
      final gone = leftBy('${kRunTempPrefix}gone_0');
      File('${gone.path}/$kRunTempWhere').writeAsStringSync('${parent.path}/x');
      final lane = checkout('lane-b');
      final lives = leftBy(runTempName(lane, 0));
      File('${lives.path}/$kRunTempWhere').writeAsStringSync(lane);
      final temp = RunTemp.take(
        parent: parent,
        now: later,
        where: checkout('lane-a'),
      );
      expect(freed.existsSync(), isFalse);
      expect(neverLocked.existsSync(), isFalse);
      expect(gone.existsSync(), isFalse);
      expect(lives.existsSync(), isTrue, reason: 'the hooks key on its name');
      expect(temp.folder.existsSync(), isTrue, reason: 'its own stays');
      temp.end();
    });

    test("🚨what a killed run left goes with any checkout's next run, though "
        'its own lives and never runs again', () {
      final lane = checkout('lane-b');
      final left = leftBy(runTempName(lane, 0));
      File('${left.path}/$kRunTempWhere').writeAsStringSync(lane);
      final made = Directory('${left.path}/flutter_tools.x');
      final held = leftBy(runTempName(lane, 1));
      File('${held.path}/$kRunTempWhere').writeAsStringSync(lane);

      RunTemp.take(parent: parent, where: checkout('lane-a')).end();
      expect(made.existsSync(), isTrue, reason: 'younger than it settles');

      sweepEndedRunTemps(
        parent,
        now: later,
        ended: (lock) => !lock.parent.path.endsWith('_1') && runHasEnded(lock),
      );
      expect(made.existsSync(), isFalse);
      expect(
        File('${left.path}/$kRunTempWhere').readAsStringSync(),
        lane,
        reason: 'without it the next sweep takes the checkout for gone',
      );
      expect(
        Directory('${held.path}/flutter_tools.x').existsSync(),
        isTrue,
        reason: 'its run holds the lock',
      );
      // Emptied and let go of: the checkout's next run takes it as ever.
      final next = RunTemp.take(parent: parent, where: lane);
      expect(next.folder.uri, left.uri);
      next.end();
    });

    test("🚨what the runs left where they stood before goes too: the system's "
        'temp, of a run that stands out of it', () {
      final home = Directory('${parent.path}/home')..createSync();
      final left = leftBy(runTempName('${parent.path}/gone', 0));

      RunTemp.take(parent: home, now: later, where: checkout('lane-a')).end();
      expect(left.existsSync(), isTrue, reason: 'a test that names its own');

      RunTemp.take(
        parent: home,
        before: parent,
        now: later,
        where: checkout('lane-a'),
      ).end();
      expect(left.existsSync(), isFalse);
      expect(
        File('tool/test_queue.dart').readAsStringSync(),
        contains('before ?? (parent == null ? Directory.systemTemp : at);'),
        reason: 'where the tools, which name neither, sweep',
      );
    });

    test("⛔what is no ended run's folder stays: one that may not be locked "
        "yet, one this process holds, another tool's", () {
      final young = leftBy('${kRunTempPrefix}1_1');
      sweepEndedRunTemps(parent);
      expect(young.existsSync(), isTrue, reason: 'younger than it settles');

      final own = RunTemp.take(parent: parent, where: '${parent.path}/gone');
      final others = [leftBy('flutter_tools.1'), leftBy('qa_run_1_1')];
      final held = leftBy('${kRunTempPrefix}3_1');
      sweepEndedRunTemps(
        parent,
        now: later,
        ended: (lock) =>
            !lock.parent.path.endsWith('${kRunTempPrefix}3_1') &&
            runHasEnded(lock),
      );
      expect(held.existsSync(), isTrue, reason: 'its run holds the lock');
      expect(young.existsSync(), isFalse, reason: 'the same one, settled');
      expect(
        own.folder.existsSync(),
        isTrue,
        reason: "a POSIX lock is the process's",
      );
      own.end();
      for (final other in others) {
        expect(other.existsSync(), isTrue, reason: other.path);
      }
    });

    test("🚨on Windows the runs stand out of the system's temp, which it "
        'empties by itself, in a folder spelled as Windows spells one', () {
      const machine = {
        'USERPROFILE': r'C:\Users\me',
        'LOCALAPPDATA': r'C:\Users\me\AppData\Local',
      };
      expect(
        runTempHome(machine, windows: true).path,
        r'C:\Users\me\.anicel-temp',
      );
      // 관제 2027-01-01: the main PC's C: fills, and its D: has room.
      expect(
        runTempHome(machine, windows: true, said: 'D:/anicel-temp\n').path,
        r'D:\anicel-temp',
        reason: "what the machine's own file says",
      );
      final system = Directory.systemTemp.path;
      expect(runTempHome(machine, windows: false).path, system);
      expect(runTempHome(const {}, windows: true).path, system);
      expect(
        File('tool/test_queue.dart').readAsStringSync(),
        contains('final at = parent ?? runTempHome(Platform.environment);'),
      );
    });

    test('⛔every tool that starts a `flutter test` starts it in a temp of its '
        'own and ends that with it', () {
      for (final tool in [
        'tool/test_queue.dart',
        'tool/affected_tests.dart',
        'tool/mutation_run.dart',
      ]) {
        final source = File(tool).readAsStringSync();
        expect(source, contains('RunTemp.take('), reason: tool);
        expect(source, contains('environment: temp.environment'), reason: tool);
        expect(source, contains('temp.end()'), reason: tool);
      }
    });
  });

  group('who is still in line', () {
    late Directory line;
    setUp(() => line = Directory.systemTemp.createTempSync('queue_fx'));
    tearDown(() => deleteTempQuietly(line));

    File ticket(String name, {DateTime? made, Object? told}) {
      final file = File('${line.path}/$name')..writeAsStringSync('1\n');
      File('${file.path}.json').writeAsStringSync(jsonEncode(told ?? {}));
      file.setLastModifiedSync(made ?? DateTime(2020));
      return file;
    }

    test('a settled ticket whose run ended is swept, with what it told', () {
      final gone = ticket('a.ticket');
      ticket('b.ticket');
      final held = heldTickets(
        line,
        mine: 'z.ticket',
        ended: (file) => nameOf(file) == nameOf(gone),
      );
      expect(held, ['b.ticket']);
      expect(gone.existsSync(), isFalse);
      expect(File('${gone.path}.json').existsSync(), isFalse);
    });

    test('⛔a ticket made a moment ago is not asked — it may not be locked '
        'yet', () {
      ticket('a.ticket', made: DateTime.now());
      final held = heldTickets(line, mine: 'z.ticket', ended: (_) => true);
      expect(held, ['a.ticket']);
    });

    test("this run's own ticket is held whatever the probe would say", () {
      ticket('mine.ticket');
      expect(
        heldTickets(line, mine: 'mine.ticket', ended: (_) => true),
        ['mine.ticket'],
      );
    });

    test('a ticket nobody holds has ended', () {
      expect(runHasEnded(ticket('a.ticket')), isTrue);
    });

    test('a ticket says its suites while running, its files, its work and '
        'how it takes; waiting or unreadable holds none', () {
      ticket('a.ticket', told: {
        'state': 'running',
        'suites': 5,
        'files': 1,
        'work': 300,
        'longest': 250,
        'takesWhatIsLeft': true,
        'lands': true,
      });
      // A tool from before 10-21 also says since when it began to wait.
      ticket('b.ticket', told: {
        'state': 'waiting',
        'files': 2,
        'since': t0.toIso8601String(),
      });
      ticket('c.ticket');
      File('${line.path}/d.ticket.json').writeAsStringSync('not json');
      expect(standingOf(line, 'a.ticket'), (
        name: 'a.ticket',
        suites: 5,
        files: 1,
        work: 300,
        longest: 250,
        since: null,
        takesWhatIsLeft: true,
        first: false,
        last: false,
        lands: true,
        analyzes: false,
      ));
      // A tool from before says nothing of how it takes: all or nothing.
      expect(standingOf(line, 'b.ticket'), (
        name: 'b.ticket',
        suites: null,
        files: 2,
        work: null,
        longest: null,
        since: t0,
        takesWhatIsLeft: false,
        first: false,
        last: false,
        lands: false,
        analyzes: false,
      ));
      expect(standingOf(line, 'c.ticket').suites, isNull);
      expect(standingOf(line, 'd.ticket'), (
        name: 'd.ticket',
        suites: null,
        files: null,
        work: null,
        longest: null,
        since: null,
        takesWhatIsLeft: false,
        first: false,
        last: false,
        lands: false,
        analyzes: false,
      ));
      ticket(
        'f.ticket',
        told: {'state': 'waiting', 'what': 'timeout 9 flutter analyze'},
      );
      expect(standingOf(line, 'f.ticket').analyzes, isTrue);
      ticket('e.ticket', told: {'state': 'waiting', 'first': true});
      expect(standingOf(line, 'e.ticket').first, isTrue);
    });

    test("--list shows the build's wide check at the head of the waiting, "
        'and says so', () {
      ticket(ticketName(ago(3600).microsecondsSinceEpoch, 1), told: {
        'state': 'waiting',
        'what': 'lane',
        'work': 600,
      });
      ticket(ticketName(t0.microsecondsSinceEpoch, 2), told: {
        'state': 'waiting',
        'what': 'wide',
        'work': 44000,
        'first': true,
      });
      final rows = describeLine(line, now: t0);
      expect(rows[0], startsWith('1. waiting · first in line · '));
      expect(rows[0], contains(' · wide · '));
      expect(rows[1], isNot(contains('first in line')));
    });

    test('--list shows the running runs, then the waiting ones in turn', () {
      final aMinuteAgo = ago(60).microsecondsSinceEpoch;
      ticket(ticketName(aMinuteAgo, 1), told: {
        'state': 'waiting',
        'what': 'long',
        'work': 3600,
      });
      ticket(ticketName(t0.microsecondsSinceEpoch, 2), told: {
        'state': 'running',
        'suites': 5,
        'what': 'running',
        'work': 3000,
      });
      ticket(ticketName(aMinuteAgo, 3), told: {
        'state': 'waiting',
        'what': 'short',
        'files': 2,
        'work': 120,
      });
      final rows = describeLine(line, now: t0);
      expect(rows, hasLength(3));
      expect(rows[0], startsWith('1. running 5 suites · ~50 machine-min'));
      expect(rows[1], startsWith('2. waiting · 2 files · ~2 machine-min'));
      expect(rows[1], contains(' · short · '));
      expect(rows[2], contains(' · long · '));
    });
  });

  group('a turn', () {
    late Directory line;
    setUp(() => line = Directory.systemTemp.createTempSync('queue_fx'));
    tearDown(() => deleteTempQuietly(line));

    List<String> tickets() => [
      for (final entity in line.listSync())
        if (entity.path.endsWith('.ticket')) entity.uri.pathSegments.last,
    ];

    /// A settled ticket another run took at [microseconds], telling [told].
    File standing(int microseconds, Map<String, Object> told) {
      final file = File('${line.path}/${ticketName(microseconds, 1)}')
        ..writeAsStringSync('1\n')
        ..setLastModifiedSync(DateTime(2020));
      File('${file.path}.json').writeAsStringSync(jsonEncode(told));
      return file;
    }

    File runningBefore(int microseconds, int suites) =>
        standing(microseconds, {'state': 'running', 'suites': suites});

    /// A ticket asked for after this run's own, telling [told].
    File askedAfter(Map<String, Object> told) => standing(
      DateTime.now().microsecondsSinceEpoch + 1000000000,
      told,
    );

    test('alone in an empty line it takes all ten, says what it took, and '
        'gives its ticket back', () async {
      final said = <String>[];
      final ran = await inTurn(
        'a run',
        (suites) async => (
          suites,
          tickets().length,
          standingOf(line, tickets().single).suites,
        ),
        line: line,
        room: () async => true,
        say: said.add,
      );
      expect(ran, (10, 1, 10));
      expect(tickets(), isEmpty);
      expect(said, isEmpty);
    });

    test('🗣️with the line\'s file at fourteen, beside two runs holding ten '
        'it starts at once on the four left', () async {
      File('${line.path}/$kSuitesFile').writeAsStringSync('14');
      final first = runningBefore(1, 5);
      runningBefore(2, 5);
      final events = <String>[];
      var looks = 0;
      await inTurn(
        'a run',
        (suites) async => events.add('ran at $suites'),
        line: line,
        room: () async => true,
        say: (_) => events.add('waits'),
        lookAgain: Duration.zero,
        ended: (file) => nameOf(file) == nameOf(first) && ++looks > 2,
      );
      expect(events, ['ran at 4']);
    });

    test('behind two runs holding the ten it starts only once one of them '
        'is given back — at five, beside the one still running', () async {
      final first = runningBefore(1, 5);
      runningBefore(2, 5);
      final events = <String>[];
      var asked = 0;
      await inTurn(
        'a run',
        (suites) async => events.add('ran at $suites'),
        line: line,
        room: () async => true,
        say: (_) => events.add('waits'),
        lookAgain: Duration.zero,
        ended: (file) {
          // The first run is given back on its third look.
          if (nameOf(file) != nameOf(first)) return false;
          asked++;
          final gone = asked == 3;
          events.add(gone ? 'given back' : 'held');
          return gone;
        },
      );
      expect(events, [
        'held', 'waits', 'held', 'given back', //
        // Asked once more under the line's lock before it starts.
        'ran at 5',
      ]);
      expect(first.existsSync(), isFalse);
    });

    /// The looks that went by before each reading of the line by a run that
    /// waits behind another, till it was read [times] — with [between] done
    /// after the first.
    Future<List<int>> looksBeforeReadings(
      int times, {
      void Function()? between,
    }) async {
      final first = runningBefore(1, 10);
      final read = <int>[];
      var looks = 0;
      var waits = true;
      Future<void> count() async {
        while (waits) {
          // One turn of the loop for each look: both wait no time at all.
          await Future<void>.delayed(Duration.zero);
          looks++;
        }
      }

      final counting = count();
      await inTurn(
        'a run',
        (_) async => waits = false,
        line: line,
        room: () async => true,
        say: (_) {},
        lookAgain: Duration.zero,
        ended: (file) {
          if (nameOf(file) != nameOf(first)) return false;
          read.add(looks);
          looks = 0;
          if (read.length == 1) between?.call();
          return read.length >= times;
        },
      );
      await counting;
      return read;
    }

    test('a line that has not moved is read again only every tenth look — '
        'and then a run that was killed is found gone', () async {
      final read = await looksBeforeReadings(3);
      expect(read.sublist(1, 3), [kLooksUnread, kLooksUnread]);
    });

    test('a line that moved is read at the next look', () async {
      final read = await looksBeforeReadings(
        2,
        between: () => noteUsage(line),
      );
      expect(read[1], 1);
    });

    test('🚨the line moved while the machine was measured: it reads the line '
        'again under the lock before it starts', () async {
      final events = <String>[];
      File? took;
      var looks = 0;
      await inTurn(
        'a run',
        (suites) async => events.add('ran at $suites'),
        line: line,
        room: () async {
          events.add('room measured');
          // Another run took all ten while this one measured.
          took ??= runningBefore(1, 10);
          return true;
        },
        say: (_) => events.add('waits'),
        lookAgain: Duration.zero,
        ended: (file) {
          if (nameOf(file) != nameOf(took!)) return false;
          looks++;
          final gone = looks == 3;
          if (gone) events.add('given back');
          return gone;
        },
      );
      expect(events, [
        'room measured', 'waits', 'given back', //
        'room measured', 'ran at 10',
      ]);
    });

    test('at its turn with no room it asks again, and runs once there is '
        'room', () async {
      final events = <String>[];
      var asks = 0;
      await inTurn(
        'a run',
        (suites) async => events.add('ran at $suites'),
        line: line,
        room: () async {
          asks++;
          events.add('room? ${asks == 3}');
          return asks == 3;
        },
        say: (_) => events.add('said'),
        askAgain: Duration.zero,
      );
      expect(events, [
        'room? false', 'said', 'room? false', 'room? true', 'ran at 10', //
      ]);
    });

    test('a one-file flutter test alone takes one suite', () async {
      final ran = await inTurn(
        'a run',
        (suites) async => suites,
        files: 1,
        line: line,
        room: () async => true,
      );
      expect(ran, 1);
    });

    test('a run of many batches keeps its ticket, says what each holds, and '
        'is decided afresh at every batch', () async {
      late File behind;
      Standing? whileWaiting;
      final seen = await standInLine(
        'a run',
        (turn) async {
          final mine = tickets().single;
          final first = await turn.take(files: 40, work: 2400, longest: 90);
          final whileRunning = standingOf(line, mine);
          turn.putDown();
          final between = standingOf(line, mine);
          // Another long run asks while the first batch runs.
          behind = askedAfter({'state': 'waiting'});
          final second = await turn.take(files: 40, work: 2400, longest: 800);
          return (
            first,
            whileRunning,
            between.suites,
            second,
            (tickets()..sort()).first == mine,
          );
        },
        line: line,
        room: () async {
          // What the rest of the line reads of a run deciding its batch.
          whileWaiting ??= standingOf(line, (tickets()..sort()).first);
          return true;
        },
        ended: (_) => false,
      );
      expect(whileWaiting!.suites, isNull);
      expect(whileWaiting!.files, 40);
      expect(whileWaiting!.work, 2400);
      expect(whileWaiting!.longest, 90);
      expect(
        whileWaiting!.takesWhatIsLeft,
        isTrue,
        reason: 'the rest of the line keeps nothing for a run of this tool '
            'that it would not take',
      );
      expect(seen.$1, 10);
      expect(seen.$2.suites, 10);
      expect(seen.$2.files, 40);
      expect(seen.$2.work, 2400);
      expect(seen.$2.longest, 90);
      expect(seen.$3, isNull);
      // Half of the ten is five; what its longest file leaves is three.
      expect(seen.$4, 3);
      expect(seen.$5, isTrue);
      expect(tickets(), [nameOf(behind)]);
    });

    test('🚨a long run at its next batch takes what a short run that waited '
        'longer leaves it — it waits nothing out', () async {
      // ↩️Until 유저 10-20 (「…6개만쓴다거나 이런거 안일어나게」) it waited
      // second, then first, until the short run was given back, and held
      // all ten again — nine standing free meanwhile.
      final events = <String>[];
      late File short;
      var looks = 0;
      await standInLine(
        'a run',
        (turn) async {
          events.add('batch at ${await turn.take()}');
          turn.putDown();
          short = standing(
            DateTime.now()
                .subtract(const Duration(minutes: 1))
                .microsecondsSinceEpoch,
            {
              'state': 'waiting',
              'files': 1,
              'work': 30,
              'takesWhatIsLeft': true,
            },
          );
          events.add('batch at ${await turn.take()}');
          turn.putDown();
        },
        line: line,
        room: () async => true,
        say: (_) => events.add('waits'),
        lookAgain: Duration.zero,
        ended: (file) {
          if (nameOf(file) != nameOf(short)) return false;
          looks++;
          if (looks == 2) {
            File('${short.path}.json').writeAsStringSync(
              jsonEncode({
                'state': 'running',
                'suites': 1,
                'files': 1,
                'work': 30,
              }),
            );
            events.add('short runs at 1');
          }
          return false;
        },
      );
      expect(events, [
        'batch at 10', //
        // The short run is first in line and takes its one; the long run
        // takes the nine beside it, never waiting.
        'short runs at 1', 'batch at 9',
      ]);
    });

    test("a run that stands first says so on its ticket — the line's every "
        'run of this tool reads it at the head; any other says not', () async {
      Future<Standing> told({required bool first}) => standInLine(
        'a run',
        (turn) async {
          await turn.take(files: 1);
          return standingOf(line, tickets().single);
        },
        first: first,
        line: line,
        room: () async => true,
      );
      expect((await told(first: true)).first, isTrue);
      expect((await told(first: false)).first, isFalse);
    });

    test('🆕one that stands last waits for the machine to have some to spare, '
        'and takes no more', () async {
      final spares = [0, 0, 3];
      await standInLine(
        'the check nobody asked for',
        (turn) async {
          expect(standingOf(line, tickets().single).last, isTrue);
          expect(await turn.take(files: 40, work: 44000), 3);
        },
        last: true,
        line: line,
        spare: () async => spares.removeAt(0),
        room: () async => true,
        askAgain: Duration.zero,
      );
      expect(spares, isEmpty);
    });

    test('🚨and a build that waits on it calls it to the head', () async {
      File('${line.path}/$kHurryFile').writeAsStringSync('');
      await standInLine(
        'the check',
        (turn) async {
          await turn.take(files: 40, work: 44000);
          final stands = standingOf(line, tickets().single);
          expect((stands.first, stands.last), (true, false));
        },
        last: true,
        line: line,
        spare: () async => fail('asked of one that stands last alone'),
        room: () async => true,
      );
      File('${line.path}/$kHurryFile').deleteSync();
    });

    test('🆕an analysis is let beside another by what the machine says as it '
        'asks, and no other run asks', () async {
      const analysis = 'dart analyze';
      final says = [1, 1, 2];
      await standInLine(analysis, line: line, room: () async => true, (
        first,
      ) async {
        expect(await first.take(files: 1), 1);
        await standInLine(
          analysis,
          (second) async => expect(await second.take(files: 1), 1),
          line: line,
          room: () async => true,
          analyses: () => says.length > 1 ? says.removeAt(0) : says.single,
          lookAgain: Duration.zero,
        );
        await standInLine(
          'timeout 9 flutter test',
          (run) async => expect(await run.take(files: 1), 1),
          line: line,
          room: () async => true,
          analyses: () => fail('asked of an analysis alone'),
        );
      }, analyses: () => 1);
      expect(says, [2]);
    });

    test('the analyses side by side are what the memory left holds', () {
      expect(analysesInMemory(kLeftOfMemory + kMemoryOfAnAnalysis), 2);
      expect(analysesInMemory(kLeftOfMemory + kMemoryOfAnAnalysis - 1), 1);
      expect(analysesInMemory(48000), 2, reason: 'never a third');
      expect(analysesInMemory(null), 1, reason: 'off Windows');
    });

    test('the memory left is real, and the suites are what it holds', () {
      expect(suitesInMemory(4800), 0);
      expect(suitesInMemory(kLeftOfMemory + memoryOfARun(3)), 3);
      expect(suitesInMemory(null), kMachineSuites, reason: 'off Windows');
      expect(freeMemoryMb(), Platform.isWindows ? greaterThan(0) : isNull);
    });

    test('🚨a run begins where the real memory holds its compiler too — and '
        'what was begun a moment ago has not taken its own yet', () async {
      // 관제 2027-01-02 15:2x: twelve compilers held more than the testers.
      final line = Directory.systemTemp.createTempSync('queue_memory');
      addTearDown(() => deleteAfterSessionEnds(line));
      File('${line.path}/$kSuitesFile').writeAsStringSync('18');
      final enough = kLeastOfMemory + memoryOfARun(1);
      var freeMb = enough - 1;
      var looks = 0;
      Future<int> begins({int files = 1, int? moreAt}) => standInLine(
        'a run',
        (turn) => turn.take(files: files),
        line: line,
        room: () async => true,
        free: () {
          if (++looks == moreAt) freeMb = 60000;
          return freeMb;
        },
        say: (_) {},
        lookAgain: Duration.zero,
        askAgain: Duration.zero,
      );
      expect(await begins(), 1, reason: 'alone it waits for nothing');
      final other = Ticket.take(line, 'another')..running(2, 40);
      addTearDown(other.giveBack);
      expect(memoryPromised(line), memoryOfARun(2));
      expect(
        memoryPromised(line, now: DateTime.now().add(kTakesItsMemory)),
        0,
        reason: 'it holds it by then, and what is free says so',
      );
      looks = 0;
      freeMb = enough + memoryOfARun(2) - 1;
      expect(await begins(moreAt: 4), isPositive);
      expect(looks, greaterThanOrEqualTo(4), reason: 'it waited for it');
    });

    test('🚨a third tree is opened once one of two has compiled', () async {
      final line = Directory.systemTemp.createTempSync('queue_trees');
      addTearDown(() => deleteAfterSessionEnds(line));
      File('${line.path}/$kSuitesFile').writeAsStringSync('18');
      final one = Ticket.take(line, 'one')..running(1, 1);
      addTearDown(one.giveBack);
      expect(treesAreOpening(line), isFalse);
      final two = Ticket.take(line, 'two')..running(1, 1);
      var looks = 0;
      final got = standInLine(
        'a run',
        (turn) => turn.take(files: 1),
        line: line,
        room: () async => true,
        free: () {
          if (++looks == 4) two.giveBack();
          return 60000;
        },
        say: (_) {},
        lookAgain: Duration.zero,
        askAgain: Duration.zero,
      );
      expect(treesAreOpening(line), isTrue);
      expect(
        treesAreOpening(line, now: DateTime.now().add(kTakesItsMemory)),
        isFalse,
      );
      expect(await got, 1);
      expect(looks, greaterThanOrEqualTo(4), reason: 'it waited for one');
    });

    test('🚨a run that stands first reads ITSELF at the head: it takes what '
        'stands free before a short run that waited longer', () async {
      // The runs of this tool hold back for it; were it to read itself
      // behind, the suites they leave it would stand free.
      runningBefore(1, 5);
      final anHourAgo = DateTime.now().subtract(const Duration(hours: 1));
      final short = standing(
        anHourAgo.microsecondsSinceEpoch,
        {'state': 'waiting', 'files': 5, 'work': 30, 'takesWhatIsLeft': true},
      );
      final events = <String>[];
      var looks = 0;
      await standInLine(
        'the wide check',
        (turn) async => events.add(
          'ran at ${await turn.take(files: 40, work: 44000)}',
        ),
        first: true,
        line: line,
        room: () async => true,
        say: (_) => events.add('waits'),
        lookAgain: Duration.zero,
        ended: (file) => nameOf(file) == nameOf(short) && ++looks > 3,
      );
      expect(events, ['ran at 5']);
    });

    test('a run that asked for fewer is handed fewer', () async {
      final ran = await inTurn(
        'a run',
        (suites) async => suites,
        asked: 3,
        line: line,
        room: () async => true,
      );
      expect(ran, 3);
    });

    test('🆕a run in two checkouts stands in two places: each holds no more '
        'than half, and the one that steps out is counted no more', () async {
      await standInLine(
        'the wide check',
        (turn) async {
          final twin = turn.another();
          expect(tickets(), hasLength(1), reason: 'it stands as it takes');
          expect(await turn.take(files: 40, work: 44000, half: true), 5);
          expect(await twin.take(files: 40, work: 44000, half: true), 5);
          expect(tickets(), hasLength(2));
          for (final ticket in tickets()) {
            expect(standingOf(line, ticket).first, isTrue);
          }
          turn.putDown();
          twin
            ..putDown()
            ..stepOut();
          expect(tickets(), hasLength(1));
          expect(await turn.take(files: 40, work: 44000), 10);
          turn
            ..putDown()
            ..stepOut();
          expect(tickets(), isEmpty);
          expect(
            await turn.take(files: 40, work: 44000),
            10,
            reason: 'and it stands there again as it takes',
          );
        },
        first: true,
        line: line,
        room: () async => true,
      );
      expect(tickets(), isEmpty);
    });

    test('🚨a batch at its last files holds no more than they need, and the '
        'rest is free to who waits', () async {
      await standInLine(
        'a run',
        (turn) async {
          expect(await turn.take(files: 40, work: 44000, longest: 90), 10);
          final mine = tickets().single;
          turn.keep(1);
          final now = standingOf(line, mine);
          expect((now.suites, now.files, now.longest), (1, 40, 90));
          final other = turn.another();
          expect(await other.take(files: 40, work: 44000), 9);
          other
            ..putDown()
            ..stepOut();
          turn.putDown();
          expect(standingOf(line, mine).suites, isNull);
        },
        line: line,
        room: () async => true,
      );
    });

    test('🆕a place nobody wants any more stops waiting, and holds '
        'nothing', () async {
      runningBefore(1, 10);
      var looks = 0;
      await standInLine(
        'the wide check',
        (turn) async {
          expect(await turn.take(files: 40, wanted: () => ++looks < 4), 0);
          expect(
            tickets().where((t) => standingOf(line, t).suites != null),
            hasLength(1),
            reason: 'the one that ran before',
          );
        },
        line: line,
        room: () async => true,
        ended: (_) => false,
        say: (_) {},
        lookAgain: Duration.zero,
      );
      expect(looks, 4);
    });

    test('a run that throws still gives its ticket back', () async {
      await expectLater(
        inTurn<void>(
          'a run',
          (_) async => throw StateError('red'),
          line: line,
          room: () async => true,
        ),
        throwsStateError,
      );
      expect(tickets(), isEmpty);
    });
  });

  group("the machine's room", () {
    test('🚨the line asks for the headroom alone — its runs take none of the '
        'four places', () async {
      // 유저 tests-crowd-the-machine-Q9 「line」(10-20): at 18:00 the line used
      // six suites of ten while nineteen runs waited, every place held.
      final asked = <bool>[];
      final room = await machineHasRoom(
        measure: ({required headroomAlone}) async {
          asked.add(headroomAlone);
          return (
            taken: 9,
            freeGb: 4,
            room: headroomAlone,
            runs: const <FlutterRun>[],
            bashRead: true,
          );
        },
      );
      expect(asked, [true]);
      expect(room, isTrue);
    });

    // 관제 2027-01-01 (the-main-pc-c-drive-keeps-filling-up): each session
    // had a number of its own to stop at.
    test('🚨nor is a run started on a drive with less than four GB, and the '
        'drive is named', () async {
      var asked = 0;
      Future<bool> room(double? gb) => machineHasRoom(
        measure: ({required headroomAlone}) async {
          asked++;
          return (
            taken: 0,
            freeGb: 9,
            room: true,
            runs: const <FlutterRun>[],
            bashRead: true,
          );
        },
        full: () => driveTooFull(free: (_) => gb),
      );
      expect(await room(3.9), isFalse);
      expect(asked, 0);
      expect(await room(4), isTrue);
      expect(await room(null), isTrue, reason: 'off Windows none is read');
      final said = driveTooFull(free: (_) => 3.94);
      expect(
        said,
        allOf(
          contains(runTempHome(Platform.environment).path),
          contains('3.9'),
        ),
        reason: "the drive asked is the runs' own",
      );
    });

    test('this machine says what its drive has free', () {
      expect(freeDiskGb(Directory.systemTemp.path), greaterThan(0));
      expect(freeDiskGb(r'Q:\no such drive'), isNull);
    }, testOn: 'windows');

    test('⛔a machine that could not be measured has no room', () async {
      expect(await machineHasRoom(measure: ({required headroomAlone}) async {
        return null;
      }), isFalse);
    });
  });

  group("the line's record of itself", () {
    late Directory line;
    setUp(() => line = Directory.systemTemp.createTempSync('queue_fx'));
    tearDown(() => deleteTempQuietly(line));

    /// The suites held and how many wait, of each row.
    List<String> rows() => [
      for (final row in File('${line.path}/$kUsageFile').readAsLinesSync())
        row.split('\t').skip(1).take(2).join('\t'),
    ];

    test('a turn writes a row as it waits, takes its suites, puts them down '
        'and leaves: the suites held, and how many wait', () async {
      await standInLine(
        'a run',
        (turn) async {
          await turn.take();
          turn.putDown();
        },
        line: line,
        room: () async => true,
      );
      expect(rows(), ['0\t1', '10\t0', '0\t1', '0\t0']);
    });

    test('a row counts every ticket there — running, waiting, or one that '
        'said nothing', () {
      File('${line.path}/a.ticket').writeAsStringSync('1\n');
      File('${line.path}/a.ticket.json').writeAsStringSync(
        jsonEncode({'state': 'running', 'suites': 5}),
      );
      File('${line.path}/b.ticket').writeAsStringSync('1\n');
      File('${line.path}/c.ticket').writeAsStringSync('1\n');
      File('${line.path}/c.ticket.json').writeAsStringSync(
        jsonEncode({'state': 'running', 'suites': 3}),
      );
      noteUsage(line);
      expect(rows(), ['8\t1']);
    });

    // 관제 2026-12-18 (card a-whole-suite-affected-run-read-as-a-blocked-
    // line): who held the line took the sessions' transcripts to tell.
    test('🆕a row names the runs that hold suites, and those that wait — '
        'by the folder they run in and what they run', () {
      void ticket(String name, Map<String, Object> about) {
        File('${line.path}/$name.ticket').writeAsStringSync('1\n');
        File('${line.path}/$name.ticket.json')
            .writeAsStringSync(jsonEncode(about));
      }

      ticket('a', {
        'state': 'running',
        'suites': 9,
        'what': 'affected_tests',
        'where': r'C:\anicel\.claude\worktrees\lane-one',
      });
      ticket('b', {
        'state': 'waiting',
        'what': 'timeout 900\tflutter test a|b_test.dart',
        'where': '/c/anicel/.claude/worktrees/lane-two/',
      });
      File('${line.path}/c.ticket').writeAsStringSync('1\n');
      noteUsage(line);

      final row = File('${line.path}/$kUsageFile').readAsLinesSync().single;
      expect(row.split('\t').skip(1).toList(), [
        '9',
        '2',
        'lane-one affected_tests=9',
        'lane-two timeout 900 flutter test a/b_test.dart | c.ticket',
      ]);
    });

    test('⛔a record past its size keeps its later half', () {
      final file = File('${line.path}/$kUsageFile')
        ..writeAsStringSync(
          '${List.filled(kUsageKeeps ~/ 20, '${t0.toIso8601String()}\t1\t1').join('\n')}\n',
        );
      noteUsage(line);
      final kept = file.readAsLinesSync();
      expect(file.lengthSync(), lessThan(kUsageKeeps));
      // The newest row — an empty line's: none held, none waiting, no names.
      expect(kept.last, endsWith('\t0\t0\t\t'));
    });

    test('how long runs waited, and the suites held meanwhile — a row stands '
        'until the next, the last until the end', () {
      String row(int seconds, int held, int waiting) =>
          '${t0.add(Duration(seconds: seconds)).toIso8601String()}'
          '\t$held\t$waiting';
      final record = [
        row(120, 3, 0),
        'not a row',
        row(0, 5, 2),
        row(60, 10, 1),
      ];
      final whole = usageOf(
        record,
        from: t0,
        to: t0.add(const Duration(seconds: 180)),
      );
      expect(whole.waited, const Duration(seconds: 120));
      expect(whole.held, 7.5);
      // From halfway through the first row, and a row before the window.
      final later = usageOf(
        record,
        from: t0.add(const Duration(seconds: 30)),
        to: t0.add(const Duration(seconds: 180)),
      );
      expect(later.waited, const Duration(seconds: 90));
      expect(later.held, closeTo((5 * 30 + 10 * 60) / 90, 1e-9));
      // While nobody waits, nothing is counted.
      expect(
        usageOf([row(0, 2, 0)], from: t0, to: t0.add(const Duration(hours: 1)))
            .waited,
        Duration.zero,
      );
    });

    test('🆕the suite-hours each run held, by the name its rows give it — '
        'and a row that names its runs counts as one that does not', () {
      String row(int minutes, int held, int waiting, String holders) =>
          '${t0.add(Duration(minutes: minutes)).toIso8601String()}'
          '\t$held\t$waiting\t$holders\t';
      final record = [
        row(60, 9, 0, 'lane-one affected_tests=9'),
        // A row from before runs were named: it names none.
        '${t0.toIso8601String()}\t4\t0',
        row(30, 18, 1, 'lane-one affected_tests=9 | lane-two x=y z=9'),
      ];
      final hours = holdersOf(
        record,
        from: t0,
        to: t0.add(const Duration(minutes: 90)),
      );
      expect(
        hours.keys,
        unorderedEquals(['lane-one affected_tests', 'lane-two x=y z']),
      );
      expect(hours['lane-one affected_tests'], closeTo(9 * 1.0, 1e-9));
      expect(hours['lane-two x=y z'], closeTo(9 * 0.5, 1e-9));
      // And who waited, by its folder.
      final waits = waitersOf(
        [
          '${t0.toIso8601String()}\t9\t2\tx a=9\tlane-one a b | lane-one c',
          '${t0.add(const Duration(minutes: 30)).toIso8601String()}'
              '\t9\t1\tx a=9\tlane-two d',
          '${t0.add(const Duration(minutes: 45)).toIso8601String()}\t9\t0\t\t',
        ],
        from: t0,
        to: t0.add(const Duration(minutes: 90)),
      );
      expect(waits.keys, unorderedEquals(['lane-one', 'lane-two']));
      expect(waits['lane-one'], closeTo(1.0, 1e-9));
      expect(waits['lane-two'], closeTo(0.25, 1e-9));
      // The named rows count in usageOf as the counts alone did.
      expect(
        usageOf(record, from: t0, to: t0.add(const Duration(minutes: 90)))
            .waited,
        const Duration(minutes: 30),
      );
    });
  });
}
