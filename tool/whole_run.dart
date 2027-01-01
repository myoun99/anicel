// A WHOLE RUN HAS A REASON — every structure test, every test, or the wide
// selection, started from a lane, is refused until the one who asks writes
// why.
//
// 🗣️유저 2027-01-01 「착지때문에 계속 병목발생하고있으니까 … 최대한 다
// 도구로 강제하고싶어」, and 관제's law that day (card
// bundles-leave-by-the-clock): the structure tests run ONCE, at the
// bundle's end; a lane runs its own tests, its mutants, and the tests that
// name what it changed. A rule written down did not hold it: that afternoon
// seven lanes ran all 252 structure files beside a landing whose engine
// tests then got 0.2 of a core.
//
//   ANICEL_WHOLE="묶음 끝 325ce3408a" bash tool/run.sh affected_tests …
//
// The words go to [kWholeRuns] in the machine's folder, a line a run, so a
// reason that is only a way round is there to be read.
//
// ⚠️TWO PLACES, NOT THREE: tool/whole_run.sh asks the same of the engine's
// whole tests, which bash starts — change both or neither.

import 'dart:io';

import 'machine_cache.dart';

/// The variable that carries the reason.
const kWholeReason = 'ANICEL_WHOLE';

/// The record of the reasons, in [machineCacheFolder].
const kWholeRuns = 'whole_runs.tsv';

/// Where the structure tests stand.
const kStructureTests = 'test/architecture/';

/// How many structure tests in one run are the whole of them: a lane that
/// names those it touches names a handful, and a near run chooses at most
/// some tens.
const kManyStructureTests = 100;

/// The fewest letters that say a reason.
const kLeastReason = 6;

/// Why a run of [files] is a whole one — or null when it is not. [asked]
/// says what flag made it so, if one did.
String? wholeBecause(List<String> files, {String? asked}) {
  if (asked != null) return asked;
  final structure = files.where((f) => f.startsWith(kStructureTests)).length;
  return structure >= kManyStructureTests ? '구조 시험 $structure개' : null;
}

/// Why a run that is whole for [whole] does not start in [environment] — or
/// null when it does. ⛔Not on GitHub: its jobs are the wide check.
String? wholeRunRefusal(String? whole, Map<String, String> environment) {
  if (whole == null ||
      environment['GITHUB_ACTIONS'] == 'true' ||
      (environment[kWholeReason] ?? '').trim().length >= kLeastReason) {
    return null;
  }
  return '통째로 도는 실행입니다($whole) — 레인에서는 시작하지 않습니다. 구조 '
      '시험은 묶음 끝에서 한 번, 넓은 시험은 착지 뒤에 한 번 돕니다. 레인은 '
      '제 시험 · 뮤턴트 · 바뀐 것을 이름으로 대는 시험만 부르세요. 까닭이 '
      '있으면 적고 부릅니다: $kWholeReason="<까닭>"';
}

/// Lays the reason of a whole run ([whole]) over the machine's record.
void keepWholeReason(String? whole, Map<String, String> environment) {
  final reason = (environment[kWholeReason] ?? '').trim();
  final folder = machineCacheFolder(environment);
  if (whole == null || reason.isEmpty || folder == null) return;
  try {
    Directory(folder).createSync(recursive: true);
    File('$folder/$kWholeRuns').writeAsStringSync(
      '${DateTime.now().toIso8601String()}\t${Directory.current.path}\t'
      '$whole\t$reason\n',
      mode: FileMode.append,
    );
  } on FileSystemException {
    // The run is what was asked for; its line is not worth stopping it.
  }
}
