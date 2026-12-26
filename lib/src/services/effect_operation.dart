import '../models/layer_blend_mode.dart';
import '../models/layer_effect.dart';

/// What an effect lays its own picture by over what it was handed — or a
/// glow, that onto its light — by a menu of After Effects' own words
/// (`effectOperations`), in their order.
///
/// After Effects' menus hold a few more, which the app has no blend for:
/// Dissolve, the stencils and the silhouettes, Luminescent Premul and Alpha
/// Add — and lines between its words that count —, so each says its number
/// there: a glow's ([inGlow]), a pattern's ([inPattern]) and a solid's
/// ([overSolid]).
enum EffectOperation {
  /// By itself: a glow's light without its picture, a pattern alone.
  none(null, inGlow: 1, inPattern: 1, overSolid: 0),
  normal(LayerBlendMode.normal, inGlow: 2, inPattern: 2, overSolid: 1),
  add(LayerBlendMode.add, inGlow: 3, inPattern: 5, overSolid: 3),
  multiply(LayerBlendMode.multiply, inGlow: 4, inPattern: 6, overSolid: 4),
  screen(LayerBlendMode.screen, inGlow: 6, inPattern: 7, overSolid: 5),
  overlay(LayerBlendMode.overlay, inGlow: 7, inPattern: 8, overSolid: 6),
  softLight(LayerBlendMode.softLight, inGlow: 8, inPattern: 9, overSolid: 7),
  hardLight(LayerBlendMode.hardLight, inGlow: 9, inPattern: 10, overSolid: 8),
  darken(LayerBlendMode.darken, inGlow: 10, inPattern: 15, overSolid: 13),
  lighten(LayerBlendMode.lighten, inGlow: 11, inPattern: 16, overSolid: 14),
  difference(
    LayerBlendMode.difference,
    inGlow: 12,
    inPattern: 17,
    overSolid: 15,
  ),
  hue(LayerBlendMode.hue, inGlow: 13, inPattern: 20, overSolid: 18),
  saturation(
    LayerBlendMode.saturation,
    inGlow: 14,
    inPattern: 21,
    overSolid: 19,
  ),
  color(LayerBlendMode.chroma, inGlow: 15, inPattern: 22, overSolid: 20),
  luminosity(
    LayerBlendMode.luminosity,
    inGlow: 16,
    inPattern: 23,
    overSolid: 21,
  ),
  colorDodge(
    LayerBlendMode.colorDodge,
    inGlow: 17,
    inPattern: 12,
    overSolid: 10,
  ),
  colorBurn(LayerBlendMode.colorBurn, inGlow: 18, inPattern: 13, overSolid: 11),
  exclusion(LayerBlendMode.exclusion, inGlow: 19, inPattern: 18, overSolid: 16);

  const EffectOperation(
    this.mode, {
    required this.inGlow,
    required this.inPattern,
    required this.overSolid,
  });

  /// The app's blend it is; null where there is none.
  final LayerBlendMode? mode;

  /// Its number in the menu of After Effects' Glow, counted from 1.
  final int inGlow;

  /// And in its Checkerboard's, Grid's and Circle's.
  final int inPattern;

  /// And in its 4-Color Gradient's and its Magnify's, which have no Stencil
  /// Alpha, the third.
  int get inFourColors => inPattern > 3 ? inPattern - 1 : inPattern;

  /// And in its Fractal Noise's, which has no Color: one that lays a grey by
  /// that is told as one that does by Saturation, the same picture.
  int get inNoise => switch (this) {
    color => saturation.inFourColors,
    luminosity => inFourColors - 1,
    _ => inFourColors,
  };

  /// And in its Solid Composite's, which has no word for none: 0 there.
  final int overSolid;

  /// The one [effect]'s menu [id] says.
  static EffectOperation of(ResolvedLayerEffect effect, String id) =>
      values[effect.parameter(id).round()];

  /// The one [effect]'s menu [id] says, a menu of those that lay it over
  /// something (`effectBlends`).
  static EffectOperation over(ResolvedLayerEffect effect, String id) =>
      values[none.index + 1 + effect.parameter(id).round()];
}
