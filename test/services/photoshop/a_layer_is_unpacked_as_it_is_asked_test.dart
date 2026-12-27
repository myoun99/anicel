import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/photoshop/psd_reader.dart';

import '../../helpers/psd_fixture.dart';

/// A document's layers are walked past as it is read, and one is unpacked as
/// its picture is asked — kept by nothing, so a stack is never held whole
/// (card a-layered-psd-is-unpacked-whole-before-it-is-cut).
///
/// Asked of the file's own bytes: written over once the document was read,
/// they are what the layer reads, and written over again, what it reads
/// next.
void main() {
  const side = 8;

  Uint8List layered() => buildPsd(
    width: side,
    height: side,
    layers: [
      for (final (name, red) in [('under', 0xA1), ('over', 0xB2)])
        PsdTestLayer(
          name: name,
          left: 0,
          top: 0,
          right: side,
          bottom: side,
          planes: psdSolidPlanes(side, side, [red, 0, 0]),
          mask: PsdTestMask(
            left: 0,
            top: 0,
            right: side,
            bottom: side,
            samples: Uint8List(side * side)
              ..fillRange(0, side * side, red + 1),
          ),
        ),
    ],
  );

  const run = side * side;

  /// Where the plane of [bytes] that is [value] all through begins.
  int planeOf(Uint8List bytes, int value) {
    for (var at = 0; at + run <= bytes.length; at += 1) {
      if (bytes.skip(at).take(run).every((byte) => byte == value)) {
        return at;
      }
    }
    fail('⛔premise: a plane of $value in the file');
  }

  /// Writes [to] over the plane of [bytes] that is [from] all through.
  void repaint(Uint8List bytes, int from, int to) {
    final at = planeOf(bytes, from);
    bytes.fillRange(at, at + run, to);
  }

  test('a layer reads its planes and its mask off the file as it is asked, '
      'each time it is', () {
    final bytes = layered();
    final document = readPsdDocument(bytes);
    final over = document.layers.last;
    expect(over.name, 'over');
    repaint(bytes, 0xB2, 0x40);
    repaint(bytes, 0xB3, 0x80);
    expect(over.pixels!.take(4), [0x40, 0, 0, 0x80]);

    repaint(bytes, 0x40, 0x55);
    expect(over.pixels!.take(4), [0x55, 0, 0, 0x80]);
    expect(
      document.layers.first.pixels!.take(4),
      [0xA1, 0, 0, 0xA2],
      reason: 'the other layer is its own',
    );
  });

  test('a layer packed by no way there is stops nobody till it is asked',
      () {
    final bytes = layered();
    // The last byte of the compression its plane is under.
    bytes[planeOf(bytes, 0xB2) - 1] = 9;
    final document = readPsdDocument(bytes);
    expect(document.layers.first.pixels!.take(4), [0xA1, 0, 0, 0xA2]);
    expect(() => document.layers.last.pixels, throwsFormatException);
  });

  test('a file that ends inside a layer is refused as the layer is asked',
      () {
    final whole = layered();
    for (final end in [planeOf(whole, 0xB2) + 10, planeOf(whole, 0xB2) - 2]) {
      final document = readPsdDocument(Uint8List.sublistView(whole, 0, end));
      expect(document.layers.first.pixels!.take(4), [0xA1, 0, 0, 0xA2]);
      expect(() => document.layers.last.pixels, throwsFormatException);
    }
  });

  test('32-bit samples it cannot step back together are said, once', () {
    final bytes = layered();
    bytes[23] = 32;
    for (final red in [0xA1, 0xB2]) {
      bytes[planeOf(bytes, red) - 1] = 3;
    }
    expect(
      [for (final said in readPsdDocument(bytes).warnings) said.key],
      ['psdBitDepth', 'psd32Bit'],
    );
  });

  test('that it has a picture, and a mask that is baked into it, are known '
      'before', () {
    final document = readPsdDocument(layered());
    for (final layer in document.layers) {
      expect(layer.hasPixels, isTrue);
      expect(layer.hasUnbakedMask, isFalse);
    }
  });

  /// The one layer of a document, of [planes] and an opaque alpha.
  PsdLayer layerOf(List<Uint8List> planes) => readPsdDocument(
    buildPsd(
      width: side,
      height: side,
      layers: [
        PsdTestLayer(
          name: 'alone',
          left: 0,
          top: 0,
          right: side,
          bottom: side,
          planes: planes,
          alpha: Uint8List(run)..fillRange(0, run, 255),
        ),
      ],
    ),
  ).layers.single;

  test('a layer of an alpha and no colour has no picture', () {
    expect(layerOf(const []).hasPixels, isFalse);
  });

  test('a colour its file holds no plane of is none', () {
    final red = layerOf(psdSolidPlanes(side, side, [0xA1]));
    expect(red.pixels!.take(4), [0xA1, 0, 0, 255]);
  });
}
