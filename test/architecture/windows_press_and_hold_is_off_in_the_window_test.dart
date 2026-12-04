import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🗣️a-touch-held-after-a-travel-opens-the-press-menu-seconds-later-Q1
/// (유저 2026-12-04 「이 앱 창에서 끈다」): Windows' press and hold for
/// right-click is off in Anicel's window — a touch held still is not
/// cancelled and handed back as a mouse press the press menu opens for.
/// ↩️The press the menu opened for then was not press and hold's: it came
/// from moves no mouse made (검증/서피스 12-04 22:1x), which
/// windows_a_move_no_mouse_made_goes_no_further_test.dart pins.
///
/// ⚠️A SOURCE PIN, because this suite runs no runner: it can say the window
/// and the view carry the property from their making to their end, and the
/// view answers the tablet service's question; a held touch opening nothing
/// is the Surface's to show.
void main() {
  // A Windows checkout ends its lines with CRLF; the pins read lines alone.
  final source = File(
    'windows/runner/flutter_window.cpp',
  ).readAsStringSync().replaceAll('\r\n', '\n');

  test('the property is the tablet pen service\'s, saying no press and '
      'hold', () {
    expect(
      source,
      contains(
        'kTabletPenServiceProperty[] =\n'
        '    L"MicrosoftTabletPenServiceProperty";',
      ),
    );
    expect(source, contains('kTabletDisablePressAndHold = 0x00000001;'));
    expect(source, contains('kTabletQuerySystemGestureStatus = 0x02C0 + 12;'));
    final say = sourceBodyOf(source, 'void SayNoPressAndHold(');
    expect(say, contains('::SetPropW(window, kTabletPenServiceProperty,'));
    expect(say, contains('kTabletDisablePressAndHold'));
    expect(say, contains('::RemovePropW(window, kTabletPenServiceProperty);'));
  });

  test('the window and the view a touch lands on carry it from their making '
      'to their end, and the view answers the service\'s question', () {
    final created = sourceBodyOf(source, 'bool FlutterWindow::OnCreate()');
    expect(created, contains('SayNoPressAndHold(GetHandle(), true);'));
    expect(
      created,
      contains(
        'SayNoPressAndHold(flutter_controller_->view()->GetNativeWindow(), '
        'true);',
      ),
    );
    expect(
      sourceBodyOf(source, 'void FlutterWindow::OnDestroy()'),
      contains('SayNoPressAndHold(GetHandle(), false);'),
    );
    final view = sourceBodyOf(
      source,
      'LRESULT CALLBACK FlutterWindow::LetGoWithWindows(',
    );
    expect(view, contains('SayNoPressAndHold(view, false);'));
    expect(
      view,
      contains(
        '} else if (message == kTabletQuerySystemGestureStatus) {\n'
        '    return kTabletDisablePressAndHold;',
      ),
    );
  });
}
