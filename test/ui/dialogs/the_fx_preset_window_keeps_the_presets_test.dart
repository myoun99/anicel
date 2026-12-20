import 'dart:io';

import 'package:anicel/src/models/fx_preset.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/fx_preset_library.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/dialogs/fx_preset_doors.dart';
import 'package:anicel/src/ui/dialogs/fx_preset_window.dart';
import 'package:anicel/src/ui/dialogs/preset_file_doors.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️I-224-Q1 (유저 2026-12-16): 「메뉴엔 적용만, 관리는 창 하나」 — THE
/// ONE WINDOW the fx presets are kept in: the selected effects added under
/// a name, each row renamed, exported and deleted by its own buttons
/// (🗣️12-20: 「해당 항목의 오른쪽에 버튼두도록」), the order by a drag.
void main() {
  late Directory room;
  late FxPresetLibrary presets;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_fx_preset_window_');
    presets = FxPresetLibrary(filePath: '${room.path}/fx_presets.json');
  });
  tearDown(() {
    presets.dispose();
    deleteTempQuietly(room);
  });

  final effects = [
    LayerEffect.defaults(
      id: const EffectId('fx-key'),
      kind: EffectKind.colorKey,
    ),
    LayerEffect.defaults(id: const EffectId('fx-blur'), kind: EffectKind.blur),
  ];

  Future<void> keep(WidgetTester tester, List<String> ids) =>
      tester.runAsync(() async {
        for (final id in ids) {
          await presets.keep(FxPreset(id: id, name: id, effects: effects));
        }
      });

  Future<void> open(
    WidgetTester tester, {
    List<LayerEffect> selected = const [],
  }) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: PresetShelvesScope(
          shelves: () => [
            fxPresetShelf(presets),
            (document: 'another.json', take: (_) async => const ['another']),
          ],
          child: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showFxPresetWindow(
                  context,
                  presets: presets,
                  selected: selected,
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
    expect(
      find.byKey(const ValueKey<String>('fx-preset-window')),
      findsOneWidget,
    );
  }

  Finder keyed(String part) =>
      find.byKey(ValueKey<String>('fx-preset-$part'));

  bool lit(WidgetTester tester, String part) =>
      tester.widget<TextButton>(keyed(part)).onPressed != null;

  Finder rowOf(String id) => find.byKey(ValueKey<String>('fx-preset-$id'));

  List<String> ids() => [for (final preset in presets.presets) preset.id];

  /// [name] typed into the name window [prefix] opened, and answered.
  Future<void> answer(WidgetTester tester, String prefix, String name) async {
    await tester.enterText(
      find.byKey(ValueKey<String>('$prefix-text-field')),
      name,
    );
    await tester.tap(find.byKey(ValueKey<String>('$prefix-ok-button')));
    await tester.pump();
  }

  testWidgets('🎯every row ends in its own buttons — rename, export, delete, '
      'as tall as the row — and under the last stand the adding and the '
      'file in; the adding is out while nothing is selected', (tester) async {
    await keep(tester, ['a', 'b']);
    await open(tester);

    for (final id in ['a', 'b']) {
      final row = tester.getRect(rowOf(id));
      var left = row.left;
      for (final does in ['rename', 'export', 'delete']) {
        final button = tester.getRect(keyed('$id-$does'));
        expect(button.left, greaterThan(left), reason: does);
        expect(
          (button.top, button.bottom),
          (row.top, row.bottom),
          reason: does,
        );
        left = button.left;
      }
      expect(tester.getRect(keyed('$id-delete')).right, row.right);
    }
    final last = tester.getRect(rowOf('b'));
    final add = tester.getRect(keyed('add'));
    expect(add.top, greaterThanOrEqualTo(last.bottom));
    expect(tester.getRect(keyed('import')).top, greaterThan(add.top));
    expect(lit(tester, 'add'), isFalse);
    expect(lit(tester, 'import'), isTrue);
  });

  testWidgets('added, the selected effects join the list under the name '
      'given', (tester) async {
    await open(tester, selected: effects);
    expect(lit(tester, 'add'), isTrue);

    await tester.tap(keyed('add'));
    await tester.pumpAndSettle();
    await answer(tester, 'fx-preset-name', '線画抜き');
    expect(
      await settleAsync(tester, () => presets.presets.isNotEmpty),
      isTrue,
    );
    await tester.pumpAndSettle();

    final saved = presets.presets.single;
    expect(saved.name, '線画抜き');
    expect(saved.effects, effects);
    expect(rowOf(saved.id), findsOneWidget);
    expect(find.text('線画抜き'), findsOneWidget);
  });

  testWidgets('🎯a row\'s rename renames that one — none picked before', (
    tester,
  ) async {
    await keep(tester, ['a', 'b']);
    await open(tester);

    await tester.tap(keyed('b-rename'));
    await tester.pumpAndSettle();
    await answer(tester, 'fx-preset-rename', 'renamed');
    expect(
      await settleAsync(tester, () => presets.presets.last.name == 'renamed'),
      isTrue,
    );
    expect(presets.presets.first.name, 'a');
  });

  testWidgets('a delete asks first, and only a yes takes it off', (
    tester,
  ) async {
    await keep(tester, ['a', 'b']);
    await open(tester);

    Future<void> delete() async {
      await tester.tap(keyed('a-delete'));
      await tester.pumpAndSettle();
    }

    await delete();
    await tester.tap(
      find.byKey(const ValueKey<String>('fx-preset-delete-cancel-button')),
    );
    await tester.pumpAndSettle();
    expect(ids(), ['a', 'b']);

    await delete();
    await tester.tap(
      find.byKey(const ValueKey<String>('fx-preset-delete-confirm-button')),
    );
    expect(await settleAsync(tester, () => ids().length == 1), isTrue);
    expect(ids(), ['b']);
    await tester.pumpAndSettle();
    expect(rowOf('a'), findsNothing);
  });

  testWidgets('a press on a row does nothing, and a drag begun on a button '
      'is the button\'s — the row stays', (tester) async {
    await keep(tester, ['a', 'b', 'c']);
    await open(tester);

    await tester.tap(rowOf('b'));
    await tester.pumpAndSettle();
    expect(find.byType(AppWindow), findsOneWidget, reason: 'none opened');

    await tester.timedDragFrom(
      tester.getCenter(keyed('c-delete')),
      tester.getCenter(rowOf('a')) - tester.getCenter(rowOf('c')),
      const Duration(milliseconds: 200),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppWindow), findsOneWidget, reason: 'let go outside');
    expect(ids(), ['a', 'b', 'c']);
  });

  // 🗣️one-file-type-for-every-preset (유저 2026-12-20).
  testWidgets('a preset file picked here goes by what it holds — an fx '
      'preset onto the list, another kind to its own', (tester) async {
    addTearDown(() => FolderPicker.debugFilePicker = null);
    final path = '${room.path}/Both.anipreset';
    File(path).writeAsStringSync(
      encodeSettingsFile({
        ...readSettingsFile(
          presets.settingsFileOf(
            FxPreset(id: 'line-art', name: '線画抜き', effects: effects),
          ),
        )!.documents,
        'another.json': {'version': 1},
      }),
    );
    FolderPicker.debugFilePicker =
        ({required acceptedTypeGroups, required allowMultiple}) async => [
          handedPath(path),
        ];
    await open(tester);

    await tester.tap(find.byKey(const ValueKey<String>('fx-preset-import')));
    final notice = find.byType(AppConfirmDialog);
    expect(
      await settleAsync(
        tester,
        () => notice.evaluate().isNotEmpty,
        everyFrame: tester.pump,
      ),
      isTrue,
    );

    expect(
      tester.widget<AppConfirmDialog>(notice).message,
      '${AppText.strings.fxPresetBrought('線画抜き')}\nanother',
    );
    expect(ids(), ['line-art']);
    expect(rowOf('line-art'), findsOneWidget);
  });

  testWidgets('a row carried up stands where it was let go', (tester) async {
    await keep(tester, ['a', 'b', 'c']);
    await open(tester);

    // Carried by its middle, the row's top rides half a row over the hand:
    // let go over the first row's middle, its top is in that row's first
    // half — where Flutter's list puts it in that row's place.
    final start = tester.getCenter(rowOf('c'));
    final leave = Offset(start.dx, tester.getTopLeft(rowOf('c')).dy - 1);
    final stop = tester.getCenter(rowOf('a')) + const Offset(0, 4);
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(1, 1));
    await tester.pump();
    for (final at in [leave, stop]) {
      await gesture.moveTo(at);
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(await settleAsync(tester, () => ids().first == 'c'), isTrue);
    expect(ids(), ['c', 'a', 'b']);
  });
}
