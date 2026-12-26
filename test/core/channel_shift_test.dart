import 'package:anicel/src/core/channel_shift.dart';
import 'package:anicel/src/core/pixel_law.dart';
import 'package:flutter_test/flutter_test.dart';

/// Channels taken from others (`channel_shift.dart`), each number here worked
/// out by hand — those of the engine's own test (`shift_tests.rs`).
void main() {
  WidePixel through(
    WidePixel pixel, {
    ChannelSource alpha = ChannelSource.alpha,
    ChannelSource red = ChannelSource.red,
    ChannelSource green = ChannelSource.green,
    ChannelSource blue = ChannelSource.blue,
  }) => ChannelShift(
    alpha: alpha,
    red: red,
    green: green,
    blue: blue,
  ).through(pixel);

  const brick = (red: 40000, green: 10000, blue: 10000, alpha: 300);

  test('each channel is the one it is taken from', () {
    const pixel = (red: 40000, green: 10000, blue: 20000, alpha: 300);
    expect(through(pixel), pixel);
    expect(
      through(
        pixel,
        alpha: ChannelSource.green,
        red: ChannelSource.blue,
        green: ChannelSource.alpha,
        blue: ChannelSource.red,
      ),
      (red: 20000, green: 300, blue: 40000, alpha: 10000),
    );
    expect(
      through(
        pixel,
        red: ChannelSource.fullOn,
        green: ChannelSource.fullOff,
      ),
      (red: 65535, green: 0, blue: 20000, alpha: 300),
    );
  });

  test('or what the colour is as a whole: how bright, how light, how strong '
      'and its hue', () {
    expect(
      through(
        brick,
        red: ChannelSource.luminance,
        green: ChannelSource.lightness,
        blue: ChannelSource.saturation,
      ),
      (red: 16378, green: 25000, blue: 39321, alpha: 300),
    );
    int strong(int red, int rest) => through(
      (red: red, green: rest, blue: rest, alpha: 300),
      red: ChannelSource.saturation,
    ).red;
    expect(
      [strong(0, 0), strong(65535, 65535), strong(65535, 0)],
      [0, 0, 65535],
    );
    expect(
      through(
        (red: 40001, green: 10000, blue: 10000, alpha: 300),
        red: ChannelSource.lightness,
      ).red,
      25001,
      reason: 'half way between two is the upper',
    );
    int hue(WidePixel pixel) => through(pixel, alpha: ChannelSource.hue).alpha;
    expect(hue(brick), 0);
    expect(hue((red: 10000, green: 40000, blue: 10000, alpha: 300)), 21845);
    expect(hue((red: 65535, green: 0, blue: 1, alpha: 300)), 65535);
  });

  test('a clear pixel is black, and shows by all there is alone', () {
    const clear = (red: 500, green: 600, blue: 700, alpha: 0);
    for (final source in ChannelSource.values) {
      final shift = ChannelShift(
        alpha: source,
        red: ChannelSource.fullOn,
        green: ChannelSource.green,
        blue: ChannelSource.luminance,
      );
      final full = source == ChannelSource.fullOn;
      expect(shift.showsTheClear, full, reason: '$source');
      expect(
        shift.through(clear),
        (red: 65535, green: 0, blue: 0, alpha: full ? 65535 : 0),
        reason: '$source',
      );
      expect(shift.words, [source.index, 8, 2, 4]);
    }
  });
}
