import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:anicel/src/core/rgba_premultiply.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/ui/export/png_sequence_export_service.dart';
import 'package:anicel/src/ui/export/still_frame_bytes.dart' show rgbaPngOf;
import 'package:anicel/src/ui/export/still_image_encoders.dart';
import 'package:anicel/src/ui/frame_shots.dart' show frameOfRows;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';
import 'package:image/image.dart' as img;

import '../../helpers/poll_until.dart';
import '../../helpers/project_scratch_folder.dart';

/// Card an-exports-frames-take-the-gpus-memory-anew-each: a run made its
/// next frame once the last one's bytes had been read off the engine and
/// copied, whatever its file's format — and the presses beside it stood
/// idle.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const still = ExportFormatSelection(kind: ExportMediaKind.still);
  final formats = <String, ExportFormatSelection>{
    for (final format in ExportStillFormat.values)
      format.label: still.copyWith(stillFormat: format),
    'PNG of three channels': still.copyWith(channels: ExportChannels.rgb),
    'PNG multiplied by its alpha': still.copyWith(
      alphaKind: ExportAlphaKind.premultiplied,
    ),
    'BMP of three channels': still.copyWith(
      stillFormat: ExportStillFormat.bmp,
      channels: ExportChannels.rgb,
    ),
  };

  // Wide enough that a frame is not a word, narrow enough that a PNG's rows
  // do not end on one.
  const width = 31;
  const height = 17;
  late int readouts;
  late Directory folder;

  setUp(() {
    readouts = GpuReadout.liveBytes;
    folder = Directory.systemTemp.createTempSync('next_frame');
    deleteAfterSessionEnds(folder);
  });

  /// Frame [index] of a run: whole, one colour of its own.
  Future<GpuShown> frameOf(int index) async {
    final rows = Uint8List(width * height * 4);
    for (var at = 0; at < rows.length; at += 4) {
      rows.setAll(at, [40 * index + 10, 200 - 30 * index, 90, 255]);
    }
    return frameOfRows(await appGpuExportKernels.ready, rows, width, height);
  }

  /// A run of [count] frames as their maker hands them: a frame let go of as
  /// the one after it is asked for. [asked] hears each ask.
  Future<ExportWriteSummary> run(
    ExportFormatSelection format,
    int count, {
    void Function(int index)? asked,
  }) async {
    GpuShown? last;
    final encoder = layeredEncoderFor(format, () => const []);
    try {
      return await const PngSequenceExportService().exportImages(
        count: count,
        directoryPath: folder.path,
        fileNameFor: (index) => '$index',
        encoderFor: (_) => encoder,
        renderImage: (index) {
          asked?.call(index);
          last?.free();
          last = null;
          return frameOf(index).then((frame) => last = frame);
        },
      );
    } finally {
      last?.free();
    }
  }

  formats.forEach((name, format) {
    test('🎯$name: its file is asked of the engine with no wait for any of '
        'its bytes, and the frame let go of', () async {
      var waits = 0;
      GpuReadout.debugBeforeMapping = () => waits += 1;
      addTearDown(() => GpuReadout.debugBeforeMapping = null);
      final encoder = layeredEncoderFor(format, () => const []) ?? rgbaPngOf;
      final frame = await frameOf(0);

      final press = await encoder(frame);
      final waited = waits;
      frame.free();
      final bytes = await press();

      expect(waited, 0);
      expect(waits, greaterThan(0), reason: '⛔premise: the press waits');
      expect(bytes, isNotEmpty);
      expect(GpuReadout.liveBytes, readouts, reason: 'all let go of');
    });
  });

  test('🎯a run asks for its next frame while the bytes of the last are on '
      'their way', () async {
    final onTheirWay = <int>[];
    await run(
      still,
      3,
      asked: (_) => onTheirWay.add(GpuReadout.liveBytes - readouts),
    );

    expect(onTheirWay.first, 0, reason: '⛔premise: none before the first');
    expect(onTheirWay.skip(1), everyElement(greaterThan(0)));
    expect(GpuReadout.liveBytes, readouts, reason: 'all let go of');
  });

  test('🎯a frame let go of as the next is asked for is written as it '
      'was', () async {
    for (final format in [
      still,
      still.copyWith(channels: ExportChannels.rgb),
      still.copyWith(stillFormat: ExportStillFormat.tiff),
    ]) {
      await run(format, 5);
      for (var index = 0; index < 5; index += 1) {
        final bytes = File('${folder.path}/$index').readAsBytesSync();
        final pixels = {
          for (final pixel in img.decodeImage(bytes)!)
            (pixel.r, pixel.g, pixel.b),
        };
        expect(
          pixels,
          {(40 * index + 10, 200 - 30 * index, 90)},
          reason: '${format.stillFormat.label} ${format.channels} $index',
        );
      }
    }
  });

  test('🚨a run whose device goes with a frame\'s bytes on their way fails '
      'by it, and keeps nothing of what it had asked for', () async {
    for (final format in [still, still.copyWith(channels: ExportChannels.rgb)]) {
      GpuReadout.debugBeforeMapping = () => appGpuEngine.debugLose();
      addTearDown(() => GpuReadout.debugBeforeMapping = null);

      await expectLater(
        run(format, 2),
        throwsA(
          isA<GpuRefused>().having(
            (refused) => refused.ofAGoneDevice,
            'of a gone device',
            isTrue,
          ),
        ),
      );

      GpuReadout.debugBeforeMapping = null;
      letTheGoneAppGpuEngineGo();
      // The frame after the one refused was asked for beside it: its press
      // is refused in its own turn.
      expect(
        await pollUntil(
          () => GpuReadout.liveBytes == readouts,
          patience: const Duration(seconds: 10),
        ),
        isTrue,
        reason: 'kept: ${GpuReadout.liveBytes - readouts} bytes',
      );
    }
  });

  // Every colour a pixel can have under every alpha: what a file asked to
  // keep its colour multiplied by its alpha takes is the frame's own bytes.
  test('a frame\'s own bytes are its straight ones multiplied by their '
      'alpha', () async {
    final rows = Uint8List(256 * 256 * 4);
    for (var at = 0; at < 256 * 256; at += 1) {
      final (alpha, colour) = (at >> 8, at & 255);
      rows.setAll(at * 4, [min(colour, alpha), 0, alpha >> 1, alpha]);
    }
    final export = await appGpuExportKernels.ready;
    final frame = await frameOfRows(export, rows, 256, 256);
    addTearDown(frame.free);

    final own = await export.read(frame).take();
    final straight = await export.straight(frame, 256, 256).take();

    expect(own, rows, reason: '⛔premise: a frame keeps what it was handed');
    expect(own, premultipliedRgbaCopy(straight));
  });

  test('where a readout\'s bytes lie is read by whoever is handed it, once '
      'they are mapped', () async {
    final frame = await frameOf(2);
    addTearDown(frame.free);
    final whole = await frame.export.straight(frame, width, height).take();

    final (bytes, lent) = await frame.export
        .straight(frame, width, height)
        .lent((mapped) async => (mapped.bytes, mapped.copy()));

    expect(bytes, width * height * 4);
    expect(lent, whole);
    expect(whole.take(4), [90, 140, 90, 255]);
    expect(GpuReadout.liveBytes, readouts);
  });
}
