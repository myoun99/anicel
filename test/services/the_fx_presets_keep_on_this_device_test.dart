import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/models/fx_preset.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/fx_preset_library.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/temp_dir.dart';

/// 🗣️I-224 (유저 2026-12-14): 「컬러키+블러를 매번 일마다 동일하게 쓰니까
/// 한번에 쓸수있게」 — THE FX PRESETS THIS DEVICE KEEPS: what a copy of the
/// selected fx takes, under a name, in the person's order. The file one
/// leaves in is every preset's
/// (`a_preset_file_goes_where_its_presets_are_kept_test.dart`).
void main() {
  late Directory room;
  late FxPresetLibrary library;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_fx_presets_');
    library = FxPresetLibrary(filePath: '${room.path}/fx_presets.json');
  });
  tearDown(() {
    library.dispose();
    deleteTempQuietly(room);
  });

  /// A key of the colour and a blur turned up — values a default would not
  /// have, so a preset that dropped them is caught.
  final effects = [
    LayerEffect.defaults(
      id: const EffectId('fx-key'),
      kind: EffectKind.colorKey,
    ),
    LayerEffect.defaults(
      id: const EffectId('fx-blur'),
      kind: EffectKind.blur,
    ).withParameter('blurriness', EffectParameter(value: 12.5)),
  ];

  FxPreset named(String id, String name) =>
      FxPreset(id: id, name: name, effects: effects);

  test('a preset saved keeps the effects as they were, and another run reads '
      'it back so', () async {
    final saved = await library.save('線画抜き', effects);
    expect(library.presets, hasLength(1));
    expect(saved.name, '線画抜き');

    final again = FxPresetLibrary(filePath: library.filePath);
    addTearDown(again.dispose);
    await again.load();
    expect(again.presets.single.id, saved.id);
    expect(again.presets.single.name, '線画抜き');
    expect(again.presets.single.effects, effects);
  });

  test('a preset of an id kept comes in in its place, one of a new id at the '
      'end', () async {
    await library.keep(named('a', 'A'));
    await library.keep(named('b', 'B'));
    await library.keep(named('a', 'A again'));
    expect([for (final preset in library.presets) preset.name], [
      'A again',
      'B',
    ]);
  });

  test('a rename keeps its id and its place', () async {
    await library.keep(named('a', 'A'));
    await library.keep(named('b', 'B'));
    await library.rename('a', 'renamed');
    expect([for (final preset in library.presets) preset.id], ['a', 'b']);
    expect(library.presets.first.name, 'renamed');
  });

  test('a move puts it before its anchor, at the end with none', () async {
    for (final id in ['a', 'b', 'c']) {
      await library.keep(named(id, id));
    }
    List<String> ids() => [for (final preset in library.presets) preset.id];

    await library.move(library.presets[2], library.presets[0]);
    expect(ids(), ['c', 'a', 'b']);
    await library.move(library.presets[0], null);
    expect(ids(), ['a', 'b', 'c']);
  });

  test('a removed preset is gone from this device', () async {
    await library.keep(named('a', 'A'));
    await library.keep(named('b', 'B'));
    await library.remove('a');
    expect([for (final preset in library.presets) preset.id], ['b']);

    final again = FxPresetLibrary(filePath: library.filePath);
    addTearDown(again.dispose);
    await again.load();
    expect([for (final preset in again.presets) preset.id], ['b']);
  });

  test('no file is an empty library, and a preset that is not whole is left '
      'out', () async {
    await library.load();
    expect(library.presets, isEmpty);

    File(library.filePath).writeAsStringSync(
      jsonEncode({
        'version': FxPresetLibrary.version,
        'presets': [
          named('a', 'A').toJson(),
          {'id': 'b'},
          {
            'id': 'c',
            'name': 'C',
            'effects': [7],
          },
        ],
      }),
    );
    await library.load();
    expect([for (final preset in library.presets) preset.id], ['a']);
  });
}
