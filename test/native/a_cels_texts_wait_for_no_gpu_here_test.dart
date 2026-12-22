import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/cel_text_laying.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/cel_text_fixture.dart';
import '../helpers/poll_until.dart';

/// 🚨★A CEL'S TEXTS ARE LAID OVER IT WITH NO WAIT FOR THE GPU ON THE THREAD
/// THAT ASKS (card the-ui-isolate-still-waits-for-the-gpu-in-places,
/// 2026-12-19): they are laid as the cel is drawn — a tile at a time under
/// the pen, and again at the first build after each commit and undo —, and
/// each plate stood there till the GPU had done all it was handed before.
/// What they show is the stamp's bytes still
/// (a_text_is_laid_as_a_stamp_is_test.dart).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final a = TileCoord(x: 0, y: 0);
  final b = TileCoord(x: 1, y: 0);

  final letters = tileOf({
    (40, 12): [200, 100, 50, 255],
    (90, 70): [200, 100, 50, 3],
  });

  /// A tile inked at [x], [y], told the box it fills, as a stroke's landing
  /// is — a tile of its own each time, under which nothing was laid yet.
  BitmapTile inkedAt(int x, int y) {
    final tile = tileOf({
      (x, y): [10, 20, 30, 255],
    });
    expect(tile.inkBounds, isNotNull, reason: '⛔premise: its box is told');
    return tile;
  }

  BitmapSurface carrying(BitmapSurface drawing, [Iterable<TileCoord>? over]) =>
      drawing.withTexts([
        textOf(1, plate: {for (final coord in over ?? [a, b]) coord: letters}),
      ]);

  /// What a scan of [tile]'s bytes finds, asked of a tile told nothing.
  TileInkBounds? scanned(BitmapTile tile) =>
      BitmapTile(size: tile.size, pixels: tile.pixels).inkBounds;

  test('🚨a cel\'s texts are laid while the engine\'s thread stands still — '
      'on tiles the engine alone holds, their ink and its box said', () {
    // ⛔premise: the pages they land on made, and the plate handed up — a
    // page is made on the engine's thread, which stands still below.
    celSurfaceWithTextsLaid(carrying(drawingOf({a: inkedAt(1, 1)})));
    final waits = debugWaitsHere;
    final stand = appGpuEngine.debugStandHold();

    final laid = celSurfaceWithTextsLaid(
      carrying(drawingOf({a: inkedAt(120, 7), b: inkedAt(60, 100)})),
    );
    final ink = [for (final coord in [a, b]) laid.tileAt(coord)!.hasInk];
    final boxes = [for (final coord in [a, b]) laid.tileAt(coord)!.inkBounds];

    expect(stand.letGo(), isTrue, reason: 'a wait for the engine\'s thread');
    expect(debugWaitsHere, waits, reason: 'a wait for the GPU here');
    expect(
      [for (final coord in [a, b]) laid.tileAt(coord)!.isOnlyOnEngine],
      [true, true],
      reason: 'LIVENESS: the engine laid them',
    );
    expect(ink, [true, true]);
    // ⛔Mutation: the box of the letters alone, or of the drawing.
    expect(boxes, [
      for (final coord in [a, b]) scanned(laid.tileAt(coord)!),
    ]);
    expect(boxes.first, isNot(scanned(letters)), reason: 'fixture');
  });

  test('a plate the engine alone holds is asked its ink and read back once '
      'each for all its tiles, and laid over another drawing it is asked '
      'nothing', () {
    final ledger = EngineTileLedger.instance;
    final text = textOf(1, plate: {
      for (final coord in [a, b])
        coord: ledger.debugOnEngine(tileOf({
          (30 + coord.x, 9): [5, 6, 7, 255],
        })),
    });
    BitmapSurface over(int x) =>
        drawingOf({a: inkedAt(x, 1), b: inkedAt(x, 1)}).withTexts([text]);
    final first = over(11);
    final next = over(12);

    final waits = debugWaitsHere;
    celSurfaceWithTextsLaid(first);
    expect(debugWaitsHere - waits, 2, reason: 'a wait a tile');
    celSurfaceWithTextsLaid(next);
    expect(debugWaitsHere - waits, 2, reason: 'asked again');
  });

  test('over bare paper such a plate is shown as it is, its ink asked and '
      'nothing read back', () {
    final ledger = EngineTileLedger.instance;
    final plate = {
      for (final coord in [a, b])
        coord: ledger.debugOnEngine(tileOf({
          (30 + coord.x, 9): [5, 6, 7, 255],
        })),
    };
    final waits = debugWaitsHere;

    final laid = celSurfaceWithTextsLaid(
      drawingOf({}).withTexts([textOf(1, plate: plate)]),
    );

    expect(debugWaitsHere - waits, 1, reason: 'a read back a tile');
    for (final coord in [a, b]) {
      expect(laid.tileAt(coord), same(plate[coord]));
    }
  });

  test('over a tile nobody told the box of, the letters say there is ink '
      'and not where', () {
    final under = EngineTileLedger.instance.debugOnEngine(
      tileOf({
        (100, 100): [1, 2, 3, 255],
      }),
    );
    expect(under.inkBoundsKnown, isFalse, reason: '⛔premise');

    final laid = celSurfaceWithTextsLaid(
      carrying(drawingOf({a: under}), [a]),
    ).tileAt(a)!;

    expect(laid.inkWithNoWait, isTrue);
    expect(laid.inkBoundsKnown, isFalse);
    expect(laid.inkBounds, scanned(laid), reason: 'asked, the GPU says');
  });

  test('🚨where the wall cuts a plate its ink is not said: what landed is '
      'the GPU\'s to say', () {
    // Walled at 600 across, its fifth tile cut 88 pixels in.
    const canvas = CanvasSize(width: 300, height: 300);
    final cut = TileCoord(x: 4, y: 0);
    final drawing = BitmapSurface(
      canvasSize: canvas,
      tileSize: celTextTestTileSize,
      tiles: {cut: inkedAt(3, 3)},
    );
    expect(drawing.pasteboard.rightExclusive, 600, reason: '⛔premise');
    final pastIt = tileOf({
      (10, 5): [200, 100, 50, 255],
      (100, 5): [200, 100, 50, 255],
    });

    final laid = celSurfaceWithTextsLaid(
      drawing.withTexts([
        textOf(1, plate: {cut: pastIt}),
      ]),
    ).tileAt(cut)!;

    expect(laid.inkWithNoWait, isNull, reason: 'nobody said it');
    expect(laid.inkBounds, scanned(laid));
    expect(laid.inkBounds!.rightExclusive, 11, reason: 'fixture: it was cut');
  });

  // ⚠️Last: a device that is gone is gone for its process.
  test('texts the engine did not put are told of, forgotten, and laid again '
      'where the cel is next shown — and one turned into drawing is refused',
      () async {
    final put = carrying(drawingOf({a: inkedAt(5, 5)}), [a]);
    final kept = celSurfaceWithTextsLaid(put);
    await patiently(appGpuEngine.done());
    expect(
      celSurfaceWithTextsLaid(put),
      same(kept),
      reason: '⛔premise: one put is kept',
    );
    final drawing = drawingOf({a: inkedAt(6, 6)});
    final text = textOf(1, plate: {a: letters});
    // Gone at once, as wgpu says it of a device it gave up for want of
    // memory: a loss told at the next wait would come after the plate.
    appGpuEngine.debugLose(forMemory: true);

    var told = 0;
    final unput = drawing.withTexts([text]);
    final shown = celSurfaceWithTextsLaid(unput, unput: () => told += 1);
    expect(shown.tileAt(a), isNotNull, reason: '⛔premise: its slot told');

    expect(
      await pollUntil(() => told > 0),
      isTrue,
      reason: 'the engine tells it was not put',
    );
    expect(celSurfaceWithTextsLaid(unput), isNot(same(shown)));
    expect(
      celSurfaceWithTextsLaid(drawing.withTexts([text])).tileAt(a),
      isNot(same(shown.tileAt(a))),
      reason: 'nor is the pair of tiles kept, for another picture of them',
    );
    expect(celSurfaceWithTextsLaid(put), same(kept));
    // ⛔Mutation: turned into drawing on its way, the cel is committed
    // without its letters, and no one is told.
    expect(
      () => celSurfaceWithTextAsDrawing(
        drawingOf({a: inkedAt(7, 7)}).withTexts([text]),
        1,
      ),
      throwsA(isA<Object>()),
    );
  });
}
