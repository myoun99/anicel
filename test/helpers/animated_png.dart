import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/services/media/animated_png_writer.dart';

import 'temp_dir.dart';

/// A picture of an animation: straight RGBA, and how long it stays up.
typedef TimedPixels = ({Uint8List rgba, Duration duration});

/// The animated PNG the app writes of [frames], each [width] × [height]
/// ([writeAnimatedPng]).
Future<Uint8List> animatedPngOf({
  required int width,
  required int height,
  required List<TimedPixels> frames,
}) async {
  final folder = Directory.systemTemp.createTempSync('animated_png');
  try {
    final path = '${folder.path}${Platform.pathSeparator}animated.png';
    await writeAnimatedPng(
      path,
      count: frames.length,
      frameAt: (index) async => (
        rgba: frames[index].rgba,
        width: width,
        height: height,
        duration: frames[index].duration,
      ),
    );
    return File(path).readAsBytesSync();
  } finally {
    deleteTempQuietly(folder);
  }
}
