import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/app_fx_preset.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/effects_and_fx.dart'
    show ActiveRowChain;
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show appFxPresetActionLabel;
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/timeline/timeline_bar_menus.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../flyout_test_helpers.dart' show noScreen;

/// The row of a preset of the app's own adds its bundle to the row stood on
/// as a paste of effects does, in one folder of its name — an equalizer then
/// a compressor on an S row, a look's effects on a picture's, one undo — and
/// is dimmed on a row that takes none of it (boards
/// audio-fx-second-effect-and-presets ②,
/// the-fx-system-grows-with-its-users ④).
///
/// 🗣️Q2 (유저 2026-11-17): 「시안 3 · 시안 1 + 성격 프리셋」 — its bundle
/// comes in as design 1's fx groups, and then is design 1's.
void main() {
  late EditorSessionManager session;
  late LayerId se;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    se = session.activeTrack.seLayers.first.id;
  });
  tearDown(() => session.dispose());

  Layer seRow() =>
      session.activeTrack.seLayers.firstWhere((layer) => layer.id == se);

  PanelFlyoutItem rowOf(AppFxPreset preset) =>
      flyoutRowsOf(
        TimelineBarMenus(
          session: session,
          panel: TimelineToolbarPanelContext(session),
        ).effects(noScreen),
      ).singleWhere(
        (item) => item.keyValue == 'add-app-preset-${preset.jsonValue}',
      );

  test('🎯on an S row, its row adds a noise removal, an equalizer then a '
      'compressor at its values — one undo takes them all away', () {
    session.selectLayer(se);
    final row = rowOf(AppFxPreset.dialogue);
    expect(row.enabled, isTrue);

    row.onSelected!();

    final [folder, ...added] = seRow().effects;
    expect(
      (folder.kind, folder.name),
      (EffectKind.folder, AppFxPreset.dialogue.labelFor(AppText.language)),
      reason: 'in one folder of its name',
    );
    expect(
      {for (final effect in added) effect.folderId},
      {folder.id},
    );
    expect([for (final effect in added) effect.kind], [
      EffectKind.noiseRemoval,
      EffectKind.equalizer,
      EffectKind.compressor,
    ]);
    final [noise, equalizer, compressor] = added;
    expect(noise.parameterOf('amount').value, 80);
    expect(equalizer.parameterOf('lowCut').value, 80);
    expect(equalizer.parameterOf('highGain').value, 2);
    expect(
      {
        for (final id in ['threshold', 'ratio', 'attack', 'release', 'makeup'])
          id: compressor.parameterOf(id).value,
      },
      {'threshold': -20, 'ratio': 3, 'attack': 5, 'release': 80, 'makeup': 3},
    );
    expect(
      {for (final effect in added) effect.id},
      hasLength(3),
      reason: 'each under an id of its own, minted for the row',
    );

    session.undo();

    expect(seRow().effects, isEmpty);
  });

  test('picked twice, it adds its bundle twice — as a paste does', () {
    session.selectLayer(se);
    rowOf(AppFxPreset.music).onSelected!();
    rowOf(AppFxPreset.music).onSelected!();

    expect([for (final effect in seRow().effects) effect.kind], [
      EffectKind.folder,
      EffectKind.equalizer,
      EffectKind.compressor,
      EffectKind.folder,
      EffectKind.equalizer,
      EffectKind.compressor,
    ]);
    expect(seRow().effects.map((effect) => effect.id).toSet(), hasLength(6));
  });

  test('🎯on a picture row, its row adds a look at its values, a choice by '
      'its name and a colour with them — one undo takes them all away', () {
    expect(session.activeLayer?.kind.playsSound, isFalse, reason: '⛔premise');
    final row = rowOf(AppFxPreset.underwater);
    expect(row.enabled, isTrue);

    row.onSelected!();

    final [folder, ...added] = session.activeLayer!.effects;
    expect(
      (folder.kind, folder.name),
      (EffectKind.folder, AppFxPreset.underwater.labelFor(AppText.language)),
    );
    expect(
      {for (final effect in added) effect.folderId},
      {folder.id},
    );
    expect([for (final effect in added) effect.kind], [
      EffectKind.waveWarp,
      EffectKind.photoFilter,
      EffectKind.blur,
      EffectKind.vignette,
    ]);
    final [wave, glass, blur, vignette] = added;
    String chosen(LayerEffect effect, String id) => effect.kind.parameters
        .singleWhere((spec) => spec.id == id)
        .choices[effect.parameterOf(id).value.toInt()]
        .id;
    expect(chosen(wave, 'wavePinning'), 'allEdges');
    expect(wave.parameterOf('waveHeight').value, 15);
    expect(chosen(glass, 'photoFilterGlass'), 'underwaterGlass');
    expect(blur.parameterOf('blurriness').value, 5.5);
    expect(chosen(vignette, 'patternBlend'), 'operationMultiply');
    expect(vignette.colors['patternColor']!.keys[0]!.value, 0xFF06283A);

    session.undo();

    expect(session.activeLayer!.effects, isEmpty);
  });

  test('a row takes its own and none of the other\'s: a sound\'s presets '
      'are dimmed on a picture row, and a picture\'s on an S row', () {
    for (final onASound in [false, true]) {
      if (onASound) session.selectLayer(se);
      expect(session.activeLayer?.kind.playsSound ?? true, onASound);
      for (final preset in AppFxPreset.values) {
        final takes = preset.filtersSound == onASound;
        expect(rowOf(preset).enabled, takes, reason: '$preset');
        if (!onASound) {
          expect(
            session.effectsAndFx.canAddEffectCopies(
              const ActiveRowChain(),
              preset.effects,
            ),
            takes,
            reason: '$preset',
          );
        }
      }
    }
  });

  test('every preset is of a sound\'s effects or of a picture\'s, at values '
      'its knobs can hold', () {
    for (final preset in AppFxPreset.values) {
      final effects = preset.effects;
      expect(effects, isNotEmpty, reason: '$preset');
      expect(
        {for (final effect in effects) effect.kind.filtersSound},
        {preset.filtersSound},
        reason: '$preset',
      );
      for (final (at, (kind, values)) in preset.told.indexed) {
        final effect = effects[at];
        expect(effect.kind, kind);
        final specs = {for (final spec in kind.parameters) spec.id: spec};
        for (final MapEntry(key: id, value: told) in values.entries) {
          final spec = specs[id];
          expect(spec, isNotNull, reason: '$preset: no $id in $kind');
          if (spec!.unit == EffectParameterUnit.color) {
            expect(effect.colors[id]!.keys[0]!.value, told, reason: id);
            continue;
          }
          final value = effect.parameterOf(id).value;
          expect(
            value,
            inInclusiveRange(spec.minimum, spec.maximum),
            reason: '$preset $id',
          );
          expect(
            told is String ? spec.choices[value.toInt()].id : value,
            told,
            reason: '$preset $id',
          );
        }
      }
    }
  });

  test('its row is named as the column names it, its action with the '
      'column first', () {
    session.selectLayer(se);
    expect(
      rowOf(AppFxPreset.dialogue).label,
      AppFxPreset.dialogue.labelFor(AppText.language),
    );
    expect(AppFxPreset.dialogue.labelFor(AppLanguage.ja), 'セリフ');
    expect(
      appFxPresetActionLabel(AppFxPreset.ambience, AppLanguage.ja),
      'プリセット: 環境音',
    );
  });
}
