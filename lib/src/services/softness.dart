/// How wide After Effects blurs a thing by a number of its own — a shadow
/// by its Softness, a matte past 5 by its Choke Matte, twice: three boxes
/// on end, each reaching 0.1845 of the number either side of a pixel, the
/// last pixel each way by the part of it reached.
///
/// 🔬Read off After Effects 2027 (관제 2026-12-23, on
/// levels-shadow-and-choker-join-the-fx-list): eleven softnesses from 0.1
/// to 35, each a hundred thousandth of the whole apart, root mean square.
///
/// A blur here is the Gaussian itself (🗣️gpu-canonical-store-Q2), so what is
/// asked of the boxes is their variance alone: the Gaussian as wide as they
/// are. An edge under it lies within 3.3 of 255 of theirs from 1 up.
library;

/// The variance of the three boxes of [softness], in pixels squared.
double softnessVariance(double softness) {
  final radius = 0.1845 * softness;
  final whole = radius.floor();
  final past = whole + 1;
  // Of the way to each pixel a side, the last by its part.
  final squares =
      whole * past * (whole + past) / 6 + (radius - whole) * past * past;
  return 3 * 2 * squares / (2 * radius + 1);
}
