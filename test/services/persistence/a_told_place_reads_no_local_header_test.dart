import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/temp_dir.dart';

/// 🔬F-534 (card a-save-of-the-1500-cut-file-holds-the-hand-nine-seconds,
/// 11-30): a save read four bytes of every local header — 187,673 reads,
/// 0.65 s of each Ctrl+S at 1500 cuts — and an open read them too (card
/// a-cold-open-of-the-1500-cut-file-reads-every-cel-twice, 20 s of an open
/// from a cold disk). A directory record of this writer tells where its
/// entry's data begins, and the header is not read.
///
/// What tells a header unread from one read: each test rewrites the name
/// length of one local header IN PLACE, under a directory that did not
/// move — read, it would put that entry's bytes somewhere else.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-told');
  });

  tearDown(() => deleteTempQuietly(directory));

  Uint8List filled(int length, int seed) => Uint8List.fromList(
    List<int>.generate(length, (i) => (i * seed + 1) & 0xFF),
  );

  BrushFrameKey celKey(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  BitmapSurface surface(int seed) {
    const side = defaultCelTileSize;
    return BitmapSurface(
      canvasSize: const CanvasSize(width: side, height: side),
      tileSize: side,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: side,
          pixels: filled(side * side * 4, seed),
        ),
      },
    );
  }

  String fileOf(String name) => '${directory.path}/$name.anicel';

  final names = [for (var i = 0; i < 3; i += 1) 'cels/entry-$i.celz'];

  /// The middle entry of the file at [path] as its directory names it,
  /// before its local header is garbled where its name length sits.
  AnicelZipEntry garbleTheMiddle(String path) {
    final middle = parseAnicelZipLayoutFile(path).entryNamed(names[1])!;
    final raf = File(path).openSync(mode: FileMode.append);
    try {
      raf
        ..setPositionSync(middle.localHeaderOffset + 26)
        ..writeFromSync(const [0x40, 0x00]);
    } finally {
      raf.closeSync();
    }
    return middle;
  }

  test('🎯a told place is taken — its local header is not read', () {
    final path = fileOf('told');
    writeAnicelArchiveFile(
      path: path,
      entries: [
        for (final (i, name) in names.indexed)
          (name: name, bytes: filled(100 + i, i + 3)),
      ],
    );

    final middle = garbleTheMiddle(path);

    expect(
      parseAnicelZipLayoutFile(path).entryNamed(middle.name)!.dataOffset,
      middle.dataOffset,
    );
  });

  test('another writer\'s record tells nothing — its local header is read',
      () {
    final path = fileOf('foreign');
    final archive = Archive();
    for (final (i, name) in names.indexed) {
      archive.add(
        ArchiveFile.bytes(name, filled(100 + i, i + 3))
          ..compression = CompressionType.none,
      );
    }
    File(path).writeAsBytesSync(ZipEncoder().encodeBytes(archive));

    final middle = garbleTheMiddle(path);

    expect(
      parseAnicelZipLayoutFile(path).entryNamed(middle.name)!.dataOffset,
      isNot(middle.dataOffset),
      reason: 'read, the garbled header moves the bytes',
    );
  });

  test('a header with this writer\'s ZIP64 extra is told with it', () {
    anicelZip64FieldLimit = 64;
    addTearDown(() => anicelZip64FieldLimit = anicelZip64FieldLimitShipped);
    final path = fileOf('zip64');
    writeAnicelArchiveFile(
      path: path,
      entries: [
        for (final (i, name) in names.indexed)
          (name: name, bytes: filled(100 + i, i + 3)),
      ],
    );

    final middle = garbleTheMiddle(path);

    expect(
      middle.dataOffset - middle.localHeaderOffset,
      30 + middle.name.length + 20,
      reason: 'premise: the entry carries the extra',
    );
    expect(
      parseAnicelZipLayoutFile(path).entryNamed(middle.name)!.dataOffset,
      middle.dataOffset,
    );
  });

  /// And the save: what it wrote tells, its clean cels' records too.
  test('🎯a save reads no local header of a clean cel — and so does not ask '
      'whether one was rewritten in place', () async {
    const service = AnicelFileService();
    final path = '${directory.path}/saved.anicel';
    final project = showingCels(createDefaultProject(), [
      celKey('f1'),
      celKey('f2'),
    ]).copyWith(id: const ProjectId('p'));
    final store = BrushFrameStore()
      ..storeBakedSurface(celKey('f1'), surface(3))
      ..storeBakedSurface(celKey('f2'), surface(5));
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );
    final f1 = parseAnicelZipLayoutFile(
      path,
    ).entryNamed(anicelCelEntryName(celKey('f1')))!;
    final raf = File(path).openSync(mode: FileMode.append);
    try {
      raf
        ..setPositionSync(f1.localHeaderOffset + 26)
        ..writeFromSync(const [0x40, 0x00]);
    } finally {
      raf.closeSync();
    }

    store.storeBakedSurface(celKey('f2'), surface(9));
    final stretches = <SaveStretch>[];
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
      onStretch: stretches.add,
    );

    expect(
      stretches,
      contains(SaveStretch.compacting),
      reason:
          'read, the garbled header would have put f1 somewhere its ref '
          'does not read, and the save would have written the file whole',
    );
  });
}
