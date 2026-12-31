import 'dart:io';

import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/services/cel_layer_preset_library.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/project_scratch_folder.dart';

/// 🗣️유저 2026-12-30 (card a-cel-holds-layers-of-its-own-Q9): 「레이어
/// 프리셋생성?」 — THE INNER LAYER PRESETS THIS DEVICE KEEPS. How a kind of
/// presets is listed, renamed, ordered and deleted is the fx presets' law,
/// held in `the_fx_presets_keep_on_this_device_test`: one library for all.
void main() {
  test('🎯a preset keeps its name and its layers, and another run reads them '
      'back', () async {
    final room = Directory.systemTemp.createTempSync('anicel_inner_layers_');
    deleteAfterSessionEnds(room);
    final path = '${room.path}/presets.json';
    final library = CelLayerPresetLibrary(filePath: path);
    addTearDown(library.dispose);
    final layers = CelLayers(
      nodes: const [
        CelLayer(number: 1, name: '채색'),
        CelLayer(number: 2, name: '선화'),
      ],
    );
    final kept = await library.save('선화 · 채색', layers);
    final again = CelLayerPresetLibrary(filePath: path);
    addTearDown(again.dispose);
    await again.load();
    expect(
      [for (final it in again.presets) (it.id, it.name, it.layers)],
      [(kept.id, '선화 · 채색', layers)],
    );
  });
}
