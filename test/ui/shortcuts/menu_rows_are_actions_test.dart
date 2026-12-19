// 🗣️I-40 (유저 2026-09-18): 「버튼 전수감사해서 숏컷리스트에 등록. 타임라인
// 버튼같은거나. 설정의 패널 열기 닫기같은거든 뭐든 모든 버튼」.
//
// THE TOP STRIP'S MENU ROWS ARE ACTIONS, AND A KEY PRESSES THE ROW: every row
// of the project and settings menus that runs something names an action of
// the shortcut list, every such action has its row, and a key recorded for
// one does what the row does — only where the row can be pressed.
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/main.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/brush_group.dart';
import 'package:anicel/src/models/brush_group_id.dart';
import 'package:anicel/src/native/window_full_screen.dart';
import 'package:anicel/src/services/persistence/app_window_store.dart';
import 'package:anicel/src/services/persistence/versioned_settings_file.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/panels/workspace_panels_menu.dart';
import 'package:anicel/src/ui/shortcuts/brush_actions.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/shortcuts/panel_actions.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_dialog.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_store.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_shelf.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/app_shortcuts.dart';
import '../../helpers/project_scratch_folder.dart';

const k = LogicalKeyboardKey.keyK;

Future<void> pumpApp(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1700, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(const AnicelApp());
  await tester.pumpAndSettle();
}

EditorTopStrip strip(WidgetTester tester) =>
    tester.widget<EditorTopStrip>(find.byType(EditorTopStrip));

BuildContext stripContext(WidgetTester tester) =>
    tester.element(find.byType(EditorTopStrip));

/// Records [k] for [actionId] and presses it, once the app has taken the
/// recording in.
Future<void> pressKeyOf(WidgetTester tester, String actionId) async {
  appShortcuts(tester).setActivators(actionId, const [SingleActivator(k)]);
  await tester.pump();
  await tester.sendKeyEvent(k);
  await tester.pumpAndSettle();
}

/// The workspace drawer's full-screen row as the strip has it now, or null
/// where the strip has none (I-103-Q2).
PanelFlyoutItem? fullScreenRow(WidgetTester tester) => strip(tester)
    .menuRows(stripContext(tester))
    .where((row) => row.shortcuts.contains(EditorActionIds.fullScreen))
    .singleOrNull;

/// Whether [definition] is one of the STRIP's — the shelves its two menus
/// fill. The rest of the registry's menu rows are the timeline bar's, which
/// `timeline_bar_rows_are_actions_test.dart` speaks for.
bool onTheStrip(EditorActionDefinition definition) =>
    definition.shelf.parent == ShortcutShelf.topStrip;

List<EditorActionDefinition> get menuActions => [
  for (final definition in editorActionDefinitions)
    if (definition.menuRow && onTheStrip(definition)) definition,
];

void main() {
  group('the registry', () {
    test('holds the strip\'s menu rows: the project menu\'s in its order '
        'under File, and the settings menu\'s after everything else', () {
      expect(
        [
          for (final definition in editorActionDefinitions)
            if (definition.shelf == ShortcutShelf.file) definition.id,
        ],
        [
          EditorActionIds.fileNew,
          // F-282 (유저 2026-10-09): one door for every file, two rows —
          // 「가져오기/배치…」 is gone.
          EditorActionIds.fileOpen,
          // I-189-Q1 (유저 2026-12-04): 「「파일 열기 ▸」 둘째 단」 — the
          // photo library and the camera under the file row.
          EditorActionIds.fileOpenPhotos,
          EditorActionIds.fileOpenCamera,
          // 유저 2026-12-20: 「파일열기에 클립보드버튼」.
          EditorActionIds.fileOpenClipboard,
          EditorActionIds.fileOpenFolder,
          EditorActionIds.fileSave,
          EditorActionIds.fileSaveAs,
          'file-save-as-png',
          'file-save-as-jpg',
          // F-716 (유저 2026-12-16): 「다른이름저장에 psd도 추가」 — in the
          // image tab's order.
          'file-save-as-psd',
          // I-117-Q1 (유저 2026-10-21): 「넷 다 넣음」.
          'file-save-as-bmp',
          'file-save-as-tga',
          'file-save-as-tiff',
          'file-save-as-webp',
          EditorActionIds.fileBackUpFailedCopy,
          EditorActionIds.fileExport,
        ],
      );
      // ↩️31 with the bake switch, gone 2026-10-23 (F-448); 31 again with
      // Send Feedback under About (I-139, 2026-10-28); 32 with the tool
      // strip's tools alone under Panels (I-128, 2026-10-30); 33 with Engine
      // Stages under Debug (H66, 2026-11-23); 29 with Debug's five switches
      // one Debug Window (one-debug-window-shows-everything Q2, 2026-11-24);
      // 31 with 「파일 열기 ▸」's photo library and camera (I-189-Q1,
      // 2026-12-04); 32 with the project's S-rows switch (I-223-Q3,
      // 2026-12-14); 33 with Save As's PSD (F-716, 2026-12-16); 34 with
      // 「파일 열기 ▸」's clipboard (2026-12-20).
      expect(menuActions, hasLength(34));
      expect(
        editorActionDefinitions.last.shelf,
        ShortcutShelf.panels,
        reason: 'the workspace\'s panels follow, under the same heading',
      );
    });

    test('only the two saves ship with a key — nobody named another', () {
      expect(
        [
          for (final definition in menuActions)
            if (definition.defaultActivators.isNotEmpty) definition.id,
        ],
        [EditorActionIds.fileSave, EditorActionIds.fileSaveAs],
      );
    });

    test('⛔no registry action reads as a panel\'s row', () {
      expect(
        editorActionDefinitions.where((row) => isPanelActionId(row.id)),
        isEmpty,
      );
      expect(isPanelActionId(panelActionId('timesheet')), isTrue);
      expect(isBrushActionId(panelActionId('timesheet')), isFalse);
    });

    test('the strip and its shelves have a word in every language', () {
      for (final language in AppLanguage.values) {
        if (language == AppLanguage.en) {
          continue;
        }
        for (final shelf in [
          ShortcutShelf.topStrip,
          ...ShortcutShelf.topStrip.shelves,
        ]) {
          expect(
            AppStrings.of(language).shortcutShelfName(shelf.name, ''),
            isNotEmpty,
            reason: '${language.name} · ${shelf.name}',
          );
        }
      }
    });
  });

  group('the panels as rows', () {
    const entries = <WorkspacePanelEntry>[
      (
        tabId: 'timesheet',
        label: 'Timesheet',
        icon: Icons.table_chart_outlined,
        visible: true,
      ),
      (
        tabId: 'media',
        label: 'Media',
        icon: Icons.library_music_outlined,
        visible: false,
      ),
    ];

    test('are one row per panel, in the list\'s order, each its menu row', () {
      final rows = panelActionsOf(entries);
      expect(rows.map((row) => row.id), ['panel-timesheet', 'panel-media']);
      expect(rows.map((row) => row.label), ['Timesheet', 'Media']);
      // 🗣️the-shortcut-window-shows-each-actions-icon-Q2 a: each its tab's
      // icon, which the shortcut window shows with its name.
      expect(rows.map((row) => row.icon), [
        Icons.table_chart_outlined,
        Icons.library_music_outlined,
      ]);
      for (final row in rows) {
        expect(row.menuRow, isTrue);
        expect(row.shelf, ShortcutShelf.panels);
        expect(row.defaultActivators, isEmpty);
      }
    });

    test('stand after the registry\'s rows and before the brushes\', and a '
        'panel shown or hidden tells nobody', () {
      final bindings = EditorShortcutBindings();
      addTearDown(bindings.dispose);
      var told = 0;
      bindings.addListener(() => told += 1);

      // The brushes first, so the order below is the list's and not the
      // order they were told in.
      bindings.setBrushActions(
        brushActionsOf(const [
          BrushGroup(id: BrushGroupId('inks'), name: 'Inks'),
        ], const []),
      );
      told = 0;
      bindings.setPanelActions(panelActionsOf(entries));
      expect(told, 1);
      expect(
        bindings.definitions
            .skip(editorActionsHere().length)
            .map((row) => row.id),
        // A paint tool has its own brush rows (F-319): the brush tool's
        // Inks, then the eraser's.
        [
          'panel-timesheet',
          'panel-media',
          'brush-group-inks',
          'eraser-group-inks',
        ],
      );

      bindings.setPanelActions(
        panelActionsOf([
          for (final entry in entries)
            (
              tabId: entry.tabId,
              label: entry.label,
              icon: entry.icon,
              visible: !entry.visible,
            ),
        ]),
      );
      expect(told, 1);

      bindings.setPanelActions(
        panelActionsOf([
          for (final entry in entries)
            (
              tabId: entry.tabId,
              label: '${entry.label}!',
              icon: entry.icon,
              visible: true,
            ),
        ]),
      );
      expect(told, 2, reason: 'another language\'s names are other rows');
    });

    test('🚨a panel\'s key is read back BEFORE the workspace has told of its '
        'panels', () async {
      final directory = await Directory.systemTemp.createTemp('panel-keys');
      deleteAfterSessionEnds(directory);
      final path = '${directory.path}/overrides.json';
      File(path).writeAsStringSync(
        '{"version":2,"preset":"anicel","overrides":{"anicel":'
        '{"panel-timesheet":[{"key":${k.keyId}}],'
        '"neither-a-panel-nor-a-brush":[{"key":${k.keyId}}]}}}',
      );
      final bindings = EditorShortcutBindings(
        store: ShortcutSettingsStore(filePath: path),
      );
      addTearDown(bindings.dispose);
      await bindings.restore();
      expect(bindings.isOverridden('panel-timesheet'), isTrue);
      expect(bindings.isOverridden('neither-a-panel-nor-a-brush'), isFalse);

      bindings.setPanelActions(panelActionsOf(entries));
      expect(
        bindings.activatorsFor('panel-timesheet').single.trigger,
        k,
      );
    });
  });

  group('a key and its menu row', () {
    final pressed = <String>[];
    List<PanelFlyoutEntry> menu() => [
      PanelFlyoutItem(
        keyValue: 'open',
        label: 'Open',
        shortcuts: const ['open'],
        onSelected: () => pressed.add('open'),
      ),
      const PanelFlyoutDivider(),
      PanelFlyoutItem(
        keyValue: 'dim',
        label: 'Dim',
        shortcuts: const ['dim'],
        enabled: false,
        onSelected: () => pressed.add('dim'),
      ),
      PanelFlyoutItem(
        keyValue: 'more',
        label: 'More',
        submenuBuilder: () => [
          PanelFlyoutItem(
            keyValue: 'under',
            label: 'Under',
            shortcuts: const ['under'],
            onSelected: () => pressed.add('under'),
          ),
        ],
      ),
    ];
    setUp(pressed.clear);

    test('the rows are the menu\'s, a second level\'s after the row that '
        'opens it', () {
      expect(flyoutRowsOf(menu()).map((row) => row.keyValue), [
        'open',
        'dim',
        'more',
        'under',
      ]);
    });

    test('a key runs the row that names its action — one level down too', () {
      pressFlyoutRow(flyoutRowsOf(menu()), 'open');
      pressFlyoutRow(flyoutRowsOf(menu()), 'under');
      expect(pressed, ['open', 'under']);
    });

    test('⛔a row the menu would not let be pressed is not pressed by key, '
        'and an action no row names presses nothing', () {
      pressFlyoutRow(flyoutRowsOf(menu()), 'dim');
      pressFlyoutRow(flyoutRowsOf(menu()), 'no-such-action');
      expect(pressed, isEmpty);
    });
  });

  group('the shortcut window', () {
    // The column of places holds each shelf once
    // (the-shortcut-window-reads-like-the-pros-Q4 a); picked, Panels lists
    // the registry's rows and the workspace's under it together. ↩️Searched
    // for 「panels」, the list held ONE heading over both.
    testWidgets('lists the panels on ONE shelf: the registry\'s, then the '
        'workspace\'s', (tester) async {
      final bindings = EditorShortcutBindings()
        ..setPanelActions(
          panelActionsOf(const [
            (
              tabId: 'timesheet',
              label: 'Timesheet',
              icon: Icons.table_chart_outlined,
              visible: true,
            ),
          ]),
        );
      addTearDown(bindings.dispose);
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ShortcutSettingsDialog(bindings: bindings)),
        ),
      );
      // A drag started on a shelf of the column is that shelf's
      // (control_press_claim.dart): the wheel turns it.
      final column = find.byKey(const ValueKey<String>('shortcut-place-list'));
      final panels = find.byKey(
        ValueKey<String>('shortcut-shelf-pick-${ShortcutShelf.panels.name}'),
      );
      for (var turn = 0; panels.evaluate().isEmpty && turn < 40; turn += 1) {
        tester.binding.handlePointerEvent(
          PointerScrollEvent(
            position: tester.getCenter(column),
            scrollDelta: const Offset(0, 40),
          ),
        );
        await tester.pump();
      }
      await tester.ensureVisible(panels);
      await tester.pump();
      await tester.tap(panels);
      await tester.pump();

      final rows = [
        for (final child
            in (tester
                        .widget<ListView>(
                          find.byKey(
                            const ValueKey<String>('shortcut-action-list'),
                          ),
                        )
                        .childrenDelegate
                    as SliverChildListDelegate)
                .children)
          if (child.key case ValueKey<String>(:final value)
              when value.startsWith('shortcut-row-'))
            value.substring('shortcut-row-'.length),
      ];
      expect(rows, [
        for (final row in bindings.definitions)
          if (row.shelf == ShortcutShelf.panels) row.id,
      ]);
      expect(
        rows,
        containsAllInOrder([
          EditorActionIds.toolRailOnRight,
          EditorActionIds.regionOnTop,
          EditorActionIds.brushValuesOnStrip,
          EditorActionIds.railToolsOnly,
          EditorActionIds.resetLayout,
          'panel-timesheet',
        ]),
      );
      expect(rows.last, 'panel-timesheet');
    });
  });

  group('the strip', () {
    testWidgets('🚨every menu action has its row, and every row that runs '
        'something names an action — but the rows that are data', (
      tester,
    ) async {
      await pumpApp(tester);
      final rows = strip(tester).menuRows(stripContext(tester));
      final named = {for (final row in rows) ...row.shortcuts};

      // Each action of the registry, and each panel the workspace told of.
      final live = [
        for (final definition in appShortcuts(tester).definitions)
          if (definition.menuRow && onTheStrip(definition)) definition.id,
      ];
      expect(live.where(isPanelActionId), isNotEmpty, reason: '⛔premise');
      expect(live.toSet().difference(named), isEmpty);
      expect(named.difference(live.toSet()), isEmpty);

      // The converse: a row with something to run and no action.
      final silent = [
        for (final row in rows)
          if (row.shortcuts.isEmpty &&
              row.onSelected != null &&
              row.submenuBuilder == null)
            row.keyValue,
      ];
      // ⚠️Not yet an action: a recent project is data, not a command — what
      // shape its action takes is asked when its round comes.
      expect(
        silent.where((key) => !key.startsWith('menu-recent-')),
        isEmpty,
      );
    });

    testWidgets('🗣️I-103-Q2: on a desktop the window\'s full screen is a row '
        'and an action — its key asks the window, its mark is what the '
        'window said', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final asked = <Object?>[];
      messenger.setMockMethodCallHandler(WindowFullScreen.channel, (
        call,
      ) async {
        asked.add(call.arguments);
        return null;
      });
      addTearDown(
        () =>
            messenger.setMockMethodCallHandler(WindowFullScreen.channel, null),
      );
      debugSettingsFileWrite = (_, _) async {};
      addTearDown(() => debugSettingsFileWrite = null);
      final folder = Directory.systemTemp.createTempSync('window');
      deleteAfterSessionEnds(folder);
      Future<void> windowSays(bool on) => messenger.handlePlatformMessage(
        WindowFullScreen.channel.name,
        WindowFullScreen.channel.codec.encodeMethodCall(
          MethodCall(WindowFullScreen.changedMethod, on),
        ),
        (_) {},
      );
      // The window as a run starts it, for whatever runs next.
      addTearDown(() async {
        if (WindowFullScreen.on.value) {
          await windowSays(false);
        }
      });

      await tester.runAsync(
        () => WindowFullScreen.restore(
          AppWindowStore(filePath: '${folder.path}/window.json'),
        ),
      );
      await pumpApp(tester);
      expect(
        appShortcuts(tester).definitions.map((action) => action.id),
        contains(EditorActionIds.fullScreen),
      );
      expect(fullScreenRow(tester)?.checked, isFalse);
      await pressKeyOf(tester, EditorActionIds.fullScreen);
      expect(asked, [true]);
      expect(
        fullScreenRow(tester)?.checked,
        isFalse,
        reason: 'asked; the window has not gone',
      );
      await windowSays(true);
      expect(fullScreenRow(tester)?.checked, isTrue);
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
      expect(asked, [true, false], reason: 'from full screen, back');
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('⛔on a tablet the window\'s full screen is neither a row nor '
        'an action', (tester) async {
      await pumpApp(tester);
      expect(fullScreenRow(tester), isNull);
      expect(
        appShortcuts(tester).definitions.map((action) => action.id),
        isNot(contains(EditorActionIds.fullScreen)),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a row wears its action\'s name and key', (tester) async {
      await pumpApp(tester);
      appShortcuts(tester).setActivators(EditorActionIds.preferences, const [
        SingleActivator(k, control: true),
      ]);
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('top-strip-settings-button')),
      );
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey<String>('menu-edit-preferences'));
      expect(
        find.descendant(of: row, matching: find.text('Preferences')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('Ctrl+K')),
        findsOneWidget,
      );
    });

    testWidgets('a key opens the window its row opens', (tester) async {
      await pumpApp(tester);
      final window = find.byKey(const ValueKey<String>('preferences-dialog'));
      expect(window, findsNothing);
      await pressKeyOf(tester, EditorActionIds.preferences);
      expect(window, findsOneWidget);
    });

    testWidgets('a project setting\'s key opens the window its row opens, '
        'one level in — and is called by that window, not by the value the '
        'row wears', (tester) async {
      await pumpApp(tester);
      for (final (action, window) in const [
        (EditorActionIds.projectFrameRate, 'project-fps-dialog'),
        (EditorActionIds.projectAudioRate, 'project-audio-rate-dialog'),
        (EditorActionIds.projectCameraSize, 'camera-size-dialog'),
        (EditorActionIds.projectPlaybackMode, 'playback-mode-dialog'),
      ]) {
        final opened = find.byKey(ValueKey<String>(window));
        expect(opened, findsNothing, reason: '⛔premise: $action');
        await pressKeyOf(tester, action);
        expect(opened, findsOneWidget, reason: action);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        appShortcuts(tester).resetAction(action);
      }
      expect(
        editorActionLabel(EditorActionIds.projectFrameRate),
        'Project frame rate',
      );
    });

    testWidgets('a key flips what its checked row flips, and back', (
      tester,
    ) async {
      await pumpApp(tester);
      final menu = strip(tester).panelsMenu;
      expect(menu.canMoveToolRail, isTrue, reason: '⛔premise');
      final before = menu.toolRailOnRight;
      await pressKeyOf(tester, EditorActionIds.toolRailOnRight);
      expect(menu.toolRailOnRight, !before);
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
      expect(menu.toolRailOnRight, before);
    });

    testWidgets('🗣️I-223-Q3: a key turns the project\'s S-rows switch as its '
        'row does, one level in, and back', (tester) async {
      await pumpApp(tester);
      final settings = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session
          .projectSettings;
      expect(settings.seLinesRead, isTrue, reason: '⛔premise: the default');
      await pressKeyOf(tester, EditorActionIds.projectSeLinesRead);
      expect(settings.seLinesRead, isFalse);
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
      expect(settings.seLinesRead, isTrue);
    });

    testWidgets('a panel\'s key shows and hides the panel', (tester) async {
      await pumpApp(tester);
      final menu = strip(tester).panelsMenu;
      final panel = menu.entries.first;
      bool shown() => menu.entries
          .firstWhere((entry) => entry.tabId == panel.tabId)
          .visible;
      await pressKeyOf(tester, panelActionId(panel.tabId));
      expect(shown(), !panel.visible);
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
      expect(shown(), panel.visible);
    });

    testWidgets('a key makes what its row makes: a new project, in a tab of '
        'its own', (tester) async {
      await pumpApp(tester);
      final projects = strip(tester).projects;
      final before = projects.sessions.length;
      await pressKeyOf(tester, EditorActionIds.fileNew);
      expect(projects.sessions.length, before + 1);
    });

    testWidgets('⛔a row that is dim does nothing by key either', (
      tester,
    ) async {
      await pumpApp(tester);
      final row = strip(tester)
          .menuRows(stripContext(tester))
          .singleWhere(
            (row) =>
                row.shortcuts.contains(EditorActionIds.fileBackUpFailedCopy),
          );
      expect(row.enabled, isFalse, reason: '⛔premise: no save has failed');
      await pressKeyOf(tester, EditorActionIds.fileBackUpFailedCopy);
      expect(find.byType(AppWindow), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
