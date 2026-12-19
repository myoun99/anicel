import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🔬F-718 (유저 2026-12-16 「출력버튼 누르면 윈도우 알림음 … 필요없어보이니
/// 관련 알림음 삭제」): a pen's tap on 出力 opened the save dialog, and the
/// tap's mouse echo, which Windows sends after the tip comes up, came to the
/// window the dialog had disabled — Windows' beep for a click on a blocked
/// window, five of five; a real mouse's click, none (검증/서피스 12-17 02:13).
/// The WM_SETCURSOR Windows sends the blocked window for it carries no mark
/// — a real click's carries the same (04:22) — so the runner tells the echo
/// by the lift that owes it.
///
/// ⚠️A SOURCE PIN, because this suite runs no runner: it can say what the
/// window answers; no beep under a pen and the beep under a mouse are the
/// Surface's to show.
void main() {
  // A Windows checkout ends its lines with CRLF; the pins read lines alone.
  final source = File(
    'windows/runner/flutter_window.cpp',
  ).readAsStringSync().replaceAll('\r\n', '\n');
  final header = File(
    'windows/runner/flutter_window.h',
  ).readAsStringSync().replaceAll('\r\n', '\n');

  // 🔬검증/메인PC 12-17 08:3x (an-owed-echo-is-pinned-whole-and-paid-by-
  // every-lift): four mutants of 2ef8dbe17 stayed green — the view's hook
  // not hung, a helper short of a button, WM_SETCURSOR answered before the
  // switch, the window owing from its first message.
  test('the view is hooked whenever the window is made — no condition '
      'stands before it', () {
    expect(
      sourceBodyOf(source, 'bool FlutterWindow::OnCreate('),
      contains(
        ';\n'
        '  ::SetWindowSubclass(flutter_controller_->view()->GetNativeWindow(),\n'
        '                      LetGoWithWindows, kLetGoWithWindows,\n'
        '                      reinterpret_cast<DWORD_PTR>(this));',
      ),
    );
  });

  test('a button going down or up is any of the three', () {
    expect(
      sourceBodyOf(source, 'bool IsMouseButtonDown('),
      contains(
        'return message == WM_LBUTTONDOWN || message == WM_RBUTTONDOWN ||\n'
        '         message == WM_MBUTTONDOWN;',
      ),
    );
    expect(
      sourceBodyOf(source, 'bool IsMouseButtonUp('),
      contains(
        'return message == WM_LBUTTONUP || message == WM_RBUTTONUP ||\n'
        '         message == WM_MBUTTONUP;',
      ),
    );
  });

  test('a window is owed no echo before a lift', () {
    expect(header, contains('  bool echo_owed_ = false;'));
  });

  test('a lift that owes an echo is a pen or a finger coming up', () {
    expect(
      sourceBodyOf(source, 'bool IsATapsLift('),
      contains(
        'return message == WM_POINTERUP &&\n'
        '         ::GetPointerType(GET_POINTERID_WPARAM(wparam), &type) &&\n'
        '         (type == PT_PEN || type == PT_TOUCH);',
      ),
    );
  });

  test('half a click on a blocked window: HTERROR read signed, a button '
      'going down or up', () {
    expect(
      sourceBodyOf(source, 'bool IsAClickOnABlockedWindow('),
      contains(
        'return static_cast<short>(LOWORD(set_cursor)) == HTERROR &&\n'
        '         (IsMouseButtonDown(mouse) || IsMouseButtonUp(mouse));',
      ),
    );
  });

  test('the view owes an echo from a lift, and is paid by any button '
      'coming up to it', () {
    final view = sourceBodyOf(
      source,
      'LRESULT CALLBACK FlutterWindow::LetGoWithWindows(',
    );
    expect(
      view,
      contains(
        '    if (IsMouseButtonUp(message)) {\n'
        '      self->echo_owed_ = false;\n'
        '    }\n'
        '  } else if (IsATapsLift(message, wparam)) {\n'
        '    self->echo_owed_ = true;',
      ),
    );
  });

  test('the blocked window answers both halves of the echo owed before '
      'DefWindowProc can, its lift paying it — and a window that hears '
      'again is owed nothing', () {
    final window = sourceBodyOf(source, 'FlutterWindow::MessageHandler(');
    expect(
      window,
      contains(
        '    case WM_SETCURSOR:\n'
        '      // The echo a lift owes, handed to no window: both its halves '
        'are\n'
        '      // answered here, and its lift pays it.\n'
        '      if (echo_owed_ && IsAClickOnABlockedWindow(lparam)) {\n'
        '        echo_owed_ = !IsMouseButtonUp(HIWORD(lparam));\n'
        '        return TRUE;\n'
        '      }\n'
        '      break;',
      ),
    );
    expect(
      window,
      contains(
        '    case WM_ENABLE:\n'
        '      if (wparam) {\n'
        '        // A window that hears again is owed no echo of a lift '
        'before it.\n'
        '        echo_owed_ = false;\n'
        '      }',
      ),
    );
    // The one way on to DefWindowProc is after the switch, and nothing
    // before the switch answers WM_SETCURSOR first.
    final theSwitch = window.indexOf('  switch (message) {');
    expect(theSwitch, isNonNegative);
    expect(
      'Win32Window::MessageHandler('.allMatches(window),
      hasLength(1),
      reason: 'one way on to DefWindowProc',
    );
    expect(
      window.substring(0, theSwitch),
      isNot(contains('WM_SETCURSOR')),
      reason: 'nothing answers it before the switch',
    );
    expect(
      window.indexOf('case WM_SETCURSOR:'),
      allOf(
        greaterThan(theSwitch),
        lessThan(window.lastIndexOf('Win32Window::MessageHandler(')),
      ),
      reason: 'answered in the switch, before the window hands it to '
          'DefWindowProc',
    );
  });
}
