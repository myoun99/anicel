import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The width and height of a [filmGif]'s frames.
const filmGifWidth = 6;
const filmGifHeight = 4;

/// The straight RGBA of picture [n] of a [filmGif]: opaque, no two of its
/// pixels alike, and none of another's.
Uint8List filmGifPixels(int n) => Uint8List.fromList([
  for (var y = 0; y < filmGifHeight; y += 1)
    for (var x = 0; x < filmGifWidth; x += 1) ..._colourOf(n, x, y),
]);

List<int> _colourOf(int n, int x, int y) => [n * 7, x * 40, y * 60, 255];

/// A GIF of [pictures], frame after frame, each named by its number
/// ([filmGifPixels]) and up for as long as [longUp] says of its place — each
/// frame with a palette of its own.
Uint8List filmGif(
  List<int> pictures, {
  Duration Function(int index) longUp = _aTenth,
}) {
  final encoder = img.GifEncoder();
  for (final (index, n) in pictures.indexed) {
    final palette = img.PaletteUint8(256, 3);
    final frame = img.Image(
      width: filmGifWidth,
      height: filmGifHeight,
      numChannels: 1,
      palette: palette,
    );
    for (var y = 0; y < filmGifHeight; y += 1) {
      for (var x = 0; x < filmGifWidth; x += 1) {
        final place = y * filmGifWidth + x;
        final [r, g, b, _] = _colourOf(n, x, y);
        palette.setRgb(place, r, g, b);
        frame.setPixelIndex(x, y, place);
      }
    }
    encoder.addFrame(frame, duration: longUp(index).inMilliseconds ~/ 10);
  }
  return encoder.finish()!;
}

Duration _aTenth(int index) => const Duration(milliseconds: 100);

/// A [filmGif] of [pictures] that breaks off as its last begins: the engine's
/// codec says it holds them all, and neither it nor the app reads the last.
Uint8List filmGifBrokenOff(List<int> pictures) {
  final before = filmGif(pictures.sublist(0, pictures.length - 1));
  // Up to its trailer, then the last frame's head and some of its palette.
  return Uint8List.sublistView(filmGif(pictures), 0, before.length + 40);
}
