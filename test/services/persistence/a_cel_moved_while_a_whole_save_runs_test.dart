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
import 'package:anicel/src/services/persistence/coordinated_project_swap.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/temp_dir.dart';

/// A cel moved to another frame, or copied, while a save writes the whole
/// file anew keeps its picture ([BrushFrameStore.unsavedRefsFollow]).
///
/// 🐛The save knew no such cel, so nothing was adopted for it: it went on
/// reading at its offset in the file from before — in the new one. Its
/// picture would not read, and every save after threw 「Unsupported cel
/// blob version」 (저장 2026-12-25, card
/// a-picture-moved-while-its-whole-file-is-written-is-lost).
void main() {
  late Directory directory;
  late String path;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-moved-mid-save');
    path = '${directory.path}/project.anicel'.replaceAll(r'\', '/');
  });
  tearDown(() {
    FolderPicker.debugCoordinatedReplacer = null;
    return deleteTempQuietly(directory);
  });

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    frameId: FrameId(frame),
  );

  /// A picture of its own length pressed, so another in its place moves
  /// every one behind it in the file.
  BitmapSurface inked(int seed) {
    const side = defaultCelTileSize;
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < pixels.length; i += 1) {
      pixels[i] = (i * seed * 31 + seed + i ~/ (seed * 7)) & 0xFF;
    }
    return BitmapSurface(
      canvasSize: const CanvasSize(width: 2 * side, height: 2 * side),
      tileSize: side,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
    );
  }

  Uint8List pixelsOf(BitmapSurface? surface) =>
      surface!.tiles[TileCoord(x: 0, y: 0)]!.pixels;

  const service = AnicelFileService();
  final project = showingCels(createDefaultProject(), [
    for (var i = 0; i < 12; i += 1) key('f$i'),
  ]);

  /// Six cels kept in the file at [path] alone, and the first drawn anew.
  Future<BrushFrameStore> opened() async {
    final first = BrushFrameStore();
    for (var i = 0; i < 6; i += 1) {
      first.storeBakedSurface(key('f$i'), inked(i + 1));
    }
    await service.save(
      project: project,
      brushFrameStore: first,
      filePath: path,
    );
    final read = await service.open(filePath: path);
    return BrushFrameStore()
      ..restoreFromFile(read.cels)
      ..storeBakedSurface(key('f0'), inked(90));
  }

  /// What Apple's file coordinator does on one volume: a move. ⚠️The handle
  /// the app holds on the file goes first — Windows, where this runs,
  /// refuses to move a file held open, and Apple's systems do not.
  void aPlatformThatMoves() {
    FolderPicker.debugCoordinatedReplacer = ({
      required String sourcePath,
      required String destinationPath,
    }) async {
      OpenProjectFile.instance.releaseFor(sourcePath);
      File(sourcePath).renameSync(destinationPath);
      return true;
    };
  }

  void aPlatformThatCopies() {
    FolderPicker.debugCoordinatedReplacer = ({
      required String sourcePath,
      required String destinationPath,
    }) async {
      File(sourcePath).copySync(destinationPath);
      return true;
    };
  }

  /// [store] written whole over [path] beside it and swapped in by the
  /// platform, [meanwhile] done as it is written.
  Future<void> throughTheCoordinator(
    BrushFrameStore store,
    void Function() meanwhile,
  ) async {
    late final String beside;
    final saving = service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
      rewriteWhole: true,
      onFullWriteLeftAt: (temp) => beside = temp,
    );
    meanwhile();
    await saving;
    await replaceProjectFileCoordinated(from: beside, to: path, stores: [store]);
  }

  final roads =
      <String, Future<void> Function(BrushFrameStore, void Function())>{
        'renamed over the file': (store, meanwhile) async {
          final saving = service.save(
            project: project,
            brushFrameStore: store,
            filePath: path,
            rewriteWhole: true,
          );
          meanwhile();
          await saving;
        },
        'moved in by the platform': (store, meanwhile) {
          aPlatformThatMoves();
          return throughTheCoordinator(store, meanwhile);
        },
        'copied in by the platform': (store, meanwhile) {
          aPlatformThatCopies();
          return throughTheCoordinator(store, meanwhile);
        },
        // A place that refuses a write beside the file.
        'written in the run\'s room and moved in': (store, meanwhile) async {
          aPlatformThatMoves();
          final staging = '${directory.path}/staged.anicel';
          final saving = service.save(
            project: project,
            brushFrameStore: store,
            filePath: staging,
          );
          meanwhile();
          await saving;
          await replaceProjectFileCoordinated(
            from: staging,
            to: path,
            stores: [store],
          );
        },
        'packed in place': (store, meanwhile) async {
          final saving = service.save(
            project: project,
            brushFrameStore: store,
            filePath: path,
          );
          meanwhile();
          await saving;
        },
      };

  for (final MapEntry(key: road, value: save) in roads.entries) {
    test('🎯$road: a cel moved and one copied meanwhile show their own '
        'pictures, and the next save writes them', () async {
      final store = await opened();
      await save(store, () {
        store
          ..rekeyFrames([(key('f3'), key('f9'))])
          ..copyCel(key('f4'), key('f10'))
          ..storeBakedSurface(key('f1'), inked(70));
      });

      expect(store.dirtyCelKeysSinceSave, {
        for (final frame in ['f1', 'f3', 'f9', 'f10']) key(frame),
      }, reason: 'what was done meanwhile is unsaved still, and no more');
      final pictures = {
        'f0': 90,
        'f1': 70,
        'f2': 3,
        'f4': 5,
        'f5': 6,
        'f9': 4,
        'f10': 5,
      };
      void expectEachIn(BrushFrameStore store, String where) {
        for (final MapEntry(key: frame, value: seed) in pictures.entries) {
          expect(
            pixelsOf(store.bakedSurfaceOrNull(key(frame))),
            pixelsOf(inked(seed)),
            reason: '$frame $where',
          );
        }
        expect(store.bakedSurfaceOrNull(key('f3')), isNull);
      }

      expectEachIn(store, 'after the save');
      expect(
        store.filesReadFrom.map((file) => file.replaceAll(r'\', '/')),
        {path},
      );

      FolderPicker.debugCoordinatedReplacer = null;
      final lost = await service.save(
        project: project,
        brushFrameStore: store,
        filePath: path,
      );
      expect(lost, isEmpty);
      final read = await service.open(filePath: path);
      expectEachIn(
        BrushFrameStore()..restoreFromFile(read.cels),
        'in the file the next save wrote',
      );
      expect(
        directory.listSync().map((file) => file.uri.pathSegments.last),
        ['project.anicel'],
        reason: 'no copy of the project is left beside it',
      );
    });
  }

  test('a copy no one shows, left unwritten beside the cel it was taken of, '
      'leaves that cel\'s move its picture', () async {
    final store = await opened();
    // Kept by the very ref f3 is, after it.
    store.copyCel(key('f3'), key('shown nowhere'));
    aPlatformThatMoves();
    final staging = '${directory.path}/staged.anicel';
    final saving = service.save(
      project: project,
      brushFrameStore: store,
      filePath: staging,
    );
    store.rekeyFrames([(key('f3'), key('f9'))]);
    await saving;
    await replaceProjectFileCoordinated(
      from: staging,
      to: path,
      stores: [store],
    );
    expect(pixelsOf(store.bakedSurfaceOrNull(key('f9'))), pixelsOf(inked(4)));
  });
}
