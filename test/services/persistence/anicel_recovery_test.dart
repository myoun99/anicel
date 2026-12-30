import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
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
import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/temp_dir.dart';

/// R24-D1 torn-tail recovery — rebuilt 2026-09-23, when the append stopped
/// writing over the old directory: a save that dies leaves the last
/// committed directory whole, so recovery opens that state, plus the
/// entries the save had fully written when it died starting the directory
/// that would have committed them. These fixtures tear a finished file
/// where such a save would have died — inside its new directory (its
/// entries survive, shadowing intact), inside its last entry (the shadowed
/// predecessor wins, a NEW name vanishes), with its last entry corrupt (the
/// predecessor wins) — and a recovered open must heal on the next save.
/// Every byte of a real save is swept in
/// `a_save_that_dies_opens_as_before_or_after_test`.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-recovery');
  });

  tearDown(() => deleteTempQuietly(directory));

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  BitmapSurface inked(int seed) {
    const side = defaultCelTileSize;
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < pixels.length; i += 1) {
      pixels[i] = (i * seed * 31 + seed) & 0xFF;
    }
    return BitmapSurface(
      canvasSize: const CanvasSize(width: 2 * side, height: 2 * side),
      tileSize: side,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: side,
          pixels: pixels,
        ),
      },
    );
  }

  /// A saved file with two cels + one incremental append (k2 edited),
  /// returning the path and the healthy layout for reference.
  ///
  /// ⚠️The file as a save that edited k2 leaves it AFTER ITS APPEND AND
  /// BEFORE IT PACKS ITS TAIL (H110) — the stretch in which every crash
  /// these tests tear it at can happen; once packed, the file holds one
  /// directory and nothing before it to fall back on. The append is the
  /// bytes that very save writes, taken from the same save run whole on a
  /// copy.
  Future<(String, AnicelZipLayout, BrushFrameStore)> buildAppendedFile({
    String name = 'torn.anicel',
  }) async {
    const service = AnicelFileService();
    final store = BrushFrameStore();
    store.storeBakedSurface(key('f1'), inked(3));
    store.storeBakedSurface(key('f2'), inked(5));
    final path = '${directory.path}/$name';
    final project = showingCels(createDefaultProject(), [key('f1'), key('f2')]);
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );
    final whole = '${directory.path}/whole-$name';
    File(path).copySync(whole);
    store.storeBakedSurface(key('f2'), inked(9));
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: whole,
    );
    final written = parseAnicelZipLayoutFile(whole);
    Uint8List bytesOf(String entryName) {
      final entry = written.entryNamed(entryName)!;
      final raf = File(whole).openSync();
      try {
        raf.setPositionSync(entry.dataOffset);
        return raf.readSync(entry.length);
      } finally {
        raf.closeSync();
      }
    }

    final edited = anicelCelEntryName(key('f2'));
    appendAnicelEntries(
      path: path,
      newEntries: {
        edited: bytesOf(edited),
        anicelProjectEntryNameCompressed: bytesOf(
          anicelProjectEntryNameCompressed,
        ),
      },
    );
    return (path, parseAnicelZipLayoutFile(path), store);
  }

  test('a tail truncation (crash mid central-directory rewrite) recovers '
      'every entry with shadowing intact', () async {
    final (path, healthy, _) = await buildAppendedFile();

    // Tear the file INSIDE the central directory rewrite: keep all
    // entry data, lose the directory + EOCD.
    final file = File(path);
    file.openSync(mode: FileMode.append)
      ..truncateSync(healthy.centralDirectoryOffset + 7)
      ..closeSync();
    expect(
      () => parseAnicelZipLayoutFile(path),
      throwsFormatException,
      reason: 'the tail is really gone',
    );

    final recovered = recoverAnicelZipLayoutFile(path);
    expect(
      {for (final entry in recovered.entries) entry.name},
      {for (final entry in healthy.entries) entry.name},
      reason: 'every ACTIVE entry survives',
    );
    for (final entry in healthy.entries) {
      final match = recovered.entryNamed(entry.name)!;
      expect(
        (match.dataOffset, match.length),
        (entry.dataOffset, entry.length),
        reason: 'shadowing resolves to the same (latest) bytes: '
            '${entry.name}',
      );
    }
  });

  test('a torn FINAL entry (crash mid append data): a shadowed name '
      'falls back to its previous version; a NEW name is dropped',
      () async {
    final (path, healthy, _) = await buildAppendedFile();
    // Case 1: the last entry is the appended k2 — tearing it must
    // resurrect the ORIGINAL k2 bytes (as if the append never ran).
    final last = healthy.entries.reduce(
      (a, b) => a.localHeaderOffset > b.localHeaderOffset ? a : b,
    );
    File(path).openSync(mode: FileMode.append)
      ..truncateSync(last.dataOffset + last.length ~/ 2)
      ..closeSync();

    final recovered = recoverAnicelZipLayoutFile(path);
    final fallback = recovered.entryNamed(last.name)!;
    expect(
      fallback.localHeaderOffset,
      lessThan(last.localHeaderOffset),
      reason: 'the earlier shadowed version wins',
    );
    expect(recovered.entries.length, healthy.entries.length);

    // Case 2 (fresh healthy file): append a BRAND-NEW name, tear its
    // data — the name must vanish entirely (it never had a complete
    // version).
    final (path2, _, _) = await buildAppendedFile(name: 'torn2.anicel');
    final repaired = appendAnicelEntries(
      path: path2,
      newEntries: {
        'cels/brand-new.celz': Uint8List.fromList([1, 2, 3, 4]),
      },
    );
    final fresh = repaired.entryNamed('cels/brand-new.celz')!;
    File(path2).openSync(mode: FileMode.append)
      ..truncateSync(fresh.dataOffset + 2)
      ..closeSync();
    final recovered2 = recoverAnicelZipLayoutFile(path2);
    expect(recovered2.entryNamed('cels/brand-new.celz'), isNull);
  });

  test('a CORRUPT final entry falls back to its shadowed predecessor',
      () async {
    final (path, healthy, _) = await buildAppendedFile();
    final last = healthy.entries.reduce(
      (a, b) => a.localHeaderOffset > b.localHeaderOffset ? a : b,
    );
    // Flip bytes inside the final entry's data, then tear the tail so
    // recovery (not the central directory) decides.
    final raf = File(path).openSync(mode: FileMode.writeOnlyAppend);
    // Reopen for random-access write.
    raf.closeSync();
    final rw = File(path).openSync(mode: FileMode.append);
    rw.setPositionSync(last.dataOffset + 4);
    rw.writeFromSync(const [0xDE, 0xAD, 0xBE, 0xEF]);
    rw.truncateSync(last.dataOffset + last.length);
    rw.closeSync();

    final recovered = recoverAnicelZipLayoutFile(path);
    final entry = recovered.entryNamed(last.name);
    // UNCONDITIONAL: this fixture's final name HAS a shadowed predecessor
    // (buildAppendedFile appends over it), so the law says fall BACK, not
    // drop. Wrapped in `if (entry != null)` this test stayed green with
    // the fallback deleted — crash recovery silently losing the last
    // saved version of a cel it could have restored. (A final name with
    // no predecessor must be gone entirely — that case is the torn-NEW-
    // name test above.)
    expect(entry, isNotNull, reason: 'the shadowed predecessor must win');
    expect(
      entry!.localHeaderOffset,
      lessThan(last.localHeaderOffset),
      reason: 'the shadowed predecessor wins, not the corrupt bytes',
    );
    expect(recovered.entries.length, healthy.entries.length);
  });

  test('END TO END: a torn file OPENS through recovery and the next save '
      'HEALS it (full rewrite, parseable tail again)', () async {
    final (path, healthy, store) = await buildAppendedFile();
    File(path).openSync(mode: FileMode.append)
      ..truncateSync(healthy.centralDirectoryOffset + 3)
      ..closeSync();

    const service = AnicelFileService();
    final result = await service.open(filePath: path);
    expect(result.cels.length, 2, reason: 'recovery finds both cels');

    final reopened = BrushFrameStore()..restoreFromFile(result.cels);
    expect(
      reopened
          .bakedSurfaceOrNull(key('f2'))!
          .tiles[TileCoord(x: 0, y: 0)]!
          .pixels,
      inked(9).tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'the recovered f2 is the EDITED (appended) version',
    );

    // The next save must fall down the FULL path and heal the tail.
    reopened.storeBakedSurface(key('f1'), inked(11));
    await service.save(
      project: showingCels(createDefaultProject(), [key('f1'), key('f2')]),
      brushFrameStore: reopened,
      filePath: path,
    );
    final healed = parseAnicelZipLayoutFile(path);
    expect(healed.entries.where((e) => e.name.endsWith('.celz')).length, 2);
    // Unused but keeps the original store alive through the test body.
    expect(store.fileCelKeys.length, greaterThanOrEqualTo(0));
  });
}
