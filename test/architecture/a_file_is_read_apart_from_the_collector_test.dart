import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨A FILE'S BYTES ARE READ AND WRITTEN THROUGH `AppFile`
/// (card the-app-halts-for-two-seconds-just-after-the-pen-is-down,
/// 2026-12-25): what `dart:io` reads or writes at once holds a list of the
/// heap's for as long as the disk takes, and the isolate the app is drawn on
/// stands for all of it, whichever isolate asked. Nothing in a test's own
/// folder is slow enough to show one back again, so none is let in by name.
void main() {
  /// A file opened, or read or written whole, at once — by anybody but
  /// `AppFile`.
  final atOnce = RegExp(
    r'(?<!\bAppFile)\.(openSync|readAsBytesSync|readAsStringSync|'
    r'readAsLinesSync|writeAsBytesSync|writeAsStringSync)\(',
  );

  const ledger = <String, ({int count, String why})>{
    'lib/src/services/media/media_byte_source.dart': (
      count: 1,
      why: 'the handle `readInto` awaits: its reads wait on threads of '
          'dart:io\'s own, and none is asked of it at once.',
    ),
    'lib/src/services/persistence/session_scratch.dart': (
      count: 2,
      why: 'a run\'s lock, which only dart:io asks: the one it holds, its '
          'name written in it as the app starts, and the one it tries.',
    ),
  };

  final sources = {
    for (final folder in ['lib', 'packages/gpu_engine/lib'])
      for (final file in dartFilesUnder(folder))
        file.path.replaceAll(r'\', '/'):
            codeOfLines(file.readAsStringSync()),
  };

  test('no file is opened, read or written at once but through AppFile', () {
    expectCountsMatchLedger(
      {
        for (final MapEntry(key: path, value: code) in sources.entries)
          if (atOnce.allMatches(code).length case final count when count > 0)
            path: count,
      },
      {for (final entry in ledger.entries) entry.key: entry.value.count},
      grew: 'a file dart:io reads at once stands the whole app while the '
          'disk is slow: open it with AppFile.openSync, or read and write it '
          'whole with AppFile\'s own verbs:',
      paidOff: 'these no longer ask dart:io, or not as many times — lower '
          'the count:',
    );
    expectEveryEntrySaysWhy({
      for (final entry in ledger.entries) entry.key: entry.value.why,
    });
  });

  test('a file opened to be awaited is asked nothing at once', () {
    final awaited = RegExp(r'\bFile\([^;]*?\)\s*\.open\(');
    final asked = RegExp(r'\b(readIntoSync|writeFromSync|writeStringSync)\(');
    final both = [
      for (final MapEntry(key: path, value: code) in sources.entries)
        if (awaited.hasMatch(code) && asked.hasMatch(code)) path,
    ];
    expect(sources.values.where(awaited.hasMatch), isNotEmpty);
    expect(both, isEmpty);
  });

  test('AppFile\'s calls can all be stopped for the collector', () {
    final code = sources['lib/src/native/app_file.dart']!;
    expect(RegExp('@Native<').allMatches(code), isNotEmpty);
    expect(code, isNot(contains('isLeaf')));
  });
}
