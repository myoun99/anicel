import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🔬a-touch-held-after-a-travel-opens-the-press-menu-seconds-later
/// (검증/서피스 12-04 22:1x, ANICEL_INPUT_TRACE): while a finger is held, a
/// window appearing on the desktop makes Windows send the view mouse moves
/// with the finger's button down and no pointer mark — the engine took them
/// for a mouse pressing, and the press menu opened. The runner hands such a
/// move no further.
///
/// ⚠️A SOURCE PIN, because this suite runs no runner: it can say what the
/// view's hook asks and drops; a held finger opening nothing while another
/// process starts is the Surface's to show.
void main() {
  // A Windows checkout ends its lines with CRLF; the pins read lines alone.
  final source = File(
    'windows/runner/flutter_window.cpp',
  ).readAsStringSync().replaceAll('\r\n', '\n');

  test('a message Windows made from a pen or a touch is told by its mark', () {
    expect(source, contains('kMadeFromAPointerMask = 0xFFFFFF00;'));
    expect(source, contains('kMadeFromAPointer = 0xFF515700;'));
    expect(
      sourceBodyOf(source, 'bool MadeFromAPointer()'),
      contains(
        '(static_cast<DWORD>(::GetMessageExtraInfo()) &\n'
        '          kMadeFromAPointerMask) == kMadeFromAPointer',
      ),
    );
  });

  test('the move dropped is a move with a button down, unmarked, while the '
      'last press was a pointer\'s', () {
    expect(
      source,
      contains(
        'kMouseButtonsDown = MK_LBUTTON | MK_RBUTTON | MK_MBUTTON;',
      ),
    );
    expect(
      sourceBodyOf(source, 'bool IsAMoveNoMouseMade('),
      contains(
        'message == WM_MOUSEMOVE && pointer_press_held &&\n'
        '         (wparam & kMouseButtonsDown) != 0 && !MadeFromAPointer()',
      ),
    );
  });

  test('the view\'s hook keeps whether the last press was a pointer\'s — any '
      'button\'s down or up says — and drops the move before the engine '
      'sees it', () {
    final view = sourceBodyOf(
      source,
      'LRESULT CALLBACK FlutterWindow::LetGoWithWindows(',
    );
    expect(
      view,
      contains(
        '} else if (IsMouseButtonDown(message) || IsMouseButtonUp(message)) {\n'
        '    self->pointer_press_held_ =\n'
        '        IsMouseButtonDown(message) && MadeFromAPointer();',
      ),
    );
    expect(
      view,
      contains(
        '} else if (IsAMoveNoMouseMade(message, wparam, '
        'self->pointer_press_held_)) {\n'
        '    return 0;',
      ),
    );
    expect(
      view.indexOf('IsAMoveNoMouseMade('),
      lessThan(view.lastIndexOf('::DefSubclassProc(view, message')),
      reason: 'dropped before the hook hands the message on',
    );
  });
}
