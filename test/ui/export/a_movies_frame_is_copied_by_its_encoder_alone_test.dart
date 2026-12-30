import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/encoder_patience.dart';
import 'package:anicel/src/native/qa_video_decoder.dart';
import 'package:anicel/src/native/qa_video_encoder.dart';
import 'package:anicel/src/ui/export/png_sequence_export_service.dart'
    show ExportWriteSummary;
import 'package:anicel/src/ui/export/video_export_service.dart';
import 'package:anicel/src/ui/frame_shots.dart' show frameOfRows;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../../helpers/os_video_codec.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/project_scratch_folder.dart';

/// Card a-movie-waits-for-each-frames-write-before-it-makes-the-next: a
/// frame on its way to the OS encoder was copied out of the engine into a
/// list and out of the list into another, for the encoder to copy — half of
/// what the frame took, on the isolate the window is drawn on. The encoder
/// copies it from where the engine mapped it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const width = 64;
  const height = 48;
  late int readouts;
  late Directory folder;

  setUp(() {
    readouts = GpuReadout.liveBytes;
    folder = Directory.systemTemp.createTempSync('copied_once');
    deleteAfterSessionEnds(folder);
  });

  tearDown(() {
    QaVideoDecoder.instance.close();
    QaVideoEncoder.instance.abort();
  });

  /// Has [encoder] answer each frame it is asked to take with [answer], till
  /// the test is over.
  void takingEach(QaVideoEncoder encoder, EncoderStep Function() answer) {
    encoder.debugTakes = answer;
    addTearDown(() => encoder.debugTakes = null);
  }

  /// Everything read of the engine is let go of: what was asked for behind a
  /// run's end as its bytes come.
  Future<void> expectAllLetGoOf() async {
    await pollUntil(() => GpuReadout.liveBytes == readouts);
    expect(GpuReadout.liveBytes, readouts);
  }

  String pathOf(String name) =>
      '${folder.path}${Platform.pathSeparator}$name.mp4';

  /// A movie [encoder] makes of [greys], each a frame all of that grey, as
  /// their maker hands them: one that is the grey before it is the same frame
  /// again, any other is let go of as the one after it is asked for.
  Future<ExportWriteSummary> run(
    QaVideoEncoder encoder,
    String name,
    List<int> greys, {
    int? failsAt,
    bool Function()? isCancelled,
  }) async {
    GpuShown? last;
    try {
      return await VideoExportService(
        encoderResolver: () => encoder,
      ).exportVideo(
        count: greys.length,
        renderFrame: (index) async {
          if (index == failsAt) {
            throw StateError('no frame $index');
          }
          if (last != null && greys[index] == greys[index - 1]) {
            return last;
          }
          last?.free();
          last = null;
          final rows = Uint8List(width * height * 4);
          for (var at = 0; at < rows.length; at += 1) {
            rows[at] = at % 4 == 3 ? 255 : greys[index];
          }
          return last = await frameOfRows(
            await appGpuExportKernels.ready,
            rows,
            width,
            height,
          );
        },
        outputFilePath: pathOf(name),
        frameRate: ProjectFrameRate.fps24,
        container: ExportVideoContainer.mp4,
        codec: ExportVideoCodec.h264,
        isCancelled: isCancelled,
      );
    } finally {
      last?.free();
    }
  }

  test('🎯each frame is in the movie as its maker made it — one held over '
      'frames in each of them — and this isolate copied none', () async {
    final encoder = osVideoEncoderOrSkip();
    if (encoder == null) {
      return;
    }
    final decoder = osVideoDecoderOrSkip();
    if (decoder == null) {
      return;
    }
    const greys = [30, 90, 90, 90, 200, 140, 140, 240, 60];
    final copied = GpuMapped.debugCopied;

    final summary = await run(encoder, 'film', greys);

    expect(summary, (written: greys.length, processed: greys.length));
    expect(GpuMapped.debugCopied - copied, 0);
    expect(GpuReadout.liveBytes, readouts, reason: 'all let go of');
    final document = decoder.openDocument(pathOf('film'));
    expect(document, isNotNull, reason: decoder.lastError);
    for (final (index, grey) in greys.indexed) {
      expect(
        decoder.frameOf(document!, index)![0],
        closeTo(grey, 6),
        reason: 'frame $index',
      );
    }
  });

  group('🚨a run that ends early lets go of the frame going in and of the one '
      'asked for behind it:', () {
    test('one the encoder refused', () async {
      final encoder = osVideoEncoderOrSkip();
      if (encoder == null) {
        return;
      }
      takingEach(encoder, () => EncoderStep.refused);
      final read = VideoExportService.debugReadbacks;

      await expectLater(
        run(encoder, 'refused', [30, 90, 200]),
        throwsA(isA<VideoExportException>()),
      );

      expect(VideoExportService.debugReadbacks - read, 2, reason: '⛔premise');
      await expectAllLetGoOf();
    });

    test('one cancelled at a write the encoder stands over', () async {
      final encoder = osVideoEncoderOrSkip();
      if (encoder == null) {
        return;
      }
      var asks = 0;
      takingEach(encoder, () {
        asks += 1;
        return asks < 2 ? EncoderStep.done : EncoderStep.still;
      });
      final read = VideoExportService.debugReadbacks;

      final summary = await run(
        encoder,
        'cancelled',
        [30, 90, 200, 60],
        isCancelled: () => asks > 4,
      );

      expect(summary.written, 2);
      expect(VideoExportService.debugReadbacks - read, 3, reason: '⛔premise');
      await expectAllLetGoOf();
    });

    test('one whose next frame cannot be made', () async {
      final encoder = osVideoEncoderOrSkip();
      if (encoder == null) {
        return;
      }
      await expectLater(
        run(encoder, 'unmade', [30, 90, 200], failsAt: 2),
        throwsStateError,
      );

      expect(GpuReadout.liveBytes, readouts);
    });
  });
}
