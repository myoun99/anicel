import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';

import '../helpers/a_project_showing_its_cels.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/temp_dir.dart';

/// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read
/// (-Q2's 마지막 저장 판 불러오기, ② of 관제's split): a cel whose picture
/// would not read takes the picture the project file last saved of it —
/// read off the file as an open reads a cel, its bytes checked to be the
/// cel's — as an edit the next save writes, and none of it changes where
/// the file holds no such picture or it would not read.
void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);
  const tileSize = 128;
  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('project'),
    trackId: const TrackId('track'),
    cutId: const CutId('cut'),
    layerId: const LayerId('layer'),
    pictureId: PictureId.first(FrameId(frame)),
  );
  final cel = key('frame');
  final other = key('other');

  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-last-saved');
  });
  tearDown(() => deleteTempQuietly(directory));

  /// A picture of [red] over the whole of a canvas of [size].
  BitmapSurface inked(int red, {CanvasSize size = canvasSize}) =>
      BitmapSurface(
        canvasSize: size,
        tileSize: tileSize,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(
            size: tileSize,
            pixels: Uint8List.fromList([
              for (var at = 0; at < tileSize * tileSize; at += 1)
                ...[red, 0x60, 0x90, 0xFF],
            ]),
          ),
        },
      );

  /// The project file, saved with each of [cels].
  Future<String> savedWith(Map<BrushFrameKey, BitmapSurface> cels) async {
    final path = '${directory.path}/project.anicel';
    final saving = BrushFrameStore();
    for (final MapEntry(:key, :value) in cels.entries) {
      saving.storeBakedSurface(key, value);
    }
    await const AnicelFileService().save(
      project: showingCels(createDefaultProject(), cels.keys),
      brushFrameStore: saving,
      filePath: path,
    );
    return path;
  }

  /// [cel] drawn on since the save — [inked] 0x10 — and parked in the
  /// run's room, its park since gone: a picture that would not read.
  BrushFrameStore drawnOnAndGone() {
    final store = BrushFrameStore();
    parkCold(store, {cel: inked(0x10)});
    File(store.bakedSnapshotForSave().cold[cel]!.filePath).deleteSync();
    return store;
  }

  BrushFrameEditingCoordinator over(BrushFrameStore store) =>
      BrushFrameEditingCoordinator(
        initialFrameKey: cel,
        frameStore: store,
        sessionStore: BrushFrameEditSessionStore(
          canvasSize: canvasSize,
          tileSize: tileSize,
        ),
        historyPolicy: const BrushHistoryPolicy(),
      );

  BrushDab dab({required int x, required int y}) => BrushDab(
    center: CanvasPoint(x: x.toDouble(), y: y.toDouble()),
    color: 0xFF000000,
    size: 2,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.round,
    pressure: 1,
    sequence: 0,
  );

  int redAt(BrushFrameStore store, {required int x, required int y}) {
    final tile = store.bakedSurfaceOrNull(cel)!.tiles[TileCoord(x: 0, y: 0)]!;
    return tile.pixels[tile.byteOffsetForPixel(x: x, y: y)];
  }

  /// [coordinator]'s first stroke on [cel] refused: its picture would not
  /// read, and nothing of it changed.
  void stillRefused(BrushFrameEditingCoordinator coordinator) => expect(
    () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
    throwsA(isA<CelUnreadableNow>()),
  );

  // 🗣️a-torn-picture-in-the-project-file-stops-every-save-Q1 (유저
  // 2026-12-25): 「보여 주고 알린다」.
  test('🚨one whose bytes changed since it was saved is taken as it reads, '
      'and told — as one that is as saved is not', () async {
    final path = await savedWith({cel: inked(0x30)});
    final coordinator = over(drawnOnAndGone());
    final its = (await coordinator.lastSaved(cel, projectFile: path))!;
    expect(await coordinator.takeLastSaved(cel, its), isTrue);
    expect(coordinator.frameStore.isNotAsSaved(cel), isFalse);

    final (:named, ref: saved) = its;
    final changed = AnicelCelFileRef(
      filePath: saved.filePath,
      dataOffset: saved.dataOffset,
      length: saved.length,
      canvasSize: saved.canvasSize,
      tileSize: saved.tileSize,
      photoPaths: saved.photoPaths,
      showsSomething: saved.showsSomething,
      // What was saved there counted to something else.
      crc32: saved.crc32! ^ 1,
    );
    expect(
      await coordinator.takeLastSaved(cel, (named: named, ref: changed)),
      isTrue,
    );
    expect(coordinator.frameStore.isNotAsSaved(cel), isTrue);
    expect(redAt(coordinator.frameStore, x: 5, y: 5), 0x30);
  });

  test('🚨the cel takes the picture the file last saved of it — an edit '
      'then lands on it, and the next save writes it', () async {
    final path = await savedWith({cel: inked(0x30), other: inked(0x70)});
    final store = drawnOnAndGone();
    final coordinator = over(store);
    stillRefused(coordinator);

    final saved = await coordinator.lastSaved(cel, projectFile: path);
    expect(saved, isNotNull, reason: 'the file holds the cel');
    expect(await coordinator.takeLastSaved(cel, saved!), isTrue);

    expect(redAt(store, x: 6, y: 6), 0x30, reason: 'the saved picture');
    expect(
      coordinator.activeSessionState.canvasState.currentSurface,
      same(store.bakedSurfaceOrNull(cel)),
      reason: 'the session stands on it',
    );
    expect(store.isCelParked(cel), isFalse, reason: 'the gone park let go');
    expect(
      store.bakedSnapshotForSave().dirtyTicks.containsKey(cel),
      isTrue,
      reason: 'an edit the next save writes — no ref into the file kept',
    );
    expect(store.isCelFileBacked(cel), isFalse);
    coordinator.restoreSurfaceSnapshot(cel, coordinator.currentSurfaceOf(cel));

    coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]);
    expect(redAt(store, x: 1, y: 1), lessThan(0x30), reason: 'it landed');
    expect(redAt(store, x: 6, y: 6), 0x30, reason: 'on the saved picture');
  });

  test('a cel linked to the saved one (겸용) takes the picture saved under '
      'the key it is kept by', () async {
    final path = await savedWith({cel: inked(0x30)});
    final store = drawnOnAndGone();
    final linked = key('linked');
    BrushFrameKey keptBy(BrushFrameKey asked) => asked == linked ? cel : asked;
    store.setLinkResolver(keptBy);
    final coordinator = over(store)..sessionStore.setLinkResolver(keptBy);

    final saved = await coordinator.lastSaved(linked, projectFile: path);
    expect(saved, isNotNull, reason: 'its entry is named by the key kept by');
    expect(await coordinator.takeLastSaved(linked, saved!), isTrue);
    expect(redAt(store, x: 6, y: 6), 0x30);
  });

  test('🚨a cel moved since the save takes the picture saved under the name '
      'it had', () async {
    final path = await savedWith({cel: inked(0x30)});
    final store = drawnOnAndGone();
    final away = key('away');
    store.rekeyFrames([(cel, away)]);
    final coordinator = over(store);

    // ⛔Mutation: asked by the name it has now → the file is said to hold
    // no picture of it.
    final saved = await coordinator.lastSaved(away, projectFile: path);
    expect(saved, isNotNull);
    expect(await coordinator.takeLastSaved(away, saved!), isTrue);

    store.rekeyFrames([(away, cel)]);
    expect(redAt(store, x: 6, y: 6), 0x30);
  });

  test('a cel the file holds none of has no last saved picture', () async {
    final path = await savedWith({other: inked(0x70)});
    final coordinator = over(drawnOnAndGone());

    expect(await coordinator.lastSaved(cel, projectFile: path), isNull);
  });

  test('a file gone or no project has no last saved picture', () async {
    final coordinator = over(drawnOnAndGone());
    final gone = '${directory.path}/gone.anicel';
    final notAProject = File('${directory.path}/not.anicel')
      ..writeAsBytesSync(List.filled(64, 7));

    expect(await coordinator.lastSaved(cel, projectFile: gone), isNull);
    expect(
      await coordinator.lastSaved(cel, projectFile: notAProject.path),
      isNull,
    );
  });

  test('an entry of the cel\'s name that is no cel — a file torn there — '
      'has no last saved picture', () async {
    final path = await savedWith({other: inked(0x70)});
    appendAnicelEntries(
      path: path,
      newEntries: {anicelCelEntryName(cel): Uint8List(64)..fillRange(0, 64, 7)},
    );
    final coordinator = over(drawnOnAndGone());

    expect(await coordinator.lastSaved(cel, projectFile: path), isNull);
  });

  test('a picture saved at a size no session here stands on is none to '
      'take', () async {
    final path = await savedWith({
      cel: inked(0x30, size: const CanvasSize(width: 16, height: 16)),
    });
    final coordinator = over(drawnOnAndGone());

    expect(await coordinator.lastSaved(cel, projectFile: path), isNull);
    final atItsSize = await AnicelFileService.lastSavedOf(
      filePath: path,
      key: cel,
    );
    expect(await coordinator.takeLastSaved(cel, atItsSize!), isFalse);
    stillRefused(coordinator);
  });

  test('🚨bytes that are another cel\'s by now — a save moved the stretch — '
      'are not taken: false, and the cel still refuses its edit', () async {
    final path = await savedWith({cel: inked(0x30), other: inked(0x70)});
    final store = drawnOnAndGone();
    final coordinator = over(store);
    final othersStretch = await AnicelFileService.lastSavedOf(
      filePath: path,
      key: other,
    );

    expect(
      await coordinator.takeLastSaved(cel, (
        named: cel,
        ref: othersStretch!.ref,
      )),
      isFalse,
    );
    stillRefused(coordinator);
  });

  test('a stretch that would not read is not taken: false, and the cel '
      'still refuses its edit', () async {
    final path = await savedWith({cel: inked(0x30)});
    final store = drawnOnAndGone();
    final coordinator = over(store);
    final saved = await coordinator.lastSaved(cel, projectFile: path);
    final gone = saved!.ref.movedTo(
      filePath: '${directory.path}/gone.anicel',
    );

    expect(
      await coordinator.takeLastSaved(cel, (named: cel, ref: gone)),
      isFalse,
    );
    stillRefused(coordinator);
  });

  // 🗣️-Q4 a (유저 2026-12-18: 「기록에서 되살리기 버튼」): the same door
  // for a picture its history held (`HistoryManager.heldPictureOf`).
  test('🚨the cel takes the picture its history held — an edit then lands '
      'on it', () {
    final store = drawnOnAndGone();
    final coordinator = over(store);
    stillRefused(coordinator);

    expect(coordinator.takeHeldPicture(cel, inked(0x50)), isTrue);

    expect(redAt(store, x: 6, y: 6), 0x50, reason: 'the held picture');
    expect(store.isCelParked(cel), isFalse, reason: 'the gone park let go');
    coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]);
    expect(redAt(store, x: 1, y: 1), lessThan(0x50), reason: 'it landed');
    expect(redAt(store, x: 6, y: 6), 0x50, reason: 'on the held picture');
  });

  test('a held picture of a size no session here stands on is none to '
      'take', () {
    final coordinator = over(drawnOnAndGone());

    expect(
      coordinator.takeHeldPicture(
        cel,
        inked(0x50, size: const CanvasSize(width: 16, height: 16)),
      ),
      isFalse,
    );
    stillRefused(coordinator);
  });
}
