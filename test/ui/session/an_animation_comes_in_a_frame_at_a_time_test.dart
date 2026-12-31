import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_import_doors.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_room_that_refuses.dart';
import '../../helpers/film_gif.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/watched_engine_frames.dart';

/// An animated picture comes in a frame at a time, each read once for the
/// fold and for the cel it becomes — as a numbered run's pictures are
/// (`a_run_is_read_once_test`), by the same code (card
/// an-animated-picture-is-unrolled-whole-as-it-comes-in).
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('anicel-animation'));
  tearDown(() => deleteTempQuietly(dir));

  EditorSessionManager newSession() {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    return session;
  }

  /// What importing the file at [path] into the cut of [session] throws.
  Future<Object?> thrownBy(
    WidgetTester tester,
    EditorSessionManager session,
    String path, {
    int? onlyFrame,
    bool carried = false,
  }) async {
    Object? thrown;
    await tester.runAsync(() async {
      try {
        await session.importDoors.importImageFile(
          path: path,
          destination: ImportDestination.activeCutLayer,
          copyIntoProject: carried,
          inFrame: onlyFrame ?? 0,
          outFrame: onlyFrame,
        );
      } on Object catch (error) {
        thrown = error;
      }
    });
    return thrown;
  }

  /// [gif] brought into the cut of [session] — the row it lands.
  Future<Layer> bring(
    WidgetTester tester,
    EditorSessionManager session,
    Uint8List gif, {
    int inFrame = 0,
    int? outFrame,
    bool rasterize = false,
  }) async {
    final path = '${dir.path}${Platform.pathSeparator}film.gif';
    File(path).writeAsBytesSync(gif);
    final before = {
      for (final layer in session.requireActiveCut.layers) layer.id,
    };
    await tester.runAsync(
      () => session.importDoors.importImageFile(
        path: path,
        destination: ImportDestination.activeCutLayer,
        copyIntoProject: false,
        inFrame: inFrame,
        outFrame: outFrame,
        rasterize: rasterize,
      ),
    );
    return session.requireActiveCut.layers.singleWhere(
      (layer) => !before.contains(layer.id),
    );
  }

  /// The pixels of [row]'s cels, each a picture standing in the middle of the
  /// cut — null for a cel with none.
  List<List<int>?> pixelsOf(EditorSessionManager session, Layer row) {
    final cut = session.requireActiveCut;
    final canvas = cut.canvasSize;
    final left = (canvas.width - filmGifWidth) ~/ 2;
    final top = (canvas.height - filmGifHeight) ~/ 2;
    int byteAt(BitmapSurface cel, int x, int y, int channel) {
      final side = cel.tileSize;
      final tile = cel.tiles[TileCoord(x: x ~/ side, y: y ~/ side)];
      return tile?.pixels[((y % side) * side + x % side) * 4 + channel] ?? 0;
    }

    return [
      for (final frame in row.frames)
        switch (session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
          session.brushFrameKeyForCut(cut, row.id, PictureId.first(frame.id)),
        )) {
          final cel? => [
            for (var y = 0; y < filmGifHeight; y += 1)
              for (var x = 0; x < filmGifWidth; x += 1)
                for (var channel = 0; channel < 4; channel += 1)
                  byteAt(cel, left + x, top + y, channel),
          ],
          null => null,
        },
    ];
  }

  final twelve = [for (var n = 0; n < 12; n += 1) n];

  testWidgets('🎯each frame is decoded once, and no more of them are in hand '
      'than are read at once', (tester) async {
    final watched = WatchedEngineFrames();
    final session = newSession();

    final row = await bring(tester, session, filmGif(twelve));

    expect(pixelsOf(session, row), [for (final n in twelve) filmGifPixels(n)]);
    expect(watched.decoded, 12);
    expect(ProjectImportDoors.picturesAtOnce, lessThan(12), reason: 'premise');
    expect(
      watched.mostInHand,
      lessThanOrEqualTo(ProjectImportDoors.picturesAtOnce),
    );
    expect(watched.inHand, 0);
  });

  testWidgets('read one at a time, one is in hand: each is let go of before '
      'the next is decoded', (tester) async {
    final atOnce = ProjectImportDoors.picturesAtOnce;
    addTearDown(() => ProjectImportDoors.picturesAtOnce = atOnce);
    ProjectImportDoors.picturesAtOnce = 1;
    final watched = WatchedEngineFrames();

    await bring(tester, newSession(), filmGif(twelve));

    expect(watched.decoded, 12);
    expect(watched.mostInHand, 1);
  });

  testWidgets('🎯a span of it decodes none past its end, and its cels are the '
      'span\'s', (tester) async {
    final watched = WatchedEngineFrames();
    final session = newSession();

    final row = await bring(
      tester,
      session,
      filmGif(twelve),
      inFrame: 3,
      outFrame: 5,
    );

    expect(pixelsOf(session, row), [
      for (final n in [3, 4, 5]) filmGifPixels(n),
    ]);
    expect(row.frames.map((frame) => frame.filePicture), [3, 4, 5]);
    expect(watched.decoded, 6);
    expect(watched.inHand, 0);
  });

  testWidgets('one held on is the cel before it, and the ones after it are '
      'their own', (tester) async {
    final session = newSession();

    final row = await bring(
      tester,
      session,
      filmGif([4, 4, 7, 7, 7, 4]),
      rasterize: true,
    );

    expect(pixelsOf(session, row), [
      for (final n in [4, 7, 4]) filmGifPixels(n),
    ]);
    expect(row.mediaReference, isNull, reason: 'baked, as it was asked');
  });

  testWidgets('one alone in its span is a still, off its one read', (
    tester,
  ) async {
    final watched = WatchedEngineFrames();
    final session = newSession();

    final row = await bring(
      tester,
      session,
      filmGif(twelve),
      inFrame: 2,
      outFrame: 2,
    );

    expect(pixelsOf(session, row), [filmGifPixels(2)]);
    expect(watched.decoded, 3);
    expect(watched.inHand, 0);
  });

  testWidgets('🚨past the room the drawings have, the rest are read once more '
      'as they are laid — in the file\'s order, no frame a third time', (
    tester,
  ) async {
    final watched = WatchedEngineFrames();
    final session = newSession();
    session.renderCaches.brushFrameStore.hotCelByteBudget = 0;

    final row = await bring(tester, session, filmGif(twelve));

    expect(pixelsOf(session, row), [for (final n in twelve) filmGifPixels(n)]);
    expect(watched.decoded, 24);
    expect(watched.inHand, 0);
  });

  testWidgets('🚨a frame that does not read lands no row, is thrown, and '
      'leaves no picture', (tester) async {
    final watched = WatchedEngineFrames();
    final session = newSession();
    final rows = session.requireActiveCut.layers.length;
    final path = '${dir.path}${Platform.pathSeparator}torn.gif';
    File(path).writeAsBytesSync(filmGifBrokenOff(twelve));

    expect(await thrownBy(tester, session, path), isFormatException);
    expect(session.requireActiveCut.layers, hasLength(rows));
    expect(watched.decoded, greaterThan(1));
    expect(watched.inHand, 0);
  });

  testWidgets('a still whose bytes could not be kept lands nothing, and '
      'leaves no picture either', (tester) async {
    final watched = WatchedEngineFrames();
    final session = newSession();
    final rows = session.requireActiveCut.layers.length;
    final path = '${dir.path}${Platform.pathSeparator}film.gif';
    File(path).writeAsBytesSync(filmGif(twelve));
    refuseTheRoom();

    expect(
      await thrownBy(tester, session, path, onlyFrame: 2, carried: true),
      isA<FileSystemException>(),
    );
    expect(session.requireActiveCut.layers, hasLength(rows));
    expect(watched.decoded, 3, reason: 'premise: its picture was read');
    expect(watched.inHand, 0);
  });
}
