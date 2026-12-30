import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/fx_preset.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/fx_preset_library.dart';
import 'package:anicel/src/ui/dialogs/preset_file_doors.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/timeline/timeline_bar_menus.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/temp_dir.dart';
import '../flyout_test_helpers.dart' show noScreen;

/// 🗣️I-224-Q1 (유저 2026-12-16): 「메뉴엔 적용만, 관리는 창 하나」 — A
/// PRESET THIS DEVICE KEEPS is a row of the Fx list's プリセット level under
/// the app's own, and its row puts its effects on as a paste of them does:
/// at the values it was kept at, each under an id of its own, one undo. The
/// level's last row opens the one window they are kept in.
void main() {
  late Directory room;
  late FxPresetLibrary presets;
  late EditorSessionManager session;

  /// A key of the colour, then a blur turned up — values a default would
  /// not have, so a row that put defaults on is caught.
  final kept = FxPreset(
    id: 'line-art',
    name: '線画抜き',
    effects: [
      LayerEffect.defaults(
        id: const EffectId('fx-key'),
        kind: EffectKind.colorKey,
      ),
      LayerEffect.defaults(
        id: const EffectId('fx-blur'),
        kind: EffectKind.blur,
      ).withParameter('blurriness', EffectParameter(value: 12.5)),
    ],
  );

  setUp(() async {
    room = Directory.systemTemp.createTempSync('anicel_kept_fx_preset_');
    presets = FxPresetLibrary(filePath: '${room.path}/fx_presets.json');
    await presets.keep(kept);
    await presets.keep(const FxPreset(id: 'b', name: 'B', effects: []));
    session = EditorSessionManager(
      initialProject: createDefaultProject(),
      fxPresets: presets,
    );
  });
  tearDown(() {
    session.dispose();
    presets.dispose();
    deleteTempQuietly(room);
  });

  /// The プリセット level, its window to open at [context].
  List<PanelFlyoutEntry> level(BuildContext context) {
    final list = TimelineBarMenus(
      session: session,
      panel: TimelineToolbarPanelContext(session),
    ).effects(context);
    return list
        .whereType<PanelFlyoutItem>()
        .singleWhere((item) => item.keyValue == 'fx-presets')
        .submenuBuilder!();
  }

  PanelFlyoutItem rowOf(String key, {BuildContext? at}) =>
      level(at ?? noScreen)
          .whereType<PanelFlyoutItem>()
          .singleWhere((item) => item.keyValue == key);

  Layer active() => session.activeLayer!;

  test('the device\'s presets stand after the app\'s own, by their names in '
      'its order, the window\'s row after them', () {
    final rows = level(noScreen);
    final keys = [
      for (final entry in rows)
        if (entry is PanelFlyoutItem) entry.keyValue else '—',
    ];
    final apps = keys.lastIndexWhere(
      (key) => key.startsWith('add-app-preset-'),
    );
    expect(keys.skip(apps + 1), [
      '—',
      'add-fx-preset-line-art',
      'add-fx-preset-b',
      '—',
      'fx-preset-manage',
      'effects-from-project',
    ]);
    expect(rowOf('add-fx-preset-line-art').label, '線画抜き');
    expect(
      rowOf('fx-preset-manage').shortcuts,
      [EditorActionIds.effectPresetsManage],
    );
  });

  test('🎯its row puts its effects on at the values kept, each under an id '
      'of its own — one undo takes them all away', () {
    expect(active().kind.playsSound, isFalse, reason: '⛔premise: a picture');
    final row = rowOf('add-fx-preset-line-art');
    expect(row.enabled, isTrue);

    row.onSelected!();

    final [folder, ...added] = active().effects;
    expect(
      (folder.kind, folder.name),
      (EffectKind.folder, '線画抜き'),
      reason: 'in one folder of its name (Q3, 유저 2026-12-29)',
    );
    expect({for (final effect in added) effect.folderId}, {folder.id});
    expect([for (final effect in added) effect.kind], [
      EffectKind.colorKey,
      EffectKind.blur,
    ]);
    expect(added.last.parameterOf('blurriness').value, 12.5);
    expect(
      {for (final effect in added) effect.id}.intersection({
        for (final effect in kept.effects) effect.id,
      }),
      isEmpty,
      reason: 'ids minted for the row, as a paste mints them',
    );

    session.undo();
    expect(active().effects, isEmpty);
  });

  test('on a row that takes none of them, its row is dimmed', () {
    session.selectLayer(session.activeTrack.seLayers.first.id);
    expect(active().kind.playsSound, isTrue, reason: '⛔premise: a sound');
    expect(rowOf('add-fx-preset-line-art').enabled, isFalse);
  });

  testWidgets('the window\'s row opens the window over the device\'s '
      'presets', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PresetShelvesScope(
          shelves: () => const [],
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  rowOf('fx-preset-manage', at: context).onSelected!(),
              child: const Text('open'),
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
    expect(
      find.byKey(const ValueKey<String>('fx-preset-line-art')),
      findsOneWidget,
    );
  });

  // The app hands the shelves down to its workspace, and a key is heard by
  // the page over it.
  testWidgets('🎯the key of the window\'s row opens it in the app', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1900, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    EditorShortcutScope.peek(
      tester.element(find.byType(EditorWorkspace)),
    )!.setActivators(EditorActionIds.effectPresetsManage, const [
      SingleActivator(LogicalKeyboardKey.keyK),
    ]);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('fx-preset-window')),
      findsOneWidget,
    );
  });
}
