import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_gpu_settings.dart';
import 'package:anicel/src/services/persistence/app_gpu_settings_store.dart';
import '../helpers/project_scratch_folder.dart';

/// The GPU choice (connection-round-checklist-Q4, 유저 2026-11-06: 「자동 ·
/// 절전 · 고성능」) as its settings file holds it — the file the Windows
/// runner reads before Dart runs.
void main() {
  tearDown(AppGpu.debugReset);

  test('the default is no preference — the OS picks', () {
    expect(const AppGpuSettings().preference, AppGpuPreference.auto);
  });

  test('each pixel of a GPU fx plugin may spend -Q19\'s 100만 by default', () {
    expect(const AppGpuSettings().pluginShare.share, 1000000);
    expect(const AppGpuSettings().pluginShare.cuts, isTrue);
  });

  test('json roundtrip, for every choice', () {
    for (final preference in AppGpuPreference.values) {
      final chosen = AppGpuSettings(preference: preference);
      expect(AppGpuSettings.fromJson(chosen.toJson()), chosen);
    }
    for (final share in FxPluginShare.values) {
      final chosen = AppGpuSettings(pluginShare: share);
      expect(AppGpuSettings.fromJson(chosen.toJson()), chosen);
    }
  });

  test('strokes are seen beneath the window on Windows till that is turned '
      'off, and elsewhere once it is turned on', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      expect(
        const AppGpuSettings().beneathTheWindow,
        platform == TargetPlatform.windows,
        reason: '$platform',
      );
      for (final thrown in [true, false]) {
        expect(
          AppGpuSettings(beneathTheWindow: thrown).beneathTheWindow,
          thrown,
          reason: '$platform',
        );
      }
    }
  });

  test('whether they are is kept as thrown, and any other word is none', () {
    for (final thrown in [true, false]) {
      final settings = AppGpuSettings(beneathTheWindow: thrown);
      expect(settings.beneathTheWindow, thrown);
      final read = AppGpuSettings.fromJson(settings.toJson());
      expect(read, settings);
      expect(read.beneathTheWindow, thrown);
      expect(settings, isNot(const AppGpuSettings()));
    }
    for (final stranger in <Object?>['false', 0, null]) {
      expect(
        AppGpuSettings.fromJson({
          'strokesBeneathTheWindow': stranger,
        }),
        const AppGpuSettings(),
        reason: '$stranger',
      );
    }
  });

  // 관제 2026-12-24 (card the-under-window-canvas-loses-its-switch-in-1-0-3):
  // a no nobody said is no choice — 1.0.1 wrote one beside every other.
  test('🚨whether they are is written only where it was thrown, whatever else '
      "is chosen, and what 1.0.1 wrote beside its owner's choice is not "
      'read', () {
    final chosen = const AppGpuSettings().copyWith(
      preference: AppGpuPreference.highPerformance,
    );
    expect(chosen.toJson(), {
      'preference': 'highPerformance',
      'pluginShare': FxPluginShare.standard.name,
    });
    expect(
      chosen.copyWith(beneathTheWindow: false).copyWith(
        pluginShare: FxPluginShare.uncut,
      ),
      const AppGpuSettings(
        preference: AppGpuPreference.highPerformance,
        pluginShare: FxPluginShare.uncut,
        beneathTheWindow: false,
      ),
      reason: 'kept as thrown beside a choice made after it',
    );
    final written = AppGpuSettings.fromJson({
      'preference': 'highPerformance',
      'pluginShare': FxPluginShare.standard.name,
      'beneathTheWindow': false,
    });
    expect(written, chosen);
  });

  test('a share this build does not know reads as the standard', () {
    for (final stranger in <Object?>['billion', '', 1000000, null]) {
      expect(
        AppGpuSettings.fromJson({'pluginShare': stranger}).pluginShare,
        FxPluginShare.standard,
        reason: '$stranger',
      );
    }
  });

  test('a name this build does not know reads as no preference, as the '
      'runner reads it', () {
    for (final stranger in <Object?>['discrete', '', 2, null]) {
      expect(
        AppGpuSettings.fromJson({'preference': stranger}).preference,
        AppGpuPreference.auto,
        reason: '$stranger',
      );
    }
  });

  test('the store keeps a choice between runs', () async {
    final directory = await Directory.systemTemp.createTemp('anicel-gpu');
    deleteAfterSessionEnds(directory);
    final store = AppGpuSettingsStore(
      filePath: '${directory.path}/gpu_settings.json',
    );
    expect(await store.load(), isNull, reason: 'nothing stored yet');

    await store.save(
      const AppGpuSettings(preference: AppGpuPreference.highPerformance),
    );

    expect(
      await store.load(),
      const AppGpuSettings(preference: AppGpuPreference.highPerformance),
    );

    // -Q8: every version reads this one file, and one stamped later than
    // this build knows is no choice — the runner reads it so too.
    await File(store.filePath).writeAsString(
      '{"version":${AppGpuSettingsStore.version + 1},'
      '"preference":"highPerformance"}',
    );
    expect(await store.load(), isNull, reason: 'a later version\'s shape');
  });

  test('what the run started with is the first word only — a later restore '
      'is not what the engine was made with', () {
    expect(AppGpu.startedWith, isNull);
    AppGpu.noteStartedWith(AppGpuPreference.lowPower);
    AppGpu.noteStartedWith(AppGpuPreference.highPerformance);
    expect(AppGpu.startedWith, AppGpuPreference.lowPower);
  });
}
