import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/models/brush_group.dart';
import 'package:anicel/src/models/brush_group_id.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/color_palette_file_service.dart';

/// One kind of file a settings room holds, as a public release saved it:
/// a new version's first launch copies the last one's room and reads it
/// (-Q1 「판마다 폴더」, 유저 12-09), so what a person made there has to
/// read the same in every build after.
///
/// ⛔ONE SAMPLER FOR EVERY KIND. The brush library had one of its own
/// (12-12), and the palette was the third family to need it (the project
/// is the first) — so the kinds are entries here, read by one loop.
final class PublicSettingsKind {
  const PublicSettingsKind({
    required this.name,
    required this.version,
    required this.write,
    required this.read,
  });

  /// The sample's name before `_v<version>.json` — its store's file name.
  final String name;

  /// The version this build writes it in.
  final int version;

  /// Writes a sample at the path its store would, and gives back the facts
  /// of what the save was handed — not of the file it wrote: read back out
  /// of the file, a reader that lost something would write down the loss
  /// as the truth.
  final Future<Map<String, Object?>> Function(String path) write;

  /// The facts of the file at the path, read the way the app reads it.
  ///
  /// ⚠️What a person would see lost, not the file's JSON: a later version
  /// writes the same things in other words, and a field it adds with a
  /// default would mark every public sample changed.
  final Future<Map<String, Object?>> Function(String path) read;
}

/// Every kind a public release leaves a sample of.
final List<PublicSettingsKind> publicSettingsKinds = [
  PublicSettingsKind(
    name: 'brush_presets',
    version: BrushPresetFileService.libraryVersion,
    write: (path) async {
      final library = _sampleBrushLibrary();
      await BrushPresetFileService(filePath: path).save(library);
      return _brushLibraryFactsOf(library);
    },
    read: (path) async => _brushLibraryFactsOf(
      await BrushPresetFileService(filePath: path).loadOrDefaults(),
    ),
  ),
  PublicSettingsKind(
    name: 'color_palette',
    version: ColorPaletteFileService.version,
    write: (path) async {
      final palettes = _samplePalettes();
      await ColorPaletteFileService(filePath: path).save(palettes);
      return _paletteFactsOf(palettes);
    },
    read: (path) async => _paletteFactsOf(
      await ColorPaletteFileService(filePath: path).loadOrDefaults(),
    ),
  ),
];

/// The samples of [kind] in [folder], oldest version first — none where it
/// is not. Beside each, as `<name>.facts.json`, what it held when it was
/// saved.
List<File> publicSettingsSamplesIn(String folder, PublicSettingsKind kind) {
  final directory = Directory(folder);
  if (!directory.existsSync()) {
    return const [];
  }
  final named = RegExp('^${RegExp.escape(kind.name)}_v\\d+\\.json\$');
  final samples = [
    for (final entry in directory.listSync())
      if (entry is File && named.hasMatch(entry.uri.pathSegments.last))
        entry,
  ];
  int version(File sample) => settingsVersionSavedIn(sample);
  return samples..sort((a, b) => version(a).compareTo(version(b)));
}

/// The version [sample] says it was saved in — read off the file, not its
/// name.
int settingsVersionSavedIn(File sample) =>
    (jsonDecode(sample.readAsStringSync()) as Map<String, dynamic>)['version']
        as int;

/// The facts [sample] was saved with.
File settingsFactsBeside(File sample) => File(
  '${sample.path.substring(0, sample.path.length - '.json'.length)}'
  '.facts.json',
);

/// Saves the sample of [kind] in THIS build's version into [folder] with
/// its facts, and gives back the sample.
Future<File> writePublicSettingsSample(
  String folder,
  PublicSettingsKind kind,
) async {
  final sample = File('$folder/${kind.name}_v${kind.version}.json');
  final facts = await kind.write(sample.path);
  final text = const JsonEncoder.withIndent('  ').convert(facts);
  settingsFactsBeside(sample).writeAsStringSync('$text\n');
  return sample;
}

/// A brush library's groups' names in order, and for each brush its name,
/// the group it sits in and how it draws.
Map<String, Object?> _brushLibraryFactsOf(BrushPresetLibraryData library) => {
  'groups': [for (final group in library.groups) group.name],
  'brushes': [
    for (final preset in library.presets)
      {
        'name': preset.name,
        'group': [
          for (final group in library.groups)
            if (group.id == preset.groupId) group.name,
        ].firstOrNull,
        'size': preset.settings.shape.size,
        'opacity': preset.settings.shape.opacity,
        'flow': preset.settings.shape.flow,
        'hardness': preset.settings.shape.hardness,
        'spacing': preset.settings.shape.spacing,
      },
  ],
};

/// Brushes someone made: two in groups of their own, one folded, and one
/// in the root — none of them a built-in, so a library read as the
/// defaults holds none of them.
BrushPresetLibraryData _sampleBrushLibrary() {
  const inks = BrushGroupId('public-inks');
  const paint = BrushGroupId('public-paint');
  return (
    groups: const [
      BrushGroup(id: inks, name: 'Inks'),
      BrushGroup(id: paint, name: 'Paint', collapsed: true),
    ],
    presets: [
      BrushPreset(
        id: const BrushPresetId('public-g-pen'),
        name: 'My G-pen',
        groupId: inks,
        settings: BrushSettings(
          size: 7.5,
          opacity: 0.75,
          flow: 0.5,
          hardness: 0.25,
          spacing: 0.125,
        ),
      ),
      BrushPreset(
        id: const BrushPresetId('public-wash'),
        name: 'Wash',
        groupId: paint,
        settings: BrushSettings(
          size: 48,
          opacity: 0.5,
          flow: 0.25,
          hardness: 0,
          spacing: 0.25,
        ),
      ),
      BrushPreset(
        id: const BrushPresetId('public-sketch'),
        name: 'Rough pencil',
        settings: BrushSettings(
          size: 3,
          opacity: 0.875,
          hardness: 0.5,
          spacing: 0.0625,
        ),
      ),
    ],
  );
}

/// Each palette's name, the colours it holds by their places — with their
/// names — whether it is locked or folded, and the palette shown.
Map<String, Object?> _paletteFactsOf(ColorPaletteState state) => {
  'palettes': [
    for (final palette in state.palettes)
      {
        'name': palette.name,
        'places': {
          for (final (place, colour) in palette.slots.indexed)
            if (colour != null) '$place': [colour.color, colour.name],
        },
        'locked': palette.locked,
        'folded': palette.folded,
      },
  ],
  'shown': state.defaultPalette.name,
};

/// Palettes someone made: colours at places of their choosing, some named,
/// one palette locked and one folded, and the second one shown — none of it
/// the starter palette a machine with none begins on.
ColorPaletteState _samplePalettes() {
  List<PaletteColor?> placed(Map<int, PaletteColor> colours) => [
    for (var place = 0; place < NamedPalette.slotCount; place++)
      colours[place],
  ];
  return ColorPaletteState(
    palettes: [
      NamedPalette(
        id: 'public-skin',
        name: 'Skin',
        slots: placed({
          0: const PaletteColor(0xFFE8B89A, name: 'base'),
          1: const PaletteColor(0xFFC98B6E, name: 'shadow'),
          7: const PaletteColor(0xFFF6D8C4),
        }),
        locked: true,
      ),
      NamedPalette(
        id: 'public-night',
        name: 'Night',
        slots: placed({
          2: const PaletteColor(0xFF1B2A49),
          29: const PaletteColor(0x80FFFFFF, name: 'mist'),
        }),
        folded: true,
      ),
    ],
    defaultId: 'public-night',
  );
}
