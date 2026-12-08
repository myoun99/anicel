import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/folder_pick_flow.dart';

/// 🗣️유저 2026-11-26 (cancelling-the-open-folder-picker-shows-the-google-
/// drive-folder-warning-Q1): 「취소면 아무 안내도 없음」 — a folder window
/// backed out of opens no window of the app's, on every system and every
/// time. ↩️iOS · macOS · Android said once a session that Google Drive
/// gives no folder (PICK-6), which read as Drive refusing a cancel.
void main() {
  setUp(() {
    FolderPicker.debugFolderPicker =
        ({String? initialDirectory}) async => const FolderGrant.cancelled();
  });
  tearDown(() {
    FolderPicker.debugFolderPicker = null;
    debugOperatingSystemOverride = null;
  });

  Future<void> pumpThePick(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => pickFolderGrantForUser(context),
            child: const Text('go'),
          ),
        ),
      ),
    ),
  );

  for (final os in const ['ios', 'macos', 'android', 'windows', 'linux']) {
    testWidgets('$os: a cancelled folder pick says nothing, the first time '
        'and after', (tester) async {
      debugOperatingSystemOverride = os;
      await pumpThePick(tester);

      for (var pick = 1; pick <= 2; pick += 1) {
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing, reason: 'pick $pick');
      }
    });
  }
}
