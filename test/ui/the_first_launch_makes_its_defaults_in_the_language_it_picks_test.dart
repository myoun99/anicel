import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/brush_tip_library_service.dart';
import 'package:anicel/src/services/color_palette_file_service.dart';
import 'package:anicel/src/services/persistence/app_language_settings_store.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import '../helpers/project_scratch_folder.dart';
import '../helpers/settle_async.dart';

/// The language the app launched in: what the device reads, where no choice
/// is saved yet.
class _LaunchedInKorean extends AppLanguageSettingsStore {
  _LaunchedInKorean() : super(filePath: 'unused');

  @override
  Future<AppLanguageSettings?> load() async => korean;

  @override
  Future<void> save(AppLanguageSettings settings) async {}
}

const korean = AppLanguageSettings(programLanguage: AppLanguage.ko);

final _window = find.byKey(const ValueKey<String>('first-run-settings'));

/// 🚨the-defaults-are-made-before-the-first-run-picks-the-language
/// (검증/메인PC 12-18, a fresh install on the Galaxy Tab): the first settings
/// window opened in the device's Korean, 日本語 was picked in it, and the
/// brush library and the untitled project stood in Korean — made before the
/// window was answered. What is named in the program language as it is
/// made (brush-preset-names-language-Q1: 「만들 때 그 언어로 적는다」) waits
/// for the language a first launch picks: the brush library, the first
/// palette, the untitled project.
void main() {
  testWidgets('a first launch makes its defaults in the language its '
      'settings window picks', (tester) async {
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
    late ProjectRepository first;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(
          firstLaunch: true,
          onRepositoryCreated: (repository) => first = repository,
          presetFileService: BrushPresetFileService(
            filePath: '${directory.path}/brush_presets.json',
          ),
          tipLibraryService: BrushTipLibraryService(
            directoryPath: '${directory.path}/tips',
          ),
          paletteService: ColorPaletteFileService(
            filePath: '${directory.path}/palettes.json',
          ),
          languageSettingsStore: _LaunchedInKorean(),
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
    expect(
      first.requireProject().name,
      AppStrings.of(AppLanguage.ja).untitledProjectTab.replaceAll('{n}', '1'),
    );
  });
}
