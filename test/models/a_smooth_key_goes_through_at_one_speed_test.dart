import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/drawn_value.dart';
import 'package:anicel/src/models/key_value_spaces.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:flutter_test/flutter_test.dart';

/// A smooth key goes through at ONE speed: its neighbours' way over their
/// time, and a sixth of the segment either side — After Effects' Auto
/// Bezier. ↩️It was held to never leave the values it joins, which stopped
/// one side of a key at a peak and left the other rising (card
/// `a-smooth-key-at-a-peak-is-bent`, 검증/서피스 2026-12-23).
///
/// 🔬Every list here is After Effects 27.0's own answer, a value a frame:
/// `valueAtTime` of three keys at 24 frames a second, the middle one set by
/// `setTemporalAutoBezierAtKey`, asked by script 2026-12-23.
void main() {
  PropertyTrack<T> smooth<T>(Map<int, T> values, {Set<int>? at}) =>
      PropertyTrack(
        keys: {
          for (final MapEntry(key: frame, :value) in values.entries)
            frame: (at ?? {values.keys.elementAt(1)}).contains(frame)
                ? PropertyKey(
                    value,
                    incoming: KeySide.auto,
                    outgoing: KeySide.auto,
                  )
                : PropertyKey(value),
        },
      );

  void goesAs<T>(
    PropertyTrack<T> track,
    KeyValueSpace<T> space,
    double Function(T value) read,
    List<num> asked, {
    double within = 0.002,
  }) {
    for (final (frame, answer) in asked.indexed) {
      expect(
        read(
          track.resolveAt(
            frameIndex: frame,
            orElse: () => throw StateError('no key'),
            space: space,
          ),
        ),
        closeTo(answer, within),
        reason: 'frame $frame',
      );
    }
  }

  void numbers(Map<int, double> values, List<num> asked, {Set<int>? at}) =>
      goesAs(smooth(values, at: at), doubleKeySpace, (value) => value, asked);

  /// Along x, from the points at [values].
  void alongX(Map<int, (double, double)> values, List<num> asked) => goesAs(
    smooth({
      for (final MapEntry(key: frame, value: (x, y)) in values.entries)
        frame: CanvasPoint(x: x, y: y),
    }),
    pathKeySpace,
    (point) => point.x,
    asked,
    // What After Effects leaves of the length of a path it measures.
    within: 0.02,
  );

  group('a number', () {
    test('🚨at a peak climbs a little past it before it turns: neither side '
        'stops', () {
      const values = {0: 0.0, 12: 90.0, 22: 40.0};
      numbers(values, const [
        0, 7.9607, 16.2348, 24.568, 32.8805, 41.125, 49.2614, 57.2451, 65.018,
        72.4925, 79.5145, 85.7479, 90, 88.5948, 84.7748, 80.0502, 74.8188,
        69.2614, 63.4835, 57.5613, 51.5667, 45.6041, 40,
      ]);
      final pace = smooth(values);
      final into = pace.paceFrom(0, doubleKeySpace)!.pace.arriving;
      final out = pace.paceFrom(12, doubleKeySpace)!.pace.leaving;
      expect(into.influence, out.influence);
      expect(
        into.speed * (90 - 0) / 12,
        closeTo(out.speed * (40 - 90) / 10, 1e-9),
        reason: 'one speed, whichever way it is counted from',
      );
    });

    test('at a peak whose sides are even it stops, on both sides', () {
      numbers(const {0: 0, 12: 90, 24: 0}, const [
        0, 8.1081, 16.6299, 25.2297, 33.8022, 42.2851, 50.625, 58.7635,
        66.6238, 74.0901, 80.9591, 86.7872, 90, 86.7872, 80.9591, 74.0901,
        66.6238, 58.7635, 50.625, 42.2851, 33.8022, 25.2297, 16.6299, 8.1081,
        0,
      ]);
    });

    test('after a steep rise it runs on into the flat', () {
      numbers(const {0: 0, 2: 100, 26: 101}, const [
        0, 55.7644, 100, 102.817, 104.4768, 105.5572, 106.2734, 106.7342,
        107.0034, 107.1228, 107.1213, 107.0201, 106.8354, 106.58, 106.2644,
        105.8975, 105.487, 105.04, 104.5631, 104.0632, 103.5474, 103.024,
        102.5036, 102.001, 101.5398, 101.1657, 101,
      ]);
    });

    test('before one it falls back first', () {
      numbers(const {0: 0, 24: 1, 26: 100}, const [
        0, -0.1636, -0.5336, -0.9897, -1.4869, -2.0017, -2.5194, -3.0296,
        -3.5241, -3.9958, -4.4379, -4.8439, -5.2067, -5.5187, -5.7712,
        -5.9536, -6.0534, -6.0545, -5.9359, -5.6689, -5.2123, -4.5028,
        -3.4329, -1.7892, 1, 44.7933, 100,
      ]);
    });

    test('at an end it goes at its segment\'s own speed', () {
      numbers(
        const {0: 0, 12: 90, 22: 40},
        const [
          0, 7.9607, 16.2348, 24.568, 32.8805, 41.125, 49.2614, 57.2451,
          65.018, 72.4925, 79.5145, 85.7479, 90, 88.5948, 84.7748, 80.0502,
          74.8188, 69.2614, 63.4835, 57.5613, 51.5667, 45.6041, 40,
        ],
        at: const {0, 12, 22},
      );
    });
  });

  group('what walks a path goes as far as the path is long', () {
    test('straight on', () {
      alongX(const {0: (100, 100), 12: (400, 100), 36: (1000, 100)}, const [
        100, 125.001, 150, 175.001, 200.001, 225.004, 250.002, 274.999,
        299.998, 324.998, 350, 374.999, 400, 425.002, 450.003, 475, 500.001,
        525.003, 550.001, 575.003, 600.002, 625.001, 650.007, 675.009,
        700.005, 724.999, 749.998, 775, 799.997, 825, 849.996, 875, 899.999,
        925, 949.999, 974.999, 1000,
      ]);
    });

    test('and stays where a way goes nowhere', () {
      alongX(const {0: (100, 100), 12: (100, 100), 24: (400, 100)}, const [
        100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100, 100,
        117.855, 140.068, 164.018, 188.962, 214.562, 240.629, 267.024, 293.662,
        320.45, 347.283, 373.986, 400,
      ]);
    });

    test('🚨and turned back: it slows, and does not run past the key', () {
      alongX(const {0: (100, 100), 12: (400, 100), 36: (300, 100)}, const [
        100, 126.127, 153.018, 180.055, 207.041, 233.866, 260.417, 286.599,
        312.266, 337.204, 361.035, 382.939, 400, 390.815, 383.727, 377.678,
        372.287, 367.37, 362.796, 358.488, 354.399, 350.491, 346.734, 343.105,
        339.583, 336.157, 332.812, 329.531, 326.3, 323.107, 319.945, 316.799,
        313.648, 310.465, 307.211, 303.794, 300,
      ]);
    });
  });

  test('a colour goes as far as its channels do together, whichever way', () {
    int ink(double red, double green) =>
        0xFF000000 | ((red * 255).round() << 16) | ((green * 255).round() << 8);
    goesAs(
      smooth({0: ink(0, 0), 12: ink(0.5, 0), 36: ink(0.5, 0.75)}),
      argbKeySpace,
      (argb) => ((argb >> 8) & 0xFF) / 255,
      const [
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.034, 0.066, 0.099, 0.131,
        0.162, 0.194, 0.225, 0.256, 0.287, 0.318, 0.349, 0.38, 0.411, 0.442,
        0.473, 0.504, 0.534, 0.565, 0.596, 0.627, 0.657, 0.688, 0.719, 0.75,
      ],
      within: 0.005,
    );
    goesAs(
      smooth({0: ink(0, 0), 12: ink(0.5, 0), 36: ink(0.25, 0)}),
      argbKeySpace,
      (argb) => ((argb >> 16) & 0xFF) / 255,
      const [
        0, 0.043, 0.088, 0.133, 0.177, 0.222, 0.266, 0.309, 0.352, 0.393,
        0.433, 0.47, 0.5, 0.482, 0.467, 0.454, 0.442, 0.43, 0.419, 0.409,
        0.398, 0.388, 0.378, 0.369, 0.359, 0.35, 0.341, 0.332, 0.323, 0.314,
        0.305, 0.296, 0.287, 0.278, 0.269, 0.26, 0.25,
      ],
      // Channels are whole here, and the answers rounded to a thousandth.
      within: 0.005,
    );
  });

  test('a mask\'s outline goes through a key as a straight one does', () {
    goesAs(
      smooth<DrawnValue>({
        for (final (frame, x) in const [(0, 0.0), (12, 100.0), (36, 40.0)])
          frame: MaskPath([CanvasPoint(x: x, y: 0)]),
      }),
      drawnValueKeySpace,
      (path) => (path as MaskPath).points.single.x,
      const [
        0, 8.3333, 16.6667, 25, 33.3333, 41.6667, 50, 58.3333, 66.6667, 75,
        83.3333, 91.6667, 100, 97.5, 95, 92.5, 90, 87.5, 85, 82.5, 80, 77.5,
        75, 72.5, 70, 67.5, 65, 62.5, 60, 57.5, 55, 52.5, 50, 47.5, 45, 42.5,
        40,
      ],
    );
  });
}
