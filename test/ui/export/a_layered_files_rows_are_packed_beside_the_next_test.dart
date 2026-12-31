import 'dart:async';
import 'dart:typed_data';

import 'package:anicel/src/core/on_a_worker.dart' show debugWorkersRunHere;
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/services/media/still_file_writing.dart'
    show StillPixels;
import 'package:anicel/src/services/photoshop/psd_writer.dart';
import 'package:anicel/src/ui/export/png_sequence_export_service.dart';
import 'package:anicel/src/ui/export/still_image_encoders.dart';
import 'package:anicel/src/ui/frame_shots.dart' show frameOfRows;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../../helpers/poll_until.dart';

/// Card a-conte-export-in-a-crowd-may-never-ask-of-ink-it-could-not-read: a
/// layered file drew no row while the one before it was packed, and more
/// than half of a conte page's time went to packs nothing was drawn beside.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const width = 8;
  const height = 6;
  const psd = ExportFormatSelection(
    kind: ExportMediaKind.still,
    stillFormat: ExportStillFormat.psd,
  );

  /// Row [n]'s picture: whole, one colour of its own.
  StillPixels pictureOf(int n) {
    final pixels = Uint8List(width * height * 4);
    for (var at = 0; at < pixels.length; at += 4) {
      pixels.setAll(at, [20 * n + 10, 200 - 20 * n, 90, 255]);
    }
    return (pixels: pixels, width: width, height: height, channels: 4);
  }

  late List<int> drawn;
  late Map<int, Completer<void>> held;
  final atOnce = PngSequenceExportService.pressesAtOnce;
  final mostHeld = PngSequenceExportService.mostHeld;

  setUp(() {
    drawn = [];
    held = {for (var n = 0; n < 6; n += 1) n: Completer()};
    PngSequenceExportService.pressesAtOnce = 3;
  });
  tearDown(() {
    PngSequenceExportService.pressesAtOnce = atOnce;
    PngSequenceExportService.mostHeld = mostHeld;
  });

  ExportLayerRow row(int n) => ExportLayerRow(
    name: 'R$n',
    draw: () async {
      drawn.add(n);
      return pictureOf(n);
    },
  );

  /// A document whose rows are packed when the test says so ([held]), told
  /// apart by their red.
  LayeredPsd document() => LayeredPsd(
    width: width,
    height: height,
    packed: (picture) async {
      await held[(picture.pixels[0] - 10) ~/ 20]!.future;
      return packPsdLayer(picture);
    },
  );

  Future<GpuShown> composite() async => frameOfRows(
    await appGpuExportKernels.ready,
    pictureOf(5).pixels,
    width,
    height,
  );

  Future<List<int>?> written(LayeredPsd document) async {
    final frame = await composite();
    addTearDown(frame.free);
    return (await document.encode(frame, psd))();
  }

  test('🎯the next rows are drawn while the first is being packed — as many '
      'as a run presses at once', () async {
    final laid = document().add([for (var n = 0; n < 6; n += 1) row(n)]);
    await pollUntil(() => drawn.length == 3);
    await pumpEventQueue();
    expect(drawn, [0, 1, 2], reason: 'three are held, and no fourth drawn');

    held[0]!.complete();
    await pollUntil(() => drawn.length == 4);
    await pumpEventQueue();
    expect(drawn, [0, 1, 2, 3], reason: 'one is in, and one more drawn');

    for (final pack in held.values.skip(1)) {
      pack.complete();
    }
    await laid;
    expect(drawn, [0, 1, 2, 3, 4, 5]);
  });

  test('and no more of them than a run may hold the bytes of', () async {
    PngSequenceExportService.mostHeld = 2 * width * height * 4;
    unawaited(document().add([for (var n = 0; n < 6; n += 1) row(n)]));
    await pollUntil(() => drawn.length == 2);
    await pumpEventQueue();
    expect(drawn, [0, 1]);
  });

  test('🎯the rows and their folders lie as they were laid, whichever is '
      'packed first', () async {
    PngSequenceExportService.pressesAtOnce = 6;
    final layered = document();
    await layered.add([
      row(0),
      ExportLayerFolder(
        name: 'outer',
        children: [
          row(1),
          ExportLayerFolder(name: 'inner', children: [row(2), row(3)]),
        ],
      ),
      const ExportLayerFolder(name: 'empty', children: []),
      row(4),
    ]);
    for (final n in [4, 2, 3, 1, 0]) {
      held[n]!.complete();
      await pumpEventQueue();
    }

    final straight = PsdBuilder(width: width, height: height)
      ..addLayer(name: 'R0', pixels: packPsdLayer(pictureOf(0)))
      ..openGroup(name: 'outer')
      ..addLayer(name: 'R1', pixels: packPsdLayer(pictureOf(1)))
      ..openGroup(name: 'inner')
      ..addLayer(name: 'R2', pixels: packPsdLayer(pictureOf(2)))
      ..addLayer(name: 'R3', pixels: packPsdLayer(pictureOf(3)))
      ..closeGroup()
      ..closeGroup()
      ..openGroup(name: 'empty')
      ..closeGroup()
      ..addLayer(name: 'R4', pixels: packPsdLayer(pictureOf(4)));
    expect(
      await written(layered),
      straight.build(composite: pictureOf(5)),
    );
  });

  test('a folder that closes last is closed in the file', () async {
    final layered = document();
    held[0]!.complete();
    await layered.add([
      ExportLayerFolder(name: 'page', children: [row(0)]),
    ]);
    final straight = PsdBuilder(width: width, height: height)
      ..openGroup(name: 'page')
      ..addLayer(name: 'R0', pixels: packPsdLayer(pictureOf(0)))
      ..closeGroup();
    expect(
      await written(layered),
      straight.build(composite: pictureOf(5)),
    );
  });

  test('folders that hold no row are in the file, every one closed',
      () async {
    final layered = document();
    ExportLayerFolder nested(int depth) => ExportLayerFolder(
      name: 'F$depth',
      children: [if (depth < 9) nested(depth + 1)],
    );
    await layered.add([nested(0)]);
    final straight = PsdBuilder(width: width, height: height);
    for (var depth = 0; depth < 10; depth += 1) {
      straight.openGroup(name: 'F$depth');
    }
    for (var depth = 0; depth < 10; depth += 1) {
      straight.closeGroup();
    }
    expect(
      await written(layered),
      straight.build(composite: pictureOf(5)),
    );
  });

  test('a row that would not pack is the file\'s failure', () async {
    final layered = document();
    await layered.add([row(0), row(1)]);
    held[1]!.complete();
    held[0]!.completeError(StateError('not packed'));
    await expectLater(written(layered), throwsStateError);
  });

  // What crosses to a worker carries the scope it was made in: a document's
  // line holds futures, which no isolate message does.
  test('packed and built on workers of their own, the file is the same',
      () async {
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    final onWorkers = LayeredPsd(width: width, height: height);
    await onWorkers.add([row(0), row(1), row(2), row(3)]);
    final here = document();
    for (final pack in held.values) {
      pack.complete();
    }
    await here.add([row(0), row(1), row(2), row(3)]);
    expect(await written(onWorkers), await written(here));
  });
}
