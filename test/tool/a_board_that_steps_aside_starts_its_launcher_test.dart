import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/board_server.dart' show stepAside;
import '../helpers/project_scratch_folder.dart';

/// 2026-12-20: the board served its 「다시 만드는 중」 page, ended, and no new
/// one came for seven minutes — it ended before the launcher it had asked
/// for was started, and some session's Stop hook brought it back.
///
/// dart:io starts a process on a turn after the one that asked; the start
/// handed here does the same, so a board that does not wait for it ends
/// first, as the real one did.
void main() {
  test('a board that steps aside has started its launcher, and handed it the '
      "records' folder, before it ends", () async {
    final at = Directory.systemTemp.createTempSync('board aside');
    deleteAfterSessionEnds(at);
    final up = File('${at.path}/up.sh')..writeAsStringSync('');
    final started = <List<String>>[];
    List<List<String>>? startedAtTheEnd;

    await expectLater(
      stepAside(
        up,
        'the records',
        start: (launcher, arguments) =>
            Future(() => started.add([launcher, ...arguments])),
        end: () {
          startedAtTheEnd = [...started];
          throw const _Ended();
        },
      ),
      throwsA(isA<_Ended>()),
    );

    expect(startedAtTheEnd, [
      ['bash', up.path, 'the records'],
    ], reason: 'the board ended before its launcher was started');
  });
}

class _Ended implements Exception {
  const _Ended();
}
