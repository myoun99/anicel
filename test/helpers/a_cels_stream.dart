import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart' show TileBytesOf;
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/services/persistence/anicel_payload_codec.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';

/// The stream of [surface], [key]'s picture, as its blob holds it — read back
/// off the blob, for the app never has one whole: it is pressed as it is
/// written.
Uint8List celStreamOf(
  BrushFrameKey key,
  BitmapSurface surface, {
  TileBytesOf? bytesOf,
}) {
  final blob = AnicelCelBlob.ofSurface(key, surface, bytesOf: bytesOf);
  return decompressAnicelPayload(
    blob.codec,
    Uint8List.sublistView(blob.bytes, AnicelCelBlob.headerLengthOf(blob.bytes)),
  );
}
