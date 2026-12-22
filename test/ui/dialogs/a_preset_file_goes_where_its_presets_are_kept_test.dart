import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/models/fx_preset.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_color_preset.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/color_palette_file_service.dart';
import 'package:anicel/src/services/fx_preset_library.dart';
import 'package:anicel/src/services/layer_color_preset_library.dart';
import 'package:anicel/src/services/persistence/file_type_groups.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:anicel/src/services/preset_file.dart';
import 'package:anicel/src/services/sheet_form_library.dart';
import 'package:anicel/src/services/sheet_form_library_service.dart';
import 'package:anicel/src/ui/color/palette_file_import.dart';
import 'package:anicel/src/ui/dialogs/fx_preset_window.dart';
import 'package:anicel/src/ui/dialogs/layer_color_preset_window.dart';
import 'package:anicel/src/ui/dialogs/preset_file_doors.dart';
import 'package:anicel/src/ui/dialogs/sheet_form_doors.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_file_import.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_store.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_company_paper.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️one-file-type-for-every-preset (유저 2026-12-20, 📨-Q1 = `preset`):
/// ONE FILE TYPE FOR EVERY PRESET — a palette, a shortcut preset, a company
/// paper, an fx preset, a row's two colours. The name says only that the file holds presets; what
/// it holds says where each goes, whichever door it came in by.
void main() {
  late Directory room;
  late ValueNotifier<ColorPaletteState> palettes;
  late EditorShortcutBindings bindings;
  late SheetFormLibrary papers;
  late FxPresetLibrary fxPresets;
  late LayerColorPresetLibrary layerColors;
  late List<PresetShelf> shelves;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_preset_file_');
    palettes = ValueNotifier(ColorPaletteState.starter('Mine'));
    bindings = EditorShortcutBindings();
    papers = SheetFormLibrary(
      service: SheetFormLibraryService(directoryPath: '${room.path}/forms'),
    );
    fxPresets = FxPresetLibrary(filePath: '${room.path}/fx_presets.json');
    layerColors = LayerColorPresetLibrary(
      filePath: '${room.path}/layer_color_presets.json',
    );
    shelves = [
      paletteShelf(palettes, (after) => palettes.value = after),
      shortcutPresetShelf(bindings),
      sheetFormShelf(papers),
      fxPresetShelf(fxPresets),
      layerColorPresetShelf(layerColors),
    ];
  });
  tearDown(() {
    palettes.dispose();
    bindings.dispose();
    papers.dispose();
    fxPresets.dispose();
    layerColors.dispose();
    deleteTempQuietly(room);
  });

  final skin = NamedPalette(
    id: 'p1',
    name: 'Skin',
    slots: NamedPalette.placed(const [PaletteColor(0xFFE53935)]),
  );
  final lines = FxPreset(
    id: 'a',
    name: '線画抜き',
    effects: [
      LayerEffect.defaults(
        id: const EffectId('fx-key'),
        kind: EffectKind.colorKey,
      ),
    ],
  );
  const shadow = LayerColorPreset(
    id: 'b',
    name: '그림자',
    color: LayerColor(main: 0xFF1030C0, sub: 0xFFD0E0FF),
  );
  final paper = aCompanyPaper.form;
  final picture = Uint8List.fromList([1, 2, 3, 4]);

  late final files = {
    ColorPaletteFileService.fileName: paletteSettingsFile(skin),
    ShortcutSettingsStore.fileName: shortcutPresetSettingsFile(
      ShortcutPreset.tvpaint,
      name: 'My keys',
      keys: const {},
    ),
    SheetFormLibraryService.indexEntry: sheetFormSettingsFile(paper, picture),
    FxPresetLibrary.fileName: fxPresets.settingsFileOf(lines),
    LayerColorPresetLibrary.fileName: layerColors.settingsFileOf(shadow),
  };

  /// The one file holding what each of [texts] holds.
  String together(Iterable<String> texts) {
    final read = [for (final text in texts) readSettingsFile(text)!];
    return encodeSettingsFile(
      {for (final file in read) ...file.documents},
      files: {for (final file in read) ...file.files},
    );
  }

  Uint8List bytesOf(String text) => Uint8List.fromList(utf8.encode(text));

  Future<String> bring(String text, {String name = 'In.anipreset'}) =>
      bringPresetFile(shelves, name, bytesOf(text));

  /// What each shelf holds, by name.
  List<List<String>> held() => [
    [for (final palette in palettes.value.palettes) palette.name],
    [for (final preset in bindings.userPresets) preset.name],
    [for (final form in papers.forms) form.name],
    [for (final preset in fxPresets.presets) preset.name],
    [for (final preset in layerColors.presets) preset.name],
  ];

  test('each kind goes to its own, and the line says which it was', () async {
    final strings = AppText.strings;
    expect(
      await bring(files.values.elementAt(0)),
      strings.paletteBrought('Skin'),
    );
    expect(held(), [
      ['Skin', 'Mine'],
      <String>[],
      <String>[],
      <String>[],
      <String>[],
    ]);
    expect(
      await bring(files.values.elementAt(1)),
      strings.shortcutPresetBrought('My keys'),
    );
    expect(
      await bring(files.values.elementAt(2)),
      strings.sheetFormBrought(paper.name),
    );
    expect(
      await bring(files.values.elementAt(3)),
      strings.fxPresetBrought('線画抜き'),
    );
    expect(
      await bring(files.values.elementAt(4)),
      strings.layerColorPresetBrought('그림자'),
    );
    expect(held(), [
      ['Skin', 'Mine'],
      ['My keys'],
      [paper.name],
      ['線画抜き'],
      ['그림자'],
    ]);
    expect(layerColors.presets.single.color, shadow.color);
    expect(await papers.pictureOf(papers.forms.single), picture);
    expect(fxPresets.presets.single.effects, lines.effects);
    expect(
      {
        strings.paletteBrought('X'),
        strings.shortcutPresetBrought('X'),
        strings.sheetFormBrought('X'),
        strings.fxPresetBrought('X'),
        strings.layerColorPresetBrought('X'),
      },
      hasLength(5),
      reason: 'no two kinds are said alike: it is how a person knows where '
          'a file from anywhere went',
    );
  });

  test('a file of several goes to each, a line for each', () async {
    final said = await bring(together(files.values));

    expect(said.split('\n'), hasLength(5));
    expect(held(), [
      ['Skin', 'Mine'],
      ['My keys'],
      [paper.name],
      ['線画抜き'],
      ['그림자'],
    ]);
  });

  test('🚨what this build reads as no preset is said, and the rest still '
      'comes in — nothing is left out in silence', () async {
    final strings = AppText.strings;
    final unread = strings.presetsUnread('In.anipreset');
    final known = readSettingsFile(
      files[FxPresetLibrary.fileName]!,
    )!.documents;

    expect(
      await bring(
        encodeSettingsFile({
          ...known,
          'a_kind_of_later.json': {'version': 1},
        }),
      ),
      '${strings.fxPresetBrought('線画抜き')}\n$unread',
    );
    for (final (document, name) in [
      (
        {...known.values.single, 'version': FxPresetLibrary.version + 1},
        'a later store wrote it',
      ),
      ({...known.values.single, 'presets': <Object?>[]}, 'it holds none'),
      ({...known.values.single, 'presets': 'x'}, 'it is no list'),
    ]) {
      expect(
        await bring(encodeSettingsFile({FxPresetLibrary.fileName: document})),
        unread,
        reason: name,
      );
    }
    expect(await bring(encodeSettingsFile(const {})), unread);
    expect(
      await bring(
        encodeSettingsFile(
          readSettingsFile(files.values.elementAt(2))!.documents,
        ),
      ),
      unread,
      reason: 'a paper without its picture',
    );
    expect(fxPresets.presets, hasLength(1));
    expect(papers.forms, isEmpty);
  });

  test('a file that is none is named, and changes nothing', () async {
    final before = held();
    for (final bytes in [
      bytesOf('not json'),
      bytesOf('[1]'),
      bytesOf(jsonEncode({'anicelSettings': settingsFileVersion + 1})),
      // 1.0.1's own fx preset file before it was out, read by nothing.
      bytesOf(jsonEncode({'anicelFxPreset': 1, 'preset': lines.toJson()})),
      Uint8List.fromList([0xFF, 0xFE, 0x00]),
    ]) {
      expect(
        await bringPresetFile(shelves, 'Broken.anipreset', bytes),
        AppText.strings.imUnreadable('Broken.anipreset'),
      );
    }
    expect(held(), before);
  });

  group('a file 1.0.0 wrote still comes in', () {
    test('a palette and a shortcut preset, whose files are the same '
        'inside', () {
      for (final name in ['Skin.anipalette', 'Mine.ANISHORTCUT']) {
        expect(openedAs(name), OpenedAs.preset, reason: name);
      }
    });

    /// A paper as 1.0.0 wrote it: a head of its own, the picture beside it.
    Map<String, Object?> paperOf100() => {
      'anicelSheetForm': 1,
      'form': paper.toJson(),
      'picture': base64Encode(picture),
    };

    test('a paper, whose file had a head of its own', () async {
      expect(openedAs('OO 스튜디오.anisheet'), OpenedAs.preset);
      expect(
        await bring(jsonEncode(paperOf100()), name: 'OO 스튜디오.anisheet'),
        AppText.strings.sheetFormBrought(paper.name),
      );
      expect(await papers.pictureOf(papers.forms.single), picture);
    });

    test('one that is damaged is named', () async {
      for (final broken in [
        {...paperOf100(), 'form': 7},
        {...paperOf100(), 'picture': 7},
        {...paperOf100(), 'picture': '%%%'},
        {...paperOf100()}..remove('picture'),
        {...paperOf100(), 'anicelSheetForm': 2},
      ]) {
        expect(
          await bring(jsonEncode(broken), name: 'Broken.anisheet'),
          AppText.strings.imUnreadable('Broken.anisheet'),
        );
      }
      expect(papers.forms, isEmpty);
    });
  });

  test('a kind is known by the name its store keeps it under', () {
    expect(
      FxPresetLibrary.defaultFilePath(),
      endsWith(FxPresetLibrary.fileName),
    );
    expect(
      LayerColorPresetLibrary.defaultFilePath(),
      endsWith(LayerColorPresetLibrary.fileName),
    );
    expect(
      '${SheetFormLibraryService.defaultDirectoryPath()}/index.json',
      endsWith(SheetFormLibraryService.indexEntry),
    );
    expect({for (final shelf in shelves) shelf.document}, files.keys.toSet());
    for (final MapEntry(key: document, value: text) in files.entries) {
      expect(readSettingsFile(text)!.documents.keys, [document]);
    }
  });

  test('every preset file opens as one — written under one name, read under '
      'four', () {
    expect(presetFileExtensions, [
      'anipreset',
      'anipalette',
      'anishortcut',
      'anisheet',
    ]);
    expect(openableExtensions, containsAll(presetFileExtensions));
    expect(FileTypeGroups.anicelPreset.extensions, ['anipreset']);
    expect(openedAs('線画抜き.anifxpreset'), isNull);
  });
}
