import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/native/qa_memory.dart';
import 'package:anicel/src/services/diagnostics/memory_black_box.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_reading_held_between.dart';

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

  test('work that finished leaves nothing to report', () {
    MemoryBlackBox.begin('save');
    MemoryBlackBox.end('save');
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
      'size it had grown to', () {
    // Exactly the shape of a kill: the BEGIN was written, the END never
    // came, and the process is gone. Nothing else in this app leaves an
    // unclosed entry.
    MemoryBlackBox.begin('save');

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
      'nothing', () {
    MemoryBlackBox.begin('save');
    // Next launch, and this time it lands.
    MemoryBlackBox.begin('save');
    MemoryBlackBox.end('save');
    expect(
      MemoryBlackBox.unfinishedEntry(),
      isNull,
      reason: 'a kill is reported once, not at every launch after it',
    );
  });

  test('the log is written where the app can always write, and written as '
      'it goes', () {
    MemoryBlackBox.begin('tvpp-import');
    final file = File(MemoryBlackBox.logPath());
    expect(
      file.existsSync(),
      isTrue,
      reason: 'a diagnostic still queued when the process dies records '
          'nothing, which is the one outcome this must not have',
    );
    expect(file.readAsStringSync(), contains('BEGIN tvpp-import'));
  });

  test('🚨 a line is with the OS when the call returns, and the screen\'s '
      'isolate waits for no disk', () {
    final asked = <({String contents, bool flush})>[];
    IOOverrides.runWithIOOverrides(() {
      MemoryBlackBox.begin('save');
      MemoryBlackBox.end('save');
    }, _WritesHeard(asked.add));

    expect(
      [for (final write in asked) write.contents.split(' ')[1]],
      ['BEGIN', 'END'],
      reason: 'a line that is not written before the call returns is one a '
          'kill takes',
    );
    expect(
      [for (final write in asked) write.flush],
      [false, false],
      reason: 'a flush waits for whatever else the disk is writing, on the '
          'isolate that draws, at both ends of every save — and keeps '
          'nothing a kill would take',
    );
  });

  test('with nothing standing in, the reading is the engine\'s — what the '
      'process holds, and what more it may take', () {
    MemoryBlackBox.debugReading = null;
    int? megabytes(int? bytes) =>
        bytes == null ? null : (bytes / (1024 * 1024)).round();
    int? logged(String name) {
      MemoryBlackBox.reset();
      MemoryBlackBox.begin('save');
      final value = RegExp('$name=' r'(\d+)MB')
          .firstMatch(MemoryBlackBox.unfinishedEntry() ?? '')
          ?.group(1);
      return value == null ? null : int.parse(value);
    }

    expectReadingHeldBetween(
      () => megabytes(QaMemory.processFootprintBytes),
      () => logged('footprint'),
    );
    expectReadingHeldBetween(
      () => megabytes(QaMemory.availableMemoryBytes),
      () => logged('available'),
    );
  });

  test('a platform that will not answer says so instead of guessing', () {
    MemoryBlackBox.debugReading = () => (footprint: null, available: null);
    MemoryBlackBox.begin('save');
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

/// The files this isolate writes a string into at once, told to [heard].
final class _WritesHeard extends IOOverrides {
  _WritesHeard(this.heard);

  final void Function(({String contents, bool flush}) write) heard;

  @override
  File createFile(String path) => _FileHeard(super.createFile(path), heard);
}

class _FileHeard extends Fake implements File {
  _FileHeard(this._file, this._heard);

  final File _file;
  final void Function(({String contents, bool flush}) write) _heard;

  @override
  Directory get parent => _file.parent;

  @override
  void writeAsStringSync(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) {
    _heard((contents: contents, flush: flush));
    _file.writeAsStringSync(
      contents,
      mode: mode,
      encoding: encoding,
      flush: flush,
    );
  }
}
