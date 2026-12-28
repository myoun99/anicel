import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_ui_scale.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/native/app_gpu_engine.dart'
    show debugAppGpuVideoMemory;
import 'package:anicel/src/ui/dialogs/first_run_settings_window.dart';
import 'package:anicel/src/ui/dialogs/preferences_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/content_scrollbar.dart';
import 'package:anicel/src/ui/widgets/settings_rows.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/text_finders.dart';
import '../../helpers/the_pens_trial_paper.dart';

/// THE SETTINGS READ ON A PHONE (cards preferences-input-names-squeeze-on-
/// a-phone and the-first-window-hides-the-finger-row-on-a-small-phone-held-
/// sideways, 관제 2026-12-20) — in the app's own faces, in every language,
/// at the two phones the cards were seen on, as the app's 80 % scale lays
/// them out: 411×923 and 375×667 — and as a first launch lays each out now
/// ([_asAFirstLaunch]): at 60% where one of its pixels is three, else at 70%.
void main() {
  late EditorSessionManager session;

  setUpAll(loadTheAppFaces);
  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
  });
  tearDown(() {
    session.dispose();
    AppText.settings.value = const AppLanguageSettings();
  });

  Future<void> open(
    WidgetTester tester,
    Size screen,
    void Function(BuildContext context) opens,
  ) async {
    await tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => opens(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> openPreferences(
    WidgetTester tester,
    Size screen, [
    PreferencesSection section = PreferencesSection.input,
  ]) => open(
    tester,
    screen,
    (context) => showPreferencesDialog(
      context,
      session: session,
      openSessions: [session],
      initialSection: section,
    ),
  );

  void speak(AppLanguage language) =>
      AppText.settings.value = AppLanguageSettings(
        programLanguage: language,
        notationLanguage: language,
      );

  for (final language in AppLanguage.values) {
    for (final (phone, screen) in const [
      ('411 wide, upright', Size(514, 1154)),
      ('375 wide, upright', Size(469, 834)),
      ('411 wide at 60%, upright', Size(856, 1923)),
      ('360 wide at 60%, upright', Size(750, 1333)),
      ('360 wide at 60%, on its side', Size(1333, 750)),
    ]) {
      testWidgets('every name of every tab reads on a phone $phone, in '
          '${language.name}', (tester) async {
        speak(language);
        var named = 0;
        for (final section in PreferencesSection.values) {
          await openPreferences(tester, screen, section);
          expect(tester.takeException(), isNull, reason: section.name);
          for (final words in _namesOf(tester)) {
            named += 1;
            expect(
              (words.size.height / words.preferredLineHeight).round(),
              lessThanOrEqualTo(3),
              reason: '${section.name}: ${words.text.toPlainText()}',
            );
            expect(
              words.getMinIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(words.constraints.maxWidth),
              reason:
                  '${section.name}: a word of ${words.text.toPlainText()} '
                  'is broken',
            );
          }
        }
        expect(named, greaterThan(30), reason: 'LIVENESS: the rows are read');
      });
    }
  }

  // At the scales the first launch gives a phone and at 100 %, on phones 411
  // and 375 wide, at the narrowest the two columns stand side by side in,
  // and on a desktop.
  for (final screen in const [
    Size(856, 1923),
    Size(750, 1333),
    Size(1333, 750),
    Size(587, 1318),
    Size(469, 834),
    Size(375, 667),
    Size(656, 900),
    Size(1200, 900),
  ]) {
    testWidgets('no word of the memory tab is broken in a window '
        '${screen.width} wide, whatever its figures', (tester) async {
      debugAppGpuVideoMemory = (
        integrated: false,
        used: 18860 << 20,
        budget: 22800 << 20,
        inSystem: 12093 << 20,
        total: 24376 << 20,
      );
      addTearDown(() => debugAppGpuVideoMemory = null);
      final tab = find.byKey(const ValueKey<String>('memory-settings-section'));
      for (final language in AppLanguage.values) {
        speak(language);
        await openPreferences(tester, screen, PreferencesSection.memory);
        expect(tester.takeException(), isNull, reason: language.name);
        for (final words in tester.renderObjectList<RenderParagraph>(
          find.descendant(of: tab, matching: find.anyRichText()),
        )) {
          expect(
            words.getMinIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(words.constraints.maxWidth),
            reason:
                '${language.name}: a word of ${words.text.toPlainText()} is '
                'broken',
          );
        }

        // Said with nothing on screen, as here, too — under the bytes, not
        // beside them.
        final onScreen = find.descendant(
          of: tab,
          matching: find.text('(0.0MB ${AppText.strings.memoryPinned})'),
        );
        final name = find.descendant(
          of: tab,
          matching: find.text(AppText.strings.memoryItemFramePictures),
        );
        expect(
          tester.getRect(onScreen).top,
          greaterThanOrEqualTo(tester.getRect(name).bottom),
          reason: language.name,
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  testWidgets('the VRAM stands beside the RAM, row for row, in the window a '
      'desktop opens, and under it on a phone', (tester) async {
    Rect cell(String column, int row) =>
        tester.getRect(find.byKey(ValueKey<String>('$column-cell-$row')));
    debugAppGpuVideoMemory = (
      integrated: false,
      used: null,
      budget: null,
      inSystem: null,
      total: null,
    );
    addTearDown(() => debugAppGpuVideoMemory = null);

    await openPreferences(
      tester,
      const Size(1200, 900),
      PreferencesSection.memory,
    );
    expect(cell('memory-vram', 0).left, greaterThan(cell('memory-ram', 0).right));
    expect(cell('memory-vram', 0).top, cell('memory-ram', 0).top);

    await openPreferences(
      tester,
      const Size(514, 1154),
      PreferencesSection.memory,
    );
    expect(cell('memory-vram', 0).left, cell('memory-ram', 0).left);
    expect(
      cell('memory-vram', 0).top,
      greaterThan(cell('memory-ram', 7).bottom),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('a mapping\'s two pickers stand side by side in the window a '
      'desktop opens, and one under the other in their column on a phone', (
    tester,
  ) async {
    Rect picker(String key) =>
        tester.getRect(find.byKey(ValueKey<String>(key)));
    for (final key in [
      'settings-canvas-right',
      'settings-canvas-wheel',
      'settings-canvas-pen-tail',
    ]) {
      await openPreferences(tester, const Size(1200, 900));
      var action = picker('$key-action');
      var release = picker('$key-release');
      expect(release.top, action.top, reason: key);
      expect(release.left, greaterThan(action.right), reason: key);

      await openPreferences(tester, const Size(514, 1154));
      action = picker('$key-action');
      release = picker('$key-release');
      expect(release.top, greaterThan(action.bottom), reason: key);
      final column = picker('settings-touch-slot-1');
      for (final one in [action, release]) {
        expect((one.left, one.right), (column.left, column.right));
      }
    }
  });

  testWidgets('the palette stands beside its name wherever it leaves the '
      'name a word\'s room, and under it where it does not', (tester) async {
    Rect swatch() => tester.getRect(
      find.byKey(const ValueKey<String>('settings-accent1-preset-ff5b9bd5')),
    );
    Rect name() => tester.getRect(find.text(AppText.strings.prefsAccent));
    void firstWindow(BuildContext context) =>
        showFirstRunSettings(context, session, paper: trialPaper());
    for (final (window, beside) in [
      (
        () => openPreferences(
          tester,
          const Size(1200, 900),
          PreferencesSection.display,
        ),
        true,
      ),
      (() => open(tester, const Size(1200, 900), firstWindow), true),
      (() => open(tester, const Size(469, 834), firstWindow), false),
    ]) {
      await window();
      if (beside) {
        expect(swatch().center.dy, closeTo(name().center.dy, 1));
      } else {
        expect(swatch().top, greaterThanOrEqualTo(name().bottom));
      }
    }
  });

  // As the first launch lays a phone out ([AppUiScale.firstRunStopFor]).
  // ↩️At the 80% of before, where the row stood under the languages to be
  // in sight; the window as drawn for the user has it last
  // (the-first-run-window-tries-the-pen, 🗣️유저 2026-12-20).
  for (final (phone, ratio) in const [
    (Size(640, 360), 2.0),
    (Size(640, 360), 3.0),
    (Size(667, 375), 2.0),
    (Size(844, 390), 3.0),
    (Size(360, 640), 3.0),
    (Size(390, 844), 3.0),
  ]) {
    testWidgets('the first window shows what a finger does with no scroll on '
        'a phone, ${phone.width} by ${phone.height} at '
        '$ratio', (tester) async {
      final screen = _asAFirstLaunch(phone, ratio);
      for (final language in AppLanguage.values) {
        speak(language);
        await open(
          tester,
          screen,
          (context) =>
              showFirstRunSettings(context, session, paper: trialPaper()),
        );
        final view = tester.getRect(
          find.byKey(const ValueKey<String>('first-run-settings-start')),
        );
        final finger = find.byKey(
          const ValueKey<String>('settings-touch-slot-1'),
        );
        expect(finger.hitTestable(), findsOneWidget, reason: language.name);
        expect(tester.getRect(finger).bottom, lessThan(view.top));
        expect(
          find.text(AppText.strings.inputCanvasTouchHeading).hitTestable(),
          findsOneWidget,
          reason: 'and whose drag it is — ${language.name}',
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('first-run-settings')),
            matching: find.byType(ContentScrollbar),
          ),
          findsOneWidget,
          reason: 'the rest, under the edge, says it is there',
        );
      }
    });
  }
}

/// The room the app has on [phone], of [ratio] to one, as the first launch
/// lays it out ([AppUiScale.firstRunStopFor]).
Size _asAFirstLaunch(Size phone, double ratio) =>
    phone /
    (AppUiScale.base *
        AppUiScale.firstRunStopFor(
          (size: phone, ratio: ratio),
          platform: TargetPlatform.android,
        ));

/// The words of every settings row in the tree, as they are laid out — of
/// those that have any.
Iterable<RenderParagraph> _namesOf(WidgetTester tester) sync* {
  for (final element in find.byType(SettingsRow).evaluate()) {
    final row = element.widget as SettingsRow;
    if (row.label.isEmpty) {
      continue;
    }
    yield tester.renderObject<RenderParagraph>(
      find
          .descendant(
            of: find.descendant(
              of: find.byWidget(row),
              matching: find.text(row.label),
            ),
            matching: find.anyRichText(),
          )
          .first,
    );
  }
}
