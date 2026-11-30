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
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// 🔬F-534 (card a-save-of-the-1500-cut-file-holds-the-hand-nine-seconds,
/// 11-30): a save read four bytes of every local header — 187,673 reads,
/// 0.65 s of each Ctrl+S at 1500 cuts. Where a reader already reads an
/// entry's bytes, and the directory puts that entry's header where such a
/// place would have it, the place is taken and the header is not read
/// ([parseAnicelZipLayoutFile]'s `vouched`).
///
/// What tells a header unread from one read: each test rewrites the name
/// length of one local header IN PLACE, under a directory that did not
/// move — read, it would put that entry's bytes somewhere else.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-vouched');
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
    frameId: FrameId(frame),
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

  /// Three entries — the middle one the test looks at — with the middle
  /// one's local header garbled where its name length sits.
  ({String path, AnicelZipEntry middle}) garbled() {
    final path = '${directory.path}/vouched.anicel';
    writeAnicelArchiveFile(
      path: path,
      entries: [
        for (var i = 0; i < 3; i += 1)
          (name: 'cels/entry-$i.celz', bytes: filled(100 + i, i + 3)),
      ],
    );
    final middle = parseAnicelZipLayoutFile(path).entryNamed(
      'cels/entry-1.celz',
    )!;
    final raf = File(path).openSync(mode: FileMode.append);
    try {
      raf
        ..setPositionSync(middle.localHeaderOffset + 26)
        ..writeFromSync(const [0x40, 0x00]);
    } finally {
      raf.closeSync();
    }
    return (path: path, middle: middle);
  }

  test('🎯a vouched place is taken — its local header is not read', () {
    final (:path, :middle) = garbled();

    final unvouched = parseAnicelZipLayoutFile(path);
    expect(
      unvouched.entryNamed(middle.name)!.dataOffset,
      isNot(middle.dataOffset),
      reason: 'premise: read, the garbled header moves the bytes',
    );

    final vouched = parseAnicelZipLayoutFile(
      path,
      vouched: {middle.dataOffset},
    );
    expect(vouched.entryNamed(middle.name)!.dataOffset, middle.dataOffset);
    expect(
      [for (final entry in vouched.entries) entry.name],
      [for (final entry in unvouched.entries) entry.name],
      reason: 'every other entry is read as before',
    );
  });

  test('a place the directory\'s header does not lead to is not taken', () {
    final (:path, :middle) = garbled();

    final layout = parseAnicelZipLayoutFile(
      path,
      vouched: {middle.dataOffset + 1},
    );

    expect(
      layout.entryNamed(middle.name)!.dataOffset,
      parseAnicelZipLayoutFile(path).entryNamed(middle.name)!.dataOffset,
      reason: 'a place one byte off is no reader\'s: the header is read',
    );
  });

  test('a header with this writer\'s ZIP64 extra is vouched for too', () {
    anicelZip64FieldLimit = 64;
    addTearDown(() => anicelZip64FieldLimit = anicelZip64FieldLimitShipped);
    final (:path, :middle) = garbled();
    expect(
      middle.dataOffset - middle.localHeaderOffset,
      30 + middle.name.length + 20,
      reason: 'premise: the entry carries the extra',
    );

    final vouched = parseAnicelZipLayoutFile(
      path,
      vouched: {middle.dataOffset},
    );

    expect(vouched.entryNamed(middle.name)!.dataOffset, middle.dataOffset);
  });

  /// And the save is the reader that vouches: its clean cels' refs.
  test('🎯a save reads no local header of a clean cel — and so does not ask '
      'whether one was rewritten in place', () async {
    const service = AnicelFileService();
    final path = '${directory.path}/saved.anicel';
    final project = createDefaultProject().copyWith(
      id: const ProjectId('p'),
    );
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
