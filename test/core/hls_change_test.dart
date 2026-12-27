import 'package:anicel/src/core/hls_change.dart';
import 'package:flutter_test/flutter_test.dart';

/// A colour turned over in HLS (`hls_change.dart`), each number here worked
/// out by hand — the ones the engine's own test has (`hls_tests.rs`).
void main() {
  List<int> through(HlsChange change, List<int> colour) {
    final (:red, :green, :blue) = change.through(
      colour[0],
      colour[1],
      colour[2],
    );
    return [red, green, blue];
  }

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

  /// Red's, as light as 50000 of 131070, its channels 30000 of the 50000
  /// there is room for apart.
  const brick = [40000, 10000, 10000];
  const grey = [10000, 10000, 10000];

  test('each of a hue, a lightness and a saturation is turned over alone', () {
    expect(through(over(hue: true), brick), [10000, 40000, 40000]);
    expect(
      through(over(hue: true), [60000, 40000, 20000]),
      [20000, 40000, 60000],
    );
    expect(through(over(light: true), brick), [55535, 25535, 25535]);
    expect(through(over(strong: true), brick), [35000, 15000, 15000]);
    expect(through(over(strong: true), [40000, 0, 0]), [20000, 20000, 20000]);
    expect(through(over(hue: true), grey), grey);
    expect(through(over(strong: true), grey), grey);
    expect(through(over(light: true), grey), [55535, 55535, 55535]);
  });

  test('a hue and a lightness turned over is red, green and blue turned '
      'over', () {
    for (final colour in [
      brick,
      [60000, 40000, 20000],
      [1, 0, 65535],
      [777, 777, 777],
      [12345, 54321, 33333],
    ]) {
      expect(through(over(hue: true, light: true), colour), [
        for (final channel in colour) closeTo(65535 - channel, 1),
      ]);
    }
  });

  test('turned over twice it is what it was', () {
    for (final colour in [
      brick,
      [60000, 40000, 20000],
      [20000, 60000, 40000],
    ]) {
      final all = over(hue: true, light: true, strong: true);
      expect(through(all, through(all, colour)), [
        for (final channel in colour) closeTo(channel, 2),
      ]);
    }
  });

  test('a part of it is laid over what was', () {
    expect(through(over(light: true, laid: 0.5), brick), [47768, 17768, 17768]);
    expect(through(over(light: true, laid: 0), brick), brick);
  });
}
