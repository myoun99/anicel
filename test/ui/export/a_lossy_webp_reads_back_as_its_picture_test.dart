import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/ui/export/still_image_encoders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../helpers/a_film_frame_on_the_engine.dart';

/// 🗣️I-214-Q2 = 1 (유저 2026-12-10 「libwebp 를 엔진에 넣는다」): a WebP asked
/// lossy is written by libwebp at its quality — a lossy frame that reads
/// back as the picture, its alpha whole — and one asked nothing stays the
/// lossless file it was. Read back by the `image` package's decoder, the
/// one the app imports a WebP with.
void main() {
  const webp = ExportFormatSelection(
    kind: ExportMediaKind.still,
    stillFormat: ExportStillFormat.webp,
  );
  final lossy = webp.copyWith(webpLossy: true);

  /// A frame of gradients with a grain — what a quality tells apart.
  Future<ui.Image> gradients() {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var y = 0; y < 128; y += 4) {
      canvas.drawRect(
        ui.Rect.fromLTWH(0, y.toDouble(), 256, 4),
        ui.Paint()
          ..shader = ui.Gradient.linear(
            ui.Offset.zero,
            ui.Offset(256 - y.toDouble(), 0),
            [ui.Color(0xFF000000 | y * 2 << 16), const ui.Color(0xFF30C0F0)],
          ),
      );
    }
    return recorder.endRecording().toImage(256, 128);
  }

  /// The file's chunks after its RIFF head, by their four letters.
  List<String> chunksOf(List<int> file) {
    final bytes = ByteData.sublistView(Uint8List.fromList(file));
    final names = <String>[];
    for (var at = 12; at < file.length;) {
      final size = bytes.getUint32(at + 4, Endian.little);
      names.add(String.fromCharCodes(file.sublist(at, at + 4)));
      at += 8 + size + size % 2;
    }
    return names;
  }

  img.Image read(List<int> file) => img.decodeWebP(Uint8List.fromList(file))!;

  /// How far apart two pictures of one size are: the mean of every
  /// colour channel's difference.
  double apart(img.Image a, img.Image b) {
    var sum = 0;
    var count = 0;
    for (var y = 0; y < a.height; y += 1) {
      for (var x = 0; x < a.width; x += 1) {
        final (p, q) = (a.getPixel(x, y), b.getPixel(x, y));
        sum += (p.r - q.r).abs().toInt() +
            (p.g - q.g).abs().toInt() +
            (p.b - q.b).abs().toInt();
        count += 3;
      }
    }
    return sum / count;
  }

  test('asked lossy, a WebP is a lossy frame that reads back as its '
      'picture; asked nothing, it stays lossless and exact', () async {
    final frame = await filmFrameOf(await gradients());
    final exact = (await fileOf(stillEncoderFor(webp)!, frame))!;
    final file = (await fileOf(stillEncoderFor(lossy)!, frame))!;

    expect(chunksOf(exact), ['VP8L']);
    expect(chunksOf(file), ['VP8 '], reason: 'opaque: no alpha kept');
    final (shown, picture) = (read(file), read(exact));
    expect((shown.width, shown.height), (256, 128));
    expect(apart(shown, picture), lessThan(4));
    expect(file.length, lessThan(exact.length));
  });

  test('a lossy WebP keeps its alpha whole beside the lossy colour', () async {
    final frame = await filmFrameIn(
      const ui.Color(0x80FF0000),
      width: 16,
      height: 8,
    );
    final file = (await fileOf(stillEncoderFor(lossy)!, frame))!;

    expect(chunksOf(file), ['VP8X', 'ALPH', 'VP8 ']);
    final shown = read(file);
    expect({for (final pixel in shown) pixel.a.toInt()}, {0x80});
    for (final pixel in shown) {
      expect(pixel.r.toInt(), closeTo(0xFF, 8), reason: 'straight red');
      expect(pixel.g.toInt(), closeTo(0, 8));
      expect(pixel.b.toInt(), closeTo(0, 8));
    }
  });

  test('a higher quality keeps more of the picture, in more bytes', () async {
    final frame = await filmFrameOf(await gradients());
    final exact = read((await fileOf(stillEncoderFor(webp)!, frame))!);
    final low = (await fileOf(
      stillEncoderFor(lossy.copyWith(webpQuality: 10))!,
      frame,
    ))!;
    final high = (await fileOf(
      stillEncoderFor(lossy.copyWith(webpQuality: 95))!,
      frame,
    ))!;

    expect(high.length, greaterThan(low.length));
    expect(apart(read(high), exact), lessThan(apart(read(low), exact)));
  });

  test('asked RGB, a lossy WebP is laid over its background with no alpha',
      () async {
    final frame = await filmFrameIn(
      const ui.Color(0x00000000),
      width: 8,
      height: 8,
    );
    final file = (await fileOf(
      stillEncoderFor(
        lossy.copyWith(
          channels: ExportChannels.rgb,
          backgroundArgb: 0xFF2080C0,
        ),
      )!,
      frame,
    ))!;

    expect(chunksOf(file), ['VP8 ']);
    for (final pixel in read(file)) {
      expect(pixel.r.toInt(), closeTo(0x20, 6));
      expect(pixel.g.toInt(), closeTo(0x80, 6));
      expect(pixel.b.toInt(), closeTo(0xC0, 6));
    }
  });
}
