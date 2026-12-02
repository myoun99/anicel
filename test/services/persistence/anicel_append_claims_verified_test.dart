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
import 'package:anicel/src/services/persistence/same_file.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/temp_dir.dart';

/// The incremental append's claim — "my bytes are already in this file" —
/// is VERIFIED against the file, not assumed from the path.
///
/// Two ways the claim goes false with the path equal, both reached by Save
/// As landing on an existing name: the file is a DIFFERENT project's
/// archive (a fresh project's cels are all dirty, so the soundness
/// precondition passes vacuously — appending would keep every foreign
/// entry alive under the new project.json, silently retaining the replaced
/// project's whole content in the file), and a file replaced out from
/// under live refs (the pre-F-14 placeholder did exactly that), where an
/// append writes only the dirty cels and every clean one silently
/// vanishes.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-claims');
  });

  tearDown(() => deleteTempQuietly(directory));

  BrushFrameKey key(String project, String frame) => BrushFrameKey(
    projectId: ProjectId(project),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    frameId: FrameId(frame),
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

  test('Save As onto a FOREIGN archive replaces it whole — nothing of the '
      'old project survives underneath', () async {
    const service = AnicelFileService();
    final path = '${directory.path}/shared name.anicel';

    // Someone else's project lives at the name first.
    final theirStore = BrushFrameStore();
    theirStore.storeBakedSurface(key('theirs', 'f1'), inked(3));
    theirStore.storeBakedSurface(key('theirs', 'f2'), inked(5));
    await service.save(
      project: showingCuts(createDefaultProject(), const [CutId('c')]).copyWith(id: const ProjectId('theirs')),
      brushFrameStore: theirStore,
      filePath: path,
    );
    final theirEntries = {
      for (final entry in parseAnicelZipLayoutFile(path).entries) entry.name,
    };
    expect(theirEntries.length, greaterThan(1));

    // A fresh project — every cel dirty, no refs into anything — saves to
    // the same name, as a Save As that confirmed the replacement does.
    final ourStore = BrushFrameStore();
    ourStore.storeBakedSurface(key('ours', 'f1'), inked(9));
    await service.save(
      project: showingCuts(createDefaultProject(), const [CutId('c')]).copyWith(id: const ProjectId('ours')),
      brushFrameStore: ourStore,
      filePath: path,
    );

    final replaced = parseAnicelZipLayoutFile(path);
    final ourCelName = anicelCelEntryName(key('ours', 'f1'));
    expect(
      {for (final entry in replaced.entries) entry.name},
      {anicelProjectEntryNameCompressed, ourCelName},
      reason:
          'replace means REPLACE — an append here would have kept every '
          'foreign cel alive under the new project.json, quietly retaining '
          'the other project\'s content (and its bytes for anyone with an '
          'unzip tool)',
    );
  });

  test('a file replaced out from under live refs fails LOUDLY instead of '
      'appending a hollow archive', () async {
    const service = AnicelFileService();
    final path = '${directory.path}/live.anicel';
    final store = BrushFrameStore();
    final project = showingCuts(createDefaultProject(), const [CutId('c')]).copyWith(
      id: const ProjectId('ours'),
    );
    store.storeBakedSurface(key('ours', 'f1'), inked(3));
    store.storeBakedSurface(key('ours', 'f2'), inked(5));
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    // The file is replaced by a minimal valid archive behind the session's
    // back (what the pre-F-14 Save As placeholder did to the live project).
    // The refs still say their bytes are inside; the file no longer holds
    // them.
    File(path).writeAsBytesSync(const [
      0x50, 0x4B, 0x05, 0x06, //
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    ], flush: true);

    // One cel edited; the other is clean and file-backed.
    store.storeBakedSurface(key('ours', 'f2'), inked(9));

    // The old behaviour appended project.json + the dirty cel onto the
    // empty archive and reported success — the clean cel silently ceased
    // to exist. The claim verification routes this to the full rewrite,
    // which tries to READ the clean cel from the gutted file and throws.
    // Loud beats silent: the bytes were already destroyed outside the
    // save; what the save must not do is certify the loss.
    // The message predicate keeps this honest: an unsendable-capture
    // mistake in the save isolate also throws, before reaching the file at
    // all — that throw must not green this expectation. (Not a type check:
    // IndexError from the gutted read IS an ArgumentError by inheritance.)
    await expectLater(
      service.save(project: project, brushFrameStore: store, filePath: path),
      throwsA(
        predicate(
          (error) => !'$error'.contains('isolate message'),
          'a failure from reading the gutted file, not from isolate '
          'messaging',
        ),
      ),
    );
  });

  test('a file swapped for a DIFFERENT healthy archive is never appended '
      'into — the clean cel survives or the save refuses', () async {
    // The gutted-file case above is also caught by the compaction check
    // (a placeholder is 100% garbage), so it cannot observe the claim
    // verification on its own. A HEALTHY foreign archive passes the
    // compaction check — the verification layer is the only thing standing
    // between it and a hollow append that silently drops every clean cel.
    const service = AnicelFileService();
    final path = '${directory.path}/swapped.anicel';
    final store = BrushFrameStore();
    final project = showingCuts(createDefaultProject(), const [CutId('c')]).copyWith(
      id: const ProjectId('ours'),
    );
    store.storeBakedSurface(key('ours', 'f1'), inked(3));
    store.storeBakedSurface(key('ours', 'f2'), inked(5));
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    // Behind the session's back, a different project's healthy archive
    // lands at the path (a sync client restoring the wrong file has this
    // exact shape). The refs still claim the path; the file no longer
    // holds their bytes.
    final foreignPath = '${directory.path}/foreign.anicel';
    final foreignStore = BrushFrameStore();
    foreignStore.storeBakedSurface(key('theirs', 'g1'), inked(7));
    await service.save(
      project: showingCuts(createDefaultProject(), const [CutId('c')]).copyWith(id: const ProjectId('theirs')),
      brushFrameStore: foreignStore,
      filePath: foreignPath,
    );
    File(
      path,
    ).writeAsBytesSync(File(foreignPath).readAsBytesSync(), flush: true);

    store.storeBakedSurface(key('ours', 'f2'), inked(9));

    Object? error;
    try {
      await service.save(
        project: project,
        brushFrameStore: store,
        filePath: path,
      );
    } on Object catch (thrown) {
      error = thrown;
    }
    // Refusing loudly is acceptable — the bytes were destroyed outside the
    // save. What is forbidden is the silent outcome: an append that writes
    // project.json + the dirty cel and reports success while the clean cel
    // quietly ceases to exist.
    if (error == null) {
      expect(
        parseAnicelZipLayoutFile(
          path,
        ).entryNamed(anicelCelEntryName(key('ours', 'f1'))),
        isNotNull,
        reason:
            'a completed save must carry the clean cel — a hollow '
            'append would have written only the dirty one',
      );
    }
  });

  test(
    '🚨an ordinary re-save APPENDS — it does not rewrite the file whole',
    () async {
      // The regression this pins: compressing the manifest made the
      // ownership check (which reads the target's project id) parse deflate
      // bytes as UTF-8, throw, and fall back to「replace, don't append」. Every
      // save became a full rewrite — on a project carrying media that means
      // re-streaming every megabyte on every Ctrl+S, silently.
      //
      // 🚨WHAT TELLS THE TWO PATHS APART. It used to be the file GROWING —
      // an append left the superseded bytes behind — and that is no longer
      // true of the save that packs the file in place
      // (deleting-save-compacts-Q1, 유저 2026-09-23: 「한 번에 밀어 내리기」):
      // it is still the incremental path, and it shrinks. Size was only ever
      // a shadow of the question anyway.
      //
      // ⛔The real difference: a full rewrite REBUILDS the archive from what
      // the project holds, so anything the project never names is gone; an
      // append keeps every entry it was not told to remove. A planted entry
      // is therefore a direct answer, and it stays one whatever the
      // compaction does to the file's size.
      const service = AnicelFileService();
      final store = BrushFrameStore();
      final path = '${directory.path}/append.anicel';
      final project = showingCuts(createDefaultProject(), const [CutId('c')]);

      store.storeBakedSurface(key('a', 'f1'), inked(1));
      await service.save(
        project: project,
        brushFrameStore: store,
        filePath: path,
      );
      // An entry no project ever names, planted in the file the save is
      // about to write onto.
      appendAnicelEntries(
        path: path,
        newEntries: {
          'planted.bin': Uint8List.fromList(List<int>.filled(64, 7)),
        },
      );
      expect(
        parseAnicelZipLayoutFile(path).entryNamed('planted.bin'),
        isNotNull,
        reason: 'fixture: it is in the file before the save',
      );

      // ⚠️The SAME cel, re-inked: that kills its file ref, so there are ZERO
      // clean refs and the save takes the ownership-check branch — which is
      // the one that reads the manifest, and the one the regression broke.
      store.storeBakedSurface(key('a', 'f1'), inked(2));
      await service.save(
        project: project,
        brushFrameStore: store,
        filePath: path,
      );

      expect(
        parseAnicelZipLayoutFile(path).entryNamed('planted.bin'),
        isNotNull,
        reason:
            'an append carries entries it was not told to remove. A full '
            'rewrite rebuilds from the project and this one would be gone — '
            'which is the regression: every Ctrl+S re-streaming every '
            'megabyte, silently.',
      );
    },
  );

  /// 🚨★★★**AND A SAVE AS IS A FULL WRITE, EVEN ONTO AN EXISTING NAME.**
  ///
  /// 유저 2026-08-31: 「다른이름저장은 항상 무조건 풀저장으로 작동하는게
  /// 좋을거같음 … 기존 파일에 저장 덮어씌우기를 하더라도 고장난 프로젝트를
  /// 고치기위해 풀저장 시키는게 맞다고 생각됨」.
  ///
  /// Onto a NEW name it always was — there is no file to append to. The
  /// hole was an overwrite onto an OLDER COPY OF THE SAME PROJECT: with
  /// every cel dirty the soundness test passes, the ownership check sees
  /// its own project id, and the write appends. The result opens fine and
  /// carries the old copy's entries underneath as dead bytes, which is the
  /// opposite of what「고치기 위해」asks for.
  test(
    '🚨a Save As onto an older copy of the same project REWRITES it',
    () async {
      const service = AnicelFileService();
      final project = showingCuts(createDefaultProject(), const [CutId('c')]);
      final path = '${directory.path}/older copy.anicel';

      // An older, fatter copy of this project: several cels, then one of
      // them re-inked so the file carries superseded bytes too.
      final past = BrushFrameStore();
      for (final frame in ['f1', 'f2', 'f3', 'f4']) {
        past.storeBakedSurface(key('a', frame), inked(frame.hashCode & 7));
      }
      await service.save(
        project: project,
        brushFrameStore: past,
        filePath: path,
      );
      past.storeBakedSurface(key('a', 'f1'), inked(6));
      await service.save(
        project: project,
        brushFrameStore: past,
        filePath: path,
      );
      final fat = File(path).lengthSync();

      // Now a DIFFERENT session of the same project — one small cel, all of
      // it dirty, no refs anywhere — is saved over that name.
      final ours = BrushFrameStore();
      ours.storeBakedSurface(key('a', 'f1'), inked(2));
      await service.save(
        project: project,
        brushFrameStore: ours,
        filePath: path,
        rewriteWhole: true,
      );

      expect(
        {
          for (final entry in parseAnicelZipLayoutFile(path).entries)
            entry.name,
        },
        {anicelProjectEntryNameCompressed, anicelCelEntryName(key('a', 'f1'))},
        reason:
            'appending would have kept f2..f4 and the superseded f1 alive '
            'under the new manifest — a file that opens correctly while '
            'carrying a whole other session of garbage',
      );
      expect(
        File(path).lengthSync(),
        lessThan(fat),
        reason: 'and the rewrite is what actually reclaims those bytes',
      );
    },
  );

  /// The swapped-archive case once more, the swap a sync client restoring
  /// another version of OUR file makes: every name is ours, so what tells
  /// the file apart is where each clean cel sits and how long it is. 🔬Those
  /// cross to the save's isolate as columns since F-534 (11-30) — names,
  /// offsets, lengths — so each column is pinned on its own.
  group('a file holding our cels by name is not appended onto when', () {
    const service = AnicelFileService();
    final project = showingCuts(createDefaultProject(), const [CutId('c')]).copyWith(
      id: const ProjectId('ours'),
    );
    final f1 = anicelCelEntryName(key('ours', 'f1'));

    /// f1 and f2 saved at a path, the file swapped for [twin]'s bytes, f2
    /// drawn on and saved again: what that save went through. Refusing is
    /// allowed, as above — appending is not.
    Future<List<SaveStretch>> secondSaveOver(
      BrushFrameStore store,
      String path,
      String twin,
    ) async {
      File(path).writeAsBytesSync(File(twin).readAsBytesSync(), flush: true);
      store.storeBakedSurface(key('ours', 'f2'), inked(9));
      final stretches = <SaveStretch>[];
      try {
        await service.save(
          project: project,
          brushFrameStore: store,
          filePath: path,
          onStretch: stretches.add,
        );
      } on Object {
        // Refused: the bytes were swapped outside the save.
      }
      return stretches;
    }

    Future<BrushFrameStore> savedOurs(String path) async {
      final store = BrushFrameStore()
        ..storeBakedSurface(key('ours', 'f1'), inked(3))
        ..storeBakedSurface(key('ours', 'f2'), inked(5));
      await service.save(
        project: project,
        brushFrameStore: store,
        filePath: path,
      );
      return store;
    }

    test('🚨our cel sits at ANOTHER place, as long as it was', () async {
      final path = '${directory.path}/ours.anicel';
      final twin = '${directory.path}/twin.anicel';
      final store = await savedOurs(path);
      // The same cels behind a longer manifest: each sits further in.
      await service.save(
        project: project.copyWith(
          name: '${project.name} — a name that moves every cel further in',
        ),
        brushFrameStore: BrushFrameStore()
          ..storeBakedSurface(key('ours', 'f1'), inked(3))
          ..storeBakedSurface(key('ours', 'f2'), inked(5)),
        filePath: twin,
      );
      final mine = parseAnicelZipLayoutFile(path).entryNamed(f1)!;
      final theirs = parseAnicelZipLayoutFile(twin).entryNamed(f1)!;
      expect(theirs.length, mine.length, reason: 'premise: as long');
      expect(theirs.dataOffset, isNot(mine.dataOffset), reason: 'premise');

      expect(
        await secondSaveOver(store, path, twin),
        isNot(contains(SaveStretch.compacting)),
        reason:
            'the clean f1 is not where its ref reads: appended onto, the '
            'file would name bytes that are not f1 as f1',
      );
    });

    test('🚨our cel sits at ITS place, of another length', () async {
      final path = '${directory.path}/ours.anicel';
      final twin = '${directory.path}/twin.anicel';
      final store = await savedOurs(path);
      // f1 inked over a second tile: the same place, longer.
      final longer = inked(3);
      await service.save(
        project: project,
        brushFrameStore: BrushFrameStore()
          ..storeBakedSurface(
            key('ours', 'f1'),
            BitmapSurface(
              canvasSize: longer.canvasSize,
              tileSize: longer.tileSize,
              tiles: {
                ...longer.tiles,
                TileCoord(x: 1, y: 1): inked(4).tiles.values.single,
              },
            ),
          )
          ..storeBakedSurface(key('ours', 'f2'), inked(5)),
        filePath: twin,
      );
      final mine = parseAnicelZipLayoutFile(path).entryNamed(f1)!;
      final theirs = parseAnicelZipLayoutFile(twin).entryNamed(f1)!;
      expect(theirs.dataOffset, mine.dataOffset, reason: 'premise: its place');
      expect(theirs.length, isNot(mine.length), reason: 'premise');

      expect(
        await secondSaveOver(store, path, twin),
        isNot(contains(SaveStretch.compacting)),
        reason:
            'the clean f1 there is not the one its ref reads: appended '
            'onto, the file would carry another picture as f1',
      );
    });

    test('🚨ANOTHER cel of ours sits at its place, as long as it', () async {
      final path = '${directory.path}/ours.anicel';
      final twin = '${directory.path}/twin.anicel';
      final store = await savedOurs(path);
      // f2 laid first, with f1's picture: where f1 was, a cel as long.
      await service.save(
        project: project,
        brushFrameStore: BrushFrameStore()
          ..storeBakedSurface(key('ours', 'f2'), inked(3))
          ..storeBakedSurface(key('ours', 'f1'), inked(5)),
        filePath: twin,
      );
      final mine = parseAnicelZipLayoutFile(path).entryNamed(f1)!;
      final there = [
        for (final entry in parseAnicelZipLayoutFile(twin).entries)
          if (entry.dataOffset == mine.dataOffset) entry,
      ].single;
      expect(there.name, isNot(f1), reason: 'premise: another cel');
      expect(there.length, mine.length, reason: 'premise: as long');

      expect(
        await secondSaveOver(store, path, twin),
        isNot(contains(SaveStretch.compacting)),
        reason:
            'what sits where the clean f1 reads is f2: appended onto, the '
            'file would name f2\'s picture as f1',
      );
    });
  });

  /// And the claim is asked of THIS file: a byte-for-byte copy of the file
  /// the refs read passes every column above, and is still another file.
  test('🚨a save onto a COPY of the file its cels are read from takes each '
      'one into the copy', () async {
    const service = AnicelFileService();
    final project = showingCuts(createDefaultProject(), const [CutId('c')]).copyWith(
      id: const ProjectId('ours'),
    );
    final first = '${directory.path}/first.anicel';
    final copy = '${directory.path}/copy.anicel';
    final store = BrushFrameStore()
      ..storeBakedSurface(key('ours', 'f1'), inked(3))
      ..storeBakedSurface(key('ours', 'f2'), inked(5));
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: first,
    );
    File(copy).writeAsBytesSync(File(first).readAsBytesSync(), flush: true);

    store.storeBakedSurface(key('ours', 'f2'), inked(9));
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: copy,
    );

    final refs = store.bakedSnapshotForSave().fileRefs;
    expect(refs.keys, contains(key('ours', 'f1')), reason: 'premise');
    expect(
      [
        for (final MapEntry(:key, :value) in refs.entries)
          if (!namesTheSameFile(value.filePath, copy)) key,
      ],
      isEmpty,
      reason:
          'appended onto, the copy would carry f1 while the session read '
          'it from the first file — kept open for a cel the project no '
          'longer saves into',
    );
  });
}
