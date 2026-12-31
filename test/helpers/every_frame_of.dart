import 'dart:typed_data';

import 'package:anicel/src/services/import/image_frames.dart';

/// Every frame of the picture file [bytes], in its order, as an import reads
/// them one at a time ([openImageFrames]) — held together, as no door of the
/// app holds them. Their pictures are the caller's to let go of.
Future<List<DecodedImageFrame>> everyFrameOf(Uint8List bytes) async {
  final frames = await openImageFrames(bytes);
  try {
    return [
      for (var index = 0; index < frames.count; index += 1)
        await frames.at(index),
    ];
  } finally {
    frames.dispose();
  }
}
