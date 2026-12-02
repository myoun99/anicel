import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨THE ENGINE BUILD IS KEPT ON EVERY MASTER PUSH, `again` OR NOT.
///
/// The Linux shards start from the engine build ci.yml's engine-target job
/// keeps (card ci-shards-build-the-engine-cold, 2026-11-17), and only a
/// master push can keep one every later run reads — a pull request's cache
/// is its own. A master push whose tree a pull request already tested sets
/// the scope's `again` and stands the test jobs down; were engine-target to
/// stand down with them, a bundle merge — the master push there is — would
/// keep nothing, and the shards would build cold for ever (관제 asked
/// for this pin that day).
void main() {
  final jobs = _jobsOf(File('.github/workflows/ci.yml').readAsLinesSync());

  test('engine-target runs on a master push whatever `again` says', () {
    final job = jobs['engine-target'];
    expect(job, isNotNull, reason: 'LIVENESS — the job is in ci.yml');
    final condition = job!.firstWhere(
      (line) => line.startsWith('    if:'),
      orElse: () => '',
    );
    expect(condition, contains("github.event_name == 'push'"));
    expect(condition, isNot(contains('again')));
    expect(job.join('\n'), contains('target: keep'));
    expect(
      [
        for (final lines in jobs.values)
          for (final line in lines)
            if (line.contains('target: keep')) line,
      ],
      hasLength(1),
      reason: 'one writer — it is the one job that keeps the folder',
    );
  });

  // 🪟The build hooks' downloads (pdfium, sqlite3) go by the same rule: a
  // runner master keeps no hooks-shared cache for fetches them from
  // GitHub's releases on every bundle PR's first attempt — the six Windows
  // shards did, and 12-01's stopped at 「Failed to download PDFium」 (card
  // a-new-lanes-first-test-downloads-pdfium-and-sqlite3).
  test('every runner a job reads the hooks cache on has a leg here', () {
    final keep = jobs['engine-target']!.join('\n');
    expect(keep, contains(r'runs-on: ${{ matrix.runner }}'));
    final readers = {
      for (final MapEntry(:key, :value) in jobs.entries)
        if (key != 'engine-target' &&
            value.any((l) => l.contains(r'hooks-shared-${{ runner.os }}')))
          value
              .firstWhere((l) => l.trimLeft().startsWith('runs-on:'))
              .split('runs-on:')
              .last
              .trim(),
    };
    expect(
      readers,
      containsAll(['ubuntu-latest', 'windows-latest']),
      reason: 'LIVENESS — the shards read it',
    );
    expect([
      for (final runner in readers)
        if (!keep.contains('runner: $runner')) runner,
    ], isEmpty);
  });
}

/// Each job under `jobs:`, by its id, as the lines below its heading.
Map<String, List<String>> _jobsOf(List<String> lines) {
  final heading = RegExp(r'^  ([\w-]+):\s*$');
  final jobs = <String, List<String>>{};
  List<String>? current;
  for (final line in lines.skip(lines.indexOf('jobs:') + 1)) {
    final named = heading.firstMatch(line);
    if (named != null) {
      current = jobs[named[1]!] = [];
    } else {
      current?.add(line);
    }
  }
  return jobs;
}
