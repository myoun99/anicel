import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/qa_video_decoder.dart';

import '../../helpers/os_video_codec.dart';

/// 🚨A ProRes movie opens where the app reads movies — on Windows with the
/// FFmpeg decoder the app ships beside its engine, which no Windows has of
/// its own (card a-prores-mov-does-not-open-on-windows, 저장 2026-12-10):
/// the video crate's build.rs fetches it, the engine's hands it to the build
/// hook, Flutter installs it beside the engine, and the engine finds it
/// there. A link of that chain missing, the movie does not open.
///
/// `test/fixtures/flat_prores_422.mov` is no one's work: three 32×16
/// ProRes 422 frames of flat colour, BT.709, written by the video crate's
/// tests (`decode/prores/tests.rs`, `shown_frames` with a `colr` box) —
/// grey, then two colours, each what its test's `by_hand` makes of it.
void main() {
  tearDown(QaVideoDecoder.instance.close);

  const shown = [
    [51, 51, 51, 255],
    [255, 159, 132, 255],
    [6, 140, 255, 255],
  ];

  test('a ProRes 422 movie opens, and each frame is its own colour', () {
    final decoder = osVideoDecoderOrSkip();
    if (decoder == null) {
      return;
    }
    final document = decoder.openDocument(
      File('test/fixtures/flat_prores_422.mov').absolute.path,
    );
    expect(document, isNotNull, reason: decoder.lastError);
    expect(
      (
        document!.info.width,
        document.info.height,
        document.info.frameCount,
      ),
      (32, 16, 3),
    );
    for (final index in [2, 0, 1]) {
      final rgba = decoder.frameOf(document, index);
      expect(rgba, isNotNull, reason: 'frame $index: ${decoder.lastError}');
      expect(rgba, hasLength(32 * 16 * 4));
      // ⚠️Within a step: a Mac reads ProRes with its own decoder, whose
      // rounding is not the app's — the exact values are the video
      // crate's tests', on the decoder the app ships.
      for (var channel = 0; channel < 4; channel += 1) {
        expect(
          rgba![channel],
          closeTo(shown[index][channel], 3),
          reason: 'frame $index, channel $channel',
        );
        expect(
          rgba[rgba.length - 4 + channel],
          rgba[channel],
          reason: 'frame $index is flat',
        );
      }
    }
  });
}
