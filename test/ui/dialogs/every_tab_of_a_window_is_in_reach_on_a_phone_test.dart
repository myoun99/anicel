import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/dialogs/preferences_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;
import 'package:anicel/src/ui/widgets/app_window.dart';

import '../../helpers/app_faces.dart';

/// a-window-s-tabs-past-the-right-edge-cannot-be-reached-by-finger
/// (검증/서피스 12-22): on an upright phone at 100% the preferences' seventh
/// tab stood past the window's right edge, and no finger could bring it in —
/// a press on a tab is the tab's, and the strip was tabs from end to end.
/// The tabs a window does not hold on one row stand on the next.
///
/// In the app's own faces and in every language it speaks: the test font is
/// far wider, and would fold a strip that fits.
void main() {
  setUpAll(loadTheAppFaces);

  late EditorSessionManager session;
  setUp(() => session = EditorSessionManager(
    initialProject: createDefaultProject(),
  ));
  tearDown(() {
    session.dispose();
    AppText.settings.value = const AppLanguageSettings();
  });

  Future<void> openPreferences(
    WidgetTester tester,
    Size screen,
    AppLanguage language,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = screen;
    addTearDown(tester.view.reset);
    AppText.settings.value = AppLanguageSettings(programLanguage: language);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPreferencesDialog(
                context,
                session: session,
                openSessions: [session],
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder tab(PreferencesSection section) =>
      find.byKey(ValueKey<String>('preferences-section-${section.name}'));

  Rect window(WidgetTester tester) => tester.getRect(
    find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first,
  );

  for (final screen in const [Size(375, 667), Size(411, 923)]) {
    for (final language in AppLanguage.values) {
      testWidgets('🚨${screen.width.toInt()} wide, in ${language.name}: every '
          'tab stands in the window, and a finger opens the last', (
        tester,
      ) async {
        await openPreferences(tester, screen, language);
        final inside = window(tester);
        for (final section in PreferencesSection.values) {
          final stands = tester.getRect(tab(section));
          expect(stands.left, greaterThanOrEqualTo(inside.left));
          expect(stands.right, lessThanOrEqualTo(inside.right));
        }

        await tester.tap(
          tab(PreferencesSection.values.last),
          kind: PointerDeviceKind.touch,
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<AppWindow>(find.byType(AppWindow))
              .selectedTab,
          PreferencesSection.values.length - 1,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the rows are a strip\'s height each, and the body stands '
      'under the last', (tester) async {
    await openPreferences(tester, const Size(375, 667), AppLanguage.en);
    final rows = {
      for (final section in PreferencesSection.values)
        tester.getRect(tab(section)).top,
    }.toList()..sort();
    expect(rows.length, greaterThan(1), reason: 'premise: one does not hold');
    for (final (i, top) in rows.indexed) {
      expect(top - rows.first, i * AppWindow.tabBarHeight);
    }
    expect(
      rows.first,
      window(tester).top + AppWindow.titleBarHeight,
      reason: 'the first is where the one row stands',
    );
  });

  testWidgets('⛔a window that holds them all keeps its one row', (
    tester,
  ) async {
    for (final language in AppLanguage.values) {
      await openPreferences(tester, const Size(1280, 800), language);
      expect(
        {
          for (final section in PreferencesSection.values)
            tester.getRect(tab(section)).top,
        },
        hasLength(1),
        reason: language.name,
      );
      Navigator.of(tester.element(find.byType(AppWindow))).pop();
      await tester.pumpAndSettle();
    }
  });
}
