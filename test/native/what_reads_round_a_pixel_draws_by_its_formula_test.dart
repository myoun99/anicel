import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// How much of what lies past a straight edge the pixels so far in from it
/// read, under a Gaussian of a reach of 3 and of 6: a third of that is its
/// sigma, and e^(−i²/2σ²) over the sum of them both sides
/// (every_softness_is_one_test has the weights).
const _of3 = [0.30047, 0.05844, 0.00443, 0.0];
const _of6 = [0.40016, 0.22395, 0.10284, 0.03801, 0.01099, 0.00222, 0.0];

/// The effects that make a pixel of the ones round it, laid by the engine
/// and counted by hand off what each is told to be.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = fourTilesSide;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  /// [effect] over a picture: what it makes of the pixel at (x, y).
  Future<List<int> Function(int x, int y)> laid(
    ResolvedLayerEffect effect,
    List<int> Function(int x, int y) picture,
  ) async {
    final out = await aRowLaidOnTheEngine(
      composite,
      letters,
      aPictureOfFourTiles(picture),
      [effect],
    );
    List<int> at(int x, int y) =>
        out.sublist((y * side + x) * 4, (y * side + x) * 4 + 4);
    return at;
  }

  // Grey, 100 left of 128 and 200 from it on, and nothing from 200 on.
  List<int> greys(int x, int y) => x < 128
      ? const [100, 100, 100, 255]
      : x < 200
      ? const [200, 200, 200, 255]
      : const [0, 0, 0, 0];

  test('an unsharp mask carries a pixel on by its amount of what it and the '
      'picture blurred are apart, past its threshold', () async {
    for (final (radius, amount, threshold, reads) in [
      (3.0, 100.0, 0.0, _of3),
      (6.0, 100.0, 0.0, _of6),
      (6.0, 50.0, 0.0, _of6),
      (6.0, 100.0, 20.0, _of6),
      (6.0, 300.0, 10.0, _of6),
    ]) {
      final at = await laid(
        fx(EffectKind.unsharpMask, {
          'unsharpAmount': amount,
          'unsharpRadius': radius,
          'unsharpThreshold': threshold,
        }),
        greys,
      );
      for (final (far, share) in reads.indexed) {
        final apart = (100 * share - threshold).clamp(0, 100) * amount / 100;
        final reason = '$radius $amount $threshold, $far in';
        expect(at(127 - far, 60)[0], closeTo(100 - apart, 0.6), reason: reason);
        expect(
          at(128 + far, 60)[0],
          closeTo((200 + apart).clamp(0, 255), 0.6),
          reason: reason,
        );
      }
      // What is clear counts for nothing: along it the grey is flat.
      expect(at(199, 60), [200, 200, 200, 255]);
      expect(at(200, 60), [0, 0, 0, 0]);
    }
  });

  test('a channel blur blurs each colour as far as its own radius, one way '
      'alone where it is told so', () async {
    List<int> corner(int x, int y) =>
        x < 128 && y < 128 ? const [255, 255, 255, 255] : const [0, 0, 0, 255];
    for (final (dimensions, across, down) in [
      (0.0, true, true),
      (1.0, true, false),
      (2.0, false, true),
    ]) {
      final at = await laid(
        fx(EffectKind.channelBlur, {
          'redBlurriness': 3,
          'greenBlurriness': 6,
          'blurDimensions': dimensions,
        }),
        corner,
      );
      for (final (channel, reads) in [(0, _of3), (1, _of6), (2, const [0.0])]) {
        for (final (far, share) in reads.indexed) {
          final reason = '$dimensions, channel $channel $far off';
          final (hard, soft) = (255.0, 255 * (1 - share));
          expect(
            at(127 - far, 60)[channel],
            closeTo(across ? soft : hard, 0.6),
            reason: reason,
          );
          expect(
            at(128 + far, 60)[channel],
            closeTo(across ? 255 - soft : 0, 0.6),
            reason: reason,
          );
          expect(
            at(60, 127 - far)[channel],
            closeTo(down ? soft : hard, 0.6),
            reason: reason,
          );
        }
      }
      expect(at(127, 60)[3], 255);
    }
  });

  test('its colours stay the ink\'s along the edge of it, and its alpha is '
      'blurred alone', () async {
    List<int> ink(int x, int y) =>
        x < 128 ? const [204, 77, 51, 255] : const [0, 0, 0, 0];
    final colours = await laid(
      fx(EffectKind.channelBlur, {
        'redBlurriness': 20,
        'greenBlurriness': 20,
        'blueBlurriness': 6,
      }),
      ink,
    );
    for (final x in [90, 120, 126, 127]) {
      expect(colours(x, 60), [204, 77, 51, 255], reason: '$x');
    }
    expect(colours(128, 60)[3], 0);
    final alpha = await laid(
      fx(EffectKind.channelBlur, {'alphaBlurriness': 6}),
      ink,
    );
    for (final (far, share) in _of6.indexed) {
      expect(alpha(127 - far, 60)[3], closeTo(255 * (1 - share), 0.6));
      expect(alpha(128 + far, 60)[3], closeTo(255 * share, 0.6));
    }
    expect(alpha(127, 60).take(3), [204, 77, 51]);
    // Faint there, and so told less finely.
    for (final (channel, was) in const [204, 77, 51].indexed) {
      expect(alpha(130, 60)[channel], closeTo(was, 6));
    }
  });

  // Nine a square, by hand: rows of 10, 20, 30 … with one pixel of 250 in
  // them, which is the middle of no square; and at an edge of the ink the
  // squares' own colours alone.
  test('a median is the middle of its square\'s colours, what is clear none '
      'of them', () async {
    List<int> rows(int x, int y) => switch ((x, y)) {
      (60, 60) => const [250, 0, 250, 255],
      (40, 40) || (>= 128, _) => const [0, 0, 0, 0],
      _ => [10 * (y % 20) + 10, 40, 100 + 20 * (x % 2), 255],
    };
    final kept = await laid(
      fx(EffectKind.median, {'medianRadius': 1}),
      rows,
    );
    // y % 20 is 0 at 60: the rows about it hold 200, 10 and 20.
    expect(kept(60, 60), [20, 40, 120, 255], reason: 'the speck is gone');
    expect(kept(30, 65), [60, 40, 120, 255]);
    expect(kept(31, 65), [60, 40, 100, 255]);
    // Two columns of three: of six the fourth, of 120 and 100 the upper.
    expect(kept(127, 65), [60, 40, 120, 255]);
    expect(kept(128, 65), [0, 0, 0, 0]);
    expect(kept(40, 40), [0, 0, 0, 0], reason: 'its alpha is kept');
    final made = await laid(
      fx(EffectKind.median, {'medianRadius': 2, 'operateOnAlpha': 1}),
      rows,
    );
    // Three columns of five opaque a pixel in, two of five a pixel out.
    expect(made(127, 65)[3], 255);
    expect(made(128, 65)[3], 0);
    expect(made(40, 40)[3], 255, reason: 'the hole is filled');
  });

  test('a speck its blur spreads to nothing keeps its colours', () async {
    List<int> speck(int x, int y) =>
        x == 90 && y == 90 ? const [204, 77, 51, 255] : const [0, 0, 0, 0];
    for (final effect in [
      fx(EffectKind.channelBlur, {
        'redBlurriness': 500,
        'greenBlurriness': 500,
        'blueBlurriness': 500,
      }),
      fx(EffectKind.unsharpMask, {'unsharpAmount': 100, 'unsharpRadius': 500}),
    ]) {
      final at = await laid(effect, speck);
      expect(at(90, 90), [204, 77, 51, 255], reason: '${effect.kind}');
    }
  });
}
