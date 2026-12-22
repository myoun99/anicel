import 'dart:io';

import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_color_settings.dart';
import 'package:anicel/src/services/layer_color_preset_library.dart';
import 'package:anicel/src/services/persistence/app_layer_color_settings_store.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:anicel/src/services/persistence/settings_room_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// 🗣️a-row-shows-in-one-colour (유저 2026-12-20): 「이런거 설정
/// 전부내보내기에 새롭게 추가되는거 맞지?」 — THE LAYER COLOURS A PERSON SET
/// go out with every setting and come in on another device: the presets and
/// the colours a row is first shown in, each written and read by its own
/// store, through the one file of everything.
void main() {
  late Directory here;
  late Directory there;

  setUp(() {
    here = Directory.systemTemp.createTempSync('qa_colours_here_');
    there = Directory.systemTemp.createTempSync('qa_colours_there_');
  });
  tearDown(() {
    deleteTempQuietly(here);
    deleteTempQuietly(there);
  });

  LayerColorPresetLibrary presetsIn(Directory room) {
    final library = LayerColorPresetLibrary(
      filePath: '${room.path}/layer_color_presets.json',
    );
    addTearDown(library.dispose);
    return library;
  }

  AppLayerColorSettingsStore firstIn(Directory room) =>
      AppLayerColorSettingsStore(
        filePath: '${room.path}/layer_color_settings.json',
      );

  const shadow = LayerColor(main: 0xFF1030C0, sub: 0xFFD0E0FF);
  const light = LayerColor(main: 0xFFFF8000);

  test('🎯the presets in their order and the colours a row starts from, set '
      'here, stand there — in the place of what stood there', () async {
    final kept = presetsIn(here);
    await kept.save('그림자', shadow);
    await kept.save('하이라이트', light);
    await firstIn(here).save(const LayerColorSettings(first: shadow));
    await presetsIn(there).save('그쪽 것', light);

    final file = await settingsFileOfTheRoom(
      travellingSettingsEntries,
      at: (entry) => '${here.path}/$entry',
    );
    await putSettingsIntoTheRoom(
      readSettingsFile(file)!,
      travellingSettingsEntries,
      at: (entry) => '${there.path}/$entry',
    );

    final brought = presetsIn(there);
    await brought.load();
    expect(
      [for (final preset in brought.presets) (preset.name, preset.color)],
      [('그림자', shadow), ('하이라이트', light)],
    );
    expect(
      await firstIn(there).load(),
      const LayerColorSettings(first: shadow),
    );
  });
}
