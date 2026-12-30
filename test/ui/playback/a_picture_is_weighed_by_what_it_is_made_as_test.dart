import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/movie_cel.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/services/playback/playback_lap.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/playback/playback_prerender_scheduler.dart';

import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';

/// Card playback-picture-weight-estimates (F-365 ③): the warmer asks the
/// playback line for room before it makes a picture, and it weighed a row as
/// the canvas — 🔬a cut's head asked 1.5–2× what it weighed, and one inked
/// onto the pasteboard less (10-15, PC, a copy of the user's project). A
/// picture is weighed by the plan its image is made by, once what its
/// making reads first is read. ↩️A row's image was weighed so too, a cel's
/// shape by a row's kind at every level, until no row image was made
/// (one-picture-per-frame ②-5b-1).
void main() {
  opensTheEnginesScreens();
  // Two tiles across and two down, at the engine's side.
  const tileSide = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * tileSide, height: 2 * tileSide);
  // The canvas as its picture lies.
  final canvasBytes = EngineStackScreen.bytesOver(canvasSize.canvasRect);

  final cut = Cut(
    id: const CutId('c'),
    name: 'c',
    duration: 1,
    canvasSize: canvasSize,
    layers: const [],
  );
  final key = BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: cut.id,
    layerId: const LayerId('l'),
    pictureId: const PictureId.first(FrameId('a')),
  );
  final picture = (cut: cut, frameIndex: 0, paintPaper: true, ghosts: FrameGhosts.none);

  /// A tile of one red, [shade] of it: no two shades the same bytes.
  BitmapTile red([int shade = 255]) => BitmapTile(
    size: tileSide,
    pixels: Uint8List.fromList([
      for (var i = 0; i < tileSide * tileSide; i += 1) ...[shade, 0, 0, 255],
    ]),
  );

  /// A cel inked whole at each of [tiles], each in a shade of its own.
  BitmapSurface inkedAt(List<TileCoord> tiles) => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: tileSide,
    tiles: {
      for (final (shade, at) in tiles.indexed) at: red(255 - 30 * shade),
    },
  );

  BitmapSurface inACorner() => inkedAt([TileCoord(x: 0, y: 0)]);

  /// Ink on every tile of the canvas and on two past it.
  ///
  /// 🚨NO TWO TILES OF THE PICTURE ALIKE, AND NONE THE PAPER'S ALONE
  /// (2026-11-19, 관제's order once master went red): pictures made of the
  /// same keep one tile and a picture weighs the tiles it made (🗣️유저
  /// 2026-11-18, F-610-Q2 「같은 타일은 한 벌만」 — 710618af0). ↩️Two red
  /// tiles past a bare canvas, till then: the canvas's four tiles, the
  /// paper's alone, came to be one tile, so the picture weighed three where
  /// its plan weighs it ahead as six — under the canvas's four, the premise
  /// these tests stand on. The product weighs right; the picture drawn
  /// here was the one thing of its kind a share makes lighter.
  /// ↩️Ahead, a plan weighed every tile it lays on, shared or not, till
  /// the change after (2026-11-19, `Kept::tiles_made`): it is weighed by
  /// the tiles its making runs for, and the picture that was drawn here
  /// is that change's pin ([pastABareCanvas]).
  BitmapSurface onThePasteboard() => inkedAt([
    TileCoord(x: -1, y: -1),
    for (var y = 0; y < 2; y += 1)
      for (var x = 0; x < 2; x += 1) TileCoord(x: x, y: y),
    TileCoord(x: 2, y: 2),
  ]);

  /// Ink on two tiles past a canvas with none on it: six tiles its plan
  /// lays on — the canvas's four the paper's alone, one tile for the four.
  BitmapSurface pastABareCanvas() =>
      inkedAt([TileCoord(x: -1, y: -1), TileCoord(x: 2, y: 2)]);

  CanvasLayerImageRequest asItLies() =>
      CanvasLayerImageRequest(frameKey: key, opacity: 1);

  FramePictures picturesOf(
    LayerFrameImageCache images, {
    List<CompositeNode<CanvasStackRow>> Function(int frame)? rowsAt,
  }) {
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    return FramePictures(
      store: store,
      layerImages: images,
      stackOf: (picture) =>
          rowsAt?.call(picture.frameIndex) ?? [CompositeLeaf(asItLies())],
      pageOf: (picture) => (
        canvasSize: picture.cut.canvasSize,
        pasteboardReach: PasteboardReach.whole,
        paintPaper: picture.paintPaper,
        paperBackground: ProjectBackground.defaultBackground,
        look: null,
      ),
    );
  }

  testWidgets('🚨a cel still in the file is weighed as the canvas, reading '
      'nothing, until what its making reads first is read — then as the '
      'picture it is made as', (tester) async {
    await tester.runAsync(() async {
      final store = BrushFrameStore();
      keepInAFile(store, {key: onThePasteboard()});
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(images);

      expect(await pictures.bytesToMake(picture), canvasBytes);
      expect(
        store.hotBakedSurfaceOrNull(key),
        isNull,
        reason: 'weighing read nothing',
      );

      await pictures.readIn(picture);
      final weight = await pictures.bytesToMake(picture);
      expect(await pictures.make(picture, shouldAbort: () => false), isTrue);

      expect(weight, pictures.weighNew(picture, {}));
      expect(
        weight,
        greaterThan(canvasBytes),
        reason: '⛔premise: ink past the canvas',
      );
    });
  });

  // 🗣️유저 2026-11-18 (F-610-Q2): 「같은 타일은 한 벌만」 — and the room is
  // asked for what a picture comes to weigh. ↩️Weighed ahead as every tile
  // it lays on, this picture was asked room for six tiles and weighed
  // three (🔬2026-11-19, master red: 393,216 against 196,608).
  testWidgets('🚨a picture is weighed ahead by the tiles its making comes to '
      'make — the tiles of its paper alone are one — not by every tile it '
      'lays on', (tester) async {
    await tester.runAsync(() async {
      final store = BrushFrameStore();
      keepInAFile(store, {key: pastABareCanvas()});
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(images);
      final tileBytes = canvasBytes ~/ 4;

      await pictures.readIn(picture);
      final weight = await pictures.bytesToMake(picture);
      expect(await pictures.make(picture, shouldAbort: () => false), isTrue);

      expect(
        weight,
        3 * tileBytes,
        reason: 'the paper once and the two inked, of the six it lays on',
      );
      expect(weight, pictures.weighNew(picture, {}));
    });
  });

  testWidgets('🚨a cel that will not read is weighed as the canvas: reading it '
      'in throws nothing, and reads nothing on this thread — its making says '
      'why', (tester) async {
    await tester.runAsync(() async {
      final store = BrushFrameStore();
      final kept = keepInAFile(store, {key: onThePasteboard()});
      File(kept[key]!.filePath).deleteSync();
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(images);

      await pictures.readIn(picture);

      expect(await pictures.bytesToMake(picture), canvasBytes);
    });
  });

  testWidgets('🚨reading a picture in reads the cels not in hand, and no cel '
      'another frame has read already', (tester) async {
    await tester.runAsync(() async {
      final other = BrushFrameKey(
        projectId: key.projectId,
        trackId: key.trackId,
        cutId: key.cutId,
        layerId: const LayerId('m'),
        pictureId: const PictureId.first(FrameId('b')),
      );
      final store = _LooksRecorded();
      keepInAFile(store, {key: inACorner(), other: inACorner()});
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(
        images,
        rowsAt: (frame) => [
          CompositeLeaf(asItLies()),
          if (frame == 1)
            CompositeLeaf(CanvasLayerImageRequest(frameKey: other, opacity: 1)),
        ],
      );
      await pictures.readIn(picture);
      expect(await pictures.make(picture, shouldAbort: () => false), isTrue);
      store.looked.clear();

      await pictures.readIn((
        cut: cut,
        frameIndex: 1,
        paintPaper: true,
        ghosts: FrameGhosts.none,
      ));

      expect(store.looked, [other]);
    });
  });

  testWidgets('🚨a walk reading its picture in asks the room for nothing once '
      'it has been replaced', (tester) async {
    await tester.runAsync(() async {
      final store = _LookAheadHeld();
      keepInAFile(store, {key: inACorner()});
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final room = _Asked();
      final scheduler = PlaybackPrerenderScheduler(
        pictures: picturesOf(images),
        resolveCut: (_) => cut,
        room: room,
        idleDelay: Duration.zero,
      );
      addTearDown(scheduler.dispose);

      scheduler.follow(
        PlayingDemand(
          lap: const PlaybackLap.whole(1),
          loops: () => false,
          playhead: () => 0,
          picturesOf: (frame) => [(
            cut: cut,
            frameIndex: frame,
            paintPaper: true,
            ghosts: FrameGhosts.none,
          )],
          playlistFrameOf: (_, frame) => frame,
        ),
      );
      await store.asked.future;
      scheduler.cancel();
      store.held.complete();
      await store.reading;
      await pumpEventQueue();

      expect(room.asked, isEmpty);
    });
  });

  testWidgets('🚨the walk asks the room for what its picture will be made as '
      '— its cel read first, not weighed as the canvas', (tester) async {
    await tester.runAsync(() async {
      final store = BrushFrameStore();
      keepInAFile(store, {key: onThePasteboard()});
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(images);
      final room = _Asked();
      final scheduler = PlaybackPrerenderScheduler(
        pictures: pictures,
        resolveCut: (_) => cut,
        room: room,
        idleDelay: Duration.zero,
      );
      addTearDown(scheduler.dispose);

      scheduler.follow(
        PlayingDemand(
          lap: const PlaybackLap.whole(1),
          loops: () => false,
          playhead: () => 0,
          picturesOf: (frame) => [(
            cut: cut,
            frameIndex: frame,
            paintPaper: true,
            ghosts: FrameGhosts.none,
          )],
          playlistFrameOf: (_, frame) => frame,
        ),
      );
      await patiently(scheduler.idle);

      expect(pictures.has(picture), isTrue, reason: '⛔premise: it was made');
      final weight = pictures.weighNew(picture, {});
      expect(weight, greaterThan(canvasBytes), reason: '⛔premise');
      expect(room.asked.first, weight);
    });
  });

  testWidgets('🚨and of a movie, its picture decoded first — as what fills '
      'the store before a frame is composed decodes it', (tester) async {
    await tester.runAsync(() async {
      final movie = BrushFrameKey(
        projectId: key.projectId,
        trackId: key.trackId,
        cutId: key.cutId,
        layerId: key.layerId,
        pictureId: PictureId.first(movieCelFrameId(key.pictureId.cel, 0)),
      );
      final store = BrushFrameStore();
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(
        images,
        rowsAt: (_) => [
          CompositeLeaf(CanvasLayerImageRequest(frameKey: movie, opacity: 1)),
        ],
      );
      final room = _Asked();
      final scheduler = PlaybackPrerenderScheduler(
        pictures: pictures,
        resolveCut: (_) => cut,
        room: room,
        idleDelay: Duration.zero,
        beforeCompose: (_, _) async {
          if (!store.hasMovieCel(movie, canvasSize)) {
            store.installMovieCel(movie, inACorner());
          }
        },
      );
      addTearDown(scheduler.dispose);

      scheduler.follow(
        PlayingDemand(
          lap: const PlaybackLap.whole(1),
          loops: () => false,
          playhead: () => 0,
          picturesOf: (_) => [picture],
          playlistFrameOf: (_, frame) => frame,
        ),
      );
      await patiently(scheduler.idle);

      expect(pictures.has(picture), isTrue, reason: '⛔premise: it was made');
      final weight = pictures.weighNew(picture, {});
      expect(weight, lessThan(canvasBytes), reason: '⛔premise');
      expect(room.asked.first, weight);
    });
  });
}

/// A store whose look ahead waits for [held], saying when it is asked —
/// a walk reads its picture's cels in as looks (card
/// `one-cut-of-fnk02-holds-nine-gigabytes`, Q1).
class _LookAheadHeld extends BrushFrameStore {
  final Completer<void> asked = Completer();
  final Completer<void> held = Completer();
  late Future<BitmapSurface?> reading;

  @override
  Future<BitmapSurface?> lookAhead(
    BrushFrameKey key, {
    required CanvasSize canvasSize,
  }) {
    if (!asked.isCompleted) {
      asked.complete();
    }
    return reading = held.future.then(
      (_) => super.lookAhead(key, canvasSize: canvasSize),
    );
  }
}

/// A store saying which cels it was asked to look at ahead.
class _LooksRecorded extends BrushFrameStore {
  final List<BrushFrameKey> looked = [];

  @override
  Future<BitmapSurface?> lookAhead(
    BrushFrameKey key, {
    required CanvasSize canvasSize,
  }) {
    looked.add(key);
    return super.lookAhead(key, canvasSize: canvasSize);
  }
}

/// A room with space for everything, saying what it was asked for.
class _Asked implements PictureRoom {
  final List<int> asked = [];

  @override
  int get bytes => 1 << 30;

  @override
  bool makeRoomFor({required int bytes, required int step}) {
    asked.add(bytes);
    return true;
  }

  @override
  bool isReadAhead({required int bytes, required int from}) => true;

  @override
  Future<bool> readAhead({
    required int bytes,
    required int from,
    required Future<bool> Function() aside,
  }) async => true;

  @override
  void letGoPastTheWindow({
    required int bytes,
    required int step,
    required int from,
  }) {}
}
