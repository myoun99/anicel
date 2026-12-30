/// The four channels of a packed `0xAARRGGBB` int — Skia's
/// SkColorGetA/R/G/B, named once.
///
/// Every site that read a colour's bytes spelled the shift-and-mask by
/// hand (the audit's clone scan, 2026-09-06: the stroke painter, the grid
/// op-stream packer, RgbaColor, the onion tint matrix, the dab kernel,
/// the ground mixer, the sampler's paper, the flood fill, the pixel verbs,
/// the hex status bar, the export background). One-expression leaf
/// functions inline under both the JIT and AOT, and none of the callers
/// reads a channel per pixel — each reads once per colour or per dab.
library;

int argbAlpha(int argb) => (argb >> 24) & 0xFF;
int argbRed(int argb) => (argb >> 16) & 0xFF;
int argbGreen(int argb) => (argb >> 8) & 0xFF;
int argbBlue(int argb) => argb & 0xFF;

/// The opaque colour of three channels, 0…255 each.
int argbOf({required int red, required int green, required int blue}) =>
    0xFF000000 | (red << 16) | (green << 8) | blue;

/// The colour of [argb] as a word of an effect the engine runs holds it:
/// red lowest, no alpha.
int argbAsRgbWord(int argb) =>
    argbRed(argb) | (argbGreen(argb) << 8) | (argbBlue(argb) << 16);
