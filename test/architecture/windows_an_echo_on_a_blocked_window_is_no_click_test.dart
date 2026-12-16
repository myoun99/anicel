import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🔬F-718 (유저 2026-12-16 「출력버튼 누르면 윈도우 알림음 … 필요없어보이니
/// 관련 알림음 삭제」): a pen's tap on 出力 opened the save dialog, and the
/// tap's mouse echo, which Windows sends after the tip comes up, landed on
/// the window the dialog had disabled — Windows' beep for a click on a
/// blocked window, five of five; a real mouse's click, none (검증/서피스
/// 12-17 02:13). The runner answers that echo's WM_SETCURSOR itself, so
/// DefWindowProc never beeps for it.
///
/// ⚠️A SOURCE PIN, because this suite runs no runner: it can say what the
/// window answers; no beep under a pen and the beep under a mouse are the
/// Surface's to show.
void main() {
  // A Windows checkout ends its lines with CRLF; the pins read lines alone.
  final source = File(
    'windows/runner/flutter_window.cpp',
  ).readAsStringSync().replaceAll('\r\n', '\n');

  test('an echo on a blocked window is a button going down where Windows '
      'found a disabled window, marked as made from a pen or a touch', () {
    expect(
      sourceBodyOf(source, 'bool IsAnEchoOnABlockedWindow('),
      contains(
        'return LOWORD(set_cursor) == HTERROR &&\n'
        '         IsMouseButtonDown(HIWORD(set_cursor)) && '
        'MadeFromAPointer();',
      ),
    );
  });

  test('the window answers it before DefWindowProc can — and lets every '
      'other WM_SETCURSOR on', () {
    final window = sourceBodyOf(source, 'FlutterWindow::MessageHandler(');
    expect(
      window,
      contains(
        '    case WM_SETCURSOR:\n'
        '      // The view\'s own goes to DefWindowProc, which asks this '
        'window first.\n'
        '      if (IsAnEchoOnABlockedWindow(lparam)) {\n'
        '        return TRUE;\n'
        '      }\n'
        '      break;',
      ),
    );
    expect(
      window.indexOf('case WM_SETCURSOR:'),
      lessThan(window.lastIndexOf('Win32Window::MessageHandler(')),
      reason: 'answered before the window hands it to DefWindowProc',
    );
  });
}
