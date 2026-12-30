import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/fx_preset.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_color_preset.dart';
import 'package:anicel/src/models/motion_preset.dart';
import 'package:anicel/src/native/handed_files.dart';
import 'package:anicel/src/services/fx_preset_library.dart';
import 'package:anicel/src/services/layer_color_preset_library.dart';
import 'package:anicel/src/services/motion_preset_library.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:anicel/src/services/persistence/settings_room_file.dart'
    show settingsRoomPath;
import 'package:anicel/src/services/sheet_form_library.dart';
import 'package:anicel/src/services/sheet_form_library_service.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/a_company_paper.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/wait_window.dart';

/// 🗣️I-142-Q3 (유저 2026-10-29): 「전부 갈아끼운다」 — THE DEVICE'S OWN
/// LIBRARIES a settings file puts in place are read again, as the others
/// are: the company papers (I-197), the fx presets (I-224) and the layer
/// colour presets (a-row-shows-in-one-colour), one law
/// (`EditorWorkspace._readAgain`), through the whole app — from the file
/// handed in to the lists the open project reads.
void main() {
  opensTheEnginesScreens();

  testWidgets('a file that brings an fx preset and a layer colour and puts '
      'the papers at their defaults leaves the presets it brought and no '
      'paper', (tester) async {
    // Kept on the device by the run before this one. ↩️Kept through the
    // libraries the app is handed, they were in its lists already, and an
    // app that read nothing as it started passed the CONTROL below.
    final before = _librariesOfTheRoom();
    await tester.runAsync(() async {
      await before.papers.keep(
        aCompanyPaper.form,
        picture: Uint8List.fromList([1, 2, 3]),
      );
      await before.presets.keep(
        const FxPreset(id: 'mine', name: 'mine', effects: []),
      );
      await before.colours.keep(
        const LayerColorPreset(
          id: 'mine',
          name: 'mine',
          color: LayerColor(main: 0xFF102030),
        ),
      );
    });

    final (:papers, :presets, :colours, :motions) = _librariesOfTheRoom();

    const brought = FxPreset(id: 'brought', name: 'brought', effects: []);
    const broughtColour = LayerColorPreset(
      id: 'brought',
      name: 'brought',
      color: LayerColor(main: 0xFF304050),
    );
    const broughtMotion = MotionPreset(
      id: 'brought',
      name: 'brought',
      text: 'value + time',
    );
    final folder = Directory.systemTemp.createTempSync('qa_put_back_');
    deleteAfterSessionEnds(folder);
    final path = '${folder.path.replaceAll(r'\', '/')}/Mine.anisettings';
    File(path).writeAsStringSync(
      encodeSettingsFile(
        {
          'fx_presets.json': {
            'version': FxPresetLibrary.version,
            'presets': [brought.toJson()],
          },
          'layer_color_presets.json': {
            'version': LayerColorPresetLibrary.version,
            'presets': [broughtColour.toJson()],
          },
          'motion_presets.json': {
            'version': MotionPresetLibrary.version,
            'presets': [broughtMotion.toJson()],
          },
        },
        atDefaults: {'sheet_forms'},
      ),
    );
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(
          sheetForms: papers,
          fxPresets: presets,
          layerColorPresets: colours,
          motionPresets: motions,
        ),
      ),
    );
    await tester.pumpAndSettle();
    List<String> presetIds() => [
      for (final preset in presets.presets) preset.id,
    ];
    List<String> colourIds() => [
      for (final preset in colours.presets) preset.id,
    ];
    expect(
      await settleAsync(
        tester,
        () =>
            presetIds().contains('mine') &&
            colourIds().contains('mine') &&
            papers.forms.isNotEmpty,
      ),
      isTrue,
      reason: 'CONTROL: the app read the three libraries as it started',
    );

    // As the platform hands the running app a file — a double-click on it.
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      HandedFiles.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(HandedFiles.openMethod, [path]),
      ),
      (_) {},
    );
    // Its window opens on what the file holds, read behind the wait window.
    await settleBehindTheWaitWindow(
      tester,
      () => find.byType(ImportDialog).evaluate().isNotEmpty,
      reason: 'CONTROL',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);

    await settleAsync(
      tester,
      () =>
          presetIds().contains('brought') &&
          colourIds().contains('brought') &&
          motions.presets.isNotEmpty &&
          papers.forms.isEmpty,
    );
    expect(
      presetIds(),
      ['brought'],
      reason: 'the presets the file brought, read again',
    );
    expect(colourIds(), ['brought'], reason: 'the layer colours with them');
    expect(motions.presets.single.text, broughtMotion.text);
    expect(
      papers.forms,
      isEmpty,
      reason: 'no paper in the room is none, read again',
    );
  });
}

/// The libraries of the room's own places, nothing read yet — so what
/// the import puts in the room is what they read again.
({
  SheetFormLibrary papers,
  FxPresetLibrary presets,
  LayerColorPresetLibrary colours,
  MotionPresetLibrary motions,
})
_librariesOfTheRoom() {
  final papers = SheetFormLibrary(
    service: SheetFormLibraryService(
      directoryPath: settingsRoomPath('sheet_forms'),
    ),
  );
  final presets = FxPresetLibrary(
    filePath: settingsRoomPath('fx_presets.json'),
  );
  final colours = LayerColorPresetLibrary(
    filePath: settingsRoomPath('layer_color_presets.json'),
  );
  final motions = MotionPresetLibrary(
    filePath: settingsRoomPath('motion_presets.json'),
  );
  addTearDown(papers.dispose);
  addTearDown(presets.dispose);
  addTearDown(colours.dispose);
  addTearDown(motions.dispose);
  return (
    papers: papers,
    presets: presets,
    colours: colours,
    motions: motions,
  );
}
