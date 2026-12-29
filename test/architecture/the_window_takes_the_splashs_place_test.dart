import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';
import '../helpers/source_ledger.dart';

/// 🚨THE APP'S WINDOW STANDS IN FRONT WHERE ITS SPLASH STOOD (검증/서피스
/// 2026-12-27, card the-app-starts-behind-the-window-it-was-started-from):
/// the splash, a window of another thread, was closed while it was the
/// foreground, and Windows gave the front to the window the app was started
/// from — 14 launches of 14.
///
/// ⛔A behaviour test cannot hold this — this suite runs no runner; a launch
/// from Explorer does.
void main() {
  test('the splash hands its place to the window once that is shown, and '
      'only where the splash is in front', () {
    final window = codeOfLines(
      File('windows/runner/flutter_window.cpp').readAsStringSync(),
    );
    final shown = window.indexOf('ShowWindowAs(GetHandle()');
    final handed = window.indexOf('launch_splash_.GiveWayTo(GetHandle())');
    expect(shown, isNonNegative);
    expect(handed, greaterThan(shown), reason: 'after the window shows');
    expect(window, isNot(contains('launch_splash_.Close(')));

    final gives = sourceBodyOf(
      codeOfLines(File('windows/runner/launch_splash.cpp').readAsStringSync()),
      'void LaunchSplash::GiveWayTo(',
    );
    final asked = gives.indexOf('::GetForegroundWindow() == window_');
    final forward = gives.indexOf('BringForward(window)');
    final closed = gives.indexOf('Close()');
    expect(asked, isNonNegative, reason: 'a person gone elsewhere stays there');
    expect(forward, greaterThan(asked));
    expect(closed, greaterThan(forward), reason: 'while the splash stands');
  });
}
