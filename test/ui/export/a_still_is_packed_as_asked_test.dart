import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/ui/export/still_frame_bytes.dart';
import 'package:anicel/src/ui/export/still_image_encoders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../helpers/a_film_frame_on_the_engine.dart';

/// 🗣️I-214-Q1 = 1 (유저 2026-12-10 「업계에 흔한 것만」): what the window asks
/// of a still reaches the file — a PNG's deflate level, and a colour
/// multiplied by its alpha where the alpha's kind says so.
void main() {
  const png = ExportFormatSelection(kind: ExportMediaKind.still);

  /// A frame of gradients — what a deflate level tells apart.
  Future<ui.Image> gradients() {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var y = 0; y < 128; y += 4) {
      canvas.drawRect(
        ui.Rect.fromLTWH(0, y.toDouble(), 256, 4),
        ui.Paint()
          ..shader = ui.Gradient.linear(
            ui.Offset.zero,
            const ui.Offset(256, 0),
            [ui.Color(0xFF000000 | y * 2 << 16), const ui.Color(0xFF30C0F0)],
          ),
      );
    }
    return recorder.endRecording().toImage(256, 128);
  }

  List<int> pixelsOf(List<int> file) {
    final image = img.decodeImage(Uint8List.fromList(file))!;
    return [
      for (final pixel in image)
        for (final channel in [pixel.r, pixel.g, pixel.b, pixel.a])
          channel.toInt(),
    ];
  }

  test('a PNG deflated at 9 is smaller than at 1, and both are the same '
      'picture; at the default it is the default\'s own', () async {
    final frame = await filmFrameOf(await gradients());
    final fast = (await fileOf(
      stillEncoderFor(png.copyWith(pngLevel: 1))!,
      frame,
    ))!;
    final small = (await fileOf(
      stillEncoderFor(png.copyWith(pngLevel: 9))!,
      frame,
    ))!;

    expect(small.length, lessThan(fast.length));
    expect(pixelsOf(small), pixelsOf(fast));
    expect(stillEncoderFor(png), isNull, reason: 'the engine PNG, at 6');
  });

  test('premultiplied, a TIFF\'s and a PNG\'s colour is multiplied by its '
      'alpha; straight, it is not', () async {
    final frame = await filmFrameIn(
      const ui.Color(0x80FF0000),
      width: 8,
      height: 4,
    );
    final premultiplied = png.copyWith(alphaKind: ExportAlphaKind.premultiplied);

    Future<List<int>> firstPixel(ExportFormatSelection format) async =>
        pixelsOf((await fileOf(stillEncoderFor(format)!, frame))!).take(4).toList();

    for (final format in [
      premultiplied,
      premultiplied.copyWith(stillFormat: ExportStillFormat.tiff),
    ]) {
      final [red, green, blue, alpha] = await firstPixel(format);
      expect(red, closeTo(0x80, 2), reason: '${format.stillFormat.label} red');
      expect((green, blue), (0, 0));
      expect(alpha, closeTo(0x80, 1));
    }
    final [straightRed, ...] = pixelsOf((await fileOf(rgbaPngOf, frame))!);
    expect(straightRed, closeTo(0xFF, 2), reason: 'straight');
    final [tiffRed, ...] = await firstPixel(
      png.copyWith(stillFormat: ExportStillFormat.tiff),
    );
    expect(tiffRed, closeTo(0xFF, 2), reason: 'a straight TIFF');
  });
}
