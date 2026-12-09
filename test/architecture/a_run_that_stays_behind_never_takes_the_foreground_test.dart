import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';
import '../helpers/source_ledger.dart';

/// 🗣️a-measured-app-on-the-main-pc-takes-the-users-focus (관제 2026-12-02,
/// 유저 「왜 앱을 백그라운드로 안띄우고 포커스 가져가는거야」): a run started
/// with ANICEL_STAY_BEHIND set never takes the person at the machine
/// (`windows/runner/utils.h` says why, and why in the product's runner).
///
/// 🚨EVERY CALL THAT CAN BRING A WINDOW FORWARD IS IN `utils.cpp`, BEHIND
/// THE SWITCH. The probe's patch held the calls it knew of, and a call it
/// left still took the foreground on 11-16. A call written anywhere else
/// is one more such call, so the source is scanned.
///
/// ⛔A behaviour test cannot hold this — this suite runs no runner. The
/// real launch is `tool/qa/drive.ps1 launch`, which says whether the
/// foreground stayed where it stood.
void main() {
  final forward = RegExp(
    r'\b(ShowWindow|SetWindowPlacement|SetWindowPos|SetForegroundWindow|'
    'SetFocus|SetActiveWindow|BringWindowToTop|SwitchToThisWindow|'
    r'AllowSetForegroundWindow)\s*\(',
  );
  const helpers = [
    'void ShowWindowAs(',
    'void PlaceWindow(',
    'void SetWindowPosAs(',
    'void BringForward(',
    'void FocusWithin(',
  ];

  test('no runner file but utils.cpp calls the Windows API that shows, '
      'activates or focuses a window', () {
    final found = <String>[];
    for (final file in Directory('windows/runner').listSync()) {
      final name = file.uri.pathSegments.last;
      if (file is! File ||
          !(name.endsWith('.cpp') || name.endsWith('.h')) ||
          name == 'utils.cpp') {
        continue;
      }
      final code = codeOfLines(file.readAsStringSync());
      for (final (index, line) in code.split('\n').indexed) {
        if (forward.hasMatch(line)) {
          found.add('windows/runner/$name:${index + 1}: ${line.trim()}');
        }
      }
    }
    expect(
      found,
      isEmpty,
      reason:
          'ask utils.h — ShowWindowAs, PlaceWindow, SetWindowPosAs, '
          'BringForward or FocusWithin — in place of the call',
    );
  });

  test('in utils.cpp each of those calls is in a function that asks '
      'StaysBehind() first, and the switch is read off the environment', () {
    var code = codeOfLines(
      File('windows/runner/utils.cpp').readAsStringSync(),
    );
    expect(
      sourceBodyOf(code, 'bool StaysBehind()'),
      contains('L"ANICEL_STAY_BEHIND"'),
    );
    for (final helper in helpers) {
      final body = sourceBodyOf(code, helper);
      expect(body, contains('StaysBehind()'), reason: helper);
      expect(forward.hasMatch(body), isTrue, reason: '$helper makes the call');
      code = code.replaceFirst(body, '');
    }
    expect(
      forward.allMatches(code).map((call) => call[0]),
      isEmpty,
      reason: 'a call outside the functions that ask the switch',
    );
  });

  // 🧪Measured 2026-12-03 (utils.cpp, KeepFromActivation): without the
  // no-activate style the hidden main window took the foreground 6 times of
  // 6; with it, 8 of 8 kept the person's window in front.
  test('every window the runner makes is kept from activation, by the '
      'switch', () {
    final made = RegExp(r'\bCreateWindow(Ex)?\s*\(');
    final kept = RegExp(r'\bKeepFromActivation\s*\(');
    var windows = 0;
    var keeps = 0;
    for (final file in Directory('windows/runner').listSync()) {
      final name = file.uri.pathSegments.last;
      if (file is! File ||
          !(name.endsWith('.cpp') || name.endsWith('.h')) ||
          name.startsWith('utils.')) {
        continue;
      }
      final code = codeOfLines(file.readAsStringSync());
      windows += made.allMatches(code).length;
      keeps += kept.allMatches(code).length;
    }
    expect(windows, greaterThan(1), reason: '⛔premise: the main window and '
        'the splash');
    expect(keeps, windows, reason: 'each CreateWindow is kept from activation');
    final keep = sourceBodyOf(
      codeOfLines(File('windows/runner/utils.cpp').readAsStringSync()),
      'void KeepFromActivation(',
    );
    expect(keep, contains('StaysBehind()'));
    expect(keep, contains('WS_EX_NOACTIVATE'));
  });

  // 🗣️release-promo-video-Q3 · Q4 (유저 2026-12-09) — utils.cpp has why: a
  // press posted while the person's pointer is elsewhere was let go at once.
  test('a run that stays behind hears no pointer leave on its view, so a '
      'posted press stays held', () {
    final keep = sourceBodyOf(
      codeOfLines(File('windows/runner/utils.cpp').readAsStringSync()),
      'void KeepPostedPresses(',
    );
    expect(keep, contains('StaysBehind()'));
    expect(keep, contains('SetWindowSubclass(view, HearingNoLeave'));
    final hearing = sourceBodyOf(
      codeOfLines(File('windows/runner/utils.cpp').readAsStringSync()),
      'LRESULT CALLBACK HearingNoLeave(',
    );
    expect(hearing, contains('message == WM_MOUSELEAVE'));
    expect(
      codeOfLines(
        File('windows/runner/flutter_window.cpp').readAsStringSync(),
      ),
      contains(
        'KeepPostedPresses(flutter_controller_->view()->GetNativeWindow())',
      ),
      reason: 'the view, which the engine asks to hear the leave on',
    );
  });

  test('drive.ps1 launch sets the switch by the name the runner reads', () {
    final drive = File('tool/qa/drive.ps1').readAsStringSync();
    expect(drive, contains(r"$env:ANICEL_STAY_BEHIND = '1'"));
  });
}
