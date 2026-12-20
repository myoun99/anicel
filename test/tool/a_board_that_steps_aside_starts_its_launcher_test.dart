import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/bash_executable.dart';
import '../helpers/project_scratch_folder.dart';

/// 2026-12-20: the board served its 「다시 만드는 중」 page, ended, and no new
/// one came for seven minutes — it ended before the launcher it had asked
/// for was started, and some session's Stop hook brought it back.
///
/// The process is a real one: what was wrong is what a process's end does to
/// a start it did not wait for, and no call of the function says it.
void main() {
  test('a board that steps aside has started its launcher, and handed it the '
      "records' folder", () async {
    final at = Directory.systemTemp.createTempSync('board aside');
    deleteAfterSessionEnds(at);
    final folder = at.path.replaceAll(r'\', '/');
    final tool = Directory('tool').absolute.path.replaceAll(r'\', '/');
    final up = File('$folder/up.sh')
      ..writeAsStringSync('echo "\$1" > "\$1/launched"\n');
    final board = File('$folder/board.dart')
      ..writeAsStringSync(
        "import 'dart:io';\n"
        "import '${Uri.file('$tool/board_server.dart')}';\n"
        'void main(List<String> a) => stepAside(File(a[0]), a[1]);\n',
      );
    final sdk = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/dart-sdk';
    final ended = await Process.run(
      '$sdk/bin/dart',
      [board.path, up.path, folder],
      // The launcher is started by its bare name: Git's bash, not WSL's.
      environment: {
        if (Platform.isWindows)
          'PATH': '${File(bashExecutable).parent.path};'
              '${Platform.environment['PATH']}',
      },
    );
    expect(ended.exitCode, 0, reason: '${ended.stdout}${ended.stderr}');

    // Started is what is pinned; it writes a moment after the board is gone.
    final launched = File('$folder/launched');
    final clock = Stopwatch()..start();
    while (!launched.existsSync() && clock.elapsed.inSeconds < 30) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(launched.existsSync(), isTrue, reason: 'no launcher was started');
    expect(launched.readAsStringSync().trim(), folder);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
