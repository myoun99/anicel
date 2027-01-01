import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';
import '../helpers/source_ledger.dart';

/// 🗣️the-last-look-before-1-0-2 (관제 2027-01-01 「사람의 조심이 아니라
/// 도구가 막아야 한다」): a test stroke of a driven app took the place of
/// what the person at the machine had copied. `drive.ps1 launch` starts the
/// app where it cannot open the clipboard (`StartWithoutClipboard` says how).
///
/// ⛔A behaviour test cannot hold this — no test starts a process
/// (`tests_do_not_race_the_code_test.dart`). 🧪Measured 2027-01-01 on a child
/// that only asked to open the clipboard: refused (error 5) as it stands;
/// opened with the right handed on, with the desktop named, and with none
/// said. Those three, and the start itself, are what is pinned.
void main() {
  final drive = codeOfLines(File('tool/qa/drive.ps1').readAsStringSync());

  test('the app is handed a station without the clipboard right, and is '
      'told of no desktop, which would open the station anew', () {
    final start = sourceBodyOf(drive, 'int StartWithoutClipboard(');
    expect(start, contains('accessClipboard = 0x4;'));
    expect(
      start,
      contains('OpenWindowStationW("WinSta0", true, all & ~accessClipboard)'),
    );
    expect(start, contains('si.si.desktop = "";'));
    expect(
      start,
      contains('Marshal.WriteIntPtr(handles, station);'),
      reason: 'the one handle it inherits is that station',
    );
  });

  test('launch starts the app that way and no other', () {
    expect(drive, contains(r'[W]::StartWithoutClipboard($exe, $hand, 0)'));
    expect(drive, isNot(contains(r'[W]::Start($exe')));
  });
}
