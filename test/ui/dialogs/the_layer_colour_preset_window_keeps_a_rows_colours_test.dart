import 'dart:io';

import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart' show EffectKind;
import 'package:anicel/src/services/layer_color_preset_library.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/dialogs/layer_color_preset_window.dart';
import 'package:anicel/src/ui/dialogs/preset_file_doors.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/widgets/swatch_dot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/until_the_settings_land.dart';

/// THE ONE WINDOW the layer colour presets are kept in (card
/// a-row-shows-in-one-colour) — the fx presets' window over another kind
/// (`the_fx_preset_window_keeps_the_presets_test` holds its buttons and
/// order): what its add keeps and what its rows show.
void main() {
  late Directory room;
  late LayerColorPresetLibrary presets;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_layer_colour_window_');
    presets = LayerColorPresetLibrary(filePath: '${room.path}/presets.json');
  });
  tearDown(() {
    presets.dispose();
    deleteTempQuietly(room);
  });

  const shadow = LayerColor(main: 0xFF1030C0, sub: 0xFFD0E0FF);

  Finder keyed(String part) =>
      find.byKey(ValueKey<String>('layer-color-preset-$part'));

  Future<void> open(WidgetTester tester, {required LayerColor? shown}) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: PresetShelvesScope(
          shelves: () => [layerColorPresetShelf(presets)],
          child: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showLayerColorPresetWindow(
                  context,
                  presets: presets,
                  shown: shown,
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
    expect(keyed('window'), findsOneWidget);
  }

  testWidgets('🎯added, the row\'s two colours join the list under the name '
      'given, its row showing both before it', (tester) async {
    await open(tester, shown: shadow);
    await tester.tap(keyed('add'));
    await tester.pumpAndSettle();
    await tester.enterText(keyed('name-text-field'), '그림자');
    await tester.tap(keyed('name-ok-button'));
    await tester.pumpAndSettle();
    await untilTheSettingsLand(tester);
    await tester.pumpAndSettle();

    final saved = presets.presets.single;
    expect((saved.name, saved.color), ('그림자', shadow));
    expect(find.text('그림자'), findsOneWidget);
    final dots = find.descendant(
      of: keyed(saved.id),
      matching: find.byType(SwatchDot),
    );
    expect(
      [for (final dot in tester.widgetList<SwatchDot>(dots)) dot.color],
      [Color(shadow.main), Color(shadow.sub)],
    );
    final name = tester.getRect(find.text('그림자'));
    final row = tester.getRect(keyed(saved.id));
    expect(tester.getRect(dots.last).right, lessThan(name.left));
    expect(name.center.dy, moreOrLessEquals(row.center.dy, epsilon: 1));
  });

  // 🗣️a-row-shows-in-one-colour (유저 2026-12-20): 「그리고 레이어 컬러
  // 프리셋도 내보내기 존재하도록」.
  testWidgets('🎯a preset leaves by its own button under its name and its '
      'kind, and the file picked under the list comes back as it was', (
    tester,
  ) async {
    FolderPicker.debugOperatingSystem = 'windows';
    addTearDown(() {
      FolderPicker.debugOperatingSystem = null;
      FolderPicker.debugSaveDestinationPicker = null;
      FolderPicker.debugFilePicker = null;
    });
    await tester.runAsync(() async {
      await presets.save('하이라이트', const LayerColor(main: 0xFFFFFFFF));
      await presets.save('그림자', shadow);
    });
    final kept = presets.presets.last;
    final path = '${room.path}/Out.anipreset';
    final asked = <String>[];
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async {
      asked.add(suggestedName);
      return handedPath(path);
    };
    FolderPicker.debugFilePicker =
        ({required acceptedTypeGroups, required allowMultiple}) async => [
          handedPath(path),
        ];
    final notice = find.byType(AppConfirmDialog);
    Future<String> said() async {
      expect(
        await settleAsync(
          tester,
          () => notice.evaluate().isNotEmpty,
          everyFrame: tester.pump,
        ),
        isTrue,
      );
      final message = tester.widget<AppConfirmDialog>(notice).message;
      Navigator.of(tester.element(notice)).pop();
      await tester.pumpAndSettle();
      return message;
    }

    await open(tester, shown: null);
    await tester.tap(keyed('${kept.id}-export'));
    await said();
    final kind = EffectKind.layerColor.labelFor(AppText.language);
    expect(asked, ['그림자 ($kind).anipreset']);

    await tester.runAsync(() => presets.remove(kept.id));
    await tester.pumpAndSettle();
    await tester.tap(keyed('import'));
    expect(await said(), AppText.strings.layerColorPresetBrought('그림자'));
    expect(
      [for (final preset in presets.presets) preset.name],
      ['하이라이트', '그림자'],
    );
    final back = presets.presets.last;
    expect((back.id, back.color), (kept.id, shadow));
  });

  testWidgets('with no row that takes a colour there is nothing to add', (
    tester,
  ) async {
    await open(tester, shown: null);
    expect(tester.widget<TextButton>(keyed('add')).onPressed, isNull);
  });
}
