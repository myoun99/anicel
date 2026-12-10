import 'dart:convert';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';

import 'cel_text_fixture.dart';

/// The format a newer Anicel writes, one past this build's.
const newerFormat = anicelFormatVersion + 1;

/// A `project.json` a newer Anicel wrote: in [newerFormat], saying its
/// bones are readable from [readableFrom], the [project] JSON (the default
/// project's where none is given) — and, where [unknown] says so, words
/// this build has no reader for, beside the project and inside it.
Uint8List newerProjectDocument({
  int readableFrom = anicelFormatVersion,
  Map<String, Object?>? project,
  bool unknown = true,
}) => utf8.encode(
  jsonEncode({
    'formatVersion': newerFormat,
    'readableFrom': readableFrom,
    'project': {
      ...project ?? createDefaultProject().toJson(),
      if (unknown) 'aSettingFromLater': {'kept': true, 'by': 'a newer build'},
    },
    if (unknown) 'aSectionFromLater': [1, 2, 3],
  }),
);

/// Writes, at [path], a `.anicel` a newer Anicel saved: the document of
/// [newerProjectDocument], [cel] (a cel of the test grid holding one inked
/// pixel), and an entry of a name no build before it lists.
void writeNewerAnicelFile(
  String path, {
  required BrushFrameKey cel,
  int readableFrom = anicelFormatVersion,
}) {
  writeAnicelArchiveFile(
    path: path,
    entries: [
      (
        name: anicelProjectEntryName,
        bytes: newerProjectDocument(readableFrom: readableFrom),
      ),
      (
        name: anicelCelEntryName(cel),
        bytes: Uint8List.fromList(
          AnicelCelBlob.ofSurface(cel, drawingOf({_origin: _ink})).bytes,
        ),
      ),
      (name: 'later/what-a-newer-build-keeps.bin', bytes: Uint8List(16)),
    ],
  );
}

final _origin = TileCoord(x: 0, y: 0);
final _ink = tileOf({
  (1, 1): [9, 9, 9, 255],
});
