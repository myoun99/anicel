import 'dart:typed_data';

import 'package:anicel/src/services/media/package_picture.dart';
import 'package:anicel/src/services/media/still_file_writing.dart';
import 'package:anicel/src/services/media/tga_reading.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// The app's own reader of a true-colour TGA (F-679) against the image
/// package's, which read every one before it.
void main() {
  const width = 5;
  const height = 4;

  /// A picture with runs in it, along a row and over its end, and a clear
  /// pixel with a colour under it.
  StillPixels picture({required int channels}) => (
    pixels: Uint8List.fromList([
      for (var at = 0; at < width * height; at += 1) ...[
        at ~/ 3 * 31,
        250 - at ~/ 3 * 17,
        if (at > 16) at else 9,
        if (channels == 4)
          if (at == 7) 0 else 255 - at,
      ],
    ]),
    width: width,
    height: height,
    channels: channels,
  );

  /// A TGA's head, [kind] and [bits] a pixel, with what follows it.
  Uint8List tga(int kind, int bits, List<int> rest, {List<int> id = const []}) =>
      Uint8List.fromList([
        ...[id.length, 0, kind, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        ...[width, 0, height, 0, bits, 0],
        ...id,
        ...rest,
      ]);

  /// [count] pixels of [bytes] bytes, no two alike.
  List<int> colours(int count, int bytes) => [
    for (var at = 0; at < count * bytes; at += 1) at * 3 + 1 & 0xFF,
  ];

  Uint8List byThePackage(Uint8List file) =>
      straightRgba8(img.TgaDecoder().decode(file)!);

  final whole = <String, Uint8List>{
    for (final channels in [3, 4])
      for (final runLength in [false, true])
        '${channels * 8} bits, ${runLength ? 'run-length' : 'plain'}':
            encodeTga(picture(channels: channels), runLength: runLength),
    'one that names itself': tga(
      2,
      32,
      colours(width * height, 4),
      id: 'cel 12'.codeUnits,
    ),
    'a run past its row, and past the last': tga(10, 24, [
      ...[0x80 | 6, 1, 2, 3],
      ...[8, ...colours(9, 3)],
      ...[0x80 | 127, 7, 8, 9],
    ]),
    'pixels past the last': tga(10, 32, [
      ...[17, ...colours(18, 4)],
      ...[5, ...colours(6, 4)],
    ]),
    'one that ends between two packets': tga(10, 32, [
      ...[0x80 | 6, 1, 2, 3, 4],
      ...[2, ...colours(3, 4)],
    ]),
  };

  for (final (wide, high) in [(300, 2), (2, 300)]) {
    test('sides past a byte: $wide, $high', () {
      final file = encodeTga((
        pixels: Uint8List.fromList([
          for (var at = 0; at < wide * high; at += 1) ...[at & 0xFF, at >> 8, 7],
        ]),
        width: wide,
        height: high,
        channels: 3,
      ));
      final read = readTrueColourTga(file)!;
      expect((read.width, read.height), (wide, high));
      expect(straightRgba8(read), byThePackage(file));
    });
  }

  for (final MapEntry(key: name, value: file) in whole.entries) {
    test('🎯$name', () {
      final read = readTrueColourTga(file)!;
      expect((read.width, read.height), (width, height));
      expect(straightRgba8(read), byThePackage(file));
      expect(straightRgba8(decodedByPackage(file)), byThePackage(file));
    });
  }

  final cutShort = <String, Uint8List>{
    'plain': tga(2, 32, colours(width * height - 1, 4)),
    'inside a packet': tga(10, 24, [9, ...colours(4, 3)]),
    'inside a run': tga(10, 32, [0x80 | 9, 1, 2]),
  };

  for (final MapEntry(key: name, value: file) in cutShort.entries) {
    test('one that ends inside a pixel does not read: $name', () {
      expect(() => img.TgaDecoder().decode(file), throwsRangeError);
      expect(() => readTrueColourTga(file), throwsRangeError);
    });
  }

  test('one of no size holds no pixel', () {
    for (final (kind, side) in [(2, 12), (2, 14), (10, 12), (10, 14)]) {
      final file = tga(kind, 24, colours(width * height, 3))..[side] = 0;
      expect(straightRgba8(readTrueColourTga(file)!), isEmpty);
    }
  });

  test('sixteen bits, a map and a grey are the package\'s', () {
    for (final (kind, bits) in [(2, 16), (10, 16), (1, 8), (9, 8), (3, 8)]) {
      expect(
        readTrueColourTga(tga(kind, bits, colours(width * height, 2))),
        isNull,
      );
    }
  });
}
