import 'dart:io';

import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/behind_the_wait_window.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/wait_window.dart';

/// Card `a-file-the-app-may-not-read-waits-as-if-from-the-cloud`: every open
/// — a .anicel, a .tvpp, a .clip — stands behind one window, and a file the
/// app has no grant for is said there with the way to give it, as a pick
/// made without the grant is.
void main() {
  const grantNotice = ValueKey<String>('storage-grant-dialog');

  Future<List<Object?>> openThatThrows(
    WidgetTester tester,
    FileSystemException refusal,
  ) async {
    final answers = <Object?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await openBehindTheWaitWindow<int>(
                context,
                (_, _) async => throw refusal,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await pumpPastTheWaitWindow(tester);
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('🎯with no grant the open ends in the grant\'s own window, its '
      'settings a press away', (tester) async {
    final answers = await openThatThrows(
      tester,
      const StorageNotGranted('/sdcard/Download/cut.anicel'),
    );

    expect(find.byKey(grantNotice), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('storage-grant-settings')),
      findsOneWidget,
    );
    expect(find.text(AppText.strings.imFileUnreadable), findsNothing);
    expect(answers, [null], reason: 'nothing was opened');
  });

  testWidgets('any other file that does not read is said as it was', (
    tester,
  ) async {
    final answers = await openThatThrows(
      tester,
      const FileSystemException('none of it could be read', '/x.anicel'),
    );

    expect(find.text(AppText.strings.imFileUnreadable), findsOneWidget);
    expect(find.byKey(grantNotice), findsNothing);
    expect(answers, [null]);
  });
}
