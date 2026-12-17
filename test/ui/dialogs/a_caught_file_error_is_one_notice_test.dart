import 'dart:io' show FileSystemException, Platform;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/home_folded.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

/// `showFileError` — the one way a caught file error reaches the user. It
/// was three spellings in the top strip (a State method the two
/// module-level save/export functions could not call, so they re-typed
/// it), and nothing named it (the audit's clone scan, 2026-09-07).
void main() {
  Future<void> pumpAndFail(WidgetTester tester, Object error) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFileError(context, error),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('the error arrives as the shared notice, under the common '
      'title, saying what it said', (tester) async {
    await pumpAndFail(tester, const FormatException('not a project'));

    expect(find.text(AppText.strings.commonNotice), findsOneWidget);
    expect(
      find.textContaining('not a project'),
      findsOneWidget,
      reason: "the error's own text is the message",
    );
    expect(find.byKey(const ValueKey<String>('app-notice-close')), findsOne);
  });

  testWidgets('a plain string error is reported the same way — the caller '
      'does not have to wrap it in an exception', (tester) async {
    await pumpAndFail(tester, 'Not found: /gone/project.anicel');

    expect(
      find.textContaining('Not found: /gone/project.anicel'),
      findsOneWidget,
    );
  });

  // 🗣️Card the-failed-copy-picker-and-file-errors-show-the-users-folder
  // (유저 2026-12-16: 「사용자가 보고 판단하는 그런 창들은 투명하게 경로
  // 보여야되」): a file's error names its path, and the user reads it to
  // judge — the real path whole, the home and all. ↩️It was written with
  // the home ~, here and not at the callers (2026-12-15); the fold is the
  // debug window's alone now.
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];

  testWidgets('the error names its path whole, the user\'s home and all — '
      'no ~ stands for it', (tester) async {
    final sep = Platform.pathSeparator;
    final path = '$home${sep}Documents${sep}cut.anicel';
    expect(homeFolded(path), isNot(path), reason: 'a fold would change it');
    await pumpAndFail(tester, FileSystemException('Cannot open file', path));

    expect(find.textContaining("'$path'"), findsOneWidget);
    expect(find.textContaining('~'), findsNothing);
  }, skip: home == null);

  testWidgets('the notice is not awaited: the caller returns while it is '
      'still open', (tester) async {
    var returned = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                showFileError(context, 'boom');
                returned = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(returned, isTrue, reason: 'fire-and-forget, by design');
    expect(find.textContaining('boom'), findsOneWidget);
  });
}
