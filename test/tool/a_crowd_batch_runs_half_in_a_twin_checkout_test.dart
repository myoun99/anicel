@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/affected_tests.dart'
    show
        RunSide,
        gcTagMarker,
        gpuTagMarker,
        impellerTagMarker,
        realtimeTagMarker,
        runInBatches,
        twinRefusal;

/// 🆕2026-11-20 (card the-wide-check-takes-five-hours, 유저 「최대한
/// 줄이고싶어」): `flutter test` compiles one file at a time, and the wide
/// check's light files ran at that one compiler's pace. Another checkout
/// of the same commit runs batches of the crowd beside it, with a
/// compiler of its own — 251 s as one run, 188 · 203 s as two, on 200
/// light files at eight suites.
void main() {
  // Five minutes of work a file: a batch at n suites holds about n files.
  const fiveMinutes = 300000;

  /// What a run of [files] did, in order — `<here|twin> takes`, each batch
  /// as `<here|twin> <kind> @<suites>` when it starts, `puts down` and
  /// `steps out` — and the files each side ran. A batch of a side ends when
  /// [batchEnds] of it does; the line gives a side half of [suites] while
  /// it asks for no more, and the next side's place comes when [placeComes].
  Future<({List<String> events, List<String> here, List<String> twin})>
  runOf(
    List<String> files, {
    int suites = 4,
    bool withTwin = true,
    Map<String, String> tree = const {},
    bool hereThrows = false,
    Future<void> Function(String where, int batch)? batchEnds,
    Future<void> Function(String where, bool Function() wanted)? placeComes,
  }) async {
    final events = <String>[];
    final ran = {'here': <String>[], 'twin': <String>[]};
    RunSide side(String where) {
      var batches = 0;
      return (
        take: (left, {required half, required wanted}) async {
          events.add('$where takes');
          await placeComes?.call(where, wanted);
          return half ? suites ~/ 2 : suites;
        },
        run: (batch, suites, {required kind}) async {
          events.add('$where ${kind.name} @$suites');
          ran[where]!.addAll(batch);
          await (batchEnds?.call(where, batches++) ?? Future<void>.value());
          if (hereThrows && where == 'here') throw StateError('red launch');
          return true;
        },
        putDown: () => events.add('$where puts down'),
        stepOut: () => events.add('$where steps out'),
      );
    }

    try {
      await runInBatches(
        files,
        known: {for (final file in files) file: fiveMinutes},
        inTheLine: true,
        read: (path) => tree[path] ?? '',
        here: side('here'),
        twin: withTwin ? side('twin') : null,
      );
    } on StateError {
      events.add('threw');
    }
    return (events: events, here: ran['here']!, twin: ran['twin']!);
  }

  List<String> named(String prefix, int count) => [
    for (var i = 0; i < count; i++) '${prefix}_${i}_test.dart',
  ];

  Iterable<String> of(String where, List<String> events) => [
    for (final said in events)
      if (said.startsWith('$where ')) said.substring(where.length + 1),
  ];

  group('the crowd, given a twin', () {
    test('runs in both, each in batches at half the suites, every file '
        'once', () async {
      final files = named('a', 8);
      final run = await runOf(files);
      for (final where in ['here', 'twin']) {
        expect(of(where, run.events).take(3), [
          'takes',
          'crowd @2',
          'puts down',
        ]);
        expect(of(where, run.events).last, 'steps out');
      }
      expect([...run.here, ...run.twin]..sort(), files);
    });

    test('🚨neither waits for the other: one takes batch after batch while '
        "the other's first still runs", () async {
      // 2027-01-02: the wide check's halves ended together, and what the
      // shorter had held stood free till the longer was over.
      final hereEnds = Completer<void>();
      final files = named('b', 12);
      final run = await runOf(
        files,
        batchEnds: (where, batch) async {
          if (where == 'here') return hereEnds.future;
          // Two files a batch: the twin runs the ten that are left, and is
          // done with its last a while before the first ends here.
          if (batch == 4) {
            Timer(const Duration(milliseconds: 20), hereEnds.complete);
          }
        },
      );
      expect(run.here, hasLength(2));
      expect(run.twin, hasLength(10));
      expect([...run.here, ...run.twin]..sort(), [...files]..sort());
      expect(
        run.events.indexOf('twin steps out'),
        lessThan(run.events.indexOf('here puts down')),
        reason: 'with nothing left to run it keeps no place in the line',
      );
    });

    test('one that stood in line for what the other ran takes none of it, '
        'and waits no longer', () async {
      // Two files a batch: the second of the one takes the last of them.
      final noneLeft = Completer<void>();
      final run = await runOf(
        named('c', 4),
        batchEnds: (_, batch) async {
          if (batch == 1) noneLeft.complete();
        },
        placeComes: (where, wanted) async {
          if (where == 'here') return;
          expect(wanted(), isTrue);
          await noneLeft.future;
          expect(wanted(), isFalse);
        },
      );
      expect(run.twin, isEmpty);
      expect(run.here, hasLength(4));
      expect(of('twin', run.events), ['takes', 'puts down', 'steps out']);
    });

    test('a batch that throws still hands its suites back, and the other '
        'starts no more', () async {
      final run = await runOf(
        named('e', 12),
        hereThrows: true,
        batchEnds: (where, _) => Future<void>.delayed(
          Duration(milliseconds: where == 'here' ? 0 : 20),
        ),
      );
      expect(run.events.last, 'threw');
      expect(run.twin, hasLength(2));
      for (final where in ['here', 'twin']) {
        expect(of(where, run.events), [
          'takes',
          'crowd @2',
          'puts down',
          'steps out',
        ]);
      }
    });
  });

  test('the batches that run apart are never paired — what they are apart '
      'from is company', () async {
    final tree = {
      for (final file in named('gc', 6)) file: gcTagMarker,
      for (final file in named('gpu', 6)) file: gpuTagMarker,
      for (final file in named('imp', 6)) file: impellerTagMarker,
      for (final file in named('rt', 2)) file: realtimeTagMarker,
    };
    final run = await runOf(tree.keys.toList(), suites: 8, tree: tree);
    expect(run.twin, isEmpty);
    expect(run.here, hasLength(tree.length));
  });

  test('given no twin, a take runs as one batch, as before', () async {
    final run = await runOf(named('f', 8), withTwin: false);
    expect(run.events, [
      for (var round = 0; round < 2; round++) ...[
        'here takes',
        'here crowd @4',
        'here puts down',
      ],
    ]);
  });

  group('a checkout is a twin', () {
    const head = 'c0ffee';
    String? refusal({
      String? there = '/b',
      String? hereHead = head,
      String? thereHead = head,
      bool hereClean = true,
      bool thereClean = true,
    }) => twinRefusal(
      here: '/a',
      there: there,
      hereHead: hereHead,
      thereHead: thereHead,
      hereClean: hereClean,
      thereClean: thereClean,
    );

    test('when it is another checkout at this commit, neither holding a '
        'change nobody committed', () {
      expect(refusal(), isNull);
    });

    test('and not otherwise — what it finds green is kept as this '
        "checkout's", () {
      expect(refusal(there: null), 'it is not a git checkout');
      expect(refusal(there: '/a'), 'it is this checkout');
      expect(
        refusal(thereHead: 'decade'),
        'it is at decade, this checkout at c0ffee',
      );
      expect(refusal(hereHead: null), contains('(no commit)'));
      expect(
        refusal(hereClean: false),
        'this checkout holds changes nobody committed',
      );
      expect(refusal(thereClean: false), 'it holds changes nobody committed');
    });
  });

  test('the twin runs in its own checkout, and its reports are read from '
      'there — where each is said', () {
    // The batches above are what is run; this is that the second's run, and
    // are read, where it is.
    final source = File('tool/affected_tests.dart').readAsStringSync();
    expect(source, contains('final twin = twinAsked == null ? null : '
        '_twinAt(twinAsked);'));
    expect(source, contains('launch(batch, suites, kind, checkout: twin)'));
    expect(source, contains('RunTemp.take(where: checkout)'));
    expect(source, contains('workingDirectory: checkout,'));
    expect(
      source,
      contains('final where = checkout ?? Directory.current.path;'),
    );
    expect(source, contains('record(i, report, result, where, '));
    expect(
      source,
      contains('runsOf[i] = _recordBatch(report, cache, root: root);'),
    );
    expect(source, contains('slow.addAll(_slowIn(report, root: root));'));
    expect(
      source,
      contains('again.addAll(_recordBatch(report, null, root: root));'),
    );
    // The wide run is given the twin lane, at the commit it checks; the
    // walk back runs one compiler.
    final check = File('tool/master_check.dart').readAsStringSync();
    expect(
      check,
      contains('final twin = await _laneAt(root, head, name: kTwinLane);'),
    );
    expect(
      check.replaceAll('\r\n', '\n'),
      contains("    checked,\n    '--twin',\n    twin,\n"),
    );
    expect(check, contains('final at = await _laneAt(root, landings[i].sha);'));
  });
}
