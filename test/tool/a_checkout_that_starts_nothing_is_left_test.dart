@TestOn('vm')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/affected_tests.dart'
    show RunSide, gcTagMarker, gpuTagMarker, realtimeTagMarker, runInBatches;
import '../../tool/held_assets.dart';
import '../helpers/temp_dir.dart';

/// 🗣️관제 2026-12-26 (card a-dead-tester-took-half-the-wide-check): one
/// flutter_tester ended and would not go, holding the engine's library, and
/// `flutter test` could not start in that checkout again. Every second batch
/// of the wide check went on being handed to it — 24 batches, 1,147 files,
/// seven seconds each — and the check said so an hour later, at its end.
///
/// ⚠️The batches themselves are not reached here: no test may start a
/// process (`tests_do_not_race_the_code_test`). What hands them out is, and
/// what frees the library is, on a library this process holds.
void main() {
  // Five minutes of work a file: a batch at n suites holds about n files.
  const fiveMinutes = 300000;

  List<String> named(String prefix, int count) => [
    for (var i = 0; i < count; i++) '${prefix}_${i}_test.dart',
  ];

  /// What a run of [files] did — each batch as `<here|twin> <kind> <count>`
  /// — the files that ran, and those told of as run nowhere. A checkout
  /// starts nothing where [dead] says so of it and of how many batches it
  /// was handed before.
  Future<({List<String> events, List<String> ran, List<String> nowhere})>
  runOf(
    List<String> files, {
    required bool Function(String where, int before) dead,
    bool withTwin = true,
    Map<String, String> tree = const {},
    int suites = 4,
  }) async {
    final events = <String>[];
    final ran = <String>[];
    final handed = {'here': 0, 'twin': 0};
    var out = 0;
    RunSide side(String where) => (
      take: (left, {required half, required wanted}) async {
        out++;
        return half ? suites ~/ 2 : suites;
      },
      run: (batch, suites, {required kind}) async {
        events.add('$where ${kind.name} ${batch.length}');
        final before = handed[where]!;
        handed[where] = before + 1;
        await Future<void>.delayed(Duration.zero);
        if (dead(where, before)) return false;
        ran.addAll(batch);
        return true;
      },
      putDown: () => out--,
      stepOut: () {},
    );
    final nowhere = await runInBatches(
      files,
      known: {for (final file in files) file: fiveMinutes},
      inTheLine: true,
      read: (path) => tree[path] ?? '',
      here: side('here'),
      twin: withTwin ? side('twin') : null,
    );
    expect(out, 0, reason: 'every take was handed back');
    return (events: events, ran: ran, nowhere: nowhere);
  }

  group('🚨a checkout that starts nothing is handed nothing more', () {
    test('its files run in the twin — every one, once', () async {
      final files = named('a', 12);
      final run = await runOf(files, dead: (where, _) => where == 'here');
      expect(run.nowhere, isEmpty);
      expect([...run.ran]..sort(), [...files]..sort());
      expect(run.events.where((said) => said.startsWith('here')), [
        'here crowd 2',
      ]);
      // Alone now, the twin is given the whole take.
      expect(run.events[2], 'twin crowd 4');
    });

    test('and the other way round, when it is the twin', () async {
      final files = named('b', 12);
      final run = await runOf(files, dead: (where, _) => where == 'twin');
      expect(run.nowhere, isEmpty);
      expect([...run.ran]..sort(), [...files]..sort());
      expect(run.events.where((said) => said.startsWith('twin')), [
        'twin crowd 2',
      ]);
    });

    test('though it ran batches before — 2026-12-26 it ran nineteen', () async {
      final files = named('c', 16);
      final run = await runOf(
        files,
        dead: (where, before) => where == 'here' && before == 2,
      );
      expect(run.nowhere, isEmpty);
      expect([...run.ran]..sort(), [...files]..sort());
      expect(
        run.events.where((said) => said.startsWith('here')),
        hasLength(3),
      );
    });

    test('the batches that run apart go to the twin too', () async {
      final tree = {
        for (final file in named('d', 4)) file: '',
        for (final file in named('gpu', 2)) file: gpuTagMarker,
        for (final file in named('rt', 2)) file: realtimeTagMarker,
        for (final file in named('gc', 2)) file: gcTagMarker,
      };
      final run = await runOf(
        tree.keys.toList(),
        tree: tree,
        dead: (where, _) => where == 'here',
      );
      expect(run.nowhere, isEmpty);
      expect([...run.ran]..sort(), [...tree.keys]..sort());
      expect(run.events.skip(2), [
        'twin crowd 2',
        'twin gpu 2',
        'twin realtime 1',
        'twin realtime 1',
        'twin collector 2',
      ]);
    });
  });

  group('🚨the run stops where no checkout is left', () {
    test('with no twin, at the first batch that started nothing — and tells '
        'of every file that ran nowhere, of every kind', () async {
      final tree = {
        for (final file in named('e', 8)) file: '',
        for (final file in named('rt', 2)) file: realtimeTagMarker,
        for (final file in named('gc', 1)) file: gcTagMarker,
      };
      final run = await runOf(
        tree.keys.toList(),
        tree: tree,
        withTwin: false,
        dead: (_, before) => before == 1,
      );
      expect(run.events, ['here crowd 4', 'here crowd 4']);
      expect(run.ran, hasLength(4));
      expect([...run.ran, ...run.nowhere]..sort(), [...tree.keys]..sort());
    });

    test('when both fail at once', () async {
      final files = named('f', 8);
      final run = await runOf(files, dead: (_, _) => true);
      expect(run.events, hasLength(2));
      expect(run.ran, isEmpty);
      expect([...run.nowhere]..sort(), files);
    });

    test('when the twin fails after it took over', () async {
      final files = named('g', 12);
      final run = await runOf(
        files,
        dead: (where, before) => where == 'here' || before == 1,
      );
      expect(run.events, ['here crowd 2', 'twin crowd 2', 'twin crowd 4']);
      expect([...run.ran, ...run.nowhere]..sort(), [...files]..sort());
    });
  });

  group('what holds the libraries of a checkout', () {
    late Directory root;
    late Directory assets;
    setUp(() {
      root = Directory.systemTemp.createTempSync('held_assets');
      assets = nativeAssetsOf(root.path)..createSync(recursive: true);
    });
    tearDown(() => deleteTempQuietly(root));

    List<String> namesIn(Directory folder) => [
      if (folder.existsSync())
        for (final entity in folder.listSync()) entity.uri.pathSegments.last,
    ];

    test('🚨steps aside: a library that cannot be deleted is moved out, and '
        'the rest goes', () {
      File('${assets.path}/free.dll').writeAsStringSync('');
      File('${assets.path}/held.dll').writeAsStringSync('');
      final left = stepAsideIn(
        root.path,
        delete: (entity) => entity.path.endsWith('held.dll')
            ? throw const FileSystemException('held')
            : entity.deleteSync(),
      );
      expect(left.moved, ['held.dll']);
      expect(left.stuck, isEmpty);
      expect(namesIn(assets), isEmpty);
      expect(namesIn(heldAssetsOf(root.path)).single, endsWith('-held.dll'));
      sweepHeldAssets(root.path);
      expect(heldAssetsOf(root.path).existsSync(), isFalse);
    });

    test('🚨a library this very process holds steps aside, and is swept once '
        'let go of', () {
      if (!Platform.isWindows) return;
      final windows = Platform.environment['SystemRoot']!;
      final held = File('$windows/System32/version.dll')
          .copySync('${assets.path}/held.dll');
      final library = DynamicLibrary.open(held.absolute.path);
      try {
        expect(
          held.deleteSync,
          throwsA(isA<FileSystemException>()),
          reason: 'LIVENESS: what stood in flutter\'s way',
        );
        final left = stepAsideIn(root.path);
        expect(left.moved, ['held.dll']);
        expect(namesIn(assets), isEmpty);
        // Its place is free for the next run's.
        File('${assets.path}/held.dll').writeAsStringSync('');
        sweepHeldAssets(root.path);
        expect(namesIn(heldAssetsOf(root.path)), hasLength(1));
      } finally {
        library.close();
      }
      sweepHeldAssets(root.path);
      expect(heldAssetsOf(root.path).existsSync(), isFalse);
    });

    test('a checkout with none has nothing to say', () {
      final none = '${root.path}/none';
      expect(stepAsideIn(none).moved, isEmpty);
      sweepHeldAssets(none);
      expect(Directory(none).existsSync(), isFalse);
    });
  });

  test('a batch that ran nothing starts once more at once, what held the '
      'libraries out of the way — and no verdict is written of a run that '
      'stopped', () {
    final source = File('tool/affected_tests.dart')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    const once =
        'if (await start(batch, suites, kind, checkout: checkout)) '
        'return true;';
    final first = source.indexOf(once);
    final aside = source.indexOf('stepAsideIn(where)', first);
    final second = source.indexOf(once, first + 1);
    expect(first, greaterThan(0));
    expect(aside, greaterThan(first));
    expect(second, greaterThan(aside));
    expect(source, contains('} else if (result.startedNothing) {\n'
        '            return false;'));
    expect(source, contains('bool get startedNothing => exitCode != 0 && '
        '!ranTests;'));
    expect(source, contains('if (nowhere.isNotEmpty) return;'));
    expect(source, contains('return nowhere.isNotEmpty && worst == 0 ? 1 : '
        'worst;'));
    // The files of a batch cut with every test over go back once.
    expect(source, contains('} else if (result.stoodIdle && idleGoesBack) {\n'
        '            idled.addAll(batch);'));
    expect(source, contains('await runAll(idled, keep);'));
  });
}
