import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/models/brush_group.dart';
import 'package:anicel/src/models/brush_group_id.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';

/// The brush libraries in [folder], oldest version first — none where it is
/// not. A folder of the files public releases saved holds one library per
/// library version that went public, and beside it, as
/// `<name>.facts.json`, what it held when it was saved
/// ([brushLibraryFactsOf]).
List<File> publicBrushLibrariesIn(String folder) {
  final directory = Directory(folder);
  if (!directory.existsSync()) {
    return const [];
  }
  final samples = [
    for (final entry in directory.listSync())
      if (entry is File && _sampleName.hasMatch(entry.uri.pathSegments.last))
        entry,
  ];
  int version(File sample) => brushLibraryVersionSavedIn(sample);
  return samples..sort((a, b) => version(a).compareTo(version(b)));
}

final _sampleName = RegExp(r'^brush_presets_v\d+\.json$');

/// The library version [sample] says it was saved in — read off the file,
/// not its name.
int brushLibraryVersionSavedIn(File sample) =>
    (jsonDecode(sample.readAsStringSync()) as Map<String, dynamic>)['version']
        as int;

/// The facts [sample] was saved with.
File brushLibraryFactsBeside(File sample) => File(
  '${sample.path.substring(0, sample.path.length - '.json'.length)}'
  '.facts.json',
);

/// What a brush library holds that a later build must still read out of
/// it: its groups' names in order, and for each brush its name, the group
/// it sits in and how it draws.
///
/// ⚠️Names and what the brush draws with, not the library's JSON: a later
/// version writes the same brushes in other words, and a setting it adds
/// with a default would mark every public library changed. What a person
/// would see lost is what is held here.
Map<String, Object?> brushLibraryFactsOf(BrushPresetLibraryData library) => {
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

/// The facts of the library at [path], read the way the app loads one.
Future<Map<String, Object?>> brushLibraryFactsOfFile(String path) async =>
    brushLibraryFactsOf(
      await BrushPresetFileService(filePath: path).loadOrDefaults(),
    );

/// Saves the library sample of THIS build's library version into [folder]
/// with its facts, and gives back the sample.
///
/// The facts are taken from what the save is handed, not from the file it
/// wrote: read back out of the file, a reader that lost something would
/// write down the loss as the truth.
Future<File> writePublicBrushLibrary(String folder) async {
  final library = _sampleLibrary();
  final sample = File(
    '$folder/brush_presets_v${BrushPresetFileService.libraryVersion}.json',
  );
  await BrushPresetFileService(filePath: sample.path).save(library);
  final facts = const JsonEncoder.withIndent(
    '  ',
  ).convert(brushLibraryFactsOf(library));
  brushLibraryFactsBeside(sample).writeAsStringSync('$facts\n');
  return sample;
}

/// Brushes someone made: two in groups of their own, one folded, and one
/// in the root — none of them a built-in, so a library read as the
/// defaults holds none of them.
BrushPresetLibraryData _sampleLibrary() {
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
