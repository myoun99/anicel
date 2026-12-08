// Lists near-miss copies across lib/ — bodies whose tokens agree in most
// of the longer one (clone_scan.dart, nearCloneCandidates). With no flags
// it reads as `one_algorithm_one_place_test` does, so the list it prints
// is the one the near-miss ceiling counts; run it on a lane and on master
// to name the pair that moved the count.
//   dart tool/refactor/near_clones.dart [--lib lib] [--min 40]
//       [--threshold 0.7] [--top 60] [--blind] [--shapes]
//       [--pair OwnerA,OwnerB …]
// `--blind` folds names as the run scan does; `--shapes` compares bodies
// that carry no algorithm too. `--pair` prints how alike the two named
// bodies are, whatever the threshold — the measure a threshold is read off.
import 'dart:io';

import 'clone_scan.dart';

void main(List<String> args) {
  var lib = 'lib';
  var min = 40;
  var threshold = 0.7;
  var top = 60;
  var common = 40;
  var named = true;
  var algorithmOnly = true;
  final pairs = <String>[];
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--lib':
        lib = args[++i];
      case '--min':
        min = int.parse(args[++i]);
      case '--threshold':
        threshold = double.parse(args[++i]);
      case '--top':
        top = int.parse(args[++i]);
      case '--common':
        common = int.parse(args[++i]);
      case '--blind':
        named = false;
      case '--shapes':
        algorithmOnly = false;
      case '--pair':
        pairs.add(args[++i]);
    }
  }
  final watch = Stopwatch()..start();
  final bodies = cloneBodies(lib);
  final parsed = watch.elapsed.inSeconds;
  for (final pair in pairs) {
    final [a, b] = pair.split(',');
    stdout.writeln(
      'pair $pair: ${nearCloneSimilarity(bodies, a, b, named: named)}',
    );
  }
  if (pairs.isNotEmpty) return;
  final hits = nearCloneCandidates(
    bodies,
    minTokens: min,
    threshold: threshold,
    commonRun: common,
    named: named,
    algorithmOnly: algorithmOnly,
  );
  stdout.writeln(
    'bodies: ${bodies.length}; near copies (>= $min tokens, '
    '>= ${(threshold * 100).round()}%): ${hits.length} '
    'in ${watch.elapsed.inSeconds} s (parsed in $parsed s)',
  );
  for (final h in hits.take(top)) {
    stdout.writeln(h.describe());
  }
}
