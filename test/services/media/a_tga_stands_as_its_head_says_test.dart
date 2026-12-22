import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/services/media/package_picture.dart';
import 'package:anicel/src/services/media/still_file_writing.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_picture_at_every_door.dart';
import '../../helpers/temp_dir.dart';

/// The corner a TGA's first pixel is at, as the last byte of its head names
/// it: from the top where [_fromTheTop] is up, from the right where
/// [_fromTheRight] is.
const _fromTheTop = 0x20;
const _fromTheRight = 0x10;

/// 🔬검증/서피스 2026-12-22 (card
/// a-tga-written-from-the-top-down-comes-in-upside-down): a TGA laid from
/// the top down came in with its last row on top — the image package reads
/// the corner a file names and goes by it nowhere.
void main() {
  /// [picture] with its pixels in the order a file begun at [corner] lays
  /// them, for a writer that lays every file from the bottom left.
  StillPixels laidFrom(int corner, StillPixels picture) {
    final (:pixels, :width, :height, :channels) = picture;
    final laid = Uint8List(pixels.length);
    for (var y = 0; y < height; y += 1) {
      final fromRow = corner & _fromTheTop != 0 ? height - 1 - y : y;
      for (var x = 0; x < width; x += 1) {
        final fromColumn = corner & _fromTheRight != 0 ? width - 1 - x : x;
        final from = (fromRow * width + fromColumn) * channels;
        laid.setRange(
          (y * width + x) * channels,
          (y * width + x + 1) * channels,
          pixels,
          from,
        );
      }
    }
    return (pixels: laid, width: width, height: height, channels: channels);
  }

  /// [picture] as a TGA begun at [corner], which its head names.
  Uint8List tgaFrom(
    int corner,
    StillPixels picture, {
    required bool runLength,
  }) {
    final file = encodeTga(laidFrom(corner, picture), runLength: runLength);
    file[17] |= corner;
    return file;
  }

  /// A picture no turn of which is itself: each pixel another colour, its
  /// sides odd and even.
  StillPixels unlikeItsTurns({required int channels}) {
    const width = 4;
    const height = 3;
    return (
      pixels: Uint8List.fromList([
        for (var at = 0; at < width * height; at += 1) ...[
          10 + at * 20,
          200 - at * 9,
          if (at.isEven) 40 else 90,
          if (channels == 4) 255,
        ],
      ]),
      width: width,
      height: height,
      channels: channels,
    );
  }

  Uint8List rgbaOf(StillPixels picture) => Uint8List.fromList([
    for (var at = 0; at < picture.pixels.length; at += picture.channels) ...[
      ...picture.pixels.sublist(at, at + 3),
      255,
    ],
  ]);

  for (final corner in [0, _fromTheTop, _fromTheRight, 0x30]) {
    final named = '0x${corner.toRadixString(16).padLeft(2, '0')}';
    for (final channels in [3, 4]) {
      for (final runLength in [false, true]) {
        test('🎯a TGA begun at the corner $named stands as it was drawn — '
            '${channels * 8} bits, '
            '${runLength ? 'run-length' : 'uncompressed'}', () {
          final picture = unlikeItsTurns(channels: channels);
          final file = tgaFrom(corner, picture, runLength: runLength);
          expect(
            straightRgba8(decodedByPackage(file, frame: 0)),
            rgbaOf(picture),
          );
        });
      }
    }

    test('one that names its colours by a map does too, from $named', () {
      const reds = [30, 90, 150, 210, 250, 60];
      const width = 3;
      const height = 2;
      final indices = laidFrom(corner, (
        pixels: Uint8List.fromList([0, 1, 2, 3, 4, 5]),
        width: width,
        height: height,
        channels: 1,
      )).pixels;
      final file = Uint8List.fromList([
        0, 1, 1, // no id, a colour map, colour-mapped and uncompressed
        0, 0, reds.length, 0, 24, // the map: from 0, six colours, 24 bits
        0, 0, 0, 0, width, 0, height, 0, 8, corner,
        for (final red in reds) ...[7, 9, red],
        ...indices.sublist(width),
        ...indices.sublist(0, width),
      ]);
      expect(straightRgba8(decodedByPackage(file, frame: 0)), [
        for (final red in reds) ...[red, 9, 7, 255],
      ]);
    });
  }

  testWidgets('🎯a TGA laid from the top down is the picture it is at every '
      'door', (tester) async {
    final dir = Directory.systemTemp.createTempSync('anicel-a-tga-stands');
    addTearDown(() => deleteTempQuietly(dir));
    final picture = fourByFour();
    final read = await readAtEveryDoor(
      tester,
      tgaFrom(_fromTheTop, picture, runLength: false),
      dir,
    );
    expect(read.importedRgba, picture.pixels);
    expect(read.viewedRgba, picture.pixels);
    expect(read.viewedFromBytesRgba, picture.pixels);
    expect(read.tipAlpha, tipAlphaOf(picture));
  });
}
