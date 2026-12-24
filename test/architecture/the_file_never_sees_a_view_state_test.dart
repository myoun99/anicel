import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_ledger.dart';

/// 🚨★★★**THE FILE NEVER SEES A VIEW STATE** (F-153).
///
/// 🗣️유저 2026-09-18: 「활성레이어 솔로는 **저장시 저장안되도록**. 지금 솔로
/// on한상태로 저장하고 열면 **적용된채로 모드는 off**되있는 상태」 — answered
/// on `solo-and-the-saved-file` with 「**저장이 솔로 이전의 눈을 기록한다**」.
///
/// ⛔**A BEHAVIOUR TEST CANNOT COVER THIS.** The pin beside it
/// (`test/services/persistence/the_file_never_sees_the_solo_test.dart`)
/// drives the roads that exist; a NEW road that read the live project for
/// itself would pass it untouched. Which road reads the project is a
/// SOURCE fact, and the door has four roads that all end at one writer.
///
/// 🚨SO THE LEDGER IS THE TEST. Every member of the door that reads the
/// live project earns a line here saying whether it writes a file. A save
/// road that is not `_carryFor` is the bug this round was.
void main() {
  const door = 'lib/src/ui/session/project_file_door.dart';

  /// 🚨THE LEDGER. Measured 2026-09-23: two. 2026-12-02: one — the save
  /// road, `_carryFor`, asks `VisibilitySolo.projectAsSaved` and reads the
  /// live project no more (pinned below).
  const allowed = <String, String>{
    'warmAudioConforms':
        'an OPEN-time read: it warms the waveform conforms off the audio '
        'paths and writes no file at all',
  };

  /// A member declaration at class level: two spaces of indent, a return
  /// type, a name, then its parameter list or body. Deliberately crude — a
  /// line it misreads shows up as a ledger mismatch, which is this test
  /// working.
  ///
  /// ⚠️The prefix must START on a word character. Letting it begin with
  /// `\s` let it swallow a body line's indent, and the first run read a
  /// CALL four levels in (`projectAudioSourcePaths`) as the member.
  final memberHead = RegExp(
    r'^  (?:[\w<>?][\w<>?,\s\[\]]* )?([_a-zA-Z]\w*)\s*[({]',
  );

  test('only the ledger reads the live project inside the .anicel door', () {
    final readers = <String>{};
    var member = '(outside any member)';
    for (final line in File(door).readAsLinesSync()) {
      final head = memberHead.firstMatch(line);
      if (head != null) {
        member = head.group(1)!;
      }
      if (line.contains('requireProject()')) {
        readers.add(member);
      }
    }

    expectSetMatchesLedger(
      readers,
      allowed.keys,
      unledgered:
          '🚨유저: 「저장이 솔로 이전의 눈을 기록한다」. A save that reads '
          'the live project reads the SOLO\'s eyes. Take the project from '
          'the _SaveCarry, or add a line to the ledger saying why this '
          'member is not a write.',
      paidOff:
          'these members no longer read the live project, or are gone — '
          'take their lines out of the ledger',
    );
  });

  test('and the writer is handed that project, not the live one', () {
    final source = File(door).readAsStringSync();
    // The one call to AnicelFileService.save: its `project:` argument.
    final argument = RegExp(
      r'_anicelFileService\.save\(\s*\n\s*project: ([^,\n]+),',
    ).allMatches(source).map((m) => m.group(1)).toList();

    expect(
      argument,
      ['carry.project'],
      reason:
          'the carry is made once per save by _carryFor; anything else '
          'here is a second answer to 「which project is being written」',
    );
  });

  test('and the carry is made of the project as the file has it', () {
    // Twice: what the save carries is asked of it, and it is what the write
    // is handed once that is found.
    expect(
      RegExp(
        r'Future<_SaveCarry> _carryFor\([^)]*\) async \{\s*'
        r'while \(true\) \{\s*'
        r'final asked = _file\.asksToCarry\(_solo\.projectAsSaved\);'
        r'[\s\S]*?\n      final saved = _solo\.projectAsSaved;'
        r'[\s\S]*?\n        project: saved\.name == name \? saved : ',
      ).hasMatch(
        File(door).readAsStringSync().replaceAll('\r\n', '\n'),
      ),
      isTrue,
      reason:
          'VisibilitySolo.projectAsSaved is what knows the eyes from '
          'before the solo — the one answer every export is drawn from too',
    );
  });

  /// 🗣️a-solo-redraws-the-conte-panel-pictures-Q2 (유저 2026-12-02:
  /// 「내보내기는 솔로를 안 본다 (전부)」): what an export writes keeps the
  /// save's law — the eyes from before the solo, as
  /// `VisibilitySolo.projectAsSaved` has them. The export window's pages,
  /// plans and files, the renderer's film and the frame under the playhead
  /// are drawn from it; a NEW read of the live project there would draw the
  /// solo's eyes and pass every behaviour test of the roads there are.
  group('the exports', () {
    const files = [
      'lib/src/ui/export/export_dialog.dart',
      'lib/src/ui/export/export_frame_renderer.dart',
      'lib/src/ui/export/frame_image_file.dart',
    ];

    /// 🚨THE LEDGER: each file's reads of the live project, a tear-off
    /// counted as a read. Measured 2026-12-02: one.
    const ledger = <String, int>{
      // The cut tool's 「표시」 cuts out of what the screen shows (I-163),
      // the solo's eyes and all — pinned to its function below.
      'lib/src/ui/export/frame_image_file.dart': 1,
    };

    test('only the ledger reads the live project', () {
      final reads = <String, int>{
        for (final path in files)
          if (RegExp(r'\brequireProject\b')
                  .allMatches(File(path).readAsStringSync())
                  .length
              case final n when n > 0)
            path: n,
      };
      expect(
        reads,
        ledger,
        reason:
            '🚨유저: 「내보내기는 솔로를 안 본다」. Read the film the window '
            'reads (_project), the renderer\'s (_film) or '
            'VisibilitySolo.projectAsSaved — or add a line saying why the '
            'read is the screen\'s',
      );
    });

    test('and the one read is the screen\'s: what 「표시」 cuts out of', () {
      final source = File(
        'lib/src/ui/export/frame_image_file.dart',
      ).readAsStringSync();
      final start = source.indexOf('> shownFramePicture(');
      expect(start, isNot(-1), reason: '⛔premise: the function is there');
      // Its body ends at the first line that is a closing brace alone — a
      // Windows checkout hands the file back with CRLF.
      final end = source.indexOf(RegExp(r'^}\r?$', multiLine: true), start);
      expect(end, isNot(-1), reason: '⛔premise: the function ends');
      expect(source.substring(start, end), contains('requireProject'));
    });
  });
}
