import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/persistence/app_memory_settings.dart';
import 'package:anicel/src/services/persistence/app_memory_settings_store.dart';
import '../../helpers/project_scratch_folder.dart';

void main() {
  tearDown(() {
    AppMemory.settings.value = const AppMemorySettings();
  });

  test('the default is the automatic allowance', () {
    expect(const AppMemorySettings().allowanceBytes, isNull);
  });

  test('json roundtrip', () {
    const chosen = AppMemorySettings(allowanceBytes: 3 << 30);
    expect(AppMemorySettings.fromJson(chosen.toJson()), chosen);
    expect(
      AppMemorySettings.fromJson(const AppMemorySettings().toJson()),
      const AppMemorySettings(),
    );
  });

  test('a stored allowance that is not a positive whole number reads as '
      'the automatic one', () {
    for (final stranger in <Object?>[0, -5, 1.5, 'lots', null]) {
      expect(
        AppMemorySettings.fromJson({
          'allowanceBytes': stranger,
        }).allowanceBytes,
        isNull,
        reason: '$stranger',
      );
    }
  });

  /// 🗣️undo-history-limit-is-settable-Q1 (유저 2026-12-04): 「단계 수
  /// 칸(기본 200)」.
  test('the undo history keeps 200 steps to start — the history\'s own '
      'default — and a stored count outside 1..1000 reads as it', () {
    expect(const AppMemorySettings().undoSteps, 200);
    expect(
      const AppMemorySettings().undoSteps,
      HistoryManager.defaultMaxEntries,
    );
    const chosen = AppMemorySettings(allowanceBytes: 3 << 30, undoSteps: 37);
    expect(AppMemorySettings.fromJson(chosen.toJson()), chosen);
    for (final stranger in <Object?>[0, -5, 1001, 1.5, 'lots', null]) {
      expect(
        AppMemorySettings.fromJson({'undoSteps': stranger}).undoSteps,
        200,
        reason: '$stranger',
      );
    }
    for (final edge in [1, 1000]) {
      expect(AppMemorySettings.fromJson({'undoSteps': edge}).undoSteps, edge);
    }
  });

  /// 🗣️conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
  /// Q4 · Q5 (유저 2026-12-04): 「언제나 N초 앞까지만」 · 「앞서 만들기(초)」
  /// 칸 — 기계마다, 기본 10초.
  test('pictures are made 10 seconds ahead to start, and a stored count '
      'outside 1..300 reads as it', () {
    expect(const AppMemorySettings().aheadSeconds, 10);
    const chosen = AppMemorySettings(undoSteps: 37, aheadSeconds: 45);
    expect(AppMemorySettings.fromJson(chosen.toJson()), chosen);
    for (final stranger in <Object?>[0, -5, 301, 1.5, 'lots', null]) {
      expect(
        AppMemorySettings.fromJson({'aheadSeconds': stranger}).aheadSeconds,
        10,
        reason: '$stranger',
      );
    }
    for (final edge in [1, 300]) {
      expect(
        AppMemorySettings.fromJson({'aheadSeconds': edge}).aheadSeconds,
        edge,
      );
    }
    expect(chosen.copyWith(undoSteps: 5).aheadSeconds, 45);
    expect(chosen.copyWith(aheadSeconds: 5).undoSteps, 37);
    expect(chosen, isNot(chosen.copyWith(aheadSeconds: 46)));
  });

  test('the allowance and the steps are set apart — one changed leaves the '
      'other', () {
    const both = AppMemorySettings(allowanceBytes: 3 << 30, undoSteps: 37);
    expect(both.copyWith(allowanceBytes: null).undoSteps, 37);
    expect(both.copyWith(undoSteps: 5).allowanceBytes, 3 << 30);
    expect(both, isNot(both.copyWith(undoSteps: 38)));
  });

  test('the store keeps a chosen allowance between runs', () async {
    final directory = await Directory.systemTemp.createTemp('anicel-memory');
    deleteAfterSessionEnds(directory);
    final store = AppMemorySettingsStore(
      filePath: '${directory.path}/memory_settings.json',
    );
    expect(await store.load(), isNull, reason: 'nothing stored yet');

    await store.save(const AppMemorySettings(allowanceBytes: 2 << 30));

    expect(
      await store.load(),
      const AppMemorySettings(allowanceBytes: 2 << 30),
    );
  });
}
