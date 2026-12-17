import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️F-719 (유저 2026-12-16): 「출력창 열때 마지막 탭 기억해서 그 탭
/// 열려있도록」 — the tab is remembered where the window's other last
/// state is ([AppExportSettings]: the app's, not the project's).
void main() {
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() => AppExport.settings.value = AppExportSettings());

  Future<void> openTheWindow(WidgetTester tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    await tester.binding.setSurfaceSize(const Size(1800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session,
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// What only the Cels tab shows: its kinds' switches.
  final celsTabShown = find.byKey(
    const ValueKey<String>('export-cels-kind-cel'),
  );

  testWidgets('the window opens on the tab it last stood on', (tester) async {
    AppExport.settings.value = AppExportSettings(lastTab: ExportTab.cels);

    await openTheWindow(tester);

    expect(celsTabShown, findsOneWidget);
    await tester.untilTheExportPreviewLands();
  });

  testWidgets('a tab switched to is the one remembered — and with none '
      'remembered, the window opens where it always has', (tester) async {
    await openTheWindow(tester);
    expect(celsTabShown, findsNothing, reason: '⛔premise: the first tab');

    await tester.tap(find.byKey(const ValueKey<String>('export-tab-cels')));
    await tester.pump();

    expect(AppExport.settings.value.lastTab, ExportTab.cels);
    await tester.untilTheExportPreviewLands();
  });
}
