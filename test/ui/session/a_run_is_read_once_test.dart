import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/media_asset.dart' show MediaFitMode;
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../helpers/temp_dir.dart';

/// 🗣️F-679 (유저 2026-12-09): 「임포트하는중도 빠르게 할수있으면 좋고」 — each
/// picture of a numbered run is read ONCE, for the fold and for the cel it
/// becomes (`ProjectImportDoors.importPictureRun`). ↩️It was read to fold,
/// let go of, and read again to bake: about half of the import.
///
/// 🧪What says so is the disk: the files are gone the moment the last one has
/// read, so a cel that is drawn was made off that read.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('anicel-run-once'));
  tearDown(() => deleteTempQuietly(dir));

  const width = 5;
  const height = 3;

  /// Picture [n] of a run: opaque, no two of its pixels the same colour, and
  /// none of another's.
  img.Image picture(int n, {int width = width, int height = height}) {
    final made = img.Image(width: width, height: height, numChannels: 4);
    for (final pixel in made) {
      pixel.setRgba(n * 20, 100 + pixel.x * 10, 50 + pixel.y * 10, 255);
    }
    return made;
  }

  String write(String name, Uint8List bytes) =>
      (File('${dir.path}/$name')..writeAsBytesSync(bytes)).path;

  /// The run of [paths] brought in — its files gone once they have read,
  /// where [gone] — and the row it lands, with the positions that did not
  /// bake.
  Future<
    ({EditorSessionManager session, Layer? row, List<int> failed, int read})
  >
  bring(
    WidgetTester tester,
    List<String> paths, {
    bool gone = true,
    int? room,
    ImportFileSettings settings = const ImportFileSettings(),
    void Function(EditorSessionManager session)? before,
    void Function(int done, int total)? onLaid,
  }) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    before?.call(session);
    if (room != null) {
      session.renderCaches.brushFrameStore.hotCelByteBudget = room;
    }
    final rowsBefore = {
      for (final layer in session.requireActiveCut.layers) layer.id,
    };
    final failed = <int>[];
    var read = 0;
    await tester.runAsync(
      () => session.importDoors.importPictureRun(
        files: [
          for (final (index, path) in paths.indexed)
            (path: path, label: '${index + 1}'),
        ],
        name: 'run',
        settings: settings,
        onReadProgress: (done, total) {
          read = done;
          if (gone && done == total) {
            for (final path in paths) {
              File(path).deleteSync();
            }
          }
        },
        onRenderProgress: onLaid,
        onCelFailed: failed.add,
      ),
    );
    return (
      session: session,
      row: session.requireActiveCut.layers
          .where((layer) => !rowsBefore.contains(layer.id))
          .where((layer) => layer.name == 'run')
          .firstOrNull,
      failed: failed,
      read: read,
    );
  }

  /// The pixels of [row]'s cels, each a [width] × [height] picture standing in
  /// the middle of the cut — null for a cel with none.
  List<List<int>?> pixelsOf(EditorSessionManager session, Layer row) {
    final cut = session.requireActiveCut;
    final canvas = cut.canvasSize;
    final left = ((canvas.width - width) / 2).roundToDouble().toInt();
    final top = ((canvas.height - height) / 2).roundToDouble().toInt();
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
            for (var y = 0; y < height; y += 1)
              for (var x = 0; x < width; x += 1)
                for (var channel = 0; channel < 4; channel += 1)
                  byteAt(cel, left + x, top + y, channel),
          ],
          null => null,
        },
    ];
  }

  List<int> bytesOf(img.Image picture) =>
      picture.getBytes(order: img.ChannelOrder.rgba);

  testWidgets('🎯its cels are drawn though its files are gone once read', (
    tester,
  ) async {
    final pictures = [for (var n = 1; n <= 7; n += 1) picture(n)];
    final came = await bring(tester, [
      for (final (index, picture) in pictures.indexed)
        write('A${index + 1}.png', img.encodePng(picture)),
    ]);
    expect(came.failed, isEmpty);
    expect(came.read, 7);
    expect(
      pixelsOf(came.session, came.row!),
      [for (final picture in pictures) bytesOf(picture)],
    );
  });

  testWidgets('🚨★★★however many its cels, they are told of ONCE as they '
      'land — each telling has the green band read the film anew', (
    tester,
  ) async {
    final told = <String>[];
    final laid = <(int, int)>[];
    final came = await bring(
      tester,
      [
        for (var n = 1; n <= 7; n += 1)
          write('A$n.png', img.encodePng(picture(n))),
      ],
      before: (session) {
        final store = session.renderCaches.brushFrameStore;
        store.celPixelRevision.addListener(() => told.add('pixels'));
        store.celContentRevision.addListener(
          () => told.add('${store.celsLastCrossed.length} drawn'),
        );
      },
      onLaid: (done, total) => laid.add((done, total)),
    );
    expect(came.failed, isEmpty);
    expect(came.row!.frames, hasLength(7), reason: 'premise');
    expect(told, ['pixels', '7 drawn']);
    expect(laid, [(7, 7)]);
  });

  testWidgets('one held on is the cel before it, and the ones after it are '
      'their own', (tester) async {
    final pictures = [picture(1), picture(1), picture(2), picture(2)];
    final came = await bring(tester, [
      for (final (index, picture) in pictures.indexed)
        write('A${index + 1}.png', img.encodePng(picture)),
    ]);
    expect(came.failed, isEmpty);
    expect(came.row!.frames.map((cel) => cel.name), ['1', '3']);
    expect(pixelsOf(came.session, came.row!), [
      bytesOf(picture(1)),
      bytesOf(picture(2)),
    ]);
  });

  testWidgets('🚨past the room the drawings have, no more of them wait: the '
      'rest are read again as they are laid', (tester) async {
    final pictures = [for (var n = 1; n <= 9; n += 1) picture(n)];
    List<String> written() => [
      for (final (index, picture) in pictures.indexed)
        write('A${index + 1}.png', img.encodePng(picture)),
    ];
    // Gone, they cannot be: only the ones read before the room was gone are
    // drawn — as many as are read at once, at the most.
    final without = await bring(tester, written(), room: 1);
    final drawn = [
      for (final cel in pixelsOf(without.session, without.row!))
        ?cel,
    ];
    expect(without.row!.frames, hasLength(9));
    expect(drawn, isNotEmpty);
    expect(drawn.length, lessThan(9));
    expect(without.failed, hasLength(9 - drawn.length));

    final laid = <int>[];
    final there = await bring(
      tester,
      written(),
      room: 1,
      gone: false,
      onLaid: (done, total) => laid.add(done),
    );
    expect(there.failed, isEmpty);
    // The ones that waited together, then each of the rest as it is made.
    expect(laid, [for (var at = laid.first; at <= 9; at += 1) at]);
    // And with room for none, nothing is told of before the first is made.
    final each = <int>[];
    await bring(
      tester,
      written(),
      room: 0,
      gone: false,
      onLaid: (done, total) => each.add(done),
    );
    expect(each, [for (var at = 1; at <= 9; at += 1) at]);
    expect(
      pixelsOf(there.session, there.row!),
      [for (final picture in pictures) bytesOf(picture)],
    );
  });

  testWidgets('laid at a fit that grows it, it is laid as it was: the cut\'s '
      'own height, off the one read', (tester) async {
    final paths = [
      for (var n = 1; n <= 2; n += 1)
        write('A$n.png', img.encodePng(picture(n))),
    ];
    final came = await bring(
      tester,
      paths,
      settings: const ImportFileSettings(fit: MediaFitMode.stretch),
    );
    expect(came.failed, isEmpty);
    final cut = came.session.requireActiveCut;
    for (final frame in came.row!.frames) {
      final cel = came.session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
        came.session.brushFrameKeyForCut(
          cut,
          came.row!.id,
          PictureId.first(frame.id),
        ),
      );
      expect(cel?.laidBounds?.width, cut.canvasSize.width);
      expect(cel?.laidBounds?.height, cut.canvasSize.height);
    }
  });

  testWidgets('into a new cut, they stand on the first one\'s size', (
    tester,
  ) async {
    final session = (await bring(
      tester,
      [
        write('A1.png', img.encodePng(picture(1))),
        write('A2.png', img.encodePng(picture(2, width: 9, height: 9))),
      ],
      settings: const ImportFileSettings(into: ImportDestination.newCut),
    )).session;
    final cut = session.repository.requireProject().tracks
        .expand((track) => track.cuts)
        .singleWhere((cut) => cut.layers.any((layer) => layer.name == 'run'));
    expect(cut.canvasSize, const CanvasSize(width: width, height: height));
    final row = cut.layers.singleWhere((layer) => layer.name == 'run');
    for (final frame in row.frames) {
      final cel = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
        session.brushFrameKeyForCut(cut, row.id, PictureId.first(frame.id)),
      );
      expect(cel?.canvasSize, cut.canvasSize, reason: 'cel ${frame.name}');
      expect(cel?.tiles, isNotEmpty);
    }
  });

  group('a TGA, which the engine reads none of', () {
    testWidgets('🎯is read once too, and is the picture its PNG is — and '
        'folds with it', (tester) async {
      final came = await bring(tester, [
        write('A1.tga', img.encodeTga(picture(1))),
        write('A2.png', img.encodePng(picture(1))),
        write('A3.tga', img.encodeTga(picture(2))),
      ]);
      expect(came.failed, isEmpty);
      expect(came.row!.frames.map((cel) => cel.name), ['1', '3']);
      expect(pixelsOf(came.session, came.row!), [
        bytesOf(picture(1)),
        bytesOf(picture(2)),
      ]);
    });

    testWidgets('🚨that breaks off lands no row of the run', (tester) async {
      final whole = img.encodeTga(picture(2));
      final came = await bring(tester, gone: false, [
        write('A1.tga', img.encodeTga(picture(1))),
        write('A2.tga', whole.sublist(0, whole.length ~/ 2)),
      ]);
      expect(came.row, isNull);
    });
  });
}
