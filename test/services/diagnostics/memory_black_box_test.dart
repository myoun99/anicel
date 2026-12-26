import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/native/qa_memory.dart';
import 'package:anicel/src/services/diagnostics/memory_black_box.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_memory_log_held.dart';
import '../../helpers/a_reading_held_between.dart';
import '../../helpers/poll_until.dart';

/// The instrument that survives a kill.
///
/// 🚨A memory termination leaves nothing: no exception, no crash report,
/// and nothing in App Store Connect — memory kills are not collected
/// there. 실기 08-27: an iPhone died three times saving a file an iPad
/// saved fine, and afterwards there was not one line of evidence on the
/// device or the server. So the app writes its own, before the fact, and
/// the ONLY thing that matters is that an interrupted entry survives to
/// be read at the next launch.
void main() {
  setUp(() {
    MemoryBlackBox.reset();
    MemoryBlackBox.debugReading = () => (
      footprint: 1234 * 1024 * 1024,
      available: 512 * 1024 * 1024,
    );
  });

  tearDown(() {
    MemoryBlackBox.debugReading = null;
    MemoryBlackBox.reset();
  });

  test('work that finished leaves nothing to report', () async {
    await MemoryBlackBox.begin('save');
    await MemoryBlackBox.end('save');
    expect(MemoryBlackBox.unfinishedEntry(), isNull);
  });

  test('🚨 the log is redirected out of the real app-support folder under '
      'test', () {
    // Every test in this file APPENDS to it and then RESETS it. Without
    // the redirect that is the developer's own log being written and then
    // deleted by a test run — and the borrowed path this had until
    // 2026-09-08 (the Recovery folder's) carried the redirect for it, so
    // moving the log is exactly when the law needs saying out loud.
    expect(
      MemoryBlackBox.logPath(),
      startsWith(Directory.systemTemp.path.replaceAll('\\', '/')),
    );
    expect(MemoryBlackBox.logPath(), endsWith('/memory-log.txt'));
  });

  test('🚨 work that never ended is what the next launch reads — with the '
      'size it had grown to', () async {
    // Exactly the shape of a kill: the BEGIN was written, the END never
    // came, and the process is gone. Nothing else in this app leaves an
    // unclosed entry.
    await MemoryBlackBox.begin('save');

    final report = MemoryBlackBox.unfinishedEntry();
    expect(report, isNotNull);
    expect(report, contains('save'));
    expect(
      report,
      contains('1234MB'),
      reason: 'the footprint at the moment it stopped is the number that '
          'says whether it was memory — a report without it only says '
          'that something happened',
    );
    expect(report, contains('512MB'), reason: 'and what was left to take');
  });

  test('the newest answer wins: a finished run after a killed one reports '
      'nothing', () async {
    await MemoryBlackBox.begin('save');
    // Next launch, and this time it lands.
    await MemoryBlackBox.begin('save');
    await MemoryBlackBox.end('save');
    expect(
      MemoryBlackBox.unfinishedEntry(),
      isNull,
      reason: 'a kill is reported once, not at every launch after it',
    );
  });

  test('the log is written where the app can always write, and written as '
      'it goes', () async {
    await MemoryBlackBox.begin('tvpp-import');
    final file = File(MemoryBlackBox.logPath());
    expect(
      file.existsSync(),
      isTrue,
      reason: 'a diagnostic still queued when the work it names begins '
          'records nothing of a kill in it, which is the one outcome this '
          'must not have',
    );
    expect(file.readAsStringSync(), contains('BEGIN tvpp-import'));
  });

  group('on a disk held', () {
    late MemoryLogHeld disk;
    setUp(() => disk = MemoryLogHeld());

    test('🚨 who says a line hears once it is the OS\'s, and not before',
        () async {
      var heard = false;
      unawaited(MemoryBlackBox.begin('save').then((_) => heard = true));
      await pumpEventQueue();
      expect(disk.open.single, contains('BEGIN save'));
      expect(
        heard,
        isFalse,
        reason: 'the work begun before its line is written is work a kill '
            'takes with nothing said of it',
      );

      await disk.land();
      expect(heard, isTrue);
    });

    test('the lines said while one is written go in after it, whole and in '
        'the order they were said', () async {
      final said = [
        MemoryBlackBox.begin('save'),
        MemoryBlackBox.end('save'),
        MemoryBlackBox.begin('tvpp-import'),
      ];
      await pumpEventQueue();
      expect(disk.open, hasLength(1), reason: 'one write at a time');

      await disk.land();
      await disk.land();
      await Future.wait(said);
      expect(
        [
          for (final line in const LineSplitter().convert(disk.held))
            line.split(RegExp(' +')).sublist(1, 3).join(' '),
        ],
        ['BEGIN save', 'END save', 'BEGIN tvpp-import'],
      );
    });

    test('a line that would not go is not the work\'s to hear of, and the '
        'next one goes', () async {
      disk.failing = true;
      final first = MemoryBlackBox.begin('save');
      await pumpEventQueue();
      await disk.land();
      await expectLater(first, completes);

      disk.failing = false;
      final next = MemoryBlackBox.end('save');
      await pumpEventQueue();
      await disk.land();
      await next;
      expect(disk.held, contains('END'));
    });
  });

  testWidgets('a line said on a clock that stands holds up none said '
      'after it', (tester) async {
    unawaited(MemoryBlackBox.begin('on a test\'s own clock'));
    unawaited(MemoryBlackBox.end('on a test\'s own clock'));
    await tester.runAsync(
      () => patiently(MemoryBlackBox.end('on the real one')),
    );
    expect(
      File(MemoryBlackBox.logPath()).readAsStringSync(),
      contains('on the real one'),
    );
  });

  test('🚨 the screen\'s isolate waits for no disk: nothing of a line is '
      'written on it, nor flushed', () async {
    final asked = <String>[];
    final others = IOOverrides.current;
    addTearDown(() => IOOverrides.global = others);
    IOOverrides.global = _AsksHeard(asked.add);
    await MemoryBlackBox.begin('save');
    await MemoryBlackBox.end('save');
    IOOverrides.global = others;

    expect(asked, ['write', 'write']);
  });

  test('with nothing standing in, the reading is the engine\'s — what the '
      'process holds, and what more it may take', () async {
    MemoryBlackBox.debugReading = null;
    int? megabytes(int? bytes) =>
        bytes == null ? null : (bytes / (1024 * 1024)).round();
    Future<int?> logged(String name) async {
      MemoryBlackBox.reset();
      await MemoryBlackBox.begin('save');
      final value = RegExp('$name=' r'(\d+)MB')
          .firstMatch(MemoryBlackBox.unfinishedEntry() ?? '')
          ?.group(1);
      return value == null ? null : int.parse(value);
    }

    await expectReadingHeldBetween(
      () => megabytes(QaMemory.processFootprintBytes),
      () => logged('footprint'),
    );
    await expectReadingHeldBetween(
      () => megabytes(QaMemory.availableMemoryBytes),
      () => logged('available'),
    );
  });

  test('a platform that will not answer says so instead of guessing', () async {
    MemoryBlackBox.debugReading = () => (footprint: null, available: null);
    await MemoryBlackBox.begin('save');
    final report = MemoryBlackBox.unfinishedEntry();
    expect(report, contains('footprint=?'));
    expect(
      report,
      isNot(contains('MB')),
      reason: 'the device\'s RAM is a different question, and standing it '
          'in here is how the cel budget came to be twice what the '
          'process is allowed',
    );
  });
}

/// Every file's writes, and what of a file or its folder is asked of the
/// disk while the isolate stands, told to [heard].
final class _AsksHeard extends IOOverrides {
  _AsksHeard(this.heard);

  final void Function(String ask) heard;

  @override
  File createFile(String path) => _FileHeard(super.createFile(path), heard);
}

class _FileHeard extends Fake implements File {
  _FileHeard(this._file, this._heard);

  final File _file;
  final void Function(String ask) _heard;

  @override
  Directory get parent => _FolderHeard(_file.parent, _heard);

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) {
    _heard(flush ? 'flush' : 'write');
    return _file.writeAsString(
      contents,
      mode: mode,
      encoding: encoding,
      flush: flush,
    );
  }

  @override
  void noSuchMethod(Invocation invocation) => _heard(
    'the isolate stood for ${invocation.memberName}',
  );
}

class _FolderHeard extends Fake implements Directory {
  _FolderHeard(this._folder, this._heard);

  final Directory _folder;
  final void Function(String ask) _heard;

  @override
  Future<Directory> create({bool recursive = false}) =>
      _folder.create(recursive: recursive);

  @override
  void noSuchMethod(Invocation invocation) => _heard(
    'the isolate stood for ${invocation.memberName}',
  );
}
