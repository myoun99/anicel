/// LIGHT IN X, Y AND Z — a red, green and blue light and the X, Y and Z it
/// is under D50, and the 3×3 matrices, row after row, that carry the one to
/// the other: a picture file's primaries to sRGB's (`colour_profile.dart`),
/// and what a coloured glass lets through (`photo_filter.dart`).
///
/// Every step is +, −, × and ÷, the same on every device
/// (🗣️gpu-same-formula-Q2 「기기가 달라도 같아야 한다」).
library;

import 'dart:typed_data';

/// sRGB's linear RGB → XYZ under D50, as its ICC profile writes it.
final Float64List srgbToXyzD50 = Float64List.fromList([
  0.436065674, 0.385147095, 0.143066406, //
  0.222488403, 0.716873169, 0.060607910, //
  0.013916016, 0.097076416, 0.714096069,
]);

/// The way back.
final Float64List xyzD50ToSrgb = inverse3(srgbToXyzD50)!;

/// The matrix that scales each channel by its own of [d].
Float64List diagonal3(List<double> d) => Float64List.fromList([
  d[0], 0, 0, //
  0, d[1], 0, //
  0, 0, d[2],
]);

/// [b], then [a].
Float64List multiplied3(Float64List a, Float64List b) => Float64List.fromList([
  for (var row = 0; row < 3; row += 1)
    for (var column = 0; column < 3; column += 1)
      a[row * 3] * b[column] +
          a[row * 3 + 1] * b[3 + column] +
          a[row * 3 + 2] * b[6 + column],
]);

/// What [m] makes of [v].
Float64List applied3(Float64List m, List<double> v) => Float64List.fromList([
  for (var row = 0; row < 3; row += 1)
    m[row * 3] * v[0] + m[row * 3 + 1] * v[1] + m[row * 3 + 2] * v[2],
]);

/// [m]'s inverse — null where it has none.
Float64List? inverse3(Float64List m) {
  final [a, b, c, d, e, f, g, h, i] = m;
  final det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
  if (det == 0) {
    return null;
  }
  return Float64List.fromList([
    (e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det, //
    (f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det, //
    (d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det,
  ]);
}
