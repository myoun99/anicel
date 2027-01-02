// ONE LINE OF TEST RUNS FOR THE WHOLE MACHINE, and ten suites at once
// between all of them, taken shortest first by the work each says it has —
// the longer a run has waited, the further forward it comes — and what the
// runs ahead leave of the ten goes to the next, so none stands free while
// a run waits.
//
//   bash tool/run.sh test_queue flutter test <files…>   run it in its turn
//   bash tool/run.sh test_queue timeout 300 flutter test <files…>
//   bash tool/run.sh test_queue --list                  who runs, who waits
//   bash tool/run.sh test_queue --usage [hours]         how much stood free,
//                                                       and who held it
//   bash tool/run.sh test_queue --window <minutes> <who…>
//                    a measurement window: nothing new starts till it closes
//                    (`--window close <who…>`, or its deadline —
//                    measure_window.dart)
//
// `affected_tests` takes its turn here by itself — a session that runs it
// waits for nothing else first.
//
// 🗣️유저 2026-10-18, tests-crowd-the-machine-Q1 「b + ③」 — b is 「②기계
// 하나의 테스트 대기열: CI 서버처럼 기계에 테스트 「자리」를 고정해(예: 실행
// 2개 × 동시 8) 세션들이 일을 넣으면 하나의 실행기가 차례로 돌린다 — 20초마다
// 묻는 폴링이 없어지고, 코어를 넘겨 나눠 먹지 않아 전체 처리량이 오른다」. And
// 10-19: 「기계가 비엇는지? 레인이 비엇는지 일일이 감시로 손으로 확인하는거말고
// ci로해서 자원 안쓰게한다」, then 「최대가 10만되게 할수있나. 지금상태면
// 단독진행일때 5개제한이잖아」.
//
// WHY, measured on the main PC (20 logical cores) on 2026-10-18 · 19: one
// run fills the CPU at about ten suites at once, and ten is what every run
// takes when nobody says otherwise (package:test's default, half the
// cores) — so four session runs were forty suites on twenty cores. The same
// 60 files in two runs side by side took 145s at five suites each and 155s
// at ten each. And every session that waited asked `flutter_room` every
// twenty seconds: a PowerShell walk of every process on the machine, one to
// two seconds of CPU each time, from every waiting script at once.
//
// HOW. A run takes a ticket in the machine's own folder (the one
// `tool/run.sh` builds its exes in, shared by every worktree), named by the
// moment it asked, so the names sort in turn order. It holds the ticket's
// lock for as long as it lives; a ticket whose lock can be taken belongs to
// a run that is gone. That is the law `SessionScratch._runHasEnded` keeps
// for the app's per-run rooms — two places, not three: change both or
// neither. A run that waits lists the folder every two seconds and
// launches nothing. Before each `flutter test` it launches ([Turn.take] —
// a run of many batches asks at every batch), a run whose turn has come
// asks the machine once whether there is room — CLAUDE.md's 4GB, measured
// before every launch; ⛔not its four places, which the line's runs take
// none of (유저 tests-crowd-the-machine-Q9 「line」, at the head of
// `flutter_room.dart`) — and asks again only while there is none. How many suites it takes ([suitesToRun]) is decided
// under one lock for the whole line, so two runs deciding in the same
// instant cannot both take the machine.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'bash_executable.dart';
import 'flutter_room.dart';
import 'measure_window.dart';
import 'process_tree.dart';
import 'stuck_stacks.dart' show sdkDart;
import 'test_seconds.dart';

/// The suites every run in the line holds between them, when the line names
/// no number of its own ([machineSuitesOf]). ⚖️TEN, AS MEASURED: one run
/// filled the CPU at ten, and two runs side by side were fastest at ten
/// between them (145s at five each, 155s at ten each).
/// 🪦It was two places of six for a morning — twelve, on a guess — and then
/// two of five, which kept a run alone in the line at five (유저 10-19:
/// 「최대가 10만되게 할수있나. 지금상태면 단독진행일때 5개제한이잖아」).
/// A run beside another long one takes half ([_wants]), so two run side by
/// side and the tail of one is filled by the other.
const kMachineSuites = 10;

/// The file in the line's folder that says how many suites this machine's
/// runs hold between them — a whole number and nothing else.
///
/// 🗣️유저 10-21: 「10줄이 진짜 괜찮나? 저번에 10줄아니면 20줄으로 확인하지
/// 않았나. 12줄이나 15줄이나. 좀 더 효율적으로 자원 극한으로 끌어서
/// 하고싶은데. pc 자원 더써도되」 — ten was the better of two points, ten and
/// twenty, measured under the Balanced power plan, and nothing between them
/// was. The number is the machine's, as its test times are, and every look
/// reads it again: a line is measured at twelve, fourteen, sixteen while
/// its runs go on, and a machine with fewer cores keeps its own.
/// ⚠️A run of a tool from before this file holds to ten whatever it says.
///
/// 📏THE MAIN PC SAYS 18 (measured 10-21 01:45–08:08, Best performance
/// power plan, half-hour blocks of 10 · 14 · 16 · 18 · 20 in turn, the
/// first six minutes of each left out). Suites truly at work — those held
/// over how much slower each file ran than its own record — were 10.0 at
/// ten (four blocks), 10.9 at fourteen, 12.9 at sixteen, 14.5 at eighteen
/// and 12.2 at twenty, where each file ran 16% slower; no file went flaky
/// at any of them. Other machines keep ten until they are measured.
///
/// 📏THE SURFACE PRO 11 SAYS 8 (measured 10-27 15:56–18:46; Core Ultra 7
/// 268V, four performance cores and four low-power ones, eight threads;
/// Best performance, on AC). Its line saw almost no runs, so the same 90
/// untagged files (1,492 record-seconds) ran through it alone at each
/// count, 38 times in mirrored order. Suites truly at work, with the
/// load of other processes taken out (each core of it cost about one):
/// 4.1 at four, 4.4 at six, 4.6 at eight, 4.5 at ten, 4.3 at twelve, 4.6
/// at fourteen, 4.1 at sixteen — flat from six to fourteen, and fourteen
/// side by side with ten lost by 0.5 in four pairs. At the same work the
/// fewer suites win: each file ran 1.8 times its four-suite time at eight
/// against 2.4 at ten, with less memory held. No file failed at any count.
const kSuitesFile = 'suites';

/// What a run that stands in no line ([outsideTheLine]) lays beside the
/// tickets: held as one is, and read by no one who counts the line's runs.
const kBeside = '.beside';

/// The suites held beside [line] by runs that stand outside it. One that is
/// gone holds none, and its note goes.
int suitesBeside(Directory line) {
  var held = 0;
  final now = DateTime.now();
  try {
    for (final entity in line.listSync()) {
      if (entity is! File || !entity.path.endsWith(kBeside)) continue;
      // As young as a ticket may be before it is locked ([heldTickets]).
      final young = now.difference(entity.lastModifiedSync()) < kTicketSettles;
      if (!young && runHasEnded(entity)) {
        _deleteQuietly(entity);
        _deleteQuietly(File('${entity.path}.json'));
        continue;
      }
      held += standingOf(line, entity.uri.pathSegments.last).suites ?? 0;
    }
  } on FileSystemException {
    // No folder yet: nobody stands beside it.
  }
  return held;
}

/// The suites [line] holds between its runs now: what the machine holds
/// ([suitesNamed]) less what runs outside the line hold ([suitesBeside]) —
/// and [suitesLeftToTheLine] at the least, so that the line never stands
/// still for one of them.
///
/// 관제 2027-01-02: a land's gate ran ten suites on top of the line's
/// eighteen — twenty-eight testers on sixteen cores — and four files of it
/// ran out of their time that are green. The number is the machine's, as
/// 유저 set it; who runs outside the line is counted in it.
int machineSuitesOf(Directory line) {
  final named = suitesNamed(line);
  return math.max(suitesLeftToTheLine(named), named - suitesBeside(line));
}

/// What a run outside the line — a land's gate — leaves the line of the
/// [named] suites of its machine: four, or a third where that is fewer.
///
/// 🗣️유저 2027-01-02: 「병목안생기게 가장 빠르게 착지하는걸 최우선으로」. A
/// gate held ten of eighteen whatever the machine held ([kMachineSuites]),
/// and that noon six of twenty cores stood idle beside it: every lane waits
/// for it, so what the line's runs do not need is its. ↩️The line kept a
/// third, six, till then. The machine's number is as it was.
int suitesLeftToTheLine(int named) => math.min(4, (named + 2) ~/ 3);

/// The most suites a run outside [line] holds at once: all but what it leaves
/// the line.
int suitesOutsideOf(Directory line) {
  final named = suitesNamed(line);
  return named - suitesLeftToTheLine(named);
}

/// The suites a run outside [line] may begin with now: what the machine holds
/// beside the runs that stand in the line already, as [freeMb] of real memory
/// has room for.
///
/// 🚨WHAT RUNS IS COUNTED, NOT WHAT THE LINE MAY STILL GIVE (관제 2027-01-02
/// 15:0x): a gate began ten beside sixteen that were running — the line gives
/// no more while it stands there, and takes none back — and with twenty-five
/// testers half a gigabyte of memory was left: the gate ended 224 files in
/// five minutes, where it ends two thousand.
int suitesFreeOf(Directory line, {required int? freeMb}) {
  final running = heldTickets(line, mine: '', ended: runHasEnded).fold<int>(
    0,
    (held, name) => held + (standingOf(line, name).suites ?? 0),
  );
  return math.max(
    0,
    math.min(
      suitesNamed(line) - running,
      suitesBegunIn(freeMb, promisedMb: memoryPromised(line)),
    ),
  );
}

/// The real memory, in MB, that the runs of [line] begun within
/// [kTakesItsMemory] have still to take, as far as it is known: what is free
/// is not yet less for them, and five begun at one look each saw it whole.
int memoryPromised(Directory line, {DateTime? now}) =>
    _justBegun(line, now).fold(0, (sum, suites) => sum + memoryOfARun(suites));

/// Whether as many runs of [line] as may ([kTreesOpenedAtOnce]) are opening
/// a tree now.
bool treesAreOpening(Directory line, {DateTime? now}) =>
    _justBegun(line, now).length >= kTreesOpenedAtOnce;

/// The runs that open a tree at once: each compiles it whole before its first
/// test, whatever it has to ask.
///
/// 관제 2027-01-02 16:1x: of nine runs at work six were of one or two files,
/// a minute of tests behind one to two minutes of a whole core and 1 to 1.6
/// GB, and a land's engine had 0.7 of a core beside them.
const kTreesOpenedAtOnce = 2;

/// The suites of each run of [line] begun within [kTakesItsMemory].
List<int> _justBegun(Directory line, DateTime? now) {
  final at = now ?? DateTime.now();
  final begun = <int>[];
  for (final name in heldTickets(line, mine: '', ended: runHasEnded)) {
    try {
      final about = jsonDecode(File('${line.path}/$name.json').readAsStringSync());
      if (about is! Map || about['state'] != 'running') continue;
      final began = DateTime.tryParse('${about['began'] ?? ''}');
      if (began == null || at.difference(began) >= kTakesItsMemory) continue;
      begun.add(about['suites'] as int? ?? 1);
    } on Object {
      // Written this moment, or gone.
    }
  }
  return begun;
}

/// How long a run takes to hold the memory it will: its compiler's first
/// program stands by then.
const kTakesItsMemory = Duration(seconds: 90);

/// How long a run outside the line waits for what runs there to end before it
/// begins with fewer than half of what it asks. It has laid its claim by
/// then, so the line begins nothing more in the meantime.
const kWaitsForTheLine = Duration(minutes: 3);

/// The suites the machine of [line] holds: what its [kSuitesFile] says, or
/// [kMachineSuites] when it says no whole number above zero.
int suitesNamed(Directory line) {
  try {
    final said = int.tryParse(
      File('${line.path}/$kSuitesFile').readAsStringSync().trim(),
    );
    if (said != null && said > 0) return said;
  } on FileSystemException {
    // No file: the line holds the default.
  }
  return kMachineSuites;
}

/// How often a run that waits looks at the line again.
const kLookAgain = Duration(seconds: 2);

/// How many looks at a line that has not moved ([lineMoved]) go by before a
/// run that waits reads every ticket again: a killed run gives nothing
/// back, and the order of the waiting shifts with the time they waited.
///
/// 🔬Main PC 2026-12-30, twenty tickets: reading them all takes a run
/// 63 ms, and each waiting run did it at every look — 0.6 of a core for
/// the twenty (card runs-that-wait-in-the-line-spend-a-core).
const kLooksUnread = 10;

/// How long a run whose turn has come waits to ask the machine again when
/// there was no room — the twenty seconds `lane.sh` waits between asks.
const kAskAgain = Duration(seconds: 20);

/// A ticket younger than this is not asked whether its run has ended: it
/// may be between being made and being locked, and taking its lock in that
/// instant would sweep a run that is alive.
const kTicketSettles = Duration(seconds: 2);

/// The line's folder on this machine, or null when it names none.
Directory? queueFolder(Map<String, String> environment) {
  final folder = machineCacheFolder(environment);
  return folder == null ? null : Directory('$folder/test_queue');
}

/// A ticket's name: when it was asked, so names sort in turn order, and
/// whose it is.
String ticketName(int microseconds, int processId) =>
    '${microseconds.toString().padLeft(17, '0')}-$processId.ticket';

/// A run whose work ([Standing.work]) is this many machine-seconds or less
/// does not halve a long run's share: ten minutes of one suite's time — a
/// handful of files, a mutant's check. ↩️It was 「two files or fewer」
/// (`kShortRun`, 유저 10-19 Q3 「짧은 실행은 틈에 끼운다」) until 유저 10-20
/// Q6 (「작은실행은 순서 앞당긴다거나 … 다 싹 개선해줘」): that day eleven runs
/// of three to thirteen files stood an hour and three quarters behind two
/// long runs, every one of them too long for the old rule.
const kSmallWork = 600;

/// What a run that cannot say its work is counted at: an hour of one
/// suite's time — long, so it does not jump the line. A whole suite is such
/// a run, and so is the ticket of a tool from before [Standing.work].
const kUnknownWork = 3600;

/// What an analysis is taken to be, in seconds: the middle of the four
/// gates' own that lay on the main PC on 2026-12-27 (248 to 1,643 s, each
/// beside other runs).
const kAnalysisWork = 450;

/// And one of the files it names ([_analyzesFiles]).
const kNearAnalysisWork = 60;

/// One held ticket as the line reads it: the suites its run holds, or null
/// while it waits; the test files its `flutter test` names — null when it
/// names none (the whole suite) or is no `flutter test`; the
/// machine-seconds that `flutter test` should take ([workOf]) — null when
/// it cannot say; the seconds the longest of those files should
/// ([longestOf]) — null the same way, and for a tool from before
/// 2026-12-27; since when a run of a tool from before 2026-10-21 says it
/// has waited ([Standing.since]) — null for every run of this tool, which
/// stands from its [name] ([askedAt]); whether its tool takes what is
/// left of its share ([suitesToRun]) — false for a tool from before, which
/// takes all of it or waits; whether it stands at the head of the line
/// ([Standing.first], [waitingInTurn]); and whether it is an analysis
/// ([Standing.analyzes], [suitesToRun]), read off what it runs; and whether
/// it stands at the end, for what nobody else wants ([Standing.last]); and
/// whether a lane waits for it to land ([Standing.lands], [waitingInTurn]).
///
/// ⚠️[Standing.since] IS READ, NEVER WRITTEN: a run of a tool from before
/// the run kept its place (tests-crowd-the-machine-Q15) counts its own wait
/// from its last batch and decides its turn by that, so the line reads it
/// so too — runs that each read the others as first left suites idle from
/// the evening it landed, and by midnight none of eighteen was held with
/// fifteen runs waiting. Once no such run is left it reads null for
/// everyone. ⚠️Whatever changes how the line orders its runs has to give
/// the order a run of the tool before it gives, for as long as one is in
/// line: each run decides its own turn. [Standing.first] alone may differ,
/// because only a run of a tool that reads it says it: that run reads
/// itself first and takes what is left, so the runs that hold back for it
/// hold back for one that takes, and a run of a tool from before that does
/// not hold back takes what it finds — no suite stands free either way.
typedef Standing = ({
  String name,
  int? suites,
  int? files,
  int? work,
  int? longest,
  DateTime? since,
  bool takesWhatIsLeft,
  bool first,
  bool last,
  bool lands,
  bool analyzes,
});

/// When the ticket [name] was asked, read off its name ([ticketName]).
DateTime? askedAt(String name) {
  final micros = int.tryParse(name.split('-').first);
  return micros == null ? null : DateTime.fromMicrosecondsSinceEpoch(micros);
}

int _workOf(Standing standing) => standing.work ?? kUnknownWork;

bool _isSmall(Standing standing) => _workOf(standing) <= kSmallWork;

/// The most suites [standing] can keep at work, or null when it cannot say:
/// one for each file it names, and never more than its work is times its
/// longest file — with more, the rest are done while that one goes on, and
/// they stand idle in its hold (card a-batchs-last-long-file-holds-its-
/// places-idle, 12-20: a last batch held five for twenty-one minutes on one
/// file). What it cannot fill is the other runs'.
int? _mostOf(Standing standing) {
  final files = standing.files;
  final work = standing.work;
  final longest = standing.longest;
  final filled = work == null || longest == null || longest < 1
      ? null
      : math.max(1, (work / longest).ceil());
  return files == null || filled == null
      ? files ?? filled
      : math.min(files, filled);
}

/// The suites of the [machine]'s that are [standing]'s side of the [line]'s:
/// a run that stands first ([Standing.first]) has two thirds of them, and
/// every other run shares the third BETWEEN them ([wideCheckShare]) — and
/// what the runs of one side cannot take ([_mostOf]) is the other's.
///
/// 🗣️「넓은 검사가 12칸, 다른 실행이 6칸」 (유저 11-20, the-wide-check-takes-
/// five-hours-Q1 「c 3분의 2」). ↩️Till 12-26 the third was each other run's,
/// so three of them held the whole machine: on 12-25 from 22:56 the check
/// stood at one suite of ten and then two for fifty-two minutes, beside
/// lanes that held eight (card the-wide-check-gets-two-of-ten-beside-four-
/// long-runs). It asks only as its own batch ends, and by then what the
/// lanes had put down meanwhile was a lane's again.
///
/// 🗣️A SMALL RUN COUNTS BESIDE THE WIDE CHECK, from the third (유저 10-20
/// Q6, [kSmallWork], lets it off halving only a LONG run's share).
/// ↩️Until 11-21 the check did not see it: it took all eighteen at every
/// batch boundary, and a one-file run waited out the whole check
/// (타임라인/콘티 11-21 01:51).
///
/// 🧮What a side cannot take is the other's (card the-wide-check-leaves-
/// suites-idle-beside-a-one-suite-run, 관제 11-30): the check stood at
/// twelve beside a one-file bench that held one, and five stood free for its
/// whole two hours. By the files a run has LEFT, not by what its batch holds
/// now: a third stays a third while the check's batch holds few, so what is
/// put down meanwhile is there for the check to take as that batch ends.
int _sideOf(Standing standing, List<Standing> line, int machine) {
  int most({required bool first}) => line
      .where((o) => o.first == first)
      .fold(0, (n, o) => n + (_mostOf(o) ?? machine));
  final kept = math.min(wideCheckShare(machine), most(first: true));
  return standing.first
      ? machine - math.min(machine - kept, most(first: false))
      : machine - kept;
}

/// The suites [standing] would take now of the [machine]'s: its share
/// ([_shareOf]) or what the other runs of its side ([_sideOf]) leave,
/// whichever is more — and never more than it can fill ([_mostOf]) or what it
/// [asked]. A run that comes waits one batch at most: at its boundary the
/// other takes its share again.
int _wants(
  Standing standing,
  List<Standing> line, {
  required int machine,
  int? asked,
}) {
  final others = _besideOf(
    standing,
    line,
  ).fold<int>(0, (n, o) {
    final its = _shareOf(o, line, machine);
    // What another run does not hold yet is kept for its next batch; the
    // other place of this one ([Turn.another]) takes what this leaves.
    return n + (_ofOneRun(standing, o) ? math.min(its, o.suites ?? its) : its);
  });
  final share = math.max(
    _shareOf(standing, line, machine),
    _sideOf(standing, line, machine) - others,
  );
  return [share, ?asked, ?_mostOf(standing)].reduce(math.min);
}

/// Whether [a] and [b] are two places of one run: the process their tickets
/// are named by ([ticketName]).
bool _ofOneRun(Standing a, Standing b) =>
    a.name.contains('-') && a.name.split('-').last == b.name.split('-').last;

/// The other runs of [standing]'s side of the [line] ([_sideOf]).
Iterable<Standing> _besideOf(Standing standing, List<Standing> line) => line
    .where((o) => o.first == standing.first && o.name != standing.name);

/// The share the law gives [standing] of its side of the [line]
/// ([_sideOf]): all of it alone among the long runs, half beside another —
/// never more than it can fill ([_mostOf]).
int _shareOf(Standing standing, List<Standing> line, int machine) {
  final side = _sideOf(standing, line, machine);
  final alone = _besideOf(standing, line).every(_isSmall);
  final share = alone ? side : side ~/ 2;
  return [share, ?_mostOf(standing)].reduce(math.min);
}

/// The suites the build's wide check ([Standing.first]) takes of the
/// [machine]'s while another run stands in the line — the rest is the
/// other runs'.
///
/// 🗣️TWO THIRDS (유저 2026-11-20, the-wide-check-takes-five-hours-Q1 「c
/// 3분의 2」 — 넓은 검사 12칸 · 다른 실행 6칸 on the main PC's eighteen,
/// over 「a 혼자 쓴다」 and 「b 지금처럼 반씩」; it turns Q18's 「칸 몫은
/// 지금 법대로」): the line stands full eighteen to twenty-three hours a day,
/// so at half the wide check ran at nine suites — on 11-18 twenty-five of
/// its thirty-seven batches, a hundred files in 2:43 where eighteen took
/// 1:15 — and the daily bundle waits on it.
int wideCheckShare(int machine) => machine * 2 ~/ 3;

/// How long [standing] should run at [suites], in seconds — never under one.
double _wallOf(Standing standing, int suites) =>
    math.max(1, _workOf(standing) / suites);

/// How far forward [standing] stands in [line] at [now]: (waited + its run)
/// over its run — the highest-response-ratio-next rule. A short run comes
/// forward fast, and a long one comes forward too as it waits, so no run
/// waits for ever; runs alike keep the order they asked in.
///
/// 🗣️IT HAS WAITED SINCE ITS TICKET WAS ASKED, whatever batches it ran
/// since (유저 2026-10-21, tests-crowd-the-machine-Q15 「실행 전체가 자리를
/// 지킨다」): the run, not the batch, is what stands in the line, and its run
/// is all the work it has left. ↩️From 10-20 every batch counted its wait
/// from naught, so a run that had just put a batch down stood behind every
/// run waiting — that evening one asked at 13:37 still had 610 files left
/// at 20:50, and the long runs took turns and all ended late together.
///
/// 🆕WHAT A LANE WAITS FOR TO LAND STANDS [kLandsForward] TIMES AS FAR
/// FORWARD ([Standing.lands]: the near tests of a lane's commits; and an
/// analysis). 관제 2027-01-02, for 유저's 「가장 빠르게 착지하는걸 최우선으로」:
/// that day the turn to land stood empty for nine hours and was used for
/// three — no lane was done yet, its last tests behind mutants and
/// measurements. ⚖️A number of times, not a place before all others: there
/// is always a lane about to land, and the rest would wait for ever.
double _forwardness(
  Standing standing,
  List<Standing> line,
  DateTime now, {
  required int machine,
}) {
  final wall = _wallOf(standing, _wants(standing, line, machine: machine));
  final since = standing.since ?? askedAt(standing.name) ?? now;
  final waited = math.max(0, now.difference(since).inMilliseconds / 1000);
  final soon = standing.lands || standing.analyzes;
  return (waited + wall) / wall * (soon ? kLandsForward : 1);
}

/// How many times as far forward a run stands that a lane waits for: a
/// mutant of half a minute goes before it once it has waited ten.
const kLandsForward = 20;

/// The waiting runs in [line], the first in line first ([_forwardness]),
/// on a machine of [machine] suites.
///
/// 🗣️THE BUILD'S WIDE CHECK STANDS AT THE HEAD ([Standing.first]; 유저
/// 2026-10-22, tests-crowd-the-machine-Q18 「맨 앞에 세우고, 칸 몫은 지금
/// 법대로」 — 「빌드는 애초에 대기열 끝에 안 서고 제일 앞으로 끼워넣게」):
/// that day's wide check waited four hours behind the lanes' runs, sixteen
/// ahead of it at 07:28 and no test run — at 734 machine-minutes it came
/// forward slower than every run that asked after it. It takes no running
/// batch's suites, only those the next ones free. ↩️Its share was anyone's
/// until 11-20; beside another run it is now two thirds ([wideCheckShare]).
/// ↩️The build's own runs stand there too since 12-15 — a release build's
/// DXIL bake waited seventy minutes in 1109 ([aReleaseBuildRunsIn]).
///
/// 🆕AND THE CHECK NOBODY ASKED FOR STANDS AT THE END ([Standing.last]; 관제
/// 2027-01-01, card bundles-leave-by-the-clock): what landed is run wide by
/// itself, on what the others leave.
List<Standing> waitingInTurn(
  List<Standing> line,
  DateTime now, {
  int machine = kMachineSuites,
}) {
  final asked = [
    for (final s in line)
      if (!s.last) s,
  ];
  final forward = {
    for (final s in line)
      if (s.suites == null)
        s.name: _forwardness(s, asked, now, machine: machine),
  };
  return [
    for (final s in line)
      if (s.suites == null) s,
  ]..sort((a, b) {
    if (a.first != b.first) return a.first ? -1 : 1;
    if (a.last != b.last) return a.last ? 1 : -1;
    final ahead = forward[b.name]!.compareTo(forward[a.name]!);
    return ahead != 0 ? ahead : a.name.compareTo(b.name);
  });
}

/// The suites the run holding [mine] may start its `flutter test` with now,
/// or null while it waits.
///
/// 🗣️NO SUITE STANDS FREE WHILE A RUN WAITS (유저 10-20: 「계속 10줄 중 아까
/// 낮처럼 2개쓴다거나 지금처럼 6개만쓴다거나 이런거 안일어나게 하고싶어」).
/// What the running runs leave of the [machine]'s suites — the number its
/// line names ([machineSuitesOf]) — is handed down the line
/// in turn ([waitingInTurn]): each waiting run takes what it may hold
/// ([_wants]) — never more than it [asked] for — or what is left when that
/// is less, and the rest goes on to the one behind it.
///
/// ↩️Until then a run took all of what it may hold or waited, and the ones
/// behind took a gap only when the line could tell they would end before
/// the first could start (EASY backfill). The first in line, wanting five
/// where three stood free, kept the three idle; behind a run that could
/// not say its work, only a two-minute run took a gap. What made it wait —
/// 「a long batch started on the one suite left would run at one for its
/// whole length」 — is answered where the batch is made: `affected_tests`
/// sizes each batch to the suites it was given (`kBatchWall`).
///
/// ⚠️A run of a tool from before ([Standing.takesWhatIsLeft] false) still
/// takes all or waits, so what it would not take is not kept for it.
///
/// 🚨A BUILD'S RUN OF ONE FILE WAITS FOR NO SUITE (관제 2026-12-22, card
/// a-releases-bake-stands-behind-every-test): it takes its one at once,
/// one past the [machine]'s where none stands free. Standing first gave a
/// release build the next suite to come free, and none came: the runs that
/// held all twelve were in batches of ten to thirty minutes, and round
/// 1113's DXIL bake — one suite, two and a half minutes — stood first for
/// twenty-eight. Its nine models are nine such runs, one after another.
///
/// ⚖️ONE ANALYSIS AT A TIME (관제 2027-01-01): a place counts one tester,
/// and an analysis is a second Dart SDK's worth of memory reading the whole
/// tree. Six stood side by side that evening over a land, 3 GB of memory
/// left, and one took seven minutes. One after another they are the same
/// work, each done sooner. 🆕And a second beside it where the machine's real
/// memory holds it ([analysesInMemory], 관제 2027-01-02: a bundle's stood
/// behind three while 9.8 GB lay free). One that waits keeps no suite from
/// the runs behind it. ⚠️A tool from before counts its one suite as taken.
///
/// 🆕A RUN THAT STANDS LAST TAKES WHAT NOBODY WANTS ([Standing.last]): while
/// any other waits it takes nothing, and beside one that runs it leaves
/// [kLeftForWhoComes] for the next. What it holds counts in nobody's share —
/// no run is halved for it. Its batches are as short as any (`kBatchWall`),
/// so whoever comes waits for no more than one — and beside another it takes
/// no more than the build's check does ([wideCheckShare]). ↩️2027-01-03: one
/// held twelve of fourteen for thirty-two minutes, a land's gates behind it
/// (card a-wide-run-holds-its-places-till-its-batch-ends).
int? suitesToRun(
  String mine,
  List<Standing> all, {
  int? asked,
  DateTime? now,
  int machine = kMachineSuites,
  int analyses = 1,
}) {
  final at = now ?? DateTime.now();
  final line = _withAnalyses(analyses, [
    for (final s in all)
      if (!s.last) s,
  ], at, machine: machine);
  if (line.any((s) => s.name == mine && s.first && s.files == 1)) return 1;
  var left = machine - all.fold<int>(0, (n, s) => n + (s.suites ?? 0));
  final me = all.where((s) => s.name == mine).firstOrNull;
  if (me != null && me.last) {
    if (line.any((s) => s.suites == null)) return null;
    final free = line.isEmpty
        ? left
        : math.min(left - kLeftForWhoComes, wideCheckShare(machine));
    return free < 1 ? null : [free, ?asked, ?_mostOf(me)].reduce(math.min);
  }
  // A run that does not stand first takes what is free of its side alone:
  // the rest stands for the check to take as its batch ends — but for a run
  // that is over by then ([kFillsAGap]).
  final behind = line.where((s) => !s.first);
  var leftBehind = behind.isEmpty
      ? 0
      : _sideOf(behind.first, line, machine) -
            behind.fold<int>(0, (n, s) => n + (s.suites ?? 0));
  final turn = waitingInTurn(line, at, machine: machine);
  for (final s in turn) {
    final free = s.first || _workOf(s) <= kFillsAGap
        ? left
        : math.min(left, leftBehind);
    if (free <= 0) return null;
    final isMe = s.name == mine;
    final wants = _wants(
      s,
      line,
      machine: machine,
      asked: isMe ? asked : null,
    );
    final takes = wants <= free || isMe || s.takesWhatIsLeft
        ? math.min(wants, free)
        : 0;
    if (isMe) return takes;
    left -= takes;
    if (!s.first) leftBehind -= takes;
  }
  return null;
}

/// The work of a run, in machine-seconds, that takes what a run standing
/// first has not filled of its side: two minutes of one suite. ↩️2027-01-02
/// 14:06: what goes next was measured with three of the line's eight, two
/// more stood free for its next batch, and fifteen runs waited — nine of
/// them a file of a minute.
const kFillsAGap = 120;

/// The suites a run that stands last ([Standing.last]) leaves free beside
/// another: who comes next finds them, and waits for no batch of its.
const kLeftForWhoComes = 2;

/// The file in the line's folder that calls the run standing last to its
/// head: a build waits on what it checks (`master_check`).
const kHurryFile = 'hurry';

/// The [line] with [most] analyses in it — those that run, then the first in
/// turn: another waits, and no run keeps a suite for it meanwhile.
List<Standing> _withAnalyses(
  int most,
  List<Standing> line,
  DateTime now, {
  required int machine,
}) {
  final analyses = line.where((s) => s.analyzes);
  if (analyses.length <= most) return line;
  final run = analyses.where((s) => s.suites != null).length;
  final next = {
    for (final s in waitingInTurn(line, now, machine: machine)
        .where((s) => s.analyzes)
        .take(math.max(0, most - run)))
      s.name,
  };
  return [
    for (final s in line)
      if (!s.analyzes || s.suites != null || next.contains(s.name)) s,
  ];
}

/// Why a run a session asks for does not run where it stands — or null when
/// it runs.
///
/// 🗣️card a-session-test-in-the-main-checkout-breaks-the-users-studio-build
/// (관제 2026-12-14 02:47; 유저 「앱 실행하려니」): the user builds and runs
/// the main checkout with Android Studio (memory
/// user-runs-own-studio-release-build). At 02:4x a session's
/// `affected_tests` ran there — its flutter_tester writing the main
/// checkout's `.dart_tool` and `build/unit_test_assets` — under that build,
/// and the build failed in flutter_assemble; it built again once the run was
/// down. The main checkout's flutter is the user's (CLAUDE.md 「같은 워크트리
/// 동시 금지」): a session runs flutter from a worktree, as `master_check`
/// does for its own reason.
///
/// Asked of a session's run only — [session]: Claude Code says
/// `CLAUDECODE=1` in every shell it starts. CI's checkout is the only one it
/// has, and the user's own terminal is the user's. The main checkout is the
/// one whose git folder is the repository's own ([gitDir] == [commonDir]); a
/// worktree's is `<common>/worktrees/<name>`. [runsFlutter]: whether the run
/// starts flutter at all.
String? sessionInTheMainCheckout({
  required bool session,
  required bool runsFlutter,
  required String? gitDir,
  required String? commonDir,
}) {
  if (!session || !runsFlutter || gitDir == null || gitDir != commonDir) {
    return null;
  }
  return "this is the main checkout, and its flutter is the user's — they "
      'build and run it from here (card a-session-test-in-the-main-'
      'checkout-breaks-the-users-studio-build). Run it from a worktree: '
      '`git worktree add --detach .claude/worktrees/<name> <commit>`, '
      '`bash tool/lane.sh furnish .claude/worktrees/<name>`, and run it '
      'there (a lane is one already)';
}

/// [sessionInTheMainCheckout], asked of the checkout this process stands
/// in.
String? sessionInTheMainCheckoutHere({required bool runsFlutter}) {
  final session = Platform.environment['CLAUDECODE'] == '1';
  if (!session || !runsFlutter) return null;
  try {
    final git = Process.runSync('git', [
      'rev-parse',
      '--path-format=absolute',
      '--git-dir',
      '--git-common-dir',
    ]);
    final dirs = (git.stdout as String).trim().split('\n');
    if (git.exitCode != 0 || dirs.length != 2) return null;
    return sessionInTheMainCheckout(
      session: session,
      runsFlutter: runsFlutter,
      gitDir: dirs.first.trim(),
      commonDir: dirs.last.trim(),
    );
  } on ProcessException {
    return null;
  }
}

/// Whether [command] runs `flutter test` — what the line reads every
/// command by.
bool runsFlutterTest(List<String> command) => _flutterTestAt(command) != null;

/// [args] and the places they say they fill: `suites 2 bash x.sh`, behind the
/// time limit where there is one.
///
/// 🚨WHAT THE LINE CAN READ NOTHING OF SAYS IT, OR DOES NOT RUN
/// ([sizeRefusal]). It is run as it was given ([placed]), so no number the
/// line gives reaches what it starts: it held the half a long run is given
/// and filled one or two of it. 📏2027-01-01 23:31: a set of mutants stood at
/// nine for seventy minutes with one test at a time, and runs waited.
/// ⚖️Said, not taken for two (관제 the same night): a script that starts a
/// `flutter test` of its own width would be counted small and run wide.
({List<String> command, int? suites}) suitesSaid(List<String> args) {
  final at = args.length > 2 && args.first == 'timeout' ? 2 : 0;
  final said = args.length > at + 2 && args[at] == 'suites'
      ? int.tryParse(args[at + 1])
      : null;
  if (said == null || said < 1) return (command: args, suites: null);
  return (
    command: [...args.sublist(0, at), ...args.sublist(at + 2)],
    suites: said,
  );
}

/// Why [command] is not taken into the line, or null where it is: it says
/// nothing of the places it fills, and the line cannot read them off it.
String? sizeRefusal(List<String> command, int? suites) =>
    suites != null || runsFlutterTest(command) || _analyzed(command) != null
    ? null
    : 'the line cannot read how many suites this runs at once. Say it — '
          '`test_queue [timeout N] suites <how many> <command…>`, the most it '
          'ever has running (one `flutter test` of its own has -j of them). '
          'Mutants: `bash tool/run.sh named_mutants <set>`, which stands in '
          'the line one by one';

/// How many suites [command] asks for, if it is a `flutter test` that says.
int? askedSuites(List<String> command) {
  final at = _flutterTestAt(command);
  if (at == null) return null;
  int? asked;
  for (var i = at + 2; i < command.length; i++) {
    final word = command[i];
    if ((word == '-j' || word == '--concurrency') && i + 1 < command.length) {
      asked = int.tryParse(command[++i]);
    } else if (word.startsWith('--concurrency=')) {
      asked = int.tryParse(word.substring('--concurrency='.length));
    } else if (word.startsWith('-j') && int.tryParse(word.substring(2)) != null) {
      asked = int.parse(word.substring(2));
    }
  }
  return asked;
}

/// Whether [command] is an analysis of the whole tree: `dart analyze` or
/// `flutter analyze`, and no file named. A session hands every one to the
/// line (tool/session_hooks/guard_commands.sh).
bool _analyzes(List<String> command) =>
    _analyzed(command)?.every((word) => !word.endsWith('.dart')) ?? false;

/// Whether [command] is an analysis of the files it names: one place, and
/// beside any other — 📏of what changed it held 1.0 GB in the middle and 1.4
/// at its most, as a suite does ([kMemoryOfASuite]), for 40 s.
bool _analyzesFiles(List<String> command) =>
    _analyzed(command)?.any((word) => word.endsWith('.dart')) ?? false;

/// What [command] hands its `analyze`; null where it is none.
List<String>? _analyzed(List<String> command) {
  for (var i = 0; i + 1 < command.length; i++) {
    if (_anAnalyzer.hasMatch(command[i]) && command[i + 1] == 'analyze') {
      return command.sublist(i + 2);
    }
  }
  return null;
}

final _anAnalyzer = RegExp(r'(^|[/\\])(dart|flutter)(\.bat|\.exe)?$');

/// How many test files [command] names, if it is a `flutter test` that
/// names them — see [filesNamed]. An analysis is one thing to do, and holds
/// one place: no more could work on it.
int? filesAsked(
  List<String> command, {
  List<String>? Function(String word) testsIn = testFilesIn,
}) => _analyzed(command) != null
    ? 1
    : _filesNamedIn(command, testsIn)?.length;

/// The test files the `flutter test` [arguments] name, as this machine's
/// times name them — a folder's by what lies in it ([testsIn]) —, or null
/// when they name none: the whole suite.
///
/// ↩️A folder was one that could not say (null) until 2027-01-01: four runs
/// of `test/architecture` stood among the runs counted at an hour
/// ([kUnknownWork]) for minutes of work (card
/// a-wrapped-run-in-the-line-is-counted-an-hour).
List<String>? filesNamed(
  List<String> arguments, {
  List<String>? Function(String word) testsIn = testFilesIn,
}) {
  final files = [
    for (final (at, word) in arguments.indexed)
      if (at == 0 || !_takesTheNextWord.contains(arguments[at - 1]))
        if (word.endsWith('.dart'))
          _asTimed(word)
        else if (!word.startsWith('-'))
          ...?testsIn(word)?.map(_asTimed),
  ];
  return files.isEmpty ? null : files;
}

/// The options of `flutter test` whose value is the word after them: a
/// test's name is no folder, and a `?` in it is a path Windows throws at
/// (2027-01-01, 브러시/렌더링: every run asked by such a name ended here with
/// no test run).
const _takesTheNextWord = {
  '--name', '--plain-name', '--tags', '-t', '--exclude-tags', '-x', //
  '--concurrency', '-j', '--reporter', '-r', '--file-reporter', //
  '--timeout', '--platform', '--total-shards', '--shard-index', //
  '--test-randomize-ordering-seed', '--coverage-path', //
  '--coverage-package', '--dart-define', '-D', //
  '--dart-define-from-file', '--device-id', '-d', '--flavor', //
};

String _asTimed(String path) {
  final slashed = path.replaceAll(r'\', '/');
  return slashed.startsWith('./') ? slashed.substring(2) : slashed;
}

/// The test files under the folder [word], or null when it is none — or
/// cannot be asked of. What is only counted never ends a run.
List<String>? testFilesIn(String word) {
  final folder = Directory(word);
  try {
    if (!folder.existsSync()) return null;
    return [
      for (final entity in folder.listSync(recursive: true))
        if (entity is File && entity.path.endsWith('_test.dart')) entity.path,
    ];
  } on FileSystemException {
    return null;
  }
}

/// Said in the environment, a `flutter test` is run as it was typed
/// ([namedForTheRecord]): by a tool that reads what it writes, and by who
/// asks whether a test that was green is green again.
const kAsTyped = 'ANICEL_AS_TYPED';

/// The test files of [command] where it is a `flutter test` that says
/// nothing but which files — what `affected_tests` runs as well, and keeps:
/// a file green with the same inputs is not run again, ten are compiled at
/// once, and a red one is asked a second time. Null where it says more (a
/// test's name, a tag, a flag of the engine's) or names what is not under
/// `test/`, and where it names none.
///
/// 📏2027-01-02, the day before it: 93 suite-hours of the line were such
/// runs and 62 `affected_tests`' own, and no green of the 93 was kept —
/// a file green in one was run again by the next, and by the land.
List<String>? namedForTheRecord(
  List<String> command, {
  List<String>? Function(String word) testsIn = testFilesIn,
}) {
  final asked = timeLimitOf(command).command;
  if (_flutterTestAt(asked) != 0) return null;
  for (var i = 2; i < asked.length; i++) {
    final word = asked[i];
    if (const {'-r', '--reporter', '-j', '--concurrency'}.contains(word)) {
      i++;
    } else if (word.startsWith('-')) {
      if (!_saysNothingMore.hasMatch(word)) return null;
    } else if (!_underTest.hasMatch(_asTimed(word)) ||
        !word.endsWith('.dart') && testsIn(word) == null) {
      return null;
    }
  }
  final files = filesNamed(asked.sublist(2), testsIn: testsIn);
  return files == null || !files.every((file) => file.endsWith('_test.dart'))
      ? null
      : files.toSet().toList();
}

final _saysNothingMore = RegExp(
  r'^(--no-pub|--reporter=\w+|-j\d+|--concurrency=\d+)$',
);
final _underTest = RegExp(r'^test/(?!.*\.\.)');

/// What is said of [command] as its [files] are handed over — and what of it
/// is not kept: no word a session typed goes without one.
String handedOver(List<String> command, List<String> files) {
  final limit = timeLimitOf(command).limit;
  return '${files.length} file(s) through affected_tests, which keeps their '
      'greens and runs none again that is green. As typed: $kAsTyped=1 '
      'before it.'
      '${limit == null ? '' : ' ⚠️Its timeout of ${limit.inSeconds} s is not '
          'kept: affected_tests cuts a batch that stands still itself.'}';
}

/// The words `affected_tests` is asked with for the files in [list], at the
/// most [suites] at once where the [command] says so, by either word.
List<String> askedOfTheRecord(
  List<String> command,
  String list, {
  int? suites,
}) => [
  '--files-from', list, //
  if (suites ?? askedSuites(command) case final most?) ...[
    '--concurrency',
    '$most',
  ],
];

/// Runs [files], the [command]'s, as a list of `affected_tests`, which stands
/// in the line itself, and answers with its exit code.
Future<int> _askTheRecord(
  List<String> command,
  List<String> files, {
  int? suites,
}) async {
  final temp = RunTemp.take();
  try {
    final list = File('${temp.folder.path}/asked.txt')
      ..writeAsStringSync(files.join('\n'));
    final started = await Process.start(
      bashExecutable,
      [
        'tool/run.sh', 'affected_tests', //
        ...askedOfTheRecord(command, list.path, suites: suites),
      ],
      mode: ProcessStartMode.inheritStdio,
    );
    final code = await started.exitCode;
    // The words a run's log is read for; with every file green already
    // nothing ran to say them.
    if (code == 0) stdout.writeln('All tests passed!');
    return code;
  } finally {
    temp.end();
  }
}

/// The machine-seconds the `flutter test` in [command] should take by
/// [known] ([workOf]) — null when it names no test files (the whole suite)
/// or is no `flutter test`. An analysis is [kAnalysisWork].
int? workAsked(
  List<String> command,
  Map<String, int> known, {
  List<String>? Function(String word) testsIn = testFilesIn,
}) {
  if (_analyzesFiles(command)) return kNearAnalysisWork;
  if (_analyzes(command)) return kAnalysisWork;
  final files = _filesNamedIn(command, testsIn);
  return files == null ? null : workOf(files, known);
}

/// The seconds the longest file the `flutter test` in [command] names should
/// take by [known] ([longestOf]) — null where [workAsked] cannot say, and
/// for an analysis, which is one thing to do.
int? longestAsked(
  List<String> command,
  Map<String, int> known, {
  List<String>? Function(String word) testsIn = testFilesIn,
}) {
  final files = _analyzed(command) != null
      ? null
      : _filesNamedIn(command, testsIn);
  return files == null ? null : longestOf(files, known);
}

/// The test files the `flutter test` in [command] names ([filesNamed]), or
/// null when it names none or is none.
List<String>? _filesNamedIn(
  List<String> command,
  List<String>? Function(String word) testsIn,
) {
  final at = _flutterTestAt(command);
  return at == null
      ? null
      : filesNamed(command.sublist(at + 2), testsIn: testsIn);
}

/// [command] as its turn runs it: a `flutter test` holds [suites] suites,
/// whatever it said; any other command runs as it was given.
///
/// The `flutter test` may come after words of its own — `timeout 300
/// flutter test …`. 🚨That is where a run's own time limit belongs: one put
/// around `test_queue` counts the wait in line too, and a mutant that only
/// waited is read as killed (브러시/렌더링 found it on the line's first
/// morning, 10-19).
List<String> placed(List<String> command, int suites) {
  final at = _flutterTestAt(command);
  if (at == null) return command;
  final rest = <String>[];
  for (var i = at + 2; i < command.length; i++) {
    final word = command[i];
    if (word == '-j' || word == '--concurrency') {
      i++;
    } else if (!word.startsWith('--concurrency=') &&
        !(word.startsWith('-j') && int.tryParse(word.substring(2)) != null)) {
      rest.add(word);
    }
  }
  return [
    ...command.take(at),
    'flutter',
    'test',
    '--concurrency=$suites',
    ...rest,
  ];
}

int? _flutterTestAt(List<String> command) {
  for (var i = 0; i + 1 < command.length; i++) {
    if (command[i] == 'flutter' && command[i + 1] == 'test') return i;
  }
  return null;
}

/// `timeout`'s own answer for a run it cut, which the runs that read it
/// (a mutant's 「it hung」) go on reading.
const kTimedOut = 124;

final _plainTimeLimit = RegExp(r'^([1-9]\d*)([smh]?)$');

/// [command] and its own time limit: `timeout 300 flutter test …` is the
/// `flutter test …` with 300 seconds, kept by [withinLimit].
///
/// 🚨NOT BY `timeout` ITSELF (card test-queue-timeout-leaves-testers): on
/// Windows it asks the flutter tool to stop, waits ten seconds and ends it,
/// and the tool goes on starting testers meanwhile — each `flutter test
/// test/ui` it cut left three to six of them with no parent, 29 and 8GB in
/// a morning, which the line cannot see and `flutter_room` pays for. Any
/// other spelling (`-k`, `1.5m`, `0` for no limit) stays the command it was.
({List<String> command, Duration? limit}) timeLimitOf(List<String> command) {
  final plain = command.length > 2 && command.first == 'timeout'
      ? _plainTimeLimit.firstMatch(command[1])
      : null;
  if (plain == null) return (command: command, limit: null);
  final seconds = const {'': 1, 's': 1, 'm': 60, 'h': 3600}[plain[2]]!;
  return (
    command: command.sublist(2),
    limit: Duration(seconds: int.parse(plain[1]!) * seconds),
  );
}

/// What the run answers with [exit], or [kTimedOut] once [limit] has passed
/// and [cut] has ended it.
Future<int> withinLimit(
  Future<int> exit,
  Duration limit,
  void Function() cut,
) async {
  var timedOut = false;
  final clock = Timer(limit, () {
    timedOut = true;
    cut();
  });
  final code = await exit;
  clock.cancel();
  return timedOut ? kTimedOut : code;
}

/// The answer of a run its [MemoryWatch] cut: a shell's for a process killed
/// (128 + SIGKILL), which is how an out-of-memory kill reads anywhere.
const kOutgrewMemory = 137;

/// What the run answers with [exit], or [kOutgrewMemory] and its name when
/// [watch] cut it — the name told to [say], the line's error stream unless
/// a caller listens itself.
///
/// 🚨A TEST LISTENS (card test-queue-memory-watch-counts-a-stranger,
/// 2026-11-17): the fake run of this answer's own test — a tester of
/// 23 GB, numbered 100, past a cap of 12 — wrote its cut into a real
/// affected run's log, and was read as the watch cutting a stranger.
Future<int> withinMemory(
  Future<int> exit,
  MemoryWatch watch, {
  void Function(String line) say = _toStderr,
}) async {
  final code = await exit;
  watch.stop();
  final outgrew = watch.outgrew;
  if (outgrew == null) return code;
  say('test_queue: $outgrew — cut the run');
  return kOutgrewMemory;
}

void _toStderr(String line) => stderr.writeln(line);

/// The tickets in [line] whose runs are alive, by name — [mine] among them
/// — after taking away every one whose run has [ended].
List<String> heldTickets(
  Directory line, {
  required String mine,
  required bool Function(File ticket) ended,
  DateTime? now,
}) {
  final held = <String>[];
  final at = now ?? DateTime.now();
  for (final entity in line.listSync()) {
    if (entity is! File || !entity.path.endsWith('.ticket')) continue;
    final name = entity.uri.pathSegments.last;
    if (name == mine) {
      held.add(name);
      continue;
    }
    final DateTime made;
    try {
      made = entity.lastModifiedSync();
    } on FileSystemException {
      continue; // Given back while we looked.
    }
    if (at.difference(made) < kTicketSettles || !ended(entity)) {
      held.add(name);
      continue;
    }
    _deleteQuietly(entity);
    _deleteQuietly(File('${entity.path}.json'));
  }
  return held;
}

/// What the run holding the ticket [name] in [line] said: the suites it
/// holds — none while it waits — the files its `flutter test` names and
/// the work it should take ([Standing]). One
/// that has said nothing readable waits, names none and cannot say its
/// work, which keeps it from halving or overtaking anyone it should not.
Standing standingOf(Directory line, String name) {
  try {
    final about = jsonDecode(
      File('${line.path}/$name.json').readAsStringSync(),
    );
    if (about is Map) {
      return (
        name: name,
        suites: about['state'] == 'running' ? about['suites'] as int? : null,
        files: about['files'] as int?,
        work: about['work'] as int?,
        longest: about['longest'] as int?,
        since: DateTime.tryParse('${about['since'] ?? ''}'),
        takesWhatIsLeft: about['takesWhatIsLeft'] == true,
        first: about['first'] == true,
        last: about['last'] == true,
        lands: about['lands'] == true,
        analyzes: _analyzes('${about['what']}'.split(' ')),
      );
    }
  } on Object {
    // Read as one that said nothing.
  }
  return (
    name: name,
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
  );
}

/// Whether the run that holds [ticket] is gone — asked by TAKING its lock,
/// as `SessionScratch._runHasEnded` asks of a room.
bool runHasEnded(File ticket) {
  RandomAccessFile? probe;
  try {
    // 🚨`append`, never `write`: on POSIX the open succeeds on a ticket a
    // live run holds (only the lock is refused), and `write` would empty it.
    probe = ticket.openSync(mode: FileMode.append);
    probe.lockSync(FileLock.exclusive);
    probe.unlockSync();
    return true;
  } on Object {
    // Held — on Windows the open itself is refused, on POSIX the lock is.
    return false;
  } finally {
    try {
      probe?.closeSync();
    } on Object {
      // Already gone.
    }
  }
}

/// Where the runs' temp folders stand: the system temp — but on Windows a
/// folder of their own, in the user's.
///
/// 🚨WINDOWS EMPTIES ITS TEMP WHILE A RUN STANDS IN IT (card a-running-
/// tests-temp-folder-is-emptied-from-outside-on-the-surface). Four times
/// from 2026-12-20 to 12-28 the folder of a running test file went, two
/// lanes' folders within a hundredth of a second of each other, and every
/// test left in the file was red with a path not found. What fits all four
/// is Storage Sense (검증/서피스 12-29): it runs where the disk is short,
/// the days it says it ran on hold those four, and what went held no file
/// at the time — a folder with one, as the lock's, stayed. ⚠️Not seen at
/// it: it keeps the hour of its last run alone. A file held open in the
/// run's folder would keep that folder and none a test makes within it;
/// outside the system's temp nothing sweeps but us.
///
/// ⛔Not in `%LOCALAPPDATA%`, where the line's own folder is: what a session
/// of the Claude app makes there lies in that app's package by its real
/// path, 57 letters longer, and a test that asked for the real path of what
/// it had made there was past the 260 Windows takes (12-29, the one red of
/// 827). The user's own folder is moved by nobody, and shorter than the
/// system's temp.
///
/// A MACHINE MAY NAME ANOTHER PLACE, in [kTempHomeFile] of the line's folder
/// (관제 2027-01-01, card the-main-pc-c-drive-keeps-filling-up): the runs'
/// batches are 0.2–1 GB each, and on the main PC they went up and down on
/// the drive that fills. [said] is what that file holds.
///
/// ⚠️Spelled as Windows spells it: a run refuses a temp of `C:/…`.
Directory runTempHome(
  Map<String, String> environment, {
  bool? windows,
  String? said,
}) {
  final user = environment['USERPROFILE'] ?? '';
  if (!(windows ?? Platform.isWindows) || user.isEmpty) {
    return Directory.systemTemp;
  }
  final named = (said ?? _tempHomeSaid(environment)).trim();
  return Directory(
    named.isEmpty ? '$user\\.anicel-temp' : named.replaceAll('/', r'\'),
  );
}

/// The file in the line's folder that names where this machine's runs have
/// their temp folders ([runTempHome]): one line, a folder, and nothing else.
const kTempHomeFile = 'temp_home';

String _tempHomeSaid(Map<String, String> environment) {
  final line = queueFolder(environment);
  if (line == null) return '';
  try {
    return File('${line.path}/$kTempHomeFile').readAsStringSync();
  } on FileSystemException {
    return '';
  }
}

/// The temp folder of one `flutter test` a tool starts — the line's command,
/// a batch of `affected_tests`, a mutant's suite — which goes when it ends.
///
/// 🚨★★★`flutter test` REMOVES ITS TEMP ONLY WHEN IT ENDS BY ITSELF (card
/// flutter-test-temp-left-behind, 11-05: C: had 11 GB free). It builds in a
/// `flutter_tools.*` folder of the temp directory, 0.4–1.7 GB each; measured
/// 11-05, a run that ended by itself left nothing, and the same run cut by
/// the line's limit after 5 s left 128 MB. Every run ended from outside — the
/// limit, a silent batch, a mutant's clock, TaskStop, a blue screen — left
/// one: 146 of them, 51 GB, from 10-20 on. Its testers' own `qa_run_*`
/// folders stayed with them, their `tearDownAll` never reached.
///
/// So the child is started with this folder as its temp ([environment]) —
/// everything it and its children make lands inside — and the tool empties
/// it when the child ends ([end]). A tool that was killed first cannot; the
/// next run to [take] any folder does it then, for every folder whose lock
/// can be taken ([sweepEndedRunTemps]), the law [runHasEnded] keeps for a
/// ticket.
///
/// ⛔ONE NAME PER CHECKOUT, NOT PER RUN (관제 2026-11-07 23:56,
/// connection-round-checklist): the hooks runner keeps a build hook's last
/// build only while TMP, TEMP and TMPDIR are what they were (its cache key,
/// `dependencies.dependencies_hash_file.json`), and a folder named for each
/// run (`4408b2347`) made every `flutter test` run every hook again — the
/// GPU engine's, pdfium's, sqlite3's, objective_c's. So the folder is named
/// for the checkout the child runs in, the same each run, and a second run
/// of that checkout at once takes the next number ([take]).
class RunTemp {
  RunTemp._(this.folder, this._lock);

  /// Takes the first free folder in [parent] — [runTempHome] unless a test
  /// names one — of the checkout at [where] (the folder the child runs in),
  /// empties it of what a killed run left, and holds its lock until [end];
  /// first what every other ended run left there goes ([sweepEndedRunTemps]),
  /// and what the runs left in [before], the system's temp, where they stood
  /// before [runTempHome] did and those of an older checkout stand yet. A test
  /// that names its [parent] alone has nothing of the machine's swept.
  factory RunTemp.take({
    Directory? parent,
    Directory? before,
    DateTime? now,
    String? where,
  }) {
    final at = parent ?? runTempHome(Platform.environment);
    final checkout = where ?? Directory.current.path;
    final old = before ?? (parent == null ? Directory.systemTemp : at);
    for (final home in {
      at.path,
      old.path,
      // Where they stood before the machine named another place.
      if (parent == null) runTempHome(Platform.environment, said: '').path,
    }) {
      sweepEndedRunTemps(Directory(home), now: now);
    }
    for (var number = 0; ; number++) {
      final folder = Directory(
        '${at.path}${Platform.pathSeparator}${runTempName(checkout, number)}',
      );
      // ⚠️On POSIX a lock is the process's: this process would take a
      // folder it holds already.
      if (_heldHere.contains(folder.path)) continue;
      final handle = _lockOrNull(File('${folder.path}/$kRunTempLock'));
      if (handle == null) continue;
      _heldHere.add(folder.path);
      File('${folder.path}/$kRunTempWhere').writeAsStringSync(checkout);
      final temp = RunTemp._(folder, handle).._empty();
      return temp;
    }
  }

  static final _heldHere = <String>{};

  final Directory folder;
  final RandomAccessFile _lock;

  /// What the child is started with: every name a platform reads its temp
  /// directory from.
  Map<String, String> get environment => {
    'TMP': folder.path,
    'TEMP': folder.path,
    'TMPDIR': folder.path,
  };

  /// The child has ended: what it made goes, under the lock — the folder
  /// stays for the checkout's next run, and what will not go yet (a handle
  /// not let go of) goes at the next sweep.
  void end() {
    _empty();
    _letGo(_lock);
    _heldHere.remove(folder.path);
  }

  void _empty() => _emptyRunTemp(folder);
}

/// What a run made in its [folder]: everything there but the lock and the
/// checkout's name.
List<FileSystemEntity> _madeIn(Directory folder) {
  try {
    return [
      for (final entity in folder.listSync(followLinks: false))
        if (!const {
          kRunTempLock,
          kRunTempWhere,
        }.contains(entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty)))
          entity,
    ];
  } on FileSystemException {
    return const [];
  }
}

/// ⚠️Only under the lock of [folder].
void _emptyRunTemp(Directory folder) {
  for (final entity in _madeIn(folder)) {
    try {
      entity.deleteSync(recursive: true);
    } on FileSystemException {
      // A handle not let go of yet: the next sweep asks again.
    }
  }
}

void _letGo(RandomAccessFile lock) {
  try {
    lock.unlockSync();
    lock.closeSync();
  } on Object {
    // Closed already.
  }
}

/// The lock at [lock], held — or null when another run holds it (on Windows
/// the open itself is refused, on POSIX the lock is).
RandomAccessFile? _lockOrNull(File lock) {
  RandomAccessFile? handle;
  try {
    // The lock lands before the folder holds anything, as a room's does
    // (`SessionScratch.ensureThisRunsFolder`).
    lock.createSync(recursive: true);
    handle = lock.openSync(mode: FileMode.append);
    handle.lockSync(FileLock.exclusive);
    handle.writeStringSync('$pid\n');
    return handle;
  } on FileSystemException {
    try {
      handle?.closeSync();
    } on Object {
      // Never opened.
    }
    return null;
  }
}

/// The folder [RunTemp.take] names for the checkout at [where]: its folder's
/// name, made safe for a file name, and [number].
String runTempName(String where, int number) {
  final name = where
      .replaceAll(r'\', '/')
      .split('/')
      .lastWhere((s) => s.isNotEmpty, orElse: () => 'root');
  final safe = name.replaceAll(RegExp('[^A-Za-z0-9._-]'), '_');
  return '$kRunTempPrefix${safe}_$number';
}

const kRunTempPrefix = 'qa_tmp_';
const kRunTempLock = 'run.lock';

/// The checkout a [RunTemp] folder was last taken for.
const kRunTempWhere = 'where.txt';

/// What every run in [parent] that has [ended] — its lock can be taken, or
/// it never got one — left in its [RunTemp] folder goes, and the folder with
/// it when its checkout is gone or was never written (a folder of a run
/// named before [runTempName]). ⛔Never one younger than [kTicketSettles] (it
/// may be between being made and being locked) or one this process holds: on
/// POSIX a lock is the process's, so this process could take its own.
///
/// ↩️Until 2026-12-27 a folder whose checkout lives was left to that
/// checkout's own next run (card the-main-pc-c-drive-keeps-filling-up). A
/// lane whose last run was killed may never run again and stand for a week:
/// that night thirteen such held 4.7 GB, with 7 left free on C:.
/// ⚠️It is emptied under its lock, so a run of that checkout that asks in
/// that instant takes the next number.
void sweepEndedRunTemps(
  Directory parent, {
  DateTime? now,
  bool Function(File lock) ended = runHasEnded,
}) {
  final at = now ?? DateTime.now();
  final List<FileSystemEntity> entries;
  try {
    entries = parent.listSync(followLinks: false);
  } on FileSystemException {
    return;
  }
  for (final entity in entries) {
    if (entity is! Directory) continue;
    final name = entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    if (!name.startsWith(kRunTempPrefix) ||
        RunTemp._heldHere.contains(entity.path)) {
      continue;
    }
    final DateTime made;
    try {
      made = entity.statSync().modified;
    } on FileSystemException {
      continue;
    }
    if (at.difference(made) < kTicketSettles) continue;
    final lives = _checkoutLives(File('${entity.path}/$kRunTempWhere'));
    if (lives && _madeIn(entity).isEmpty) continue;
    final lock = File('${entity.path}/$kRunTempLock');
    if (!ended(lock)) continue;
    if (!lives) {
      _deleteFolderQuietly(entity);
    } else if (_lockOrNull(lock) case final held?) {
      _emptyRunTemp(entity);
      _letGo(held);
    }
  }
}

bool _checkoutLives(File where) {
  try {
    return Directory(where.readAsStringSync()).existsSync();
  } on FileSystemException {
    return false;
  }
}

void _deleteFolderQuietly(Directory folder) {
  try {
    folder.deleteSync(recursive: true);
  } on FileSystemException {
    // A handle not let go of yet: the next sweep asks again.
  }
}

/// One run's place in the line, held for as long as the run lives.
class Ticket {
  Ticket._(this.file, this._lock, this._about);

  /// Takes a ticket at the back of [line] for a run that does [what] — at
  /// its head when it is [first], at its end when [last], and before the rest
  /// when a lane waits for it to land ([lands], [waitingInTurn]).
  factory Ticket.take(
    Directory line,
    String what, {
    bool first = false,
    bool last = false,
    bool lands = false,
    bool beside = false,
  }) {
    line.createSync(recursive: true);
    final named = ticketName(DateTime.now().microsecondsSinceEpoch, pid);
    final file = File('${line.path}/$named${beside ? kBeside : ''}');
    final lock = file.openSync(mode: FileMode.append);
    lock.lockSync(FileLock.exclusive);
    // It has content on purpose, written under the lock: an empty ticket
    // would hide a probe that opened it the truncating way.
    lock.writeStringSync('$pid\n');
    final about = <String, Object>{
      'pid': pid,
      // Every look reads it: of a command that names hundreds of files, its
      // beginning.
      'what': what.length > 400 ? what.substring(0, 400) : what,
      'where': Directory.current.path,
      'asked': DateTime.now().toIso8601String(),
      'takesWhatIsLeft': true,
      'first': first,
      'last': last,
      'lands': lands,
    };
    final ticket = Ticket._(file, lock, about);
    ticket.waiting(null);
    return ticket;
  }

  final File file;
  final RandomAccessFile _lock;
  final Map<String, Object> _about;
  Map<String, Object?> _told = const {};

  String get name => file.uri.pathSegments.last;

  /// What `--list` and the rest of the line read: the lock itself cannot be
  /// read on Windows while it is held, so who, what, how many suites and
  /// how many files go in a file beside it.
  void _tell(Map<String, Object?> now) {
    _told = now;
    try {
      File('${file.path}.json').writeAsStringSync(jsonEncode({..._about, ...now}));
    } on FileSystemException {
      // The line reads this ticket as waiting; nobody behind it starts.
    }
  }

  /// It stands elsewhere from its next word on ([kHurryFile]).
  void stands({required bool first, required bool last}) =>
      _about.addAll({'first': first, 'last': last});

  /// Holds no suites, and its next `flutter test` names [files] and should
  /// take [work] machine-seconds, the longest of them [longest].
  void waiting(int? files, {int? work, int? longest}) => _tell({
    'state': 'waiting',
    'files': files,
    'work': work,
    'longest': longest,
  });

  void running(int suites, int? files, {int? work, int? longest}) => _tell({
    'state': 'running',
    'began': DateTime.now().toIso8601String(),
    'suites': suites,
    'files': files,
    'work': work,
    'longest': longest,
  });

  /// Holds [suites] now, of what it said it runs.
  void holds(int suites) => _tell({..._told, 'suites': suites});

  void giveBack() {
    try {
      _lock.unlockSync();
      _lock.closeSync();
    } on Object {
      // Closed with the process, if it came to that.
    }
    _deleteQuietly(file);
    _deleteQuietly(File('${file.path}.json'));
  }
}

void _deleteQuietly(File file) {
  try {
    file.deleteSync();
  } on FileSystemException {
    // Gone already, or another waiter swept it first.
  }
}

/// [decide] with the whole line's decision lock held: one run at a time
/// reads the line and says what it takes.
T _deciding<T>(Directory line, T Function() decide) {
  final lock = File('${line.path}/deciding.lock').openSync(
    mode: FileMode.append,
  );
  try {
    lock.lockSync(FileLock.blockingExclusive);
    return decide();
  } finally {
    try {
      lock.unlockSync();
    } on Object {
      // Released with the handle below.
    }
    lock.closeSync();
  }
}

/// One run's place in the machine's line, from its ticket until it is
/// given back. Every `flutter test` the run launches first [take]s its
/// suites and [putDown]s them when it ends — so a run of many batches
/// keeps its place between them, and the line decides each batch afresh:
/// the moment a run's suites can change is the moment a `flutter test`
/// starts. A long run that took all ten alone gives five to the next long
/// run at its next batch, and room to a short run waiting, instead of
/// holding them to its end.
class Turn {
  Turn._(
    this._folder,
    this._what, {
    required this.asked,
    required this.room,
    required this.ended,
    required this.say,
    required this.lookAgain,
    required this.askAgain,
    bool first = false,
    bool last = false,
    this.lands = false,
    this.spare = spareSuites,
    this.free = freeMemoryMb,
    this.analyses = analysesNow,
    this.waits = kWaitsForTheLine,
    Directory? beside,
    bool stands = true,
  }) : _first = first,
       _last = last,
       _outsideOf = beside {
    final folder = _folder;
    if (folder != null && stands) _ticket = _newTicket(folder);
  }

  /// A second place for the same run, which stands in the line from its first
  /// [take] till it [stepOut]s: each checkout it runs in takes batches as its
  /// own end (`runInBatches`).
  Turn another() => Turn._(
    _folder,
    _what,
    asked: asked,
    room: room,
    ended: ended,
    say: say,
    lookAgain: lookAgain,
    askAgain: askAgain,
    first: _first,
    last: _last,
    lands: lands,
    spare: spare,
    free: free,
    analyses: analyses,
    beside: _outsideOf,
    stands: false,
  );

  Ticket _newTicket(Directory folder) =>
      Ticket.take(folder, _what, first: first, last: last, lands: lands);

  final Directory? _folder;
  final String _what;
  Ticket? _ticket;

  /// The line this run stands outside of and tells what it holds
  /// ([suitesBeside]).
  final Directory? _outsideOf;
  Ticket? _note;

  final bool _first;
  final bool _last;

  /// Whether this run stands at the head of the line ([waitingInTurn]).
  bool get first => _first || (_last && _hurried);

  /// Whether it stands at the line's end ([Standing.last]).
  bool get last => _last && !_hurried;

  bool get _hurried => switch (_folder) {
    final folder? => File('${folder.path}/$kHurryFile').existsSync(),
    null => false,
  };

  /// Whether a lane waits for this run to land ([Standing.lands]).
  final bool lands;

  /// Whether another batch follows the one that runs: a run outside the line
  /// keeps what it holds till then, or the line's would take it in between
  /// and every lane wait for them.
  bool moreToCome = false;

  /// How long a run outside the line waits for the line's ([kWaitsForTheLine]).
  final Duration waits;

  /// The machine's free real memory in MB.
  final int? Function() free;

  /// The suites the machine has to spare for a run that stands last.
  final Future<int> Function() spare;

  /// The analyses the machine lets run side by side.
  final int Function() analyses;

  /// The most suites this run asked for, whatever the line would give.
  final int? asked;
  final Future<bool> Function() room;
  final bool Function(File ticket) ended;
  final void Function(String) say;
  final Duration lookAgain;
  final Duration askAgain;

  /// The suites a `flutter test` naming [files] test files, with [work]
  /// machine-seconds to do ([workOf]) and its longest file [longest] seconds
  /// ([longestOf]), may hold ([suitesToRun]), once its
  /// turn has come and the machine has [room]. [say] hears where it stands;
  /// nothing is said while nothing changes.
  ///
  /// With [half] it asks for no more than half the machine: another place of
  /// this run ([another]) takes the rest. Once it is no longer [wanted] it
  /// stops waiting and holds none — 0.
  Future<int> take({
    int? files,
    int? work,
    int? longest,
    bool half = false,
    bool Function()? wanted,
  }) async {
    int? mostAsked(int machine) => half
        ? [?asked, math.max(1, machine ~/ 2)].reduce(math.min)
        : asked;
    final folder = _folder;
    if (folder == null) {
      // No machine folder: no line to stand in, and the machine is its own —
      // but for the drive its runs write on, which fills for all at once.
      for (var said = false; !await room(); said = true) {
        if (!said) say('test_queue: ⚠️${driveTooFull() ?? '자리가 없습니다'}');
        await Future<void>.delayed(askAgain);
      }
      final line = _outsideOf;
      final machine = line == null ? kMachineSuites : suitesOutsideOf(line);
      final claim = [
        machine,
        ?mostAsked(machine),
        ?files,
      ].reduce(math.min);
      if (line == null) return claim;
      final note = _note ??= Ticket.take(line, _what, beside: true);
      note.running(claim, files, work: work, longest: longest);
      final least = math.min(claim, suitesLeftToTheLine(suitesNamed(line)));
      var begins = math.min(claim, suitesFreeOf(line, freeMb: free()));
      if (begins * 2 < claim) {
        say('test_queue: $begins of $claim suites stand free beside what the '
            'line runs — waiting for more, ${waits.inSeconds} s at the most');
      }
      for (final since = Stopwatch()..start();
          begins * 2 < claim && since.elapsed < waits;) {
        await Future<void>.delayed(lookAgain);
        begins = math.min(claim, suitesFreeOf(line, freeMb: free()));
      }
      begins = math.max(least, begins);
      note.running(begins, files, work: work, longest: longest);
      _noteUsage();
      return begins;
    }
    (_ticket ??= _newTicket(folder))
      ..stands(first: first, last: last)
      ..waiting(files, work: work, longest: longest);
    _noteUsage();
    List<Standing> standings() => [
      for (final name in heldTickets(folder, mine: _ticket!.name, ended: ended))
        if (name == _ticket!.name)
          (
            name: name,
            suites: null,
            files: files,
            work: work,
            longest: longest,
            since: null,
            takesWhatIsLeft: true,
            first: first,
            last: last,
            lands: lands,
            analyzes: _analyzes(_what.split(' ')),
          )
        else
          standingOf(folder, name),
    ];
    int? stood;
    var roomless = false;
    MeasureWindow? waitedFor;
    int? readAt;
    var unread = 0;
    var atTheEnd = last;
    while (true) {
      if (wanted != null && !wanted()) return 0;
      if (atTheEnd != last) {
        atTheEnd = last;
        _ticket!
          ..stands(first: first, last: last)
          ..waiting(files, work: work, longest: longest);
      }
      // A ticket swept in the instant between being made and being locked
      // stands nowhere; it takes another at the back.
      if (!_ticket!.file.existsSync()) {
        _ticket = _newTicket(folder)
          ..waiting(files, work: work, longest: longest);
      }
      // 🪟While the machine's measurement window is open no run takes
      // suites, whatever its turn (measure_window.dart) — every run waits
      // where it stands, and says what it waits for.
      final window = openWindow(folder);
      if (window != null) {
        if (window != waitedFor) say('test_queue: ${waitingFor(window)}');
        waitedFor = window;
        stood = null;
        await Future<void>.delayed(lookAgain);
        continue;
      }
      waitedFor = null;
      // Asked before the tickets are read: a run that moves meanwhile has
      // the line read again.
      final moved = lineMoved(folder);
      if (moved != null && moved == readAt && ++unread < kLooksUnread) {
        await Future<void>.delayed(lookAgain);
        continue;
      }
      final line = standings();
      final machine = machineSuitesOf(folder);
      // Measured for a run that is one: no other starts by it.
      final most = _analyzes(_what.split(' ')) ? analyses() : 1;
      if (suitesToRun(
            _ticket!.name,
            line,
            asked: mostAsked(machine),
            machine: machine,
            analyses: most,
          ) !=
          null) {
        final freeMb = last ? null : free();
        final spared = last
            ? await spare()
            : freeMb != null && treesAreOpening(folder)
            ? 0
            : freeMb == null
            ? null
            : math.max(
                suitesBegunIn(freeMb, promisedMb: memoryPromised(folder)),
                // With nobody at work no memory comes free by waiting.
                _nobodyRuns(folder) ? 1 : 0,
              );
        final wide = [?mostAsked(machine), ?spared].fold<int?>(
          null,
          (a, b) => a == null ? b : math.min(a, b),
        );
        if (spared != 0 && await room()) {
          // Asked again under the lock: the line may have moved while the
          // machine was measured — or a window opened — and what is taken is
          // said before the lock goes.
          final suites = _deciding(folder, () {
            final now = openWindow(folder) != null
                ? null
                : suitesToRun(
                    _ticket!.name,
                    standings(),
                    asked: wide,
                    machine: machineSuitesOf(folder),
                    analyses: most,
                  );
            if (now != null) {
              _ticket!.running(now, files, work: work, longest: longest);
              noteUsage(folder);
            }
            return now;
          });
          if (suites != null) return suites;
          continue;
        }
        if (!roomless) {
          say('test_queue: my turn, and the machine has no room — asking '
              'again every ${askAgain.inSeconds}s'
              '${switch (driveTooFull()) {
                final why? => '. ⚠️$why',
                null => '',
              }}');
        }
        roomless = true;
        await Future<void>.delayed(askAgain);
        continue;
      }
      final waiting = waitingInTurn(line, DateTime.now(), machine: machine);
      final at = waiting.indexWhere((s) => s.name == _ticket!.name) + 1;
      if (at != stood) {
        say('test_queue: number $at of the ${waiting.length} waiting, '
            'shortest and longest-waiting first — $machine suites '
            'between the runs (nothing runs while it waits)');
        stood = at;
      }
      readAt = moved;
      unread = 0;
      await Future<void>.delayed(lookAgain);
    }
  }

  /// The `flutter test` that [take] let start has ended: this run holds no
  /// suites until it takes them again.
  void putDown() {
    _ticket?.waiting(null);
    if (!moreToCome) _note?.waiting(null);
    _noteUsage();
  }

  /// Holds [suites] from now on, fewer than it took: the batch has no more
  /// files left than that ([FilesOver]).
  void keep(int suites) {
    _ticket?.holds(suites);
    if (!moreToCome) _note?.holds(suites);
    _noteUsage();
  }

  /// Leaves the line till it [take]s again: what has nothing more to run keeps
  /// no suites from another, waiting or not.
  void stepOut() {
    _ticket?.giveBack();
    _ticket = null;
    _noteUsage();
  }

  void _giveBack() {
    _ticket?.giveBack();
    _note?.giveBack();
    _noteUsage();
  }

  void _noteUsage() {
    final folder = _folder ?? _outsideOf;
    if (folder != null) _deciding(folder, () => noteUsage(folder));
  }
}

/// Runs [run] with a place in the machine's line ([Turn]) — at its head
/// when [first], at its end when [last], before the rest when a lane waits
/// for it to land ([lands]) — never more than [asked] suites for any of its
/// `flutter test`s.
Future<T> standInLine<T>(
  String what,
  Future<T> Function(Turn turn) run, {
  int? asked,
  bool first = false,
  bool last = false,
  bool lands = false,
  Directory? line,
  Future<bool> Function()? room,
  Future<int> Function() spare = spareSuites,
  int Function() analyses = analysesNow,
  int? Function()? free,
  bool Function(File ticket) ended = runHasEnded,
  void Function(String) say = print,
  Duration lookAgain = kLookAgain,
  Duration askAgain = kAskAgain,
}) async {
  final turn = Turn._(
    line ?? queueFolder(Platform.environment),
    what,
    asked: asked,
    room: room ?? machineHasRoom,
    ended: ended,
    say: say,
    lookAgain: lookAgain,
    askAgain: askAgain,
    first: first,
    last: last,
    lands: lands,
    spare: spare,
    analyses: analyses,
    // Who says what room there is says it whole.
    free: free ?? (room == null ? freeMemoryMb : () => null),
  );
  try {
    return await run(turn);
  } finally {
    turn._giveBack();
  }
}

/// Runs [run] with NO place in the machine's line: every `flutter test` it
/// starts holds what it asked at once — at most [suitesOutsideOf] the line it
/// stands [beside], and [kMachineSuites] on a machine with none ([Turn.take]
/// with no folder).
///
/// ⚙️A CI SHARD'S (`affected_tests --outside-the-line`, which only a list
/// run may ask for there): its runner holds one job, so there is no line
/// to share. And a land's gates' — 유저 10-08,
/// a-sent-lane-is-gated-once-Q1 「착지 게이트는 이 넷에 세지 않는다」: a land
/// waiting in the line would hold the land's turn all the while, and every
/// other lane's land behind it. It says what it holds [beside] the line,
/// which shares out the rest ([machineSuitesOf]).
Future<T> outsideTheLine<T>(
  String what,
  Future<T> Function(Turn turn) run, {
  int? asked,
  Directory? beside,
  int? Function() free = freeMemoryMb,
  Future<bool> Function()? room,
  void Function(String) say = print,
  Duration lookAgain = kLookAgain,
  Duration askAgain = kAskAgain,
  Duration waits = kWaitsForTheLine,
}) async {
  final turn = Turn._(
    null,
    what,
    asked: asked,
    // A CI shard's machine is its own, and its drive too.
    room: room ?? () async => beside == null || driveTooFull() == null,
    ended: runHasEnded,
    say: say,
    lookAgain: lookAgain,
    askAgain: askAgain,
    beside: beside,
    free: free,
    waits: waits,
  );
  try {
    return await run(turn);
  } finally {
    turn._giveBack();
  }
}

/// Runs [run] — one `flutter test` naming [files] test files, or any one
/// command — in its turn in the machine's line, at its head when [first],
/// handing it the suites it may hold ([Turn.take]); before the rest when a
/// lane waits for it to land ([lands]).
Future<T> inTurn<T>(
  String what,
  Future<T> Function(int suites) run, {
  int? asked,
  int? files,
  int? work,
  int? longest,
  bool first = false,
  bool lands = false,
  Directory? line,
  Future<bool> Function()? room,
  bool Function(File ticket) ended = runHasEnded,
  void Function(String) say = print,
  Duration lookAgain = kLookAgain,
  Duration askAgain = kAskAgain,
}) => standInLine(
  what,
  (turn) async =>
      run(await turn.take(files: files, work: work, longest: longest)),
  asked: asked,
  first: first,
  lands: lands,
  line: line,
  room: room,
  ended: ended,
  say: say,
  lookAgain: lookAgain,
  askAgain: askAgain,
);

/// The mark a release build lays in its checkout while it runs
/// (tool/release_build.sh says why), relative to the checkout.
/// ⚠️TWO READERS: this file and tool/cargo_turn.sh — change both or neither.
const kReleaseBuildMark = 'build/.release-build';

/// How long a mark stands for a build: one a killed build left behind
/// stops putting the checkout first after this (cargo_turn.sh: 180 min).
const kReleaseBuildMarkLasts = Duration(hours: 3);

/// Whether a release build runs in [checkout] at [now]: its mark is there,
/// and younger than [kReleaseBuildMarkLasts]. Its runs stand at the head of
/// the line, as the build's wide check does ([Standing.first]).
bool aReleaseBuildRunsIn(String checkout, DateTime now) {
  final mark = File('$checkout/$kReleaseBuildMark');
  if (!mark.existsSync()) return false;
  return now.difference(mark.lastModifiedSync()) < kReleaseBuildMarkLasts;
}

/// The fewest GB free on the drive of the runs' temp ([runTempHome]) that a
/// run is started on.
///
/// 관제 2027-01-01 (card the-main-pc-c-drive-keeps-filling-up): C: came
/// down to 9.2 GB and one session stopped every test of its own, while the
/// others ran on — each had a line of its own, and nobody the same. A batch
/// writes its programs there, some hundred MB a file at once, and a drive
/// that fills under it reds what is right. So the line asks, for all.
const kLeastDiskGb = 4;

/// Why that drive takes no run now — or null when it does, or cannot be
/// told. [free] is [freeDiskGb], wherever there is one to ask.
String? driveTooFull({double? Function(String folder) free = freeDiskGb}) {
  final folder = runTempHome(Platform.environment).path;
  final gb = free(folder);
  if (gb == null || gb >= kLeastDiskGb) return null;
  return '$folder 의 드라이브에 ${gb.toStringAsFixed(1)} GB 남아 시험을 '
      '시작하지 않습니다($kLeastDiskGb GB 부터)';
}

/// Whether this machine has room for one more run, by `flutter_room`'s own
/// measure. ⛔One that cannot be measured has none — 「no answer」 is not
/// 「room」 (`lane.sh`'s room_first). Off Windows there is nothing to
/// measure with, and the line's suites are the whole bound.
///
/// It asks for the headroom alone: the line's runs take none of the four
/// places (유저 tests-crowd-the-machine-Q9 「line」). [measure] is
/// `flutter_room`'s, wherever there is one to ask.
Future<bool> machineHasRoom({
  Future<MachineRoom?> Function({required bool headroomAlone})? measure,
  String? Function() full = driveTooFull,
}) async {
  if (full() != null) return false;
  final ask = measure ?? (Platform.isWindows ? measureRoom : null);
  if (ask == null) return true;
  final measured = await ask(headroomAlone: true);
  return measured?.room ?? false;
}

/// What a run that stands last leaves of the machine's real memory, in MB.
const kLeftOfMemory = 6500;

/// What a run that somebody waits for leaves of it, in MB.
const kLeastOfMemory = 3000;

/// What a run is taken to hold whatever its suites, in MB: its compiler and
/// the tool that drives it. 📏Main PC 2027-01-02 15:2x, sixteen runs at work,
/// each tree whole: one suite 1.0 to 1.9 GB, two or three 2.1 to 2.3, a
/// gate's ten 5.8 — twelve compilers held 13.7 GB between them and
/// twenty-three testers 10.4, with 1.6 GB left.
/// ↩️A suite was taken to hold 1 GB and its run nothing, so ten runs of a
/// file each counted as one run of ten.
const kMemoryOfARun = 1500;

/// What each of its suites holds beside that, in MB.
const kMemoryOfASuite = 500;

/// What a run of [suites] is taken to hold, in MB.
int memoryOfARun(int suites) => kMemoryOfARun + suites * kMemoryOfASuite;

/// The suites a run may begin with where [freeMb] of real memory stands free
/// and [promisedMb] of it is another's — as many as the line gives where it
/// cannot be measured.
int suitesBegunIn(
  int? freeMb, {
  int promisedMb = 0,
  int leaves = kLeastOfMemory,
}) => freeMb == null
    ? kMachineSuites
    : math.max(
        0,
        (freeMb - promisedMb - leaves - kMemoryOfARun) ~/ kMemoryOfASuite,
      );

bool _nobodyRuns(Directory line) =>
    suitesBeside(line) == 0 &&
    heldTickets(line, mine: '', ended: runHasEnded)
        .every((name) => standingOf(line, name).suites == null);

/// What an analysis of the tree holds at its most, in MB. 📏Main PC
/// 2027-01-02, four of them: 1.5 to 1.9 GB.
const kMemoryOfAnAnalysis = 2000;

/// The analyses that may stand side by side with [freeMb] of real memory: a
/// second where it holds one beside what is left of it, and no more than the
/// one where it cannot be measured.
int analysesInMemory(int? freeMb) =>
    freeMb != null && freeMb >= kLeftOfMemory + kMemoryOfAnAnalysis ? 2 : 1;

/// The analyses the line lets run now: one while a lane lands, whose own
/// runs beside the line.
int analysesNow() => aLaneLands() ? 1 : analysesInMemory(freeMemoryMb());

/// The suites [freeMb] of real memory holds beside what a run that stands
/// last leaves of it.
int suitesInMemory(int? freeMb) =>
    suitesBegunIn(freeMb, leaves: kLeftOfMemory);

/// The suites a run that stands last may begin now ([Standing.last]): none
/// while a lane lands — every session waits for it — and no more than the
/// memory holds. ⚠️The headroom `flutter_room` measures is of what Windows
/// may promise, and that evening it said 37 GB with 4.8 of them real.
Future<int> spareSuites() async =>
    aLaneLands() ? 0 : suitesInMemory(freeMemoryMb());

/// The line's record of itself, in its folder: one row each time a run
/// starts to wait, takes its suites, puts them down or leaves — when, the
/// suites the runs hold and how many wait — so how much of the ten stood
/// free while runs waited is a number ([usageOf]), not a look at `--list`
/// (유저 10-20: 「계속 10줄 중 아까 낮처럼 2개쓴다거나 지금처럼 6개만쓴다거나
/// 이런거 안일어나게 하고싶어」).
///
/// 🆕AND WHO (관제 2026-12-18, card a-whole-suite-affected-run-read-as-a-
/// blocked-line): a row names the runs that hold suites and those that
/// wait ([whoOf]), so 「who held the line, and how long」 is `--usage`
/// ([holdersOf]) — that day it took the sessions' transcripts to tell a
/// whole-suite run that ran from one that waited eighty minutes.
const kUsageFile = 'usage.tsv';

/// The size past which the record keeps only its later half — four times
/// the counts' own, as a row that names its runs is several times longer.
const kUsageKeeps = 4 << 20;

/// What stands between two runs a row names ([whoOf] keeps it out of each).
const kUsageRuns = ' | ';

/// The run holding the ticket [name] in [line] as a row names it: the
/// folder it runs in and what it runs, on one line of no tab and no
/// [kUsageRuns] — its ticket's name when it said neither.
String whoOf(Directory line, String name) {
  try {
    final about = jsonDecode(
      File('${line.path}/$name.json').readAsStringSync(),
    );
    if (about is Map && about['what'] is String) {
      final where = '${about['where'] ?? ''}'
          .split(RegExp(r'[\\/]'))
          .lastWhere((part) => part.isNotEmpty, orElse: () => '');
      final who = '$where ${about['what']}'
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceAll('|', '/')
          .trim();
      return who.length <= 80 ? who : '${who.substring(0, 79)}…';
    }
  } on Object {
    // Named by its ticket, as one that said nothing.
  }
  return name;
}

/// How far [kUsageFile] of [line] has grown, or null when it has none: a run
/// writes a row there each time it takes, holds or gives back its place
/// ([noteUsage]), after its ticket says so — the same number is the same
/// line, but for a run that was killed.
int? lineMoved(Directory line) {
  try {
    return File('${line.path}/$kUsageFile').lengthSync();
  } on FileSystemException {
    return null;
  }
}

/// Writes the row [kUsageFile] keeps for [line] as it stands now. ⚠️With
/// the line's decision lock held ([_deciding]): it is the one writer then,
/// and the one that may cut the record down.
///
/// ⚠️It reads the tickets there and asks no run whether it has ended —
/// sweeping is [heldTickets]' job, done every look of every run that waits,
/// so a ticket left by a run that was killed counts until the next look.
void noteUsage(Directory line) {
  final standings = [
    for (final entity in line.listSync())
      if (entity is File &&
          (entity.path.endsWith('.ticket') || entity.path.endsWith(kBeside)))
        standingOf(line, entity.uri.pathSegments.last),
  ]..sort((a, b) => a.name.compareTo(b.name));
  final held = standings.fold<int>(0, (n, s) => n + (s.suites ?? 0));
  final waiting = standings.where((s) => s.suites == null).length;
  final holders = [
    for (final s in standings)
      if (s.suites != null) '${whoOf(line, s.name)}=${s.suites}',
  ].join(kUsageRuns);
  final waiters = [
    for (final s in standings)
      if (s.suites == null) whoOf(line, s.name),
  ].join(kUsageRuns);
  final file = File('${line.path}/$kUsageFile');
  try {
    file.writeAsStringSync(
      '${DateTime.now().toIso8601String()}\t$held\t$waiting'
      '\t$holders\t$waiters\n',
      mode: FileMode.append,
    );
    if (file.lengthSync() > kUsageKeeps) {
      final rows = file.readAsLinesSync();
      file.writeAsStringSync('${rows.skip(rows.length ~/ 2).join('\n')}\n');
    }
  } on FileSystemException {
    // A row missed is a moment unrecorded; the line runs on.
  }
}

/// From the rows of [kUsageFile] (in any order), between [from] and [to]:
/// how long runs waited, and the suites held and left free in that time on
/// average. A row stands until the next one, the last until [to].
({Duration waited, double held}) usageOf(
  Iterable<String> rows, {
  required DateTime from,
  required DateTime to,
}) {
  final states = [
    for (final row in rows)
      if (row.split('\t') case [final at, final held, final waiting, ...])
        if ((DateTime.tryParse(at), int.tryParse(held), int.tryParse(waiting))
            case (final DateTime at?, final int held?, final int waiting?))
          (at: at, held: held, waiting: waiting),
  ]..sort((a, b) => a.at.compareTo(b.at));
  var waited = Duration.zero;
  var heldWhileWaiting = 0.0;
  for (final (i, state) in states.indexed) {
    final start = state.at.isBefore(from) ? from : state.at;
    final next = i + 1 < states.length ? states[i + 1].at : to;
    final end = next.isAfter(to) ? to : next;
    if (state.waiting == 0 || !end.isAfter(start)) continue;
    final span = end.difference(start);
    waited += span;
    heldWhileWaiting += state.held * span.inMilliseconds;
  }
  return (
    waited: waited,
    held: waited == Duration.zero
        ? 0
        : heldWhileWaiting / waited.inMilliseconds,
  );
}

/// From the rows of [kUsageFile] (in any order), between [from] and [to]:
/// the suite-hours each run held, by the name its rows give it ([whoOf]) —
/// a row stands until the next, the last until [to], as in [usageOf]. A
/// row from before runs were named names none.
Map<String, double> holdersOf(
  Iterable<String> rows, {
  required DateTime from,
  required DateTime to,
}) => _hoursOf(rows, 3, from: from, to: to, read: (run) {
  final cut = run.lastIndexOf('=');
  final suites = cut < 0 ? null : int.tryParse(run.substring(cut + 1));
  return suites == null ? null : (who: run.substring(0, cut), times: suites);
});

/// The same of the runs that waited: the hours each folder's stood in the
/// line with no place, two at once counted twice.
///
/// 🗣️유저 2027-01-02 「기다린 시간이 왜 이렇게 길지? 그 사이에 뭐가 있고
/// 줄이고 있는 건가」: a row had named who waits since the day before, and
/// nothing read it. By the folder, for that is a lane's.
Map<String, double> waitersOf(
  Iterable<String> rows, {
  required DateTime from,
  required DateTime to,
}) => _hoursOf(rows, 4, from: from, to: to, read: (run) {
  final who = run.split(' ').first;
  return who.isEmpty ? null : (who: who, times: 1);
});

/// The hours the runs in the [column] of [rows] stood there, as [read] names
/// and counts each: a row stands until the next, the last until [to].
Map<String, double> _hoursOf(
  Iterable<String> rows,
  int column, {
  required DateTime from,
  required DateTime to,
  required ({String who, int times})? Function(String run) read,
}) {
  final states = [
    for (final row in rows)
      if (row.split('\t') case final cells when cells.length > column)
        if (DateTime.tryParse(cells.first) case final DateTime at?)
          (at: at, runs: cells[column]),
  ]..sort((a, b) => a.at.compareTo(b.at));
  final hours = <String, double>{};
  for (final (i, state) in states.indexed) {
    final start = state.at.isBefore(from) ? from : state.at;
    final next = i + 1 < states.length ? states[i + 1].at : to;
    final end = next.isAfter(to) ? to : next;
    if (!end.isAfter(start)) continue;
    final span =
        end.difference(start).inMilliseconds / Duration.millisecondsPerHour;
    for (final run in state.runs.split(kUsageRuns)) {
      final stood = read(run);
      if (stood == null) continue;
      hours[stood.who] = (hours[stood.who] ?? 0) + stood.times * span;
    }
  }
  return hours;
}

/// The line as `--list` prints it at [now], one ticket a row: the running
/// runs, then the waiting ones in turn ([waitingInTurn]).
List<String> describeLine(Directory line, {DateTime? now}) {
  if (!line.existsSync()) return const ['(nobody in line)'];
  final tickets = {
    for (final entity in line.listSync())
      if (entity is File && entity.path.endsWith('.ticket'))
        entity.uri.pathSegments.last: entity,
  };
  if (tickets.isEmpty) return const ['(nobody in line)'];
  final standings = [
    for (final name in tickets.keys.toList()..sort()) standingOf(line, name),
  ];
  final inTurn = [
    for (final s in standings)
      if (s.suites != null) s,
    ...waitingInTurn(
      standings,
      now ?? DateTime.now(),
      machine: machineSuitesOf(line),
    ),
  ];
  return [
    for (final (i, s) in inTurn.indexed)
      '${i + 1}. ${_about(tickets[s.name]!)}'
          '${runHasEnded(tickets[s.name]!) ? '  (ended)' : ''}',
  ];
}

String _about(File ticket) {
  try {
    final about = jsonDecode(File('${ticket.path}.json').readAsStringSync())
        as Map<String, dynamic>;
    final suites = about['suites'] == null ? '' : ' ${about['suites']} suites';
    final files = about['files'] == null ? '' : ' · ${about['files']} files';
    final work = about['work'] == null
        ? ''
        : ' · ~${((about['work'] as int) / 60).ceil()} machine-min';
    final head = about['first'] == true
        ? ' · first in line'
        : about['last'] == true
        ? ' · last in line'
        : '';
    return '${about['state']}$head$suites$files$work · pid ${about['pid']} · '
        'since ${about['asked']} · ${about['what']} · ${about['where']}';
  } on Object {
    return ticket.uri.pathSegments.last;
  }
}

Future<void> main(List<String> args) async {
  endWhatThisStartsWithIt();
  final line = queueFolder(Platform.environment);
  // The real memory free, in MB — or nothing where it cannot be measured.
  if (args.length == 1 && args.first == '--free-memory') {
    stdout.writeln(freeMemoryMb() ?? '');
    return;
  }
  if (args.length == 1 && args.first == '--list') {
    if (line == null) {
      stdout.writeln('(this machine names no folder for the line)');
      return;
    }
    final window = openWindow(line);
    if (window != null) stdout.writeln(windowIsOpen(window));
    describeLine(line).forEach(stdout.writeln);
    return;
  }
  if (args.isNotEmpty && args.first == '--usage' && args.length <= 2) {
    final hours = args.length == 2 ? int.tryParse(args[1]) : 24;
    final file = line == null ? null : File('${line.path}/$kUsageFile');
    if (hours == null || file == null || !file.existsSync()) {
      stdout.writeln('(no record of the line on this machine)');
      return;
    }
    final to = DateTime.now();
    final from = to.subtract(Duration(hours: hours));
    final rows = file.readAsLinesSync();
    final (:waited, :held) = usageOf(rows, from: from, to: to);
    final machine = suitesNamed(line!);
    stdout.writeln(
      'the last $hours h: runs waited ${waited.inMinutes} min, and the runs '
      'held ${held.toStringAsFixed(1)} of $machine suites meanwhile — '
      '${((machine - held) * waited.inMinutes / 60).toStringAsFixed(1)}'
      ' suite-hours stood free',
    );
    void most(Map<String, double> hours, String of) {
      final all = hours.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final MapEntry(key: who, :value) in all) {
        stdout.writeln('  ${value.toStringAsFixed(1)} $of  $who');
      }
    }

    most(holdersOf(rows, from: from, to: to), 'suite-hours');
    stdout.writeln('and waited, by folder:');
    most(waitersOf(rows, from: from, to: to), 'hours');
    return;
  }
  if (args.isNotEmpty && args.first == '--window') {
    exitCode = windowCommand(line, args.sublist(1), describe: describeLine);
    return;
  }
  if (args.isEmpty) {
    stderr.writeln(
      'usage: bash tool/run.sh test_queue <command…> | --list | '
      '--usage [hours] | --window [<minutes> <who…> | close [<who…>]]',
    );
    exitCode = 2;
    return;
  }
  final (command: asks, :suites) = suitesSaid(args);
  final unsaid = sizeRefusal(asks, suites);
  if (unsaid != null) {
    stderr.writeln('test_queue: $unsaid.');
    exitCode = 2;
    return;
  }
  final here = sessionInTheMainCheckoutHere(runsFlutter: runsFlutterTest(asks));
  if (here != null) {
    stderr.writeln('test_queue: $here.');
    exitCode = 2;
    return;
  }
  runAtIdle();
  final named = Platform.environment.containsKey(kAsTyped) ||
          !File('tool/run.sh').existsSync()
      ? null
      : namedForTheRecord(asks);
  if (named != null) {
    stdout.writeln('test_queue: ${handedOver(asks, named)}');
    exitCode = await _askTheRecord(asks, named, suites: suites);
    return;
  }
  exitCode = await inTurn(
    asks.join(' '),
    asked: suites ?? askedSuites(asks),
    files: filesAsked(asks),
    work: workAsked(asks, timesOnThisMachine()),
    longest: longestAsked(asks, timesOnThisMachine()),
    first: aReleaseBuildRunsIn(Directory.current.path, DateTime.now()),
    lands: _analyzesFiles(asks),
    (given) async {
      final (:command, :limit) = timeLimitOf(placed(asks, given));
      final temp = RunTemp.take();
      try {
        // ⚠️Windows' shell takes 8,191 letters, and the files of a near
        // analysis are more: the program itself is started, which takes four
        // times as many.
        final dart = command.first == 'dart'
            ? sdkDart(Platform.environment)
            : null;
        final started = await Process.start(
          dart ?? command.first,
          command.skip(1).toList(),
          environment: temp.environment,
          mode: ProcessStartMode.inheritStdio,
          runInShell: Platform.isWindows && dart == null,
        );
        final exit = limit == null
            ? started.exitCode
            : withinLimit(started.exitCode, limit, () {
                stderr.writeln(
                  'test_queue: ${limit.inSeconds}s are up, cutting it',
                );
                cutTree(started.pid);
              });
        return await withinMemory(exit, MemoryWatch(started.pid));
      } finally {
        temp.end();
      }
    },
  );
}
