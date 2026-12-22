import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/services/persistence/app_ui_scale_store.dart';
import 'package:anicel/src/ui/ui_scale.dart';
import '../../helpers/temp_dir.dart';

void main() {
  late Directory directory;
  late AppUiScaleStore store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ui_scale_store');
    store = AppUiScaleStore(filePath: '${directory.path}/ui_scale.json');
  });

  tearDown(() => deleteTempQuietly(directory));

  test('a missing file is not an error — it is the default', () async {
    expect(await store.load(), isNull);
  });

  test('round-trips a ladder stop', () async {
    for (final stop in AppUiScale.ladder) {
      await store.save(stop);
      expect(await store.load(), stop);
    }
  });

  test('an OFF-LADDER stored value is snapped on the way in', () async {
    // The normal way one arrives: a file written by a build whose ladder
    // had different stops. Handing it back unchanged would put a value in
    // the notifier that the settings row cannot show as selected.
    await File(store.filePath).writeAsString(
      jsonEncode({'version': AppUiScaleStore.version, 'scale': 1.23}),
    );
    expect(await store.load(), 1.2);
  });

  test('🎯a file of before 100% was made smaller is brought forward, and says '
      'the same each time it is read till it is written again', () async {
    // 🗣️유저 2026-12-20: 「100%로 두던 사람은 새 100%로, 나머지는 보이는
    // 크기 그대로」.
    Future<void> before(double scale) => File(store.filePath).writeAsString(
      jsonEncode({'version': 1, 'scale': scale}),
    );
    await before(1.0);
    expect(await store.load(), 1.0);
    await before(0.8);
    expect(await store.load(), 1.0);
    await before(0.6);
    expect(await store.load(), 0.8);
    expect(await store.load(), 0.8, reason: 'the next launch finds the same');

    await store.save(0.8);
    expect(await store.load(), 0.8, reason: 'written now: 80% is 80%');
  });

  test('the file says which it holds', () async {
    await store.save(0.6);
    expect(jsonDecode(await File(store.filePath).readAsString()), {
      'version': 2,
      'scale': 0.6,
    });
  });

  test('a hostile scale never reaches the divisor', () async {
    for (final bad in <Object>['big', 0, -1.5, {}]) {
      for (final version in [1, AppUiScaleStore.version]) {
        await File(store.filePath).writeAsString(
          jsonEncode({'version': version, 'scale': bad}),
        );
        expect(await store.load(), isNull, reason: 'scale=$bad at $version');
      }
    }
  });

  test('corrupt JSON, a directory, and a future version all yield null', () async {
    await File(store.filePath).writeAsString('{not json');
    expect(await store.load(), isNull);

    await File(store.filePath).writeAsString(
      jsonEncode({'version': AppUiScaleStore.version + 1, 'scale': 1.25}),
    );
    expect(await store.load(), isNull);
  });

  test('save creates the parent directory', () async {
    final nested = AppUiScaleStore(
      filePath: '${directory.path}/deep/deeper/ui_scale.json',
    );
    await nested.save(0.9);
    expect(await nested.load(), 0.9);
  });
}
