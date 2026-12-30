/// THE GREY OF WHAT IS MADE OF NO PICTURE — clouds (`cloud_noise.dart`),
/// cells (`cell_noise.dart`) —, by how far from the middle it lies: so many
/// times as strong and so much brighter, and past black and white as it is
/// told.
///
/// 📐What is pressed into black and white goes by x / (1 + x) (Reinhard et
/// al., "Photographic Tone Reproduction for Digital Images", 2002), and what
/// is turned back as a mirrored picture comes round.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `toned.wgsl`.
library;

import 'double_hexcone.dart' show partOf;

/// What is past black and white: cut off there, pressed into them, or turned
/// back.
enum GreyOverflow { clip, softClamp, wrapBack }

final class GreyTone {
  /// [contrast] times as strong, and [brightness] of all there is brighter —
  /// and [inverted], white for black.
  GreyTone({
    required double contrast,
    required double brightness,
    required GreyOverflow overflow,
    required bool inverted,
  }) : words = List.unmodifiable([
         (contrast * 65536).round(),
         (brightness * _one).round(),
         overflow.index | (inverted ? _turned : 0),
       ]);

  /// The whole of a channel.
  static const int _one = 65535;
  static const int _turned = 4;

  /// How strong, 65536 as it comes; how much brighter, 65535 to white; and
  /// what is past those.
  final List<int> words;

  /// The grey, of 65535, of what lies [far] from the middle, 65536 to all
  /// there is.
  int greyOf(int far) {
    final [contrast, brightness, how] = words;
    final off = partOf(far, contrast) + brightness;
    final grey = switch (GreyOverflow.values[how & 3]) {
      GreyOverflow.clip => (32768 + off).clamp(0, _one),
      GreyOverflow.softClamp =>
        (32768 + (32768 - _divided(1 << 30, 32768 + off.abs())) * off.sign)
            .clamp(0, _one),
      GreyOverflow.wrapBack => switch ((32768 + off).abs() % (2 * _one)) {
        final there when there > _one => 2 * _one - there,
        final there => there,
      },
    };
    return how & _turned == 0 ? grey : _one - grey;
  }

  /// [n] over [d], as the engine's `word_divr`.
  static int _divided(int n, int d) {
    final rest = n % d;
    return n ~/ d + (rest >= d - rest ? 1 : 0);
  }
}
