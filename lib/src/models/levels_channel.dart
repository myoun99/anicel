/// A channel fx Levels has five values for ([EffectKind.levels]), in After
/// Effects' order: red, green and blue together, each of the three, and the
/// alpha. Its five are the kind's parameters of these ids.
enum LevelsChannel {
  rgb,
  red,
  green,
  blue,
  alpha;

  String get inputBlack => '${name}InputBlack';
  String get inputWhite => '${name}InputWhite';
  String get gamma => '${name}Gamma';
  String get outputBlack => '${name}OutputBlack';
  String get outputWhite => '${name}OutputWhite';
}
