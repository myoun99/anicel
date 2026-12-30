import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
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
import 'package:anicel/src/services/persistence/scratch_file.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/os_file_modes.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/shells_with_no_bytes.dart';

/// 🚨A PICTURE A SAVE WENT WITHOUT IS NOWHERE BUT IN THE RUN'S ROOM: pasted
/// of a project closed since, its bytes there would not read for the moment.
/// The room lets go of a pasted cel's bytes once the project it was pasted
/// in keeps it (`BrushFrameStore._letTheClosedLetGo`) — and that save did
/// not: they stay till one does, whatever the file held of the cel before.
void main() {
  const service = AnicelFileService();
  const canvas = CanvasSize(
    width: defaultCelTileSize,
    height: defaultCelTileSize,
  );
  final origin = TileCoord(x: 0, y: 0);
  BrushFrameKey named(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );
  final copied = named('copied');
  final pasted = named('pasted');
  final drawn = named('drawn');

  BitmapSurface ink(int seed) => aCelOfManyColours(canvas, seed);
  Uint8List pixelsOf(BitmapSurface surface) => surface.tiles[origin]!
      .readPixels((_, pixels) => Uint8List.fromList(pixels));

  Set<String> theRoom() {
    final room = SessionScratch.stagedFolder();
    return {
      for (final file in filesWrittenUnder(Directory(room))) '$room/$file',
    };
  }

  for (final (:said, :savedBefore, :elsewhere) in [
    (said: 'its cel never saved', savedBefore: false, elsewhere: false),
    (said: 'another of its cel saved', savedBefore: true, elsewhere: false),
    // Written whole: what the file held of the cel is carried over.
    (said: 'and saved as another', savedBefore: true, elsewhere: true),
  ]) {
    test('🚨the bytes of a picture a save went without stay till a save keeps '
        'it — $said', () async {
      final directory = Directory.systemTemp.createTempSync('anicel-left-out');
      addTearDown(() => deleteAfterSessionEnds(directory));
      var path = '${directory.path}/project.anicel';
      String? last;
      final project = showingCels(createDefaultProject(), [pasted, drawn]);
      final engine = ShellsWithNoBytes();
      final source = BrushFrameStore(shells: engine);
      final store = BrushFrameStore(shells: engine);
      final leftOut = <BrushFrameKey>[];
      Future<void> save() async {
        await service.save(
          project: project,
          brushFrameStore: store,
          filePath: path,
          lastSavedIn: last,
          onLeftOut: (miss) => leftOut.add(miss.cel),
        );
        last = path;
        store.letGoOfBytesTheEngineHolds();
        await ScratchFile.lettingGo;
      }

      Future<Uint8List?> opened() async {
        final cels = (await service.open(filePath: path)).cels;
        final read = (BrushFrameStore()..restoreFromFile(cels))
            .bakedSurfaceOrNull(pasted);
        return read == null ? null : pixelsOf(read);
      }

      if (savedBefore) {
        store.storeBakedSurface(pasted, ink(1));
        await save();
      }
      if (elsewhere) {
        path = '${directory.path}/another.anicel';
      }
      final before = theRoom();
      parkCold(source, {copied: ink(4)});
      final itsBytes = theRoom().difference(before).single;
      source
        ..bakedSurfaceOrNone(copied)
        ..letGoOfBytesTheEngineHolds();
      final picture = source.pictureForACopy(copied)!.surface;
      expect(picture.keptTileBytes, 0, reason: '⛔premise: a shell');
      store
        ..storeBakedSurface(pasted, picture)
        ..storeBakedSurface(drawn, ink(2));
      source.dispose();
      await source.drainTiering();
      engine
        ..whole = false
        ..slots = false;
      final letGo = holdUnread(itsBytes);
      var let = false;
      addTearDown(() => let ? null : letGo());

      await save();

      expect(leftOut, [pasted], reason: '⛔premise');
      expect(await opened(), savedBefore ? pixelsOf(ink(1)) : isNull);
      // ⛔Mutation: taken over by a cel kept nowhere → let go of here, and
      // the picture nowhere.
      expect(source.keptBytesHeldOn, 1);
      letGo();
      let = true;
      expect(File(itsBytes).existsSync(), isTrue);
      expect(pixelsOf(picture), pixelsOf(ink(4)));

      leftOut.clear();
      await save();

      expect(leftOut, isEmpty);
      expect(await opened(), pixelsOf(ink(4)));
      expect(source.keptBytesHeldOn, 0, reason: 'its own file keeps it now');
      expect(File(itsBytes).existsSync(), isFalse);
      expect(pixelsOf(picture), pixelsOf(ink(4)));
    }, skip: nothingIsHeldHere);
  }
}
