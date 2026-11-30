import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/lane_script.dart';

/// Two packages' build hooks fetch a prebuilt library from GitHub into a
/// checkout's .dart_tool when it is not there — pdfium_dart's and
/// sqlite3's — and a lane's .dart_tool is new, so every lane's first
/// `flutter test` fetched both again, unasked; at 08:25 GitHub did not
/// answer and a lane could run no test (card
/// a-new-lanes-first-test-downloads-pdfium-and-sqlite3, 2026-12-01). So
/// `furnish` — the one door `open`, `receive` and `furnish` share — copies
/// the trunk's in, and a trunk that holds none is refused as a package not
/// here is.
/// 🧪What it does was run by hand that day: a lane opened from the trunk
/// and furnished by this script held eight files byte for byte the
/// trunk's (31 MB — the Android ones too), and its first `flutter test`
/// passed with every one of them unchanged, hash and time: neither hook
/// fetched. In a scratch repository: a trunk holding neither, or pdfium's
/// alone, refused the lane naming what is missing; one holding both gave
/// the lane those folders and not the hooks' per-build ones beside them;
/// and a file the lane already held was left as it was.
void main() {
  final script = LaneScript(File('tool/lane.sh').readAsStringSync());

  test('🚨the door every worktree is readied through copies them', () {
    final code = script.codeOf('furnish');
    expect(code.map((line) => line.trim()), contains(r'hook_downloads "$p"'));
  });

  test('from the TRUNK\'s shared hook folder, by the names the trunk holds '
      '— no release or hash is written here', () {
    final code = script.codeOf('hook_downloads').join('\n');
    expect(code, contains('--git-common-dir'));
    expect(code, contains('/.dart_tool/hooks_runner/shared'));
    expect(code, contains("'pdfium_dart/build/chromium_*'"));
    expect(code, contains("'sqlite3/build/download-*'"));
    expect(script.text, isNot(contains('chromium_7811')));
    expect(script.text, isNot(contains('download-563a01a5')));
  });

  test('a trunk that holds none is refused as a download, not left to the '
      'first test to fetch', () {
    final code = script.codeOf('hook_downloads').join('\n');
    expect(code, contains('not_downloaded'));
  });
}
