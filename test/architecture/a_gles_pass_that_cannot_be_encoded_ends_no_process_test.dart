import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨A GLES PASS THAT CANNOT BE ENCODED ENDS ITS PICTURE, NOT THE PROCESS
/// (patch 0014 — card a-real-gpu-reset-ends-the-app-before-its-save-window).
/// A GPU reset takes the OpenGL context; the app hears of it, and offers to
/// save and start again. 🔬On the main PC, 2026-12-18, it ended nine seconds
/// after the reset with that window still to come: Impeller's pass checked
/// that its commands encode and ended the process where they did not, in a
/// picture's snapshot.
///
/// This reads that the patch leaves neither pass that check, that a pass
/// says it failed instead, and that a picture any pass of which said so — as
/// it was drawn, or as its bytes were copied out — is handed to nobody as if
/// it stood. What the engine does with it is asked by its own tests, which
/// the patch adds.
void main() {
  const patch =
      'tool/flutter_engine/3.47.4/'
      '0014-impeller-gles-a-pass-that-cannot-be-encoded-ends-its-picture-'
      'not-the-process.patch';
  const gles = 'engine/src/flutter/impeller/renderer/backend/gles';

  /// The lines of [file] the patch changes by [sign], its comments out.
  String changed(String file, String sign) {
    final text = File(patch).readAsStringSync().replaceAll('\r\n', '\n');
    final at = text.indexOf('diff --git a/$file b/$file');
    expect(at, isNot(-1), reason: 'the patch changes $file');
    final end = text.indexOf('\ndiff --git ', at + 1);
    return text
        .substring(at, end == -1 ? text.length : end)
        .split('\n')
        .where((line) => line.startsWith(sign) && !line.startsWith(sign * 3))
        .map((line) => line.substring(1).trim())
        .where((line) => !line.startsWith('//'))
        .join('\n');
  }

  for (final pass in ['render_pass_gles.cc', 'blit_pass_gles.cc']) {
    test('🎯$pass: the check that ended the process is out, and a pass that '
        'cannot be encoded says so', () {
      expect(changed('$gles/$pass', '-'), contains('FML_CHECK(result)'));
      final added = changed('$gles/$pass', '+');
      expect(
        added,
        matches(
          RegExp(
            r'if \(!result\) \{\s*reactor\.NoteOperationFailed\(\);\s*\}',
          ),
        ),
      );
      expect(added, isNot(contains('FML_CHECK')));
    });
  }

  test('🎯a picture any pass of which failed as it was drawn has no texture: '
      'who asked for it hears so', () {
    expect(
      changed(
        'engine/src/flutter/impeller/display_list/dl_dispatcher.cc',
        '+',
      ),
      matches(
        RegExp(
          r'const size_t failed_before =\s*'
          r'context\.GetContext\(\)->GetFailedOperationCount\(\);'
          '[^}]*'
          r'if \(context\.GetContext\(\)->GetFailedOperationCount\(\) != '
          r'failed_before\) \{[^}]*return nullptr;\s*\}',
        ),
      ),
    );
  });

  test('🎯a copy asks the framebuffer again once it has read: the read can be '
      'the first to meet the device that went', () {
    // 2026-12-18 19:15, a real reset: the one pixel asked was read as 0, and
    // nothing said that it had not been read.
    expect(
      changed('$gles/blit_command_gles.cc', '+'),
      matches(
        RegExp(
          r'if \(gl\.CheckFramebufferStatus\(GL_FRAMEBUFFER\) != '
          r'GL_FRAMEBUFFER_COMPLETE\) \{[^}]*return false;\s*\}',
        ),
      ),
    );
  });

  test('🎯a picture whose bytes could not be copied out is told as failed: '
      'the queue says done of that copy, and the buffer holds whatever was '
      'there', () {
    // An import lays what it reads on a cel (straightRgbaOf), and stops only
    // where the engine says it gave none.
    expect(
      changed(
        'engine/src/flutter/lib/ui/painting/image_encoding_impeller.cc',
        '+',
      ),
      matches(
        RegExp(
          r'const size_t failed_before =\s*'
          r'impeller_context->GetFailedOperationCount\(\);'
          r'[\s\S]*'
          r'context->GetFailedOperationCount\(\) != failed_before\) \{\s*'
          r'encode_task\(fml::Status\([^;]*;\s*return;\s*\}',
        ),
      ),
    );
  });

  test('the count is the reactor\'s on OpenGL, and none where submitting '
      'says whether it was done', () {
    expect(
      changed('$gles/context_gles.cc', '+'),
      contains('return reactor_->GetFailedOperationCount();'),
    );
    expect(
      changed('engine/src/flutter/impeller/renderer/context.cc', '+'),
      matches(
        RegExp(
          r'size_t Context::GetFailedOperationCount\(\) const \{\s*'
          'return 0u;',
        ),
      ),
    );
  });

  test('🎯the engine says by name that it carries this, and the stock one '
      'has no such name', () {
    const windows = 'engine/src/flutter/shell/platform/windows';
    expect(
      changed('$windows/public/flutter_windows.h', '+'),
      contains(
        'FLUTTER_EXPORT bool FlutterDesktopOutlivesALostGLContext(void);',
      ),
    );
    expect(
      changed('$windows/flutter_windows.cc', '+'),
      matches(
        RegExp(
          r'bool FlutterDesktopOutlivesALostGLContext\(void\) \{\s*'
          'return true;',
        ),
      ),
    );
  });

  test('the engine\'s own tests ask it of a pass that draws, of one that '
      'copies, and of who reads the copy', () {
    expect(
      changed('$gles/render_pass_gles_unittests.cc', '+'),
      allOf(
        contains('APassThatCannotBeEncodedIsCountedAndEndsNothing'),
        contains('ACopyThatCannotBeEncodedIsCountedAndEndsNothing'),
        contains('ACopyTheContextIsLostInIsCounted'),
        contains('ACopyThatStandsIsNotCounted'),
      ),
    );
    expect(
      changed(
        'engine/src/flutter/lib/ui/painting/image_encoding_unittests.cc',
        '+',
      ),
      contains('ConvertDlImageToSkImageTellsAFailedCopy'),
    );
  });
}
