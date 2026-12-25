import 'package:anicel/src/core/hls_change.dart';
import 'package:flutter_test/flutter_test.dart';

/// A colour moved or turned over in HLS (`hls_change.dart`), each number
/// here worked out by hand — the ones the engine's own test has
/// (`hls_tests.rs`), and what the app makes of an effect's lanes.
void main() {
  List<int> through(HlsChange change, List<int> colour) {
    final (:red, :green, :blue) = change.through(
      colour[0],
      colour[1],
      colour[2],
    );
    return [red, green, blue];
  }

  HlsChange moved({double hue = 0, double light = 0, double strong = 0}) =>
      HlsChange.moved(hueDegrees: hue, lightness: light, saturation: strong);

  HlsChange over({
    bool hue = false,
    bool light = false,
    bool strong = false,
    double laid = 1,
  }) => HlsChange.turnedOver(
    hue: hue,
    lightness: light,
    saturation: strong,
    laid: laid,
  );

  /// Red's, as light as 50000 of 131070, its channels 30000 apart.
  const brick = [40000, 10000, 10000];

  test('nothing moved is the colour itself', () {
    for (final colour in [
      brick,
      [1, 0, 65535],
      [65535, 32768, 32767],
      [777, 777, 777],
      [12345, 54321, 33333],
    ]) {
      expect(through(moved(), colour), colour);
    }
  });

  test('a hue is turned the shorter way, however many times round', () {
    expect(through(moved(hue: 120), brick), [10000, 40000, 10000]);
    expect(through(moved(hue: -120), brick), [10000, 10000, 40000]);
    expect(moved(hue: 1200).words, moved(hue: 120).words);
    expect(moved(hue: 240).words, moved(hue: -120).words);
    expect(moved(hue: 240).words[1], -(2 << 16));
  });

  test('a colour goes a part of its way to white or to black, and its '
      'channels of theirs apart or together', () {
    expect(through(moved(light: 0.5), brick), [52768, 37768, 37768]);
    expect(through(moved(light: -0.5), brick), [20000, 5000, 5000]);
    expect(through(moved(strong: 0.5), brick), [45000, 5000, 5000]);
    expect(through(moved(strong: -0.5), brick), [32500, 17500, 17500]);
    // Lightened first: what there is room for is what is left then.
    expect(through(moved(light: 0.5, strong: 1), brick), [65535, 25001, 25001]);
    const grey = [10000, 10000, 10000];
    expect(through(moved(strong: 1), grey), grey);
  });

  test('each of a hue, a lightness and a saturation is turned over alone', () {
    expect(through(over(hue: true), brick), [10000, 40000, 40000]);
    expect(
      through(over(hue: true), [60000, 40000, 20000]),
      [20000, 60000, 40000],
    );
    expect(through(over(light: true), brick), [55535, 25535, 25535]);
    expect(through(over(strong: true), brick), [42768, 7233, 7233]);
    // No farther apart than there is room, a grey's hue red's.
    expect(through(over(strong: true), [10000, 10000, 10000]), [20000, 0, 0]);
    expect(
      through(over(light: true, strong: true), [45535, 45535, 45535]),
      [40000, 0, 0],
    );
  });

  test('a part of it is laid over what was', () {
    expect(through(over(light: true, laid: 0.5), brick), [47768, 17768, 17768]);
  });
}
