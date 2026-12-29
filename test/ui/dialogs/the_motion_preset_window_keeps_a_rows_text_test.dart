import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/motion_preset.dart';
import 'package:anicel/src/services/motion_preset_library.dart';
import 'package:anicel/src/ui/dialogs/motion_preset_window.dart';
import 'package:anicel/src/ui/dialogs/preset_file_doors.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 —
/// of the mock: 「식은 이름을 붙여 저장하고, 파일 하나로 주고받을 수
/// 있습니다」.
void main() {
  late Directory room;
  late MotionPresetLibrary presets;
  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_motion_window_');
    presets = MotionPresetLibrary(
      filePath: '${room.path}/motion_presets.json',
    );
  });
  tearDown(() {
    presets.dispose();
    deleteTempQuietly(room);
  });

  Future<void> open(WidgetTester tester, String? text) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: PresetShelvesScope(
          shelves: () => [motionPresetShelf(presets)],
          child: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showMotionPresetWindow(
                  context,
                  presets: presets,
                  text: text,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder keyed(String part) =>
      find.byKey(ValueKey<String>('motion-preset-$part'));

  testWidgets('🎯its add keeps what the row goes by, under the name given', (
    tester,
  ) async {
    await open(tester, 'value + 3 * time');
    await tester.tap(keyed('add'));
    await tester.pumpAndSettle();
    await tester.enterText(keyed('name-text-field'), '둥실');
    await tester.tap(keyed('name-ok-button'));
    await settleAsync(tester, () => presets.presets.isNotEmpty);
    final kept = presets.presets.single;
    expect((kept.name, kept.text), ('둥실', 'value + 3 * time'));
    await tester.pumpAndSettle();
    expect(find.text('value + 3 * time'), findsOneWidget);
  });

  testWidgets('there is nothing to add from a row its keys alone give', (
    tester,
  ) async {
    await open(tester, null);
    expect(tester.widget<TextButton>(keyed('add')).onPressed, isNull);
  });

  test('🎯one handed on in a file is brought to this library', () async {
    const given = MotionPreset(id: 'g', name: 'G', text: 'wiggle(1, 2) + 1');
    expect(
      await bringPresetFile(
        [motionPresetShelf(presets)],
        'In.anipreset',
        Uint8List.fromList(utf8.encode(presets.settingsFileOf(given))),
      ),
      AppText.strings.motionPresetBrought('G'),
    );
    expect(presets.presets.single.text, given.text);
  });
}
