// A mixing stamp moves its ink half way, as Clip Studio's does, and the
// built-ins that lay lighter for it had their values picked again (card
// a-mixing-brush-mixes-as-clip-studio-does, 2027-01-02). A library and a pack
// saved before hold the values they were first given: they are read with the
// picked ones, once, and with whatever somebody set left as it is.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/services/brush_mixes_as_first_given.dart';
import 'package:anicel/src/services/brush_pack_file.dart';
import 'package:anicel/src/services/brush_preset_defaults.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';

import '../helpers/temp_dir.dart';

void main() {
  late Directory room;
  late BrushPresetFileService service;

  setUp(() {
    room = Directory.systemTemp.createTempSync('mixes');
    service = BrushPresetFileService(filePath: '${room.path}/library.json');
  });
  tearDown(() => deleteTempQuietly(room));

  final mixing = [
    for (final preset in defaultBrushPresets)
      if (mixesAsFirstGiven.containsKey(preset.id.value)) preset,
  ];

  BrushPreset asGiven(BrushPreset builtIn) {
    final given = mixesAsFirstGiven[builtIn.id.value]!;
    return builtIn.copyWith(
      settings: builtIn.settings.copyWith(
        flow: given.flow,
        paintDensity: given.density,
        textureDensity: given.texture,
      ),
    );
  }

  ({double flow, double density, double texture}) valuesOf(
    BrushSettings settings,
  ) => (
    flow: settings.flow,
    density: settings.paintDensity,
    texture: settings.textureDensity,
  );

  String unmarked(String written) {
    final json = jsonDecode(written) as Map<String, dynamic>;
    expect(json.remove(mixesHalfWayAStamp), isTrue);
    return jsonEncode(json);
  }

  Future<Map<String, BrushSettings>> savedAndRead(
    List<BrushPreset> presets, {
    required bool before,
  }) async {
    await service.save((groups: defaultBrushGroups, presets: presets));
    if (before) {
      final file = File(service.filePath);
      file.writeAsStringSync(unmarked(file.readAsStringSync()));
    }
    return {
      for (final preset in (await service.loadOrDefaults()).presets)
        preset.id.value: preset.settings,
    };
  }

  test('premise: each of them is a built-in that mixes, and had a value '
      'picked again', () {
    expect(mixing, hasLength(mixesAsFirstGiven.length));
    for (final preset in mixing) {
      expect(preset.settings.shape.picksUpGround, isTrue);
      expect(
        valuesOf(preset.settings),
        isNot(mixesAsFirstGiven[preset.id.value]),
        reason: preset.name,
      );
    }
  });

  test('🚨a library saved before has its mixing built-ins read with the '
      'values picked for the new mixing', () async {
    final read = await savedAndRead(
      [for (final preset in mixing) asGiven(preset)],
      before: true,
    );
    for (final preset in mixing) {
      expect(
        valuesOf(read[preset.id.value]!),
        valuesOf(preset.settings),
        reason: preset.name,
      );
    }
  });

  test('🚨what somebody set on one stays, and so does a brush of their own '
      'with the same values', () async {
    final pastel = mixing.firstWhere((one) => one.name == 'Pastel');
    final set = asGiven(pastel).settings.copyWith(flow: 0.44);
    final own = BrushPreset(
      id: const BrushPresetId('mine'),
      name: 'mine',
      settings: asGiven(pastel).settings,
    );
    final read = await savedAndRead(
      [pastel.copyWith(settings: set), own],
      before: true,
    );
    expect(read[pastel.id.value]!.flow, 0.44);
    expect(
      read[pastel.id.value]!.paintDensity,
      pastel.settings.paintDensity,
    );
    expect(valuesOf(read['mine']!), valuesOf(own.settings));
  });

  test('🚨once: a library saved since keeps the first values where somebody '
      'put them back', () async {
    final read = await savedAndRead(
      [for (final preset in mixing) asGiven(preset)],
      before: false,
    );
    for (final preset in mixing) {
      expect(
        valuesOf(read[preset.id.value]!),
        mixesAsFirstGiven[preset.id.value],
        reason: preset.name,
      );
    }
  });

  test('a brush pack is read by the same law', () {
    final pack = encodeBrushPack(
      BrushPack(
        presets: [for (final preset in mixing) asGiven(preset)],
        handSettings: const {},
      ),
    );
    List<Object> held(String source) => [
      for (final preset in decodeBrushPack(source).presets)
        valuesOf(preset.settings),
    ];
    expect(held(unmarked(pack)), [
      for (final preset in mixing) valuesOf(preset.settings),
    ]);
    expect(held(pack), [
      for (final preset in mixing) mixesAsFirstGiven[preset.id.value],
    ]);
  });
}
