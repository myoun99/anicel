import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/brush_tip_library_service.dart';
import 'package:anicel/src/services/color_palette_file_service.dart';
import 'package:anicel/src/services/persistence/app_language_settings_store.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import '../helpers/project_scratch_folder.dart';
import '../helpers/settle_async.dart';

/// The language the app launched in: what the device reads, where no choice
/// is saved yet — or the saved one, back only when the test says so.
class _Launched extends AppLanguageSettingsStore {
  _Launched(this.language, {bool late = false}) : super(filePath: 'unused') {
    if (!late) back.complete();
  }

  final AppLanguageSettings language;
  final back = Completer<void>();

  @override
  Future<AppLanguageSettings?> load() async {
    await back.future;
    return language;
  }

  @override
  Future<void> save(AppLanguageSettings settings) async {}
}

const korean = AppLanguageSettings(programLanguage: AppLanguage.ko);
const japanese = AppLanguageSettings(programLanguage: AppLanguage.ja);

String _untitledNumbered(AppLanguage language, int n) =>
    AppStrings.of(language).untitledProjectTab.replaceAll('{n}', '$n');

String _untitled(AppLanguage language) => _untitledNumbered(language, 1);

final _window = find.byKey(const ValueKey<String>('first-run-settings'));

/// The timesheet panel brought to the front of its group, as a tap on its
/// tab does.
Future<void> _showTheSheet(WidgetTester tester) async {
  tester
      .widgetList<EditorPanelTabs>(find.byType(EditorPanelTabs))
      .firstWhere(
        (host) =>
            host.tabs.any((tab) => tab.id == EditorWorkspace.timesheetTabId),
      )
      .onTabSelected(EditorWorkspace.timesheetTabId);
  await tester.pump();
}

/// The title the sheet panel PRINTS — not the model's name: a name written
/// where no one hears it is right in the model and wrong on the paper.
String _sheetTitle(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('timesheet-content-paint')),
  );
  return (paint.painter! as TimesheetDocumentPainter).document.title;
}

/// 🚨the-defaults-are-made-before-the-first-run-picks-the-language
/// (검증/메인PC 12-18, a fresh install on the Galaxy Tab): the first settings
/// window opened in the device's Korean, 日本語 was picked in it, and the
/// brush library and the untitled project stood in Korean — made before the
/// window was answered. What is named in the program language as it is
/// made (brush-preset-names-language-Q1: 「만들 때 그 언어로 적는다」) waits
/// for the language a first launch picks: the brush library, the first
/// palette.
///
/// 🚨검증/메인PC 12-19 (1d35a0ec2, the Galaxy Tab): and an ordinary launch
/// lost its untitled name — the sheet panel's title stood in 「Untitled
/// Project」 three runs in four, for good: the name waited for the saved
/// language, and was written after the sheet had printed with no word to it.
void main() {
  testWidgets('a first launch makes its defaults in the language its '
      'settings window picks — and the sheet prints the name', (tester) async {
    AppText.settings.value = korean;
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // Real file IO only inside runAsync — the testWidgets clock is fake, and
    // an awaited read never completes on it.
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('first_run_words'),
    ))!;
    deleteAfterSessionEnds(directory);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(
          firstLaunch: true,
          presetFileService: BrushPresetFileService(
            filePath: '${directory.path}/brush_presets.json',
          ),
          tipLibraryService: BrushTipLibraryService(
            directoryPath: '${directory.path}/tips',
          ),
          paletteService: ColorPaletteFileService(
            filePath: '${directory.path}/palettes.json',
          ),
          languageSettingsStore: _Launched(korean),
        ),
      ),
    );

    List<BrushPreset> presets() {
      final panels = find.byType(BrushPresetPanel);
      return panels.evaluate().isEmpty
          ? const []
          : tester.widget<BrushPresetPanel>(panels.first).presets;
    }

    String palette() => tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .colorPalette!
        .value
        .palettes
        .first
        .name;

    // Long enough for a library that did NOT wait to finish its reads: each
    // read completes in real time and its continuation runs on a pump.
    await lendBothClocks(
      tester,
      rounds: 10,
      beat: const Duration(milliseconds: 50),
    );
    expect(_window, findsOneWidget, reason: '⛔premise: the window is up');
    await _showTheSheet(tester);
    expect(
      _sheetTitle(tester),
      _untitled(AppLanguage.ko),
      reason: 'behind the window, the sheet says what the tab says',
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('settings-program-language')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-program-language-ja')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('first-run-settings-start')),
    );
    await tester.pump();

    expect(
      await settleAsync(
        tester,
        () =>
            presets().isNotEmpty &&
            palette() == AppStrings.of(AppLanguage.ja).paletteNumbered(1),
      ),
      isTrue,
      reason: 'the library and the palette never landed in Japanese',
    );
    expect(
      presets().firstWhere((preset) => preset.id.value == 'builtin-g-pen').name,
      'Gペン',
    );
    expect(_sheetTitle(tester), _untitled(AppLanguage.ja));
  });

  testWidgets('an ordinary launch prints its untitled name from the first '
      'frame — the saved language landing late changes nothing', (
    tester,
  ) async {
    // What main reads before the app runs: the saved language — and the
    // session's own restore lands on the same value, later.
    AppText.settings.value = korean;
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final saved = _Launched(korean, late: true);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(languageSettingsStore: saved),
      ),
    );
    await _showTheSheet(tester);
    expect(_sheetTitle(tester), _untitled(AppLanguage.ko));

    saved.back.complete();
    await lendBothClocks(tester, rounds: 3);
    expect(_sheetTitle(tester), _untitled(AppLanguage.ko));
  });

  testWidgets('a decision that changes the tab\'s words names only the '
      'projects still open — one closed before it is let go of', (
    tester,
  ) async {
    AppText.settings.value = korean;
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final saved = _Launched(japanese, late: true);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(languageSettingsStore: saved),
      ),
    );
    await tester.pump();
    // The last tab closing opens a fresh one beside it — the second.
    await tester.tap(
      find.byKey(const ValueKey<String>('project-tab-close-0')),
    );
    await tester.pumpAndSettle();
    await _showTheSheet(tester);
    expect(_sheetTitle(tester), _untitledNumbered(AppLanguage.ko, 2));

    saved.back.complete();
    await lendBothClocks(tester, rounds: 3);
    expect(_sheetTitle(tester), _untitledNumbered(AppLanguage.ja, 2));
  });
}
