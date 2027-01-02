// The Dart files an analysis of a change is asked of before its lane is
// firm: what changed, and what imports it.
//
//   dart tool/near_analysis.dart [<base>]    one file a line, or `whole`
//
// 관제 2027-01-02, for 유저's 「가장 빠르게 착지하는걸 최우선으로」. The whole
// tree takes seven to eight minutes beside other runs and two gigabytes, one
// at a time on the machine, and six lanes stood for it that noon.
//
// 📏What changed alone, over the last 30 commits with a file changed beside
// another: 40 s in the middle, and the error of two of them lay past it — in
// a file that reads the change through another. ⚖️So a land's own analysis
// stays of everything, and is what says a lane is clean.
import 'dart:io';

import 'import_graph.dart';

/// Files whose paths come to more letters than this are asked as the whole:
/// a command handed to `dart` on Windows holds 8,191, the rest of its words
/// among them. ↩️It was 300 files, and 143 of them, 8,098 letters, were
/// refused as 「The input line is too long」 and read as an analysis that is
/// not clean (2027-01-02).
const kNearAnalysisLetters = 7000;

/// What to analyze of [changed] in a tree whose imports are [graph], or null
/// for the whole of it: where a file changed that says how everything is
/// read ([_readsEverything]), or where they are too many.
List<String>? nearAnalysis(
  Set<String> changed,
  Map<String, Set<String>> graph,
) {
  if (changed.any(_readsEverything.hasMatch)) return null;
  final near = {
    for (final MapEntry(key: file, value: imports) in graph.entries)
      if (changed.contains(file) || imports.any(changed.contains)) file,
  };
  final letters = near.fold(0, (sum, file) => sum + file.length + 1);
  return letters > kNearAnalysisLetters ? null : (near.toList()..sort());
}

final _readsEverything = RegExp(
  r'(^|/)(pubspec\.(yaml|lock)|analysis_options\.yaml)$',
);

void main(List<String> args) {
  final base = args.firstOrNull ?? 'master';
  String git(List<String> args) => '${Process.runSync('git', args).stdout}';
  final changed = {
    for (final path
        in git(['diff', '--name-only', '$base...HEAD']).split('\n'))
      if (path.trim().isNotEmpty) path.trim(),
  };
  final near = nearAnalysis(changed, buildImportGraph(roots: kGraphRoots));
  stdout.writeln(near == null ? 'whole' : near.join('\n'));
}
