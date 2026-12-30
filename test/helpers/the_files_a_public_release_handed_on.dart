import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/services/brush_hand_overlay.dart';
import 'package:anicel/src/services/brush_pack_file.dart';
import 'package:anicel/src/services/persistence/settings_file.dart';
import 'package:anicel/src/services/persistence/settings_room_file.dart';
import 'package:anicel/src/ui/import/settings_rows.dart';

import 'a_settings_file_a_public_release_saved.dart';
import 'project_scratch_folder.dart';
import 'public_settings_kind.dart';

/// Every kind of file a person hands on: to somebody else, or to the
/// machine they will have. The room is copied once, by the next version;
/// one of these is opened by whatever version it is given to, whenever.
///
/// ⚠️A preset file (`.anipreset`) has no sample of its own: it is the file
/// of every setting holding one store's document ([settingsFileVersion]),
/// read by the same reader (`readPresetFile`).
final List<PublicSettingsKind> publicHandedOnKinds = [
  _brushFile,
  _everySetting,
];

/// A brush file: its brushes as their hand left them, with their tips and
/// papers inside.
///
/// ⚠️A brush in it is written as the library writes one and says the PACK's
/// version, not the library's — so a change to how a brush is written that
/// raises the library's alone is seen here.
final _brushFile = PublicSettingsKind.handedOn(
  name: 'brushes',
  extension: anicelBrushExtension,
  versionWord: 'anicelBrushPack',
  version: brushPackVersion,
  write: (path) async {
    await File(path).writeAsString(
      encodeBrushPack(
        BrushPack(
          presets: _sampleBrushes,
          handSettings: {
            _inHand.id.value: brushHandOverlay(
              file: _inHand.settings,
              hand: _sampleHand,
              byName: (_) => false,
            ),
          },
        ),
      ),
    );
    return _brushesFactsOf([
      for (final brush in _sampleBrushes)
        if (identical(brush, _inHand))
          brush.copyWith(settings: _sampleHand)
        else
          brush,
    ]);
  },
  read: (path) async => _brushesFactsOf(
    brushesAsHanded(decodeBrushPack(await File(path).readAsString())),
  ),
);

/// The file of every setting (「설정 전부 내보내기」): the sample of each kind
/// the room lets out, in the one file — read as the import window reads it,
/// which offers a row only where this build reads what the file holds of
/// it ([SettingsRow.readsIn]).
final _everySetting = PublicSettingsKind.handedOn(
  name: 'every_setting',
  extension: anicelSettingsExtension,
  versionWord: 'anicelSettings',
  version: settingsFileVersion,
  write: (path) async {
    final room = await _aRoom();
    final facts = {
      for (final kind in _travelling)
        kind.entry: await kind.write('$room/${kind.entry}'),
      _leftAlone: 'at its defaults',
    };
    await File(path).writeAsString(
      await settingsFileOfTheRoom(
        travellingSettingsEntries,
        at: (entry) => '$room/$entry',
      ),
    );
    return facts;
  },
  read: (path) async {
    final file = readSettingsFile(await File(path).readAsString());
    if (file == null) {
      return const {'read': 'nothing'};
    }
    // What stood in the room the file came to, which it is to replace.
    final room = await _aRoom();
    await File('$room/$_leftAlone').writeAsString('{"version":1}');
    await putSettingsIntoTheRoom(
      file,
      [
        for (final row in settingsRows)
          if (row.heldBy(file) && row.readsIn(file)) ...row.entries,
      ],
      at: (entry) => '$room/$entry',
    );
    return {
      // A kind the room gained since holds nothing of the file's to read.
      for (final kind in _travelling)
        if (_holds(file, kind))
          kind.entry: await kind.read('$room/${kind.entry}'),
      _leftAlone: await File('$room/$_leftAlone').exists()
          ? 'as it stood'
          : 'at its defaults',
    };
  },
);

/// The kinds of the room that leave in the file of every setting.
final List<PublicSettingsKind> _travelling = [
  for (final kind in publicSettingsKinds)
    if (travellingSettingsEntries.contains(kind.entry)) kind,
];

/// Whether [file] says anything of [kind]'s store, by the import window's
/// own question ([SettingsRow.heldBy]).
bool _holds(SettingsFile file, PublicSettingsKind kind) => settingsRows.any(
  (row) => row.entries.contains(kind.entry) && row.heldBy(file),
);

/// A setting nobody touched on the machine the file is of.
const _leftAlone = 'accent_settings.json';

Future<String> _aRoom() async {
  final room = await Directory.systemTemp.createTemp('qa-public-room');
  deleteAfterSessionEnds(room);
  return room.path;
}

/// Each brush's name, how it draws, and what its tip and its paper cover.
Map<String, Object?> _brushesFactsOf(List<BrushPreset> brushes) => {
  'brushes': [
    for (final brush in brushes)
      {
        'name': brush.name,
        ...brushFactsOf(brush.settings),
        'tips': [for (final tip in brush.settings.tips) tip.alpha.toList()],
        'paper': brush.settings.textureMaskSource?.alpha.toList(),
        'paper inverted': brush.settings.textureInvert,
      },
  ],
};

/// The brush that was in the hand as the file was made.
final BrushPreset _inHand = BrushPreset(
  id: const BrushPresetId('public-chalk'),
  name: '분필',
  settings: BrushSettings(
    size: 21,
    opacity: 0.75,
    flow: 0.5,
    hardness: 0.25,
    spacing: 0.125,
    tips: [
      _mask('public-chalk-tip', const [0, 90, 180, 255]),
    ],
    textureMaskSource: _mask('public-chalk-paper', const [255, 60, 30, 0]),
    textureInvert: true,
  ),
);

final BrushSettings _sampleHand = _inHand.settings.copyWith(
  size: 44,
  opacity: 0.5,
);

final List<BrushPreset> _sampleBrushes = [
  _inHand,
  BrushPreset(
    id: const BrushPresetId('public-fine'),
    name: 'Fine line',
    settings: BrushSettings(size: 2.5, flow: 1, hardness: 1, spacing: 0.05),
  ),
];

BrushTipMask _mask(String id, List<int> covers) =>
    BrushTipMask(id: id, size: 2, alpha: Uint8List.fromList(covers));
