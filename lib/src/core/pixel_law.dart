/// A LAW OF ONE PIXEL'S COLOUR, by that colour alone: the app makes its
/// words from an effect, the engine runs them over a picture, and the same
/// steps are run here over the one pixel the eyedropper reads.
library;

/// A straight colour on the engine's 16-bit scale, each channel 0…65535.
typedef WideColour = ({int red, int green, int blue});

/// A straight pixel on it.
typedef WidePixel = ({int red, int green, int blue, int alpha});

/// Which law: the engine's kernel for each (`composite_tree_plan.dart`).
enum PixelLawKind {
  /// `change.wgsl`, `color_change.dart`.
  change,

  /// `hls.wgsl`, `hls_change.dart`.
  hls,

  /// `steps.wgsl`, `color_steps.dart`.
  steps,

  /// `greys.wgsl`, `black_and_white.dart`.
  greys,

  /// `glass.wgsl`, `photo_filter.dart`.
  glass,

  /// `vibrance.wgsl`, `vibrance.dart`.
  vibrance,

  /// `selective.wgsl`, `selective_color.dart`.
  selective,
}

/// One of them, as an effect sets it.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH ITS KERNEL, from the same [words]:
/// the eyedropper names the colour the picture shows, on every device.
abstract interface class PixelLaw {
  PixelLawKind get kind;

  /// The law as its kernel reads it (the kernel's head has the layout).
  List<int> get words;

  /// One straight colour through it, its alpha kept.
  WideColour through(int red, int green, int blue);
}
