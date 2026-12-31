// The built-ins drew their stamps nearer than their gap said, till a gap was
// laid as it is written (card a-stamps-gap-follows-the-pens-pace,
// 2026-12-30). They took the gap they had drawn at — and so do they in a
// library saved before, where nobody had set one: what it draws stays.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/services/brush_hand_overlay.dart';
import 'package:anicel/src/services/brush_preset_defaults.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';

import '../helpers/temp_dir.dart';

void main() {
  late Directory room;
  late BrushPresetFileService service;

  setUp(() {
    room = Directory.systemTemp.createTempSync('gaps');
    service = BrushPresetFileService(filePath: '${room.path}/library.json');
  });
  tearDown(() => deleteTempQuietly(room));

  /// [builtIn] with the gaps it was first given.
  BrushSettings asFirstGiven(BrushPreset builtIn) {
    final given = gapsAsFirstGiven[builtIn.id.value];
    return builtIn.settings.copyWith(
      spacing: given?.spacing,
      dualSpacing: given?.dualSpacing,
    );
  }

  BrushPreset builtIn(String id) =>
      defaultBrushPresets.firstWhere((preset) => preset.id.value == id);

  /// [presets] as a build from before wrote them down.
  Future<void> savedBefore(List<BrushPreset> presets) async {
    await service.save((groups: defaultBrushGroups, presets: presets));
    final file = File(service.filePath);
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(json.remove('gapsLaidAsWritten'), isTrue);
    file.writeAsStringSync(jsonEncode(json));
  }

  Future<Map<String, BrushSettings>> read() async => {
    for (final preset in (await service.loadOrDefaults()).presets)
      preset.id.value: preset.settings,
  };

  test('every built-in laid farther than a tenth of its size has the gap it '
      'was given kept, and draws nearer now', () {
    for (final preset in defaultBrushPresets) {
      final settings = preset.settings;
      final given = gapsAsFirstGiven[preset.id.value];
      final wide = settings.spacing > 0.1;
      final secondWide =
          settings.shape.dualMask != null && settings.shape.dualSpacing > 0.1;
      expect(given?.spacing != null, wide, reason: preset.name);
      expect(given?.dualSpacing != null, secondWide, reason: preset.name);
      if (given?.spacing case final before?) {
        expect(settings.spacing, lessThan(before), reason: preset.name);
      }
      if (given?.dualSpacing case final before?) {
        expect(settings.dualSpacing, lessThan(before), reason: preset.name);
      }
    }
    expect(
      defaultBrushPresets.map((preset) => preset.id.value),
      containsAll(gapsAsFirstGiven.keys),
    );
  });

  test('🚨a library saved before draws its built-ins as it did, whatever else '
      'was changed on them', () async {
    await savedBefore([
      for (final preset in defaultBrushPresets)
        preset.copyWith(
          settings: asFirstGiven(preset).copyWith(size: 77, flow: 0.31),
        ),
    ]);
    final settings = await read();
    for (final preset in defaultBrushPresets) {
      final loaded = settings[preset.id.value]!;
      expect(loaded.spacing, preset.settings.spacing, reason: preset.name);
      expect(
        loaded.dualSpacing,
        preset.settings.dualSpacing,
        reason: preset.name,
      );
      expect(loaded.size, 77);
      expect(loaded.flow, 0.31);
    }
  });

  test('a gap somebody set stays, and so does every brush they made', () async {
    final chalk = builtIn('builtin-chalk-preset');
    final charcoal = builtIn('builtin-charcoal');
    await savedBefore([
      chalk.copyWith(settings: chalk.settings.copyWith(spacing: 0.3)),
      charcoal.copyWith(
        settings: charcoal.settings.copyWith(spacing: 0.12, dualSpacing: 0.8),
      ),
      chalk.copyWith(
        id: const BrushPresetId('mine'),
        settings: asFirstGiven(chalk),
      ),
    ]);
    final settings = await read();
    expect(settings['builtin-chalk-preset']!.spacing, 0.3);
    expect(
      settings['builtin-charcoal']!.spacing,
      charcoal.settings.spacing,
    );
    expect(settings['builtin-charcoal']!.dualSpacing, 0.8);
    expect(settings['mine']!.spacing, 0.2);
  });

  test('once: in a library saved since, the number it was given first is '
      'somebody\'s', () async {
    final chalk = builtIn('builtin-chalk-preset');
    await savedBefore([chalk.copyWith(settings: asFirstGiven(chalk))]);
    final once = await service.loadOrDefaults();
    await service.save(once);
    expect(
      (await read())['builtin-chalk-preset']!.spacing,
      chalk.settings.spacing,
    );
    await service.save((
      groups: once.groups,
      presets: [chalk.copyWith(settings: asFirstGiven(chalk))],
    ));
    expect((await read())['builtin-chalk-preset']!.spacing, 0.2);
  });

  test('what the hand set on a brush lies over the gap it draws at now — a '
      'gap of its own stays', () {
    final chalk = builtIn('builtin-chalk-preset');
    final before = asFirstGiven(chalk);
    BrushSettings now(BrushSettings hand) => brushSettingsUnderHand(
      chalk.settings,
      brushHandOverlay(file: before, hand: hand, byName: (_) => true),
    );
    final resized = now(before.copyWith(size: 51));
    expect(resized.size, 51);
    expect(resized.spacing, chalk.settings.spacing);
    expect(now(before.copyWith(spacing: 0.4)).spacing, 0.4);
  });
}
