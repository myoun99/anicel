// An app that closes takes the writes it has not made with it. A brush's
// size is written once the hand has rested from it, off the screen's
// isolate: closed right after it was set, the app writes it first
// (HomePage._closing, settingsFilesLanded).
import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/brush_tip_library_service.dart';
import 'package:anicel/src/ui/brush/brush_hand_settings_store.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../helpers/project_scratch_folder.dart';
import '../helpers/rail_group_button.dart';
import '../helpers/settle_async.dart';
import '../helpers/until_the_brushes_land.dart';
import '../helpers/until_the_settings_land.dart';

void main() {
  final bank = File(BrushHandSettingsStore.defaultBrushHandSettingsFilePath());

  /// The app with no brush bank yet, a size set on the brush in hand and not
  /// written yet; its layout is kept in [layout].
  Future<void> aSizeJustSet(
    WidgetTester tester, {
    WorkspaceLayoutStore? layout,
  }) async {
    if (bank.existsSync()) {
      bank.deleteSync();
    }
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = Directory.systemTemp.createTempSync('presets');
    deleteAfterSessionEnds(directory);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(
          layoutStore: layout,
          presetFileService: BrushPresetFileService(
            filePath: '${directory.path}/brush_presets.json',
          ),
          tipLibraryService: BrushTipLibraryService(
            directoryPath: '${directory.path}/tips',
          ),
        ),
      ),
    );
    await untilTheBrushesLand(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await tester.pump();
    expect(bank.existsSync(), isFalse, reason: 'premise: not written yet');
  }

  testWidgets('🚨 a brush\'s size set the moment before the app closes is in '
      'its file when the app goes', (tester) async {
    await aSizeJustSet(tester);

    AppExitResponse? answered;
    unawaited(
      tester.binding.handleRequestAppExit().then((said) => answered = said),
    );
    await settleAsync(tester, () => answered != null);

    expect(answered, AppExitResponse.exit);
    expect(bank.readAsStringSync(), contains('"size"'));
  });

  testWidgets('a workspace that goes keeps what was changed the moment '
      'before — the brush\'s size and the panels alike', (tester) async {
    final directory = Directory.systemTemp.createTempSync('layout');
    deleteAfterSessionEnds(directory);
    final file = File('${directory.path}/workspace_layout.json');
    await aSizeJustSet(
      tester,
      layout: WorkspaceLayoutStore(filePath: file.path),
    );
    await tester.pump(const Duration(seconds: 2));
    await untilTheSettingsLand(tester);
    if (file.existsSync()) {
      file.deleteSync();
    }
    bank.deleteSync();

    await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await tester.tap(railGroupButton(EditorWorkspace.rightGroupId));
    await tester.pump();
    expect(bank.existsSync(), isFalse, reason: 'premise: not written yet');
    expect(file.existsSync(), isFalse, reason: 'premise: not written yet');
    await tester.pumpWidget(const SizedBox.shrink());

    expect(await settleAsync(tester, bank.existsSync), isTrue);
    expect(await settleAsync(tester, file.existsSync), isTrue);
  });
}
