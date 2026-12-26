/// LIGHT IN X, Y AND Z — a red, green and blue light and the X, Y and Z it
/// is under D50, by the matrices (`matrix3.dart`) that carry the one to the
/// other: a picture file's primaries to sRGB's (`colour_profile.dart`), and
/// what a coloured glass lets through (`photo_filter.dart`).
library;

import 'dart:typed_data';

import 'matrix3.dart';

/// sRGB's linear RGB → XYZ under D50, as its ICC profile writes it.
final Float64List srgbToXyzD50 = Float64List.fromList([
  0.436065674, 0.385147095, 0.143066406, //
  0.222488403, 0.716873169, 0.060607910, //
  0.013916016, 0.097076416, 0.714096069,
]);

/// The way back.
final Float64List xyzD50ToSrgb = inverse3(srgbToXyzD50)!;
