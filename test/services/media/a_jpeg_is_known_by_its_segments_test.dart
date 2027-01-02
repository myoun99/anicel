import 'dart:typed_data';

import 'package:anicel/src/services/media/jpeg_head.dart';
import 'package:flutter_test/flutter_test.dart';

/// A JPEG read by its segments, with no pixel of it decoded: how it stands,
/// what of it draws the picture, and whether every reader shows it alike.
void main() {
  /// A segment of [marker] holding [payload], its length told.
  List<int> segment(int marker, List<int> payload) => [
    0xff,
    marker,
    (payload.length + 2) >> 8,
    (payload.length + 2) & 0xff,
    ...payload,
  ];

  /// A frame header of [names]' channels, two pixels by one.
  List<int> frame({
    int marker = 0xc0,
    int bits = 8,
    List<int> names = const [1, 2, 3],
  }) => segment(marker, [
    bits, 0, 1, 0, 2, names.length, //
    for (final name in names) ...[name, 0x11, 0],
  ]);

  List<int> adobe(int transform) => segment(0xee, [
    ...'Adobe'.codeUnits, 0, 100, 0, 0, 0, 0, transform,
  ]);

  const start = [0xff, 0xd8];
  const end = [0xff, 0xd9];
  List<int> scan(List<int> coded) => [
    ...segment(0xda, [1, 1, 0, 0, 63, 0]),
    ...coded,
  ];

  Uint8List file(List<int> head) =>
      Uint8List.fromList([...start, ...head, ...scan([1, 2, 3]), ...end]);

  group('how it stands', () {
    List<int> exif(int said, {bool little = false}) {
      List<int> number(int value, int bytes) {
        final high = [
          for (var at = bytes - 1; at >= 0; at -= 1) value >> (at * 8) & 0xff,
        ];
        return little ? high.reversed.toList() : high;
      }

      return segment(0xe1, [
        ...'Exif'.codeUnits, 0, 0, //
        ...(little ? 'II' : 'MM').codeUnits, ...number(42, 2), ...number(8, 4),
        // Two entries: the camera's maker, then how it was held.
        ...number(2, 2),
        ...number(0x010f, 2), ...number(2, 2), ...number(4, 4), 65, 66, 67, 0,
        ...number(0x0112, 2), ...number(3, 2), ...number(1, 4),
        ...number(said, 2), 0, 0, //
        ...number(0, 4),
      ]);
    }

    test('🎯is what its Exif says, written either way round, past another '
        'segment of the same marker', () {
      final other = segment(0xe1, 'http://ns.adobe.com/xap/1.0/'.codeUnits);
      for (var said = 1; said <= 8; said += 1) {
        for (final little in [false, true]) {
          expect(
            jpegOrientationOf(file([...other, ...exif(said, little: little)])),
            said,
            reason: 'little: $little',
          );
        }
      }
    });

    test('is as it lies where nothing it can mean is said', () {
      expect(jpegOrientationOf(file(frame())), 1);
      expect(jpegOrientationOf(file(exif(0))), 1);
      expect(jpegOrientationOf(file(exif(9))), 1);
      final cut = exif(6);
      expect(
        jpegOrientationOf(file(segment(0xe1, cut.sublist(4, cut.length - 8)))),
        1,
        reason: 'its last entry runs past the segment',
      );
      for (final (left, reason) in [
        (8, 'no more than the word it begins by'),
        (14, 'no entries where it says they are'),
      ]) {
        expect(
          jpegOrientationOf(file(segment(0xe1, cut.sublist(4, 4 + left)))),
          1,
          reason: reason,
        );
      }
    });
  });

  group('the picture alone', () {
    test('🎯keeps its tables, its frame, the word on its channels and every '
        'scan, and nothing else of the file', () {
      final table = segment(0xdb, [0, for (var i = 0; i < 64; i += 1) i]);
      // A table between two scans, holding what would read as an end.
      final between = segment(0xc4, [0, ...end, 7]);
      final drawn = [
        ...scan([1, 0xff, 0x00, 2, 0xff, 0xd0, 3]),
        ...between,
        ...scan([4, 5]),
        ...end,
      ];
      final read = jpegOfThePictureAlone(
        Uint8List.fromList([
          ...start,
          ...segment(0xe0, [...'JFIF'.codeUnits, 0]),
          ...segment(0xe1, [...'Exif'.codeUnits, 0, 0]),
          ...table,
          ...segment(0xe2, [...'ICC_PROFILE'.codeUnits, 0]),
          ...adobe(1),
          ...frame(marker: 0xc2),
          ...segment(0xfe, 'where it was taken'.codeUnits),
          ...drawn,
          ...'the film of it'.codeUnits,
        ]),
      );
      expect(read, [
        ...start,
        ...table,
        ...adobe(1),
        ...frame(marker: 0xc2),
        ...drawn,
      ]);
    });

    test('is none where no scan follows its head, or none that ends', () {
      expect(
        jpegOfThePictureAlone(Uint8List.fromList([...start, ...frame()])),
        isNull,
      );
      expect(
        jpegOfThePictureAlone(
          Uint8List.fromList([...start, ...frame(), ...end]),
        ),
        isNull,
      );
      expect(
        jpegOfThePictureAlone(
          Uint8List.fromList([...start, ...frame(), ...scan([1, 2, 3])]),
        ),
        isNull,
      );
    });
  });

  test('🎯every reader shows alike a grey one and one of luma and chromas, '
      'and no other', () {
    expect(isACommonJpeg(file(frame())), isTrue);
    expect(isACommonJpeg(file(frame(marker: 0xc2))), isTrue);
    expect(isACommonJpeg(file([...adobe(1), ...frame()])), isTrue);
    expect(isACommonJpeg(file(frame(names: [1]))), isTrue);
    expect(isACommonJpeg(file([...adobe(0), ...frame(names: [1])])), isTrue);

    expect(
      isACommonJpeg(file([...adobe(0), ...frame()])),
      isFalse,
      reason: 'red, green and blue, said by Adobe\'s word',
    );
    expect(
      isACommonJpeg(file(frame(names: 'RGB'.codeUnits))),
      isFalse,
      reason: 'red, green and blue, said by their names',
    );
    expect(isACommonJpeg(file(frame(names: [1, 2, 3, 4]))), isFalse);
    expect(isACommonJpeg(file(frame(bits: 12))), isFalse);
    expect(isACommonJpeg(file(frame(marker: 0xc9))), isFalse);
    expect(isACommonJpeg(file(const [])), isFalse);
    expect(isACommonJpeg(Uint8List.fromList('GIF89a'.codeUnits)), isFalse);
  });
}
