import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️H110 (유저 2026-11-30): 「저장시 규격데이터? 계속 늘어나는건
/// 어떻게됫지? 1500컷 실제로 만들어서 확인했을때 기록」 — every save grew the
/// file by the whole directory it superseded, an unchanged Ctrl+S too:
/// +72.7 MB a save at 1500 cuts with their 원화 (F-534, 11-04), dead until
/// garbage passed half the file, ~470 saves away.
///
/// Each save packs what it wrote down over what it left dead behind the
/// entries it found — the directory and the manifest it superseded — and
/// cuts the tail ([compactAnicelInPlace]'s `from`) — into the holes in
/// front of what it found first, where one fits (card
/// the-next-save-writes-new-cels-into-the-holes-old-ones-left, 11-30).
void main() {
  late Directory directory;
  late String path;
  const service = AnicelFileService();
  const canvas = CanvasSize(width: 64, height: 64);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-no-growth');
    path = '${directory.path}/project.anicel';
  });

  tearDown(() => deleteTempQuietly(directory));

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  final project = showingCels(createDefaultProject(), [
    for (var i = 0; i < 3; i += 1) ...[key('f$i'), key('new$i')],
  ]);

  /// The file's length after one more save of [store].
  Future<int> saved(BrushFrameStore store) async {
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );
    return File(path).lengthSync();
  }

  /// The bytes the file's directory and the records closing it take.
  int directoryLength() =>
      File(path).lengthSync() -
      parseAnicelZipLayoutFile(path).centralDirectoryOffset;

  /// A store of three cels, saved whole and then once appended — the
  /// manifest the whole write put in front of the cels is the hole the
  /// next one goes into.
  Future<BrushFrameStore> savedTwice() async {
    final store = BrushFrameStore();
    for (var i = 0; i < 3; i += 1) {
      store.storeBakedSurface(key('f$i'), aCelFilled(canvas, [i, 9, 9, 255]));
    }
    await saved(store);
    await saved(store);
    return store;
  }

  test('🚨🚨an unchanged save leaves the file the length it was', () async {
    final store = await savedTwice();
    final settled = await saved(store);
    final oneDirectory = directoryLength();

    final lengths = [for (var i = 0; i < 4; i += 1) await saved(store)];

    expect(
      lengths,
      everyElement(settled),
      reason: 'each of them grew the file by its directory '
          '($oneDirectory bytes) and its manifest',
    );
  });

  test('🚨drawing on the same cel save after save leaves the file the length '
      'it was', () async {
    final store = await savedTwice();
    // Its first picture lies in front of the cels that stay; each picture
    // after it goes into the hole the one before it left.
    store.storeBakedSurface(key('f0'), aCelFilled(canvas, [10, 1, 1, 255]));
    final settled = await saved(store);

    final lengths = <int>[];
    for (var i = 0; i < 4; i += 1) {
      // Colours that encode to the same length, so the length says only
      // what the save left behind.
      store.storeBakedSurface(
        key('f0'),
        aCelFilled(canvas, [11 + i, 1, 1, 255]),
      );
      lengths.add(await saved(store));
    }

    expect(lengths, everyElement(settled));
  });

  test('🚨a cel drawn on a frame of its own grows the file by that cel '
      'alone — the manifest it superseded goes with the directory, '
      'not left in front of the cels that stay', () async {
    final store = await savedTwice();
    await saved(store);
    // What lies in front of the directory — which grows by a record for
    // every entry added, as it must.
    int entriesLength() =>
        parseAnicelZipLayoutFile(path).centralDirectoryOffset;
    var before = entriesLength();

    for (var i = 0; i < 3; i += 1) {
      final frame = 'new$i';
      store.storeBakedSurface(key(frame), aCelFilled(canvas, [i, 2, 2, 255]));
      await saved(store);
      final after = entriesLength();
      final layout = parseAnicelZipLayoutFile(path);
      final cel = layout.entryNamed(anicelCelEntryName(key(frame)))!;
      final celSpan = cel.dataOffset - cel.localHeaderOffset + cel.length;
      final manifest = layout.entryNamed(anicelProjectEntryNameCompressed)!;

      expect(
        after - before,
        lessThan(celSpan + manifest.length ~/ 2),
        reason: 'save ${i + 1} grew the entries by ${after - before}: its '
            'cel is $celSpan, its manifest ${manifest.length}',
      );
      before = after;
    }
  });
}
