import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';

import 'settle_async.dart';
import 'wait_window.dart';

/// The import window over [picked] on a session of its own, taking more
/// through [inbox]: a view of [size], tall enough for its table to stand
/// whole.
Future<EditorSessionManager> openImportWindow(
  WidgetTester tester,
  List<String> picked, {
  ImportWindowInbox? inbox,
  Size size = const Size(1400, 1600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final session = EditorSessionManager(initialProject: createDefaultProject());
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ImportDialog(
          session: session,
          initialPaths: picked,
          inbox: inbox,
        ),
      ),
    ),
  );
  return session;
}

/// Waits until [path]'s row is named [standing] and is no longer being
/// read.
Future<void> importRowStandsAs(
  WidgetTester tester,
  String path,
  String standing,
) async {
  final name = find.byKey(ValueKey<String>('import-name-$path'));
  final reading = find.byKey(ValueKey<String>('import-reading-$path'));
  expect(
    await settleAsync(
      tester,
      () =>
          name.evaluate().isNotEmpty &&
          tester.widget<Text>(name).data == standing &&
          reading.evaluate().isEmpty,
      step: const Duration(milliseconds: 50),
    ),
    isTrue,
    reason: name.evaluate().isEmpty
        ? 'no row for $path'
        : 'stands as ${tester.widget<Text>(name).data}, not $standing',
  );
}

/// The layers a press of Import adds to [session]'s cut.
Future<List<Layer>> pressImport(
  WidgetTester tester,
  EditorSessionManager session,
) async {
  final before = {
    for (final layer in session.requireActiveCut.layers) layer.id,
  };
  await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
  await pumpPastTheWaitWindow(tester);
  await tester.pumpAndSettle();
  return [
    for (final layer in session.requireActiveCut.layers)
      if (!before.contains(layer.id)) layer,
  ];
}
