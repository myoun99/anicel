import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/media_asset.dart' show MediaCarry;
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'a_project_showing_its_cels.dart';
import 'cel_text_fixture.dart';

/// The samples in [folder], oldest format first — none where it is not. A
/// folder of the files public releases saved holds one `.anicel` per
/// format that went public, and beside it, as `<name>.facts.json`, what it
/// held when it was saved ([factsOf]).
List<File> publicSamplesIn(String folder) {
  final directory = Directory(folder);
  if (!directory.existsSync()) {
    return const [];
  }
  final samples = [
    for (final entry in directory.listSync())
      if (entry is File && entry.path.endsWith('.anicel')) entry,
  ];
  return samples
    ..sort((a, b) => formatSavedIn(a).compareTo(formatSavedIn(b)));
}

/// The format [sample] says it was saved in — read off the file, not its
/// name.
int formatSavedIn(File sample) =>
    _documentIn(sample)['formatVersion'] as int;

/// The oldest format whose reader [sample] says reads its bones — what an
/// older Anicel weighs before it opens it
/// ([anicelReadableFromFormatVersion]).
int readableFromIn(File sample) => _documentIn(sample)['readableFrom'] as int;

/// The word each effect [sample] holds is written as — a row's chain, a
/// track's, a conte's — what a reader of another format matches against
/// its own.
Set<String> effectWordsIn(File sample) => {..._effectWordsUnder(
  _documentIn(sample)['project'],
)};

Iterable<String> _effectWordsUnder(Object? json) sync* {
  switch (json) {
    case final Map<String, dynamic> map:
      if (map['effects'] case final List<dynamic> effects) {
        for (final effect in effects) {
          if (effect case {'kind': final String word}) {
            yield word;
          }
        }
      }
      for (final value in map.values) {
        yield* _effectWordsUnder(value);
      }
    case final List<dynamic> list:
      for (final item in list) {
        yield* _effectWordsUnder(item);
      }
  }
}

Map<String, dynamic> _documentIn(File sample) {
  final archive = ZipDecoder().decodeBytes(sample.readAsBytesSync());
  final project =
      archive.find(anicelProjectEntryNameCompressed) ??
      archive.find(anicelProjectEntryName)!;
  final bytes = decodeAnicelProjectEntryBytes(
    project.name,
    project.readBytes()!,
  );
  return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
}

/// The facts [sample] was saved with.
File factsBeside(File sample) => File(
  '${sample.path.substring(0, sample.path.length - '.anicel'.length)}'
  '.facts.json',
);

/// What a file holds that a later build must still read out of it: how
/// many cuts, rows and pictures, and for each cel its canvas, its tiles'
/// pixels (as one hash) and its texts' words.
///
/// ⚠️Counts and pixels, not the project's JSON: a later format writes the
/// same project in other words, and a field it adds with a default would
/// mark every public file changed. What a person would see lost is what
/// is held here.
Map<String, Object?> factsOf(
  Project project,
  Map<BrushFrameKey, BitmapSurface> cels,
) {
  final cuts = [
    for (final track in project.tracks) ...track.cuts,
  ];
  final keys = cels.keys.toList()
    ..sort((a, b) => _named(a).compareTo(_named(b)));
  return {
    'cuts': cuts.length,
    'rows': cuts.fold<int>(0, (sum, cut) => sum + cut.layers.length),
    'pictures': cuts.fold<int>(
      0,
      (sum, cut) => cut.layers.fold<int>(
        sum,
        (rows, layer) => rows + layer.frames.length,
      ),
    ),
    'cels': {
      for (final key in keys) _named(key): _celFacts(cels[key]!),
    },
  };
}

/// The facts of the file at [path], read the way the app opens one.
Future<Map<String, Object?>> factsOfFile(String path) async {
  final opened = await const AnicelFileService().open(filePath: path);
  return factsOf(opened.project, celsShownIn(opened));
}

/// Every cel [opened] holds, as the app shows it.
Map<BrushFrameKey, BitmapSurface> celsShownIn(AnicelOpenResult opened) {
  final store = BrushFrameStore()..restoreFromFile(opened.cels);
  return {
    for (final key in opened.cels.keys)
      key: store.bakedSurfaceOrNull(key, read: CelRead.look)!,
  };
}

/// Saves the sample of THIS build's format into [folder] with its facts,
/// and gives back the sample.
Future<File> writePublicSample(String folder) async {
  final cels = _sampleCels();
  final project = showingCels(createDefaultProject(), cels.keys);
  return writePublicSampleOf(
    folder,
    project: project,
    cels: cels,
    facts: factsOf(project, cels),
  );
}

/// Saves [project] into [folder] as the sample of THIS build's format, with
/// [facts] beside it, and gives back the sample.
///
/// [facts] are taken from what the save is handed, not from the file it
/// wrote: read back out of the file, a reader that lost something would
/// write down the loss as the truth.
Future<File> writePublicSampleOf(
  String folder, {
  required Project project,
  required Map<BrushFrameKey, BitmapSurface> cels,
  required Map<String, Object?> facts,
  Map<MediaCarry, MediaByteSource> media = const {},
}) async {
  final store = BrushFrameStore();
  for (final MapEntry(:key, :value) in cels.entries) {
    store.storeBakedSurface(key, value);
  }
  final sample = File('$folder/anicel_v$anicelFormatVersion.anicel');
  sample.parent.createSync(recursive: true);
  await const AnicelFileService().save(
    project: project,
    brushFrameStore: store,
    filePath: sample.path,
    mediaToStore: media,
  );
  factsBeside(sample).writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(facts)}\n',
  );
  return sample;
}

/// Three cels over two cuts: ink in two tiles, a picture with a text, and
/// a cut of its own with a tile filled edge to edge.
Map<BrushFrameKey, BitmapSurface> _sampleCels() {
  BrushFrameKey cel(String cut, String row, String picture) => BrushFrameKey(
    projectId: const ProjectId('default-project'),
    trackId: const TrackId('public-track'),
    cutId: CutId(cut),
    layerId: LayerId(row),
    pictureId: PictureId.first(FrameId(picture)),
  );
  return {
    cel('public-a', 'ink', 'one'): drawingOf({
      TileCoord(x: 0, y: 0): tileOf({
        (1, 1): [12, 34, 56, 255],
        (64, 2): [200, 10, 10, 128],
      }),
      TileCoord(x: 1, y: 1): tileFilledWith([30, 60, 90, 77]),
    }),
    cel('public-a', 'ink', 'two'): drawingOf({
      TileCoord(x: 2, y: 0): tileOf({
        for (var x = 0; x < celTextTestTileSize; x += 1)
          (x, x): [x, 255 - x, 7, 255],
      }),
    }).withTexts([textOf(1, words: 'public')]),
    cel('public-b', 'paper', 'one'): drawingOf({
      TileCoord(x: 3, y: 3): tileFilledWith([240, 235, 220, 255]),
    }),
  };
}

String _named(BrushFrameKey key) =>
    '${key.cutId.value}/${key.layerId.value}/${key.pictureId.cel.value}';

Map<String, Object?> _celFacts(BitmapSurface surface) {
  final coords = surface.tiles.keys.toList()
    ..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
  final pixels = BytesBuilder();
  for (final coord in coords) {
    pixels.add(utf8.encode('${coord.x},${coord.y};'));
    surface.tiles[coord]!.readPixels((_, view) => pixels.add(view));
  }
  return {
    'canvas': '${surface.canvasSize.width}x${surface.canvasSize.height}',
    'tiles': coords.length,
    'pixels': '${sha256.convert(pixels.takeBytes())}',
    'texts': [
      for (final text in surface.texts)
        text.content.spans.map((span) => span.text).join(),
    ],
  };
}
