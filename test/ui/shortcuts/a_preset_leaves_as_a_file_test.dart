import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/app_support_path.dart'
    show appSettingsFilePath;
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_file_import.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_dialog.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_store.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';

/// I-142 (유저 2026-10-29): 「키보드 단축키 내보내기 등 … 임포트도 물론」,
/// by the preset (I-142-Q4: 「프리셋 하나」) from its own row (I-142-Q1:
/// 「주인 자리에서 내보내고, 읽기는 「파일 열기」 하나」). What comes back in
/// is a new preset of the user's, which comes into use — I-107-Q1's
/// 「가져올땐 새 프리셋으로서 등록」, as a program's files are.
void main() {
  late EditorShortcutBindings bindings;
  late EditorShortcutBindings elsewhere;

  setUp(() {
    bindings = EditorShortcutBindings();
    elsewhere = EditorShortcutBindings();
  });
  tearDown(() {
    bindings.dispose();
    elsewhere.dispose();
  });

  const f9 = SingleActivator(LogicalKeyboardKey.f9);
  const f2 = SingleActivator(LogicalKeyboardKey.f2);

  /// [actionId]'s live keys as the window writes them on a PC.
  List<String> keysOf(String actionId, EditorShortcutBindings held) => [
    for (final key in held.activatorsFor(actionId))
      singleActivatorLabel(key, TargetPlatform.windows),
  ];

  /// [preset] of [bindings] as its row writes it, under [name].
  String fileOf(ShortcutLayout preset, String name) =>
      shortcutPresetSettingsFile(
        preset,
        name: name,
        keys: bindings.keysOf(preset),
      );

  /// [file] handed to [into] as a preset file of it — what it said.
  Future<List<String>> bring(EditorShortcutBindings into, String file) =>
      shortcutPresetShelf(into).take(readSettingsFile(file)!);

  group('the file', () {
    test('⛔fixture premise: what the TVPaint preset holds', () {
      bindings.setPreset(ShortcutPreset.tvpaint);
      expect(keysOf(EditorActionIds.undo, bindings), ['Ctrl+Z', 'U']);
      expect(keysOf(EditorActionIds.cutNew, bindings), isNot(['F9']));
      expect(keysOf(EditorActionIds.cutNew, elsewhere), isNot(['F9']));
    });

    test('a preset the app ships leaves as the user has it — what was '
        'recorded over it along — and comes back a new preset of the '
        'user\'s, in use', () async {
      bindings
        ..setPreset(ShortcutPreset.tvpaint)
        ..setActivators(EditorActionIds.cutNew, const [f9])
        ..setPreset(ShortcutPreset.anicel);

      await bring(elsewhere, fileOf(ShortcutPreset.tvpaint, 'TVPaint'));

      final brought = elsewhere.userPresets;
      expect(brought, hasLength(1));
      expect(elsewhere.preset, brought.single);
      expect((brought.single.name, brought.single.base), (
        'TVPaint',
        ShortcutPreset.tvpaint,
      ));
      expect(keysOf(EditorActionIds.cutNew, elsewhere), ['F9']);
      expect(keysOf(EditorActionIds.undo, elsewhere), ['Ctrl+Z', 'U']);
      expect(
        elsewhere.isOverridden(EditorActionIds.cutNew),
        isFalse,
        reason: 'F9 is a key it was made with',
      );
    });

    test('a preset of the user\'s leaves whole — what it was made with and '
        'what was recorded under it', () async {
      bindings
        ..setPreset(ShortcutPreset.tvpaint)
        ..setActivators(EditorActionIds.cutNew, const [f9]);
      final mine = bindings.duplicatePreset(bindings.preset, 'Mine');
      bindings.setActivators(EditorActionIds.undo, const [f2]);

      await bring(elsewhere, fileOf(mine, 'Mine'));

      expect(elsewhere.preset.base, ShortcutPreset.tvpaint);
      expect(keysOf(EditorActionIds.cutNew, elsewhere), ['F9']);
      expect(keysOf(EditorActionIds.undo, elsewhere), ['F2']);
    });

    test('brought in twice, it is two presets — never the id of one still '
        'on the list', () async {
      final mine = bindings.duplicatePreset(ShortcutPreset.tvpaint, 'Mine');
      final file = fileOf(mine, 'Mine');

      await bring(elsewhere, file);
      await bring(elsewhere, file);
      await bring(bindings, file);

      expect([for (final preset in elsewhere.userPresets) preset.name], [
        'Mine',
        'Mine',
      ]);
      for (final held in [elsewhere, bindings]) {
        expect({for (final preset in held.userPresets) preset.id}, hasLength(2));
      }
    });

    test('it is the shortcut store\'s own document, under the name of the '
        'store\'s file', () {
      expect(
        appSettingsFilePath(ShortcutSettingsStore.fileName),
        ShortcutSettingsStore.defaultShortcutSettingsFilePath(),
      );
      final documents = readSettingsFile(
        fileOf(ShortcutPreset.anicel, 'Anicel'),
      )!.documents;
      expect(documents.keys, [ShortcutSettingsStore.fileName]);
      expect(documents.values.single['version'], ShortcutSettingsStore.version);
    });

    test('an action this build does not know is left out, as the store '
        'leaves it out of its own file', () async {
      final file = encodeSettingsFile({
        ShortcutSettingsStore.fileName: {
          'version': ShortcutSettingsStore.version,
          'presets': [
            {
              'id': 'user-9',
              'name': 'From later',
              'base': ShortcutPreset.tvpaint.name,
              'keys': {
                'anActionNotYetShipped': [singleActivatorToJson(f9)],
                EditorActionIds.cutNew: [singleActivatorToJson(f2)],
              },
            },
          ],
        },
      });

      await bring(elsewhere, file);

      final brought = elsewhere.userPresets.single;
      expect(brought.ownKeys.keys, [EditorActionIds.cutNew]);
      expect(keysOf(EditorActionIds.cutNew, elsewhere), ['F2']);
    });
  });

  group('on a device whose command key is the other one (I-142-Q8: 「기기가 '
      '바뀌면 Ctrl 과 ⌘ 를 바꿔 읽는다」)', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    const k = LogicalKeyboardKey.keyK;

    /// [pressed] recorded on [from] and its file opened on [to] — the
    /// key it comes back as there.
    Future<SingleActivator> carried(
      SingleActivator pressed, {
      required TargetPlatform from,
      required TargetPlatform to,
    }) async {
      debugDefaultTargetPlatformOverride = from;
      bindings.setActivators(EditorActionIds.cutNew, [pressed]);
      final file = fileOf(bindings.preset, 'Mine');
      debugDefaultTargetPlatformOverride = to;
      await bring(elsewhere, file);
      return elsewhere.activatorsFor(EditorActionIds.cutNew).single;
    }

    /// What [key] holds, in a shape a matcher compares.
    List<Object?> held(SingleActivator key) => [
      key.trigger,
      key.control,
      key.shift,
      key.alt,
      key.meta,
    ];

    test('a Ctrl recorded on a PC is ⌘ on a Mac — and a ⌘ recorded on an '
        'iPad is Ctrl on Android', () async {
      expect(
        held(
          await carried(
            const SingleActivator(k, control: true, shift: true, alt: true),
            from: TargetPlatform.windows,
            to: TargetPlatform.macOS,
          ),
        ),
        held(const SingleActivator(k, meta: true, shift: true, alt: true)),
      );
      expect(
        held(
          await carried(
            const SingleActivator(k, meta: true),
            from: TargetPlatform.iOS,
            to: TargetPlatform.android,
          ),
        ),
        held(const SingleActivator(k, control: true)),
      );
    });

    test('a ⌘ recorded on a PC — its Windows key — is Ctrl on a Mac', () async {
      expect(
        held(
          await carried(
            const SingleActivator(k, meta: true),
            from: TargetPlatform.linux,
            to: TargetPlatform.iOS,
          ),
        ),
        held(const SingleActivator(k, control: true)),
      );
    });

    test('between two devices with one command key, a key is as '
        'pressed', () async {
      for (final (from, to, pressed) in [
        (
          TargetPlatform.windows,
          TargetPlatform.android,
          const SingleActivator(k, control: true),
        ),
        (
          TargetPlatform.macOS,
          TargetPlatform.iOS,
          const SingleActivator(k, meta: true),
        ),
        (TargetPlatform.windows, TargetPlatform.macOS, f9),
      ]) {
        expect(
          held(await carried(pressed, from: from, to: to)),
          held(pressed),
          reason: '$from → $to',
        );
      }
    });

    test('a shortcut document that names no command key is read as '
        'pressed', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await bring(
        elsewhere,
        encodeSettingsFile({
          ShortcutSettingsStore.fileName: {
            'version': ShortcutSettingsStore.version,
            'presets': [
              {
                'id': 'user-1',
                'name': 'Unsaid',
                'base': ShortcutPreset.tvpaint.name,
                'keys': {
                  EditorActionIds.cutNew: [
                    singleActivatorToJson(
                      const SingleActivator(k, control: true),
                    ),
                  ],
                },
              },
            ],
          },
        }),
      );

      expect(
        held(elsewhere.activatorsFor(EditorActionIds.cutNew).single),
        held(const SingleActivator(k, control: true)),
      );
    });

    test('the shortcut store\'s own file reads by the same law — what the '
        'whole-settings file carries', () async {
      final directory = Directory.systemTemp.createTempSync('qa_command_');
      deleteAfterSessionEnds(directory);
      final path = '${directory.path}/overrides.json';
      EditorShortcutBindings saving() {
        final opened = EditorShortcutBindings(
          store: ShortcutSettingsStore(filePath: path),
        );
        addTearDown(opened.dispose);
        return opened;
      }

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final saved = saving()
        ..setActivators(
          EditorActionIds.cutNew,
          const [SingleActivator(k, control: true)],
        );
      saved
        ..duplicatePreset(saved.preset, 'Mine')
        ..setActivators(
          EditorActionIds.undo,
          const [SingleActivator(k, control: true, shift: true)],
        );
      await saved.pendingPersist;
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final again = saving();
      await again.restore();

      expect(
        held(again.activatorsFor(EditorActionIds.undo).single),
        held(const SingleActivator(k, meta: true, shift: true)),
        reason: 'recorded under the user\'s preset',
      );
      again.setPreset(again.userPresets.single.base);
      expect(
        held(again.activatorsFor(EditorActionIds.cutNew).single),
        held(const SingleActivator(k, meta: true)),
        reason: 'recorded under the preset the app ships',
      );
    });
  });

  group('a preset file', () {
    test('says a line for each preset it brought, the last in use', () async {
      final mine = bindings.duplicatePreset(ShortcutPreset.tvpaint, 'Mine');

      expect(await bring(elsewhere, fileOf(mine, 'Mine')), [
        AppText.strings.shortcutPresetBrought('Mine'),
      ]);
      expect(elsewhere.preset, elsewhere.userPresets.single);
    });

    test('one that holds no preset this build reads brings nothing', () async {
      final written = readSettingsFile(
        fileOf(ShortcutPreset.anicel, 'Anicel'),
      )!.documents.values.single;
      String withDocument(Map<String, dynamic> document) =>
          encodeSettingsFile({ShortcutSettingsStore.fileName: document});

      for (final file in [
        encodeSettingsFile({}),
        withDocument({
          ...written,
          'version': ShortcutSettingsStore.version + 1,
        }),
        withDocument({...written, 'presets': []}),
        withDocument({...written, 'presets': 'x'}),
      ]) {
        expect(await bring(elsewhere, file), isEmpty);
      }
      expect(elsewhere.userPresets, isEmpty);
      expect(
        await bring(elsewhere, withDocument(written)),
        [AppText.strings.shortcutPresetBrought('Anicel')],
        reason: '⛔전제: the document as it was written is read',
      );
    });
  });

  group('a row\'s export', () {
    late Directory folder;

    setUp(() => folder = Directory.systemTemp.createTempSync('qa_preset_'));
    tearDown(() {
      FolderPicker.debugOperatingSystem = null;
      FolderPicker.debugSaveDestinationPicker = null;
      deleteTempQuietly(folder);
    });

    Finder byKey(String key) => find.byKey(ValueKey<String>(key));

    testWidgets('asks where under the row\'s name, writes the file 「파일 '
        '열기」 reads back, and says so — the row\'s preset, not the one in '
        'use', (tester) async {
      FolderPicker.debugOperatingSystem = 'windows';
      final asked = <String>[];
      FolderPicker.debugSaveDestinationPicker = ({
        required String suggestedName,
        String? initialDirectory,
      }) async {
        asked.add(suggestedName);
        return FolderGrant.granted(
          path: '${folder.path}/$suggestedName',
          kind: GrantKind.file,
        );
      };
      bindings
        ..setPreset(ShortcutPreset.tvpaint)
        ..setActivators(EditorActionIds.cutNew, const [f9])
        ..setPreset(ShortcutPreset.anicel);
      final shown = AppText.strings.shortcutPresetName(
        ShortcutPreset.tvpaint.name,
        ShortcutPreset.tvpaint.label,
      );
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ShortcutSettingsDialog(bindings: bindings)),
        ),
      );
      await tester.pump();

      await tester.tap(byKey('shortcut-preset'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('shortcut-preset-tvpaint-export'));
      final notice = find.byType(AppConfirmDialog);
      await settleAsync(
        tester,
        () => notice.evaluate().isNotEmpty,
        everyFrame: tester.pump,
      );

      final named = '$shown (${AppText.strings.presetKindShortcuts})';
      expect(asked, ['$named.$anicelPresetExtension']);
      await bring(
        elsewhere,
        File('${folder.path}/${asked.single}').readAsStringSync(),
      );
      expect(elsewhere.userPresets.single.name, shown);
      expect(keysOf(EditorActionIds.cutNew, elsewhere), ['F9']);
      expect(bindings.preset, ShortcutPreset.anicel);
      expect(
        tester.widget<AppConfirmDialog>(notice).message,
        AppText.strings.settingsExported(named),
      );
    });
  });
}
