import 'dart:io';

import 'package:anicel/src/services/brush_preset_defaults.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/brush_tip_library_service.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_preset_library.dart';
import 'package:anicel/src/ui/dialogs/pen_trial_canvas.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/project_scratch_folder.dart';
import '../helpers/settle_async.dart';
import '../helpers/the_pens_trial_paper.dart';

/// 🗣️유저 2026-12-22 (the-first-run-window-tries-the-pen): 「첫설정창
/// 입력테스트는 기존 재료 다 그대로 … 켜져있는 브러시 그대로 사용하면되고
/// 그런거 싹 다」.
void main() {
  test('what the hand holds before the library is what a library nobody has '
      'changed opens on, under no name', () {
    final opening = openingPresetFor(
      presets: defaultBrushPresets,
      toolPaints: true,
      alreadyChosen: false,
    )!;
    expect(handBeforeTheLibrary.shape, opening.settings.shape);
    expect(
      handBeforeTheLibrary.presetId,
      isNull,
      reason: 'the library takes a hand holding a named brush for chosen',
    );
  });

  // 🚨The library waits for the language this very window picks
  // (EditorAppSettings.languageDecided): the hand is on no brush of it yet,
  // and a round that hears no pressure would say the pen has none.
  testWidgets('🎯a first launch: the paper is drawn on with the app\'s own '
      'hand, and a heavy press is wider than a light one before there is a '
      'library — which then names that brush', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('first_window_hand'),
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
        ),
      ),
    );
    await lendBothClocks(
      tester,
      rounds: 10,
      beat: const Duration(milliseconds: 50),
    );
    expect(find.byType(PenTrialCanvas), findsOneWidget);

    final workspace = tester.widget<EditorWorkspace>(
      find.byType(EditorWorkspace),
    );
    final hand = workspace.brushTool!;
    expect(hand.value.presetId, isNull, reason: '⛔premise: no library yet');

    final paper = tester.widget<BrushCanvasPanel>(
      find.descendant(
        of: find.byType(PenTrialCanvas),
        matching: find.byType(BrushCanvasPanel),
      ),
    );
    expect(paper.brushToolState, same(hand));
    expect(paper.colorBackground, same(workspace.colorBackground));
    expect(paper.toolHold, same(workspace.toolHold));

    final light = widestOf(await strokeOnTheTrialPaper(tester, 0.25));
    final heavy = widestOf(await strokeOnTheTrialPaper(tester, 1, pointer: 8));
    expect(heavy, hand.value.size);
    expect(light, lessThan(heavy * 0.5));

    await tester.tap(
      find.byKey(const ValueKey<String>('first-run-settings-start')),
    );
    await tester.pump();
    expect(
      await settleAsync(tester, () => hand.value.presetId != null),
      isTrue,
      reason: 'the library never named the brush in hand',
    );
    expect(hand.value.presetId, firstBuiltInBrush.id);
    expect(hand.value.shape, firstBuiltInBrush.settings.shape);
  });
}
