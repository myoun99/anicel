import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:anicel/src/core/on_a_worker.dart' show debugWorkersRunHere;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/pdf/pdf_pressed_image.dart';
import 'package:anicel/src/ui/export/conte_pdf_pictures.dart';
import 'package:anicel/src/ui/export/png_sequence_export_service.dart';
import 'package:anicel/src/ui/export/sheet_ink_picture.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_sheets_ink.dart';
import '../../helpers/pdf_content.dart';
import '../../helpers/poll_until.dart';

/// Card a-contes-pdf-holds-every-panel-raw-to-the-end: every picture of a
/// conte's PDF was kept raw till the document was written, and pressed then
/// one after another.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 16;
  const size = CanvasSize(width: side, height: side);

  /// Page [n]'s ink: whole, one see-through colour of its own.
  BitmapSurface inkOf(int n) => BitmapSurface(
    canvasSize: size,
    tileSize: side,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: side,
        pixels: Uint8List.fromList([
          for (var at = 0; at < side * side; at += 1) ...[
            20 * n + 10,
            200 - 20 * n,
            90,
            128,
          ],
        ]),
      ),
    },
  );
  SheetInkPaper paperOf(int n) => inkPaperOf([
    SheetInk(
      SheetPaintLayer.ink,
      key: conteInkRowKey(const CutId('cut'), 'ink-$n'),
      placement: SheetInkPlacement(
        window: Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
        scale: 1,
      ),
    ),
  ], (_) => inkOf(n));

  late Map<int, Completer<void>> held;
  late List<int> pressing;
  final atOnce = PngSequenceExportService.pressesAtOnce;
  final mostHeld = PngSequenceExportService.mostHeld;

  setUp(() {
    held = {for (var n = 0; n < 6; n += 1) n: Completer()};
    pressing = [];
    PngSequenceExportService.pressesAtOnce = 3;
  });
  tearDown(() {
    PngSequenceExportService.pressesAtOnce = atOnce;
    PngSequenceExportService.mostHeld = mostHeld;
  });

  /// Pictures pressed when the test says so ([held]), told apart by their
  /// red.
  ContePdfPictures pictures() => ContePdfPictures(
    pressed: (rgba, width, height) async {
      final n = (rgba[0] - 10) ~/ 20;
      pressing.add(n);
      await held[n]!.future;
      return PressedPicture.ofStraight(rgba, width, height);
    },
  );

  Future<void> takeAll(ContePdfPictures into) async {
    for (var n = 0; n < 6; n += 1) {
      await into.takeInk(n, paperOf(n));
    }
  }

  test('🎯the next is read while the first is being pressed — as many as a '
      'run presses at once', () async {
    final into = pictures();
    unawaited(takeAll(into));
    await pollUntil(() => pressing.length == 3);
    await pumpEventQueue();
    expect(pressing, [0, 1, 2], reason: 'three are held, and no fourth read');

    held[0]!.complete();
    await pollUntil(() => pressing.length == 4);
    await pumpEventQueue();
    expect(pressing, [0, 1, 2, 3], reason: 'one is in, and one more read');
    expect(into.ink.keys, [0]);
  });

  test('and no more of them than a run may hold the bytes of', () async {
    PngSequenceExportService.mostHeld = 2 * side * side * 4;
    unawaited(takeAll(pictures()));
    await pollUntil(() => pressing.length == 2);
    await pumpEventQueue();
    expect(pressing, [0, 1]);
  });

  test('🎯they stand in the document as they were taken, whichever is pressed '
      'first', () async {
    PngSequenceExportService.pressesAtOnce = 7;
    final into = pictures();
    await takeAll(into);
    for (final n in [4, 2, 5, 3, 1, 0]) {
      held[n]!.complete();
      await pumpEventQueue();
    }
    await into.allIn();
    expect(into.ink.keys, [for (var n = 0; n < 6; n += 1) n]);
    for (var n = 0; n < 6; n += 1) {
      final read = pressedPixels(into.ink[n]!);
      expect(read.colour.take(3), [20 * n + 10, 200 - 20 * n, 90]);
      expect(read.alpha!.toSet(), {128});
    }
  });

  test('one that would not press is the document\'s failure', () async {
    final into = pictures();
    await into.takeInk(0, paperOf(0));
    await into.takeInk(1, paperOf(1));
    held[1]!.complete();
    held[0]!.completeError(StateError('not pressed'));
    await expectLater(into.allIn(), throwsStateError);
  });

  test('one taken is known as taken before it is pressed, and one not taken '
      'is not', () async {
    final into = pictures();
    await into.takeInk(0, paperOf(0));
    expect(into.has(0), isTrue);
    expect(into.ink, isEmpty);
    expect(into.has(1), isFalse);
  });

  // What crosses to a worker carries the scope it was made in: a run's line
  // holds futures, which no isolate message does.
  test('pressed on workers of their own, they are the same', () async {
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    final into = ContePdfPictures();
    await takeAll(into);
    await into.allIn();
    for (var n = 0; n < 6; n += 1) {
      final here = PressedPicture.ofStraight(
        Uint8List.fromList(inkOf(n).tiles.values.single.pixels),
        side,
        side,
      );
      expect(into.ink[n]!.colour, here.colour);
      expect(into.ink[n]!.alpha, here.alpha);
    }
  });
}
