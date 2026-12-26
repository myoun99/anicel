// An expanded Photoshop layer is cut on a worker of its own, side by side
// (card a-layered-psd-is-unpacked-whole-before-it-is-cut): the isolate that
// paints takes its tiles, and lays on the engine only those a fit resamples
// (card a-raster-import-goes-gpu-cpu-gpu-cpu) — the cels the engine lays of
// the same layers. ↩️One worker read the document and cut them in turn, and
// before it the isolate that paints did.
import 'dart:typed_data';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/core/rgba_premultiply.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/import/cel_picture.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/services/import/psd_expand_import.dart';
import 'package:anicel/src/services/import/psd_layer_plan.dart';
import 'package:anicel/src/services/import/raster_cel_import.dart';
import 'package:anicel/src/services/photoshop/psd_reader.dart';
import 'package:anicel/src/services/straight_rgba_image.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/engine_pixels.dart';
import '../../helpers/psd_fixture.dart';

void main() {
  const document = CanvasSize(width: 150, height: 90);

  /// An opaque layer over [left]..[right] × [top]..[bottom], each pixel its
  /// own colour — a cut from the wrong rows or a slip of the place shows.
  PsdTestLayer layer(String name, int left, int top, int right, int bottom) {
    final width = right - left;
    final height = bottom - top;
    return PsdTestLayer(
      name: name,
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      planes: [
        for (final step in [5, 9, 3])
          Uint8List.fromList([
            for (var y = 0; y < height; y += 1)
              for (var x = 0; x < width; x += 1)
                (x * step + y * (step + 2)) % 256,
          ]),
      ],
    );
  }

  final bytes = buildPsd(
    width: document.width,
    height: document.height,
    layers: [
      layer('inside', 20, 10, 120, 70),
      // Past the document's left and bottom: only its part inside is laid.
      layer('past the side', -30, 5, 90, 110),
    ],
  );

  ImportIdMint mint() {
    var minted = 0;
    return ImportIdMint(
      nextLayerId: () => LayerId('L${minted += 1}'),
      nextFrameId: (_) => FrameId('F${minted += 1}'),
      nextCutId: () => const CutId('C1'),
    );
  }

  Future<PsdExpansion> expanded(
    CanvasSize? canvas,
    MediaFitMode fit, {
    bool newCut = false,
  }) async => (await readPsdExpansion(
    bytes: bytes,
    displayName: 'stack.psd',
    cutId: const CutId('c'),
    duration: 12,
    canvas: canvas,
    fit: fit,
    mint: mint(),
    newCut: newCut,
  ))!;

  /// The cel the engine lays of [source]'s part inside the document where
  /// [placement] puts it on [canvas] — the layer uploaded and held by it.
  Future<BitmapSurface> engineLaid(
    PsdLayer source,
    PsdLayerPlacement placement,
    CanvasSize canvas,
  ) async {
    final crop = placement.crop;
    final rgba = Uint8List(crop.width * crop.height * 4);
    for (var y = 0; y < crop.height; y += 1) {
      final from = ((crop.top + y) * source.width + crop.left) * 4;
      rgba.setRange(
        y * crop.width * 4,
        (y + 1) * crop.width * 4,
        source.pixels!,
        from,
      );
    }
    final picture = EnginePicture(
      await uploadRawRgba(
        premultipliedRgbaCopy(rgba),
        width: crop.width,
        height: crop.height,
      ),
    );
    try {
      return await layCelPicture(
        picture: picture,
        canvas: canvas,
        placement: rectPlacement(
          placement.rect,
          width: crop.width,
          height: crop.height,
        ),
      );
    } finally {
      picture.dispose();
    }
  }

  /// [ours] against the cels the engine lays of the document's layers where
  /// the plan of an expansion onto [canvas] by [fit] places them.
  Future<void> expectEngineLaid(
    PsdExpansion ours,
    CanvasSize canvas,
    MediaFitMode fit,
  ) async {
    final read = readPsdDocument(bytes);
    final plan = planPsdExpansion(
      document: read,
      displayName: 'stack.psd',
      cutId: const CutId('c'),
      duration: 12,
      canvas: canvas,
      fit: fit,
      mint: mint(),
      newCut: false,
    );
    expect(ours.cels, hasLength(plan.placements.length));
    expect(plan.placements, hasLength(2));
    for (final (index, placement) in plan.placements.indexed) {
      final theirs = await engineLaid(
        read.layers[placement.sourceIndex],
        placement,
        canvas,
      );
      expect(theirs.tiles, isNotEmpty);
      expectSameCel(ours.cels[index].surface, theirs);
    }
  }

  testWidgets('🎯laid 1:1 on a cut of its own, each layer is the cel the '
      'engine copies of it — and the engine runs nothing', (tester) async {
    await tester.runAsync(() async {
      final runs = debugLayRuns;
      final ours = await expanded(null, MediaFitMode.none, newCut: true);
      expect(debugLayRuns, runs);
      expect(ours.canvas, document);
      await expectEngineLaid(ours, document, MediaFitMode.none);
    });
  });

  testWidgets('🎯a cut of its own said another size is laid at that: its '
      'layers unwrapped still, each about the middle', (tester) async {
    await tester.runAsync(() async {
      const canvas = CanvasSize(width: 211, height: 133);
      final ours = await expanded(canvas, MediaFitMode.none, newCut: true);
      expect(ours.canvas, canvas);
      expect(ours.layers.any((layer) => layer.name == 'stack.psd'), isFalse);
      final joined = await expanded(canvas, MediaFitMode.none);
      for (final (index, cel) in ours.cels.indexed) {
        expect(
          cel.surface.tiles.keys,
          joined.cels[index].surface.tiles.keys,
          reason: 'laid as in a cut of that size that was there',
        );
      }
    });
  });

  testWidgets('stood 1:1 on a larger cut, half a pixel off its centre, each '
      'layer is the cel the engine copies of it', (tester) async {
    await tester.runAsync(() async {
      const canvas = CanvasSize(width: 211, height: 133);
      final runs = debugLayRuns;
      final ours = await expanded(canvas, MediaFitMode.none);
      expect(debugLayRuns, runs);
      await expectEngineLaid(ours, canvas, MediaFitMode.none);
    });
  });

  testWidgets('🎯fitted onto another cut, each layer is the cel the engine '
      'lays of it', (tester) async {
    await tester.runAsync(() async {
      const canvas = CanvasSize(width: 64, height: 48);
      for (final fit in [MediaFitMode.contain, MediaFitMode.stretch]) {
        final ours = await expanded(canvas, fit);
        await expectEngineLaid(ours, canvas, fit);
      }
    });
  });

  /// A stack of solid squares, each [side] pixels at [left] of a document
  /// [width] wide.
  Uint8List squares(int width, List<({int left, int side})> of) => buildPsd(
    width: width,
    height: 1600,
    layers: [
      for (final (index, (:left, :side)) in of.indexed)
        PsdTestLayer(
          name: '$index',
          left: left,
          top: 0,
          right: left + side,
          bottom: side,
          planes: psdSolidPlanes(side, side, [index + 1, 0, 0]),
        ),
    ],
  );

  Future<List<BitmapSurface>> laid(Uint8List bytes, CanvasSize? canvas) async {
    final expansion = await readPsdExpansion(
      bytes: bytes,
      displayName: 'squares.psd',
      cutId: const CutId('c'),
      duration: 12,
      canvas: canvas,
      fit: MediaFitMode.none,
      mint: mint(),
      newCut: true,
    );
    return [for (final cel in expansion!.cels) cel.surface];
  }

  testWidgets('🚨the cels stand in the document\'s order, whichever worker is '
      'done first', (tester) async {
    await tester.runAsync(() async {
      debugWorkersRunHere = false;
      addTearDown(() => debugWorkersRunHere = true);
      final surfaces = await laid(
        squares(1600, [
          (left: 0, side: 1600),
          for (var i = 1; i < 6; i += 1) (left: 0, side: 8),
        ]),
        null,
      );
      expect(
        [for (final surface in surfaces) surface.tiles.values.first.pixels[0]],
        [1, 2, 3, 4, 5, 6],
      );
    });
  });

  testWidgets('a layer that falls past the canvas it is laid on is an empty '
      'cel', (tester) async {
    await tester.runAsync(() async {
      final surfaces = await laid(
        squares(8000, [(left: 0, side: 8), (left: 3996, side: 8)]),
        const CanvasSize(width: 64, height: 1600),
      );
      expect(surfaces.first.tiles, isEmpty);
      expect(surfaces.last.tiles, isNotEmpty);
    });
  });
}
