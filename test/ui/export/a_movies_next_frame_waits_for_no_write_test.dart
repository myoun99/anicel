import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/ui/export/png_sequence_export_service.dart'
    show ExportWriteSummary;
import 'package:anicel/src/ui/export/video_export_service.dart';
import 'package:anicel/src/ui/frame_shots.dart' show frameOfRows;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';
import 'package:image/image.dart' as img;

import '../../helpers/poll_until.dart';
import '../../helpers/project_scratch_folder.dart';
import 'fake_ffmpeg_process.dart';

/// Card an-exports-frames-take-the-gpus-memory-anew-each: a movie made its
/// next frame once the last one's bytes had been read off the engine and
/// were in the file — so the engine stood through every write, and the
/// writer through every frame's making.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const width = 16;
  const height = 8;
  const frameBytes = width * height * 4;
  late int readouts;

  setUp(() => readouts = GpuReadout.liveBytes);

  List<int> colourOf(int index) => [40 * index + 10, 200 - 30 * index, 90, 255];

  /// A run of [count] frames as their maker hands them, each one colour of
  /// its own: a frame let go of as the one after it is asked for.
  Future<ExportWriteSummary> run(
    VideoExportService service,
    int count, {
    String outputFilePath = 'out.mp4',
    ExportVideoContainer container = ExportVideoContainer.mp4,
    ExportVideoCodec codec = ExportVideoCodec.h264,
    bool alpha = false,
    int Function(int index)? widthOf,
    void Function(int index)? asked,
  }) async {
    GpuShown? last;
    try {
      return await service.exportVideo(
        count: count,
        renderFrame: (index) async {
          asked?.call(index);
          last?.free();
          last = null;
          final wide = widthOf?.call(index) ?? width;
          final rows = Uint8List(wide * height * 4);
          for (var at = 0; at < rows.length; at += 4) {
            rows.setAll(at, colourOf(index));
          }
          return last = await frameOfRows(
            await appGpuExportKernels.ready,
            rows,
            wide,
            height,
          );
        },
        outputFilePath: outputFilePath,
        frameRate: const ProjectFrameRate.integer(10),
        container: container,
        codec: codec,
        alpha: alpha,
      );
    } finally {
      last?.free();
    }
  }

  VideoExportService over(FakeFfmpegProcess process) =>
      VideoExportService(processStarter: (_, _) async => process);

  test('🎯a frame is going into the movie while the next is made and asked '
      'of the engine — and no frame past that one', () async {
    const count = 4;
    final readBefore = VideoExportService.debugReadbacks;
    var made = 0;
    final besideEach = <(int made, int read)>[];
    final process = FakeFfmpegProcess(
      // A frame is in once the one after it has been read: a run that waits
      // for the frame before it asks for the next never gets there.
      flushed: (frames) async {
        final next = frames < count ? frames + 1 : count;
        await pollUntil(
          () => VideoExportService.debugReadbacks - readBefore >= next,
        );
        // Whatever else the run would ask for meanwhile.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        besideEach.add((made, VideoExportService.debugReadbacks - readBefore));
      },
    );

    final summary = await run(
      over(process),
      count,
      asked: (index) => made = index + 1,
    );

    expect(summary, (written: count, processed: count));
    expect(besideEach, [(2, 2), (3, 3), (4, 4), (4, 4)]);
    expect(GpuReadout.liveBytes, readouts, reason: 'all let go of');
  });

  test('🎯a frame let go of as the next is asked for goes down the pipe as it '
      'was, in its turn', () async {
    final process = FakeFfmpegProcess();

    await run(over(process), 5);

    final bytes = process.collectedStdin.toBytes();
    expect(bytes.length, 5 * frameBytes);
    for (var index = 0; index < 5; index += 1) {
      final frame = bytes.sublist(index * frameBytes, (index + 1) * frameBytes);
      expect(
        frame,
        [for (var at = 0; at < width * height; at += 1) ...colourOf(index)],
        reason: 'frame $index',
      );
    }
  });

  for (final alpha in [false, true]) {
    test('🎯and into a GIF${alpha ? ' that keeps its clear pixels' : ''} as it '
        'was', () async {
      final folder = Directory.systemTemp.createTempSync('next_frame');
      deleteAfterSessionEnds(folder);
      final path = '${folder.path}${Platform.pathSeparator}film.gif';

      await run(
        VideoExportService(
          processStarter: (_, _) => throw StateError('ffmpeg for a GIF'),
        ),
        5,
        outputFilePath: path,
        container: ExportVideoContainer.gif,
        codec: ExportVideoCodec.gif,
        alpha: alpha,
      );

      final frames = img.decodeGif(File(path).readAsBytesSync())!.frames;
      expect(frames, hasLength(5));
      for (final (index, frame) in frames.indexed) {
        final pixel = frame.getPixel(1, 1);
        final [r, g, b, a] = colourOf(index);
        expect(pixel.r, closeTo(r, 12), reason: 'frame $index');
        expect(pixel.g, closeTo(g, 12), reason: 'frame $index');
        expect(pixel.b, closeTo(b, 12), reason: 'frame $index');
        expect(pixel.a, a, reason: 'frame $index');
      }
      expect(GpuReadout.liveBytes, readouts, reason: 'all let go of');
    });
  }

  group('🚨a run ended by its second frame ends once the first is in — '
      'ffmpeg is let go of behind it, not beside it —', () {
    final refused = StateError('the engine refused the frame');
    for (final (name, widthOf, refuses, ends) in [
      ('one that fails to be made', null, true, same(refused)),
      (
        'one of another size',
        (int index) => index == 1 ? width ~/ 2 : width,
        false,
        isA<VideoExportException>(),
      ),
    ]) {
      test(name, () async {
        final told = <String>[];
        final process = FakeFfmpegProcess(
          flushed: (frames) async {
            await Future<void>.delayed(const Duration(milliseconds: 100));
            told.add('in');
          },
        );

        await expectLater(
          run(
            over(process),
            3,
            widthOf: widthOf,
            asked: (index) {
              if (index == 1) {
                told.add('the second');
                if (refuses) {
                  throw refused;
                }
              }
            },
          ),
          throwsA(ends),
        );
        told.add('ended');

        expect(told, ['the second', 'in', 'ended']);
      });
    }
  });

  test('🚨the last frame\'s write that fails is the run\'s failure: nothing '
      'is asked for after it', () async {
    final process = FakeFfmpegProcess(
      exitCodeValue: 1,
      stderrText: 'No space left on device\n',
      breaksAtFrame: 3,
    );

    await expectLater(
      run(over(process), 3),
      throwsA(
        isA<VideoExportException>().having(
          (error) => error.message,
          'message',
          contains('No space left'),
        ),
      ),
    );
    expect(process.receivedFrameCount, 2);
  });
}
