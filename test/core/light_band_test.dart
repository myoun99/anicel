import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/light_band.dart';

/// Where fx Luma Key's band begins and ends, to the light itself.
void main() {
  LightBand key(LumaKeyType type, double threshold, [double tolerance = 0]) =>
      LightBand.key(type, threshold: threshold, tolerance: tolerance);
  bool grey(LightBand band, int of) => band.keeps(of, of, of);

  test('a light at the threshold is not over it, and the least over it is', () {
    // A light of 100 of 255 is 25700 of each channel, and the least over it
    // 25670 of red, 25707 of green and 25719 of blue: 63780 less, 50064 and
    // 13718 more, ten-thousandths.
    final brighter = key(LumaKeyType.brighter, 100);
    final darker = key(LumaKeyType.darker, 100);
    expect(grey(brighter, 25700), isTrue);
    expect(brighter.keeps(25670, 25707, 25719), isFalse);
    expect(grey(darker, 25700), isFalse);
    expect(darker.keeps(25670, 25707, 25719), isTrue);
  });

  test('at the ends of the scale white is no brighter than the most, and '
      'black is within a band that would begin under it', () {
    expect(grey(key(LumaKeyType.brighter, 255), 65535), isTrue);
    expect(grey(key(LumaKeyType.darker, 255), 65535), isFalse);
    expect(grey(key(LumaKeyType.similar, 0, 30), 0), isFalse);
    expect(grey(key(LumaKeyType.dissimilar, 0, 30), 0), isTrue);
    expect(grey(key(LumaKeyType.similar, 240, 30), 65535), isFalse);
  });
}
