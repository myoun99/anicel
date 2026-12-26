import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/app_faces.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/the_tree_goes_first.dart';

/// the-export-queue-strip-opens-nothing-on-a-narrower-screen (2026-12-24):
/// a window without the room for both drawers folds the queue and then the
/// presets. The press on a strip it had folded opened nothing — a window on
/// a screen 1600 wide had no way to its queue but by folding the presets.
void main() {
  opensTheEnginesScreens();
  setUpAll(loadTheAppFaces);
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() => AppExport.settings.value = AppExportSettings());

  Finder keyed(String value) => find.byKey(ValueKey<String>(value));

  /// Which of the two the next window opens with, where it has the room.
  Set<String> kept() => {
    if (AppExport.settings.value.presetsDrawerOpen) 'presets',
    if (AppExport.settings.value.queueDrawerOpen) 'queue',
  };

  /// Which of the two stand open.
  Set<String> opened() => {
    for (final drawer in ['presets', 'queue'])
      if (keyed('export-$drawer-collapse').evaluate().isNotEmpty) drawer,
  };

  /// Presses what is keyed [key], scrolled to where it is out of sight.
  Future<void> press(WidgetTester tester, String key) async {
    if (keyed(key).hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(keyed(key));
      await tester.pump();
    }
    await tester.tap(keyed(key));
    await tester.pump();
    await tester.pump();
    await tester.settleExportPreview();
  }

  Future<void> open(WidgetTester tester, Size screen) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = screen;
    addTearDown(tester.view.reset);
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ExportDialog(
            session: session,
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.settleExportPreview();
  }

  testWidgets('🎯where one of them fits, the one pressed opens and the other '
      'yields to it — and comes back once it is folded by hand', (
    tester,
  ) async {
    await open(tester, const Size(1700, 1000));
    expect(opened(), {'presets'}, reason: 'the premise: no room for both');
    await press(tester, 'export-queue-strip');
    expect(opened(), {'queue'});
    expect(kept(), {'presets', 'queue'}, reason: 'it yields, and is not shut');
    await press(tester, 'export-presets-strip');
    expect(opened(), {'presets'});
    await press(tester, 'export-queue-strip');
    await press(tester, 'export-queue-collapse');
    expect(opened(), {'presets'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('🎯where neither fits, the one pressed opens and is scrolled '
      'into sight, and folds again', (tester) async {
    await open(tester, const Size(450, 1000));
    expect(opened(), isEmpty, reason: 'the premise: no room for either');
    for (final drawer in ['queue', 'presets', 'queue']) {
      await press(tester, 'export-$drawer-strip');
      expect(opened(), {drawer});
      expect(
        keyed('export-$drawer-collapse').hitTestable(),
        findsOneWidget,
        reason: drawer,
      );
    }
    // The whole of it: the last column's far edge.
    expect(keyed('export-queue-render-all').hitTestable(), findsOneWidget);
    await press(tester, 'export-queue-collapse');
    expect(opened(), isEmpty);
    expect(keyed('export-presets-strip').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('where both fit, neither yields', (tester) async {
    await open(tester, const Size(2400, 1350));
    expect(opened(), {'presets', 'queue'});
    for (final (drawer, other) in [
      ('queue', 'presets'),
      ('presets', 'queue'),
    ]) {
      await press(tester, 'export-$drawer-collapse');
      expect(opened(), {other});
      expect(kept(), {other});
      await press(tester, 'export-$drawer-strip');
      expect(opened(), {'presets', 'queue'});
      expect(kept(), {'presets', 'queue'});
    }
  });
}
