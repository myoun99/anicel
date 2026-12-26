import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/photoshop/psd_layer_picture.dart';
import 'package:anicel/src/services/photoshop/psd_pixels.dart';
import 'package:anicel/src/services/photoshop/psd_writer.dart'
    show packBitsRow;

/// A layer is unpacked a row at a time as it is cut into tiles — each way
/// its file may pack a plane, at each depth, a part of the layer from any
/// row and column, the mask that is on baked in where it lies
/// (psd-planes-pack-on-the-engine, 2026-11-16;
/// a-layered-psd-is-unpacked-whole-before-it-is-cut, 2026-12-26). Every
/// pixel is checked against the samples it was packed from.
void main() {
  const box = (left: 100, top: 50, width: 37, height: 11);
  const count = 37 * 11;
  var seed = 0x2545f491;

  /// Samples with runs in them, so PackBits writes both its packets.
  Uint8List samples(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i += 1) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      out[i] = i > 0 && seed >> 16 & 3 != 0 ? out[i - 1] : seed >> 20 & 255;
    }
    return out;
  }

  final colours = [for (var i = 0; i < 3; i += 1) samples(count)];
  final alpha = samples(count);
  const maskBox = (left: 110, top: 53, width: 20, height: 6);
  final maskPlane = samples(20 * 6);

  /// [plane]'s samples at [depth]: 16 bits a sample hold its 8 on top.
  Uint8List deep(Uint8List plane, int depth) => depth == 8
      ? plane
      : Uint8List.fromList([
          for (final (i, sample) in plane.indexed) ...[sample, i * 7 & 255],
        ]);

  /// Each row's samples as their steps from the one before.
  Uint8List stepped(Uint8List raw, int width, int depth) {
    final out = Uint8List.fromList(raw);
    final view = ByteData.sublistView(out);
    final unit = depth ~/ 8;
    for (var row = 0; row < raw.length; row += width * unit) {
      for (var x = width - 1; x > 0; x -= 1) {
        final at = row + x * unit;
        if (depth == 8) {
          out[at] = out[at] - out[at - 1] & 0xff;
        } else {
          final step = view.getUint16(at) - view.getUint16(at - 2);
          view.setUint16(at, step & 0xffff);
        }
      }
    }
    return out;
  }

  PsdStoredPlane stored(
    Uint8List plane,
    int width, {
    required int compression,
    required int depth,
    required bool psb,
  }) {
    final raw = deep(plane, depth);
    final stride = width * depth ~/ 8;
    final bytes = switch (compression) {
      0 => raw,
      1 => () {
        final rows = [
          for (var at = 0; at < raw.length; at += stride)
            packBitsRow(Uint8List.sublistView(raw, at, at + stride)),
        ];
        return [
          for (final row in rows) ...[
            if (psb) ...[0, 0],
            row.length >> 8,
            row.length & 255,
          ],
          for (final row in rows) ...row,
        ];
      }(),
      2 => ZLibEncoder().convert(raw),
      _ => ZLibEncoder().convert(stepped(raw, width, depth)),
    };
    return (
      bytes: Uint8List.fromList([0, compression, ...bytes]),
      width: width,
      height: plane.length ~/ width,
    );
  }

  /// What pixel ([x], [y]) of the layer is, its mask baked in — hidden past
  /// the mask's rectangle, as its default says.
  List<int> pixel(int x, int y, {required bool masked}) {
    final i = y * box.width + x;
    final maskX = box.left + x - maskBox.left;
    final maskY = box.top + y - maskBox.top;
    final over =
        maskX >= 0 &&
        maskX < maskBox.width &&
        maskY >= 0 &&
        maskY < maskBox.height;
    final coverage = !masked
        ? 255
        : (over ? maskPlane[maskY * maskBox.width + maskX] : 0);
    return [
      for (final colour in colours) colour[i],
      alpha[i] * coverage ~/ 255,
    ];
  }

  PsdLayerPicture layer({
    required int compression,
    int depth = 8,
    bool psb = false,
    bool masked = true,
  }) {
    PsdStoredPlane plane(Uint8List of, int width) => stored(
      of,
      width,
      compression: compression,
      depth: depth,
      psb: psb,
    );
    return PsdLayerPicture(
      samples: (
        mode: PsdColorMode.rgb,
        depth: depth,
        psb: psb,
        palette: null,
      ),
      stored: {
        for (final (id, colour) in colours.indexed)
          id: plane(colour, box.width),
        PsdLayerPicture.alphaId: plane(alpha, box.width),
        PsdLayerPicture.maskId: plane(maskPlane, maskBox.width),
      },
      at: box,
      mask: masked
          ? (left: maskBox.left, top: maskBox.top, defaultColor: 0)
          : null,
    );
  }

  void expectRows(PsdLayerPicture picture, {bool masked = true}) {
    const crop = (left: 5, top: 2, width: 25, height: 8);
    final seen = <int>[];
    Uint8List? buffer;
    picture.rows(
      crop,
      row: (y, rgba) {
        seen.add(y);
        expect(identical(buffer ?? rgba, rgba), isTrue, reason: 'one buffer');
        buffer = rgba;
        expect(rgba, [
          for (var x = 0; x < crop.width; x += 1)
            ...pixel(crop.left + x, crop.top + y, masked: masked),
        ], reason: 'row $y');
      },
    );
    expect(seen, [for (var y = 0; y < crop.height; y += 1) y]);
    expect(picture.rgba(), [
      for (var y = 0; y < box.height; y += 1)
        for (var x = 0; x < box.width; x += 1) ...pixel(x, y, masked: masked),
    ]);
  }

  for (final (name, compression) in [
    ('as it is', 0),
    ('by PackBits', 1),
    ('deflated', 2),
    ('deflated by steps', 3),
  ]) {
    for (final depth in [8, 16]) {
      test('packed $name, $depth bits a sample', () {
        expectRows(layer(compression: compression, depth: depth));
      });
    }
  }

  test('a large document counts its PackBits rows in four bytes', () {
    expectRows(layer(compression: 1, psb: true));
  });

  test('a mask that is off is left where it is', () {
    expectRows(layer(compression: 1, masked: false), masked: false);
  });

  test('apart from its file it is the same picture, its bytes its own', () {
    final whole = layer(compression: 1);
    final apart = whole.apart();
    expectRows(apart);
    for (final plane in whole.stored.values) {
      plane.bytes.fillRange(0, plane.bytes.length, 9);
    }
    expectRows(apart);
  });

  test('its bytes apart are no view of a file', () {
    final file = Uint8List(4096);
    final view = PsdLayerPicture(
      samples: (mode: PsdColorMode.rgb, depth: 8, psb: false, palette: null),
      stored: {
        0: (bytes: Uint8List.sublistView(file, 8, 74), width: 8, height: 8),
      },
      at: (left: 0, top: 0, width: 8, height: 8),
    );
    expect(view.stored[0]!.bytes.buffer.lengthInBytes, 4096);
    expect(view.apart().stored[0]!.bytes.buffer.lengthInBytes, 66);
  });
}
