import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/services/layer_color_preset_library.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/temp_dir.dart';

/// 🗣️a-row-shows-in-one-colour (유저 2026-12-20): 「프리셋 만들수있게 해서
/// 유저가 그림자용/하이라이트용 이렇게 레이어컬러 프리셋 만들게하고」 — THE
/// LAYER COLOUR PRESETS THIS DEVICE KEEPS. How a kind of presets is listed,
/// renamed, ordered and deleted is the fx presets' law, held in
/// `the_fx_presets_keep_on_this_device_test`: one library for both.
void main() {
  late Directory room;
  late LayerColorPresetLibrary library;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_layer_colours_');
    library = LayerColorPresetLibrary(filePath: '${room.path}/presets.json');
  });
  tearDown(() {
    library.dispose();
    deleteTempQuietly(room);
  });

  const shadow = LayerColor(main: 0xFF1030C0, sub: 0xFFD0E0FF);

  Future<List<(String, LayerColor)>> readAgain() async {
    final again = LayerColorPresetLibrary(filePath: library.filePath);
    addTearDown(again.dispose);
    await again.load();
    return [for (final preset in again.presets) (preset.name, preset.color)];
  }

  test('🎯a preset keeps its name and both colours, and another run reads '
      'them back — shown, whether the row showed them or not', () async {
    await library.save('그림자', shadow.copyWith(isOn: false));
    await library.save('하이라이트', const LayerColor(main: 0xFFFF8000));
    expect(
      library.presets.map((preset) => preset.id).toSet(),
      hasLength(2),
      reason: 'each its own',
    );
    expect(library.presets.first.color, shadow, reason: 'shown at once too');
    expect(await readAgain(), [
      ('그림자', shadow),
      ('하이라이트', const LayerColor(main: 0xFFFF8000)),
    ]);
  });

  test('a rename keeps the colours', () async {
    final saved = await library.save('그림자', shadow);
    await library.rename(saved.id, '影');
    expect(await readAgain(), [('影', shadow)]);
  });

  test('a preset that is not whole is left out', () async {
    File(library.filePath).writeAsStringSync(
      jsonEncode({
        'version': LayerColorPresetLibrary.version,
        'presets': [
          {'id': 'a', 'name': 'A', 'main': 0xFF102030, 'sub': 0xFFFFFFFF},
          {'id': 'b', 'name': 'B', 'main': 0xFF102030},
          {'id': 'c', 'name': 'C', 'main': 'red', 'sub': 1},
          7,
        ],
      }),
    );
    expect(await readAgain(), [('A', const LayerColor(main: 0xFF102030))]);
  });
}
