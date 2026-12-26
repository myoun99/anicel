/// A BLEND'S STEPS OVER ONE PIXEL on the engine's 16-bit scale: how bright a
/// colour is to a blend, and a colour made as bright as is asked.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `blend.wgsl`
/// (`blend_mul`, `blend_lum`, `blend_set_lum`), for the laws of one pixel
/// that the eyedropper runs here (`pixel_law.dart`).
library;

const int _whole = 65535;

/// As much of [a] as [b] of 65535 is.
int blendMul(int a, int b) {
  final t = a * b + 0x8000;
  return (t + (t >> 16)) >> 16;
}

/// How bright a colour is by 0.3, 0.59 and 0.11 of its red, green and blue.
int blendLuminosity(List<int> colour) =>
    (19661 * colour[0] + 38666 * colour[1] + 7209 * colour[2] + 32768) >> 16;

/// [colour] as bright as [luminosity]: moved to it whole, and a channel past
/// an end drawn back to it, the others with it.
List<int> withBlendLuminosity(List<int> colour, int luminosity) {
  final shift = luminosity - blendLuminosity(colour);
  var made = [for (final channel in colour) channel + shift];
  List<int> toward(int share, int whole) => [
    for (final channel in made) _toward(luminosity, channel, share, whole),
  ];
  final low = made.reduce((a, b) => a < b ? a : b);
  final high = made.reduce((a, b) => a > b ? a : b);
  if (low < 0 && luminosity != low) {
    made = toward(luminosity, luminosity - low);
  }
  if (high > _whole && high != luminosity) {
    made = toward(_whole - luminosity, high - luminosity);
  }
  return [for (final channel in made) channel.clamp(0, _whole)];
}

/// [start] moved [share] of [whole] of the way to [to], to either side alike.
int _toward(int start, int to, int share, int whole) {
  final way = ((to - start).abs() * share + whole ~/ 2) ~/ whole;
  return to < start ? start - way : start + way;
}
