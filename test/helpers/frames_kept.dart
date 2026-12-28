import 'dart:io';
import 'dart:typed_data';

import 'package:gpu_engine/gpu_engine.dart' show GpuShown;
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/ui/export/png_sequence_export_service.dart'
    show ExportWriteSummary;
import 'package:anicel/src/ui/export/video_export_service.dart';

/// A movie writer that keeps each frame's pixels — premultiplied RGBA,
/// row after row — and writes a byte for the file.
class FramesKept extends VideoExportService {
  final List<({int width, Uint8List rgba})> frames = [];

  @override
  Future<ExportWriteSummary> exportVideo({
    required int count,
    required Future<GpuShown?> Function(int index) renderFrame,
    required String outputFilePath,
    required ProjectFrameRate frameRate,
    String? audioMixPath,
    SoundBefore? soundBefore,
    ExportVideoContainer container = ExportVideoContainer.mp4,
    ExportVideoCodec codec = ExportVideoCodec.h264,
    bool alpha = false,
    int bitrateBps = 0,
    ExportGifSettings gif = const ExportGifSettings(),
    void Function(int completed, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    for (var index = 0; index < count; index += 1) {
      final frame = await renderFrame(index);
      if (frame != null) {
        frames.add((
          width: frame.width,
          rgba: await frame.export.read(frame).take(),
        ));
      }
    }
    File(outputFilePath).writeAsBytesSync(const [0]);
    return (written: count, processed: count);
  }
}
