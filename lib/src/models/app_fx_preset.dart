import 'layer_effect.dart';
import 'property_track.dart';

/// A PRESET OF THE APP'S OWN: a sound's character (board
/// audio-fx-second-effect-and-presets ②) or a picture's look (board
/// the-fx-system-grows-with-its-users ④), picked from the Fx pill's
/// プリセット. Its [effects] come onto the row as a paste of them does, in a
/// folder of its name (`EffectsAndFx.addEffectCopies`) — and are then the
/// row's own, as effects added one by one are.
///
/// 🗣️Q2 (유저 2026-11-17): 「시안 3 · 시안 1 + 성격 프리셋」 — the sounds' as
/// approved: セリフ · 音楽 · 効果音 · 環境音, each an equalizer then a
/// compressor; セリフ's has the design's ノイズ除去 before them (board
/// audio-fx-second-effect-and-presets-Q1 = 1: 「ノイズ除去 는 다음 라운드에
/// 효과로 지어 セリフ 에 더한다」).
///
/// The values are my choice — common starting points for each kind of sound,
/// and for each look what it is by a picture of a scene (board
/// the-fx-system-grows-with-its-users-Q7), ⛔not any tool's table — and are
/// changed if the user says so. A length is for paper some 2300 pixels wide,
/// a new project's.
enum AppFxPreset {
  /// A voice: the noise under it taken out, the rumble cut, its presence
  /// lifted, its level held.
  dialogue('dialogue', 'Dialogue', [
    (EffectKind.noiseRemoval, {'amount': 80}),
    (EffectKind.equalizer, {'lowCut': 80, 'highGain': 2}),
    (
      EffectKind.compressor,
      {'threshold': -20, 'ratio': 3, 'attack': 5, 'release': 80, 'makeup': 3},
    ),
  ]),

  /// Music: only what is under hearing cut, turned down gently.
  music('music', 'Music', [
    (EffectKind.equalizer, {'lowCut': 30, 'highGain': 0}),
    (
      EffectKind.compressor,
      {'threshold': -16, 'ratio': 2, 'attack': 20, 'release': 200, 'makeup': 2},
    ),
  ]),

  /// A hit: the rumble cut, its peak caught at once and let go soon.
  soundEffects('soundEffects', 'Sound effects', [
    (EffectKind.equalizer, {'lowCut': 40, 'highGain': 0}),
    (
      EffectKind.compressor,
      {'threshold': -12, 'ratio': 4, 'attack': 2, 'release': 60, 'makeup': 2},
    ),
  ]),

  /// A room or a street: kept under a voice — its lows cut, its highs
  /// softened, turned down slowly.
  ambience('ambience', 'Ambience', [
    (EffectKind.equalizer, {'lowCut': 100, 'highGain': -2}),
    (
      EffectKind.compressor,
      {'threshold': -24, 'ratio': 2, 'attack': 30, 'release': 300, 'makeup': 0},
    ),
  ]),

  /// 透過光: light through the cel — what is brightest shines, close by and
  /// far about.
  transmittedLight('transmittedLight', 'Transmitted light', [
    (
      EffectKind.glow,
      {
        'glowThreshold': 88,
        'glowRadius': 80,
        'glowIntensity': 1,
        'glowOperation': 'operationScreen',
      },
    ),
    (
      EffectKind.glow,
      {
        'glowThreshold': 94,
        'glowRadius': 290,
        'glowIntensity': 0.5,
        'glowOperation': 'operationScreen',
      },
    ),
  ]),

  /// A diffusion filter before the lens: all of it a little hazy.
  diffusion('diffusion', 'Diffusion', [
    (
      EffectKind.glow,
      {
        'glowThreshold': 0,
        'glowRadius': 50,
        'glowIntensity': 0.42,
        'glowOperation': 'operationScreen',
      },
    ),
  ]),

  /// 玉ボケ: lamps out of focus behind what is looked at, each a circle of its
  /// own light (board a-tamaboke-is-made-with-the-lens-blur).
  ///
  /// 🗣️ITS RIM IS THE ONE A LENS GIVES TO WHAT LIES BEHIND (유저 2026-12-31:
  /// 「타마보케는 보통 앞에 피사체앞을 보케하는게아니라 뒤에 할때 많이쓰니까 그
  /// 기준으로하자」, board the-tamaboke-rim-is-red-where-a-background-is-
  /// greenish): blue, by half of what it was (「세기는 추천대로」). 📐Glass bends
  /// blue the most, so it comes together the nearest behind the lens — of a
  /// lamp farther off than what is sharp, the farthest before the film, and
  /// its circle there is the largest; of one nearer it is red's. ↩️It was
  /// red's, by 30.
  bokeh('bokeh', 'Bokeh', [
    (
      EffectKind.cameraLensBlur,
      {
        'blurRadius': 50,
        'irisShape': 'decagon',
        'irisRoundness': 100,
        'irisDiffractionFringe': 150,
        'irisSoftness': 10,
        'irisAberration': 15,
        'irisEdgeColor': 0xFF0080FF,
        'highlightGain': 25,
        'highlightThreshold': 110,
        'highlightSaturation': 100,
        'highlightPreserve': 50,
        'repeatEdgePixels': 'replicate',
        'useLinearWorkingSpace': 1,
      },
    ),
  ]),

  /// A day's picture at sundown: greyer first, so that a blue sky turns
  /// orange and not green.
  evening('evening', 'Evening', [
    (EffectKind.hueSaturation, {'saturation': -35}),
    (
      EffectKind.photoFilter,
      {'photoFilterGlass': 'orangeGlass', 'photoFilterDensity': 62},
    ),
    (
      EffectKind.exposure,
      {'masterExposure': 0.1, 'masterGammaCorrection': 0.8},
    ),
    (
      EffectKind.glow,
      {
        'glowThreshold': 70,
        'glowRadius': 145,
        'glowIntensity': 0.7,
        'glowOperation': 'operationScreen',
      },
    ),
  ]),

  /// A day's picture by night, its lights still lit.
  night('night', 'Night', [
    (EffectKind.hueSaturation, {'saturation': -45}),
    (EffectKind.exposure, {'masterGammaCorrection': 0.42}),
    (
      EffectKind.photoFilter,
      {'photoFilterGlass': 'deepBlueGlass', 'photoFilterDensity': 38},
    ),
    (
      EffectKind.glow,
      {
        'glowThreshold': 80,
        'glowRadius': 110,
        'glowIntensity': 0.7,
        'glowOperation': 'operationScreen',
      },
    ),
  ]),

  /// Under water: it sways, its edges held where they are.
  underwater('underwater', 'Underwater', [
    (
      EffectKind.waveWarp,
      {
        'wavePinning': 'allEdges',
        'waveHeight': 15,
        'waveWidth': 440,
        'waveDirection': 0,
        'waveSpeed': 0.4,
      },
    ),
    (
      EffectKind.photoFilter,
      {'photoFilterGlass': 'underwaterGlass', 'photoFilterDensity': 72},
    ),
    (EffectKind.blur, {'blurriness': 5.5}),
    (
      EffectKind.vignette,
      {
        'patternColor': 0xFF06283A,
        'patternOpacity': 45,
        'patternBlend': 'operationMultiply',
      },
    ),
  ]),

  /// 回想: what is remembered — brown, soft, white about its edges.
  flashback('flashback', 'Flashback', [
    (
      EffectKind.blackAndWhite,
      {'greyIsTinted': 1, 'greyTintColor': 0xFFE1CFA8},
    ),
    (
      EffectKind.glow,
      {
        'glowThreshold': 0,
        'glowRadius': 36,
        'glowIntensity': 0.3,
        'glowOperation': 'operationScreen',
      },
    ),
    (
      EffectKind.vignette,
      {
        'vignetteWidth': 88,
        'vignetteHeight': 88,
        'patternColor': 0xFFFFFFFF,
        'patternOpacity': 80,
        'patternBlend': 'operationNormal',
      },
    ),
  ]),

  /// Shot on film: no black quite black, a grain, darker at the corners.
  film('film', 'Film', [
    (EffectKind.levels, {'rgbOutputBlack': 22, 'rgbOutputWhite': 242}),
    (EffectKind.noise, {'noiseAmount': 9, 'useColorNoise': 0}),
    (
      EffectKind.vignette,
      {'patternOpacity': 38, 'patternBlend': 'operationMultiply'},
    ),
  ]),

  /// Printed in a comic: one ink, by dots.
  comic('comic', 'Comic', [
    (EffectKind.halftone, {'halftoneSize': 24, 'halftoneAngle': 45}),
  ]),

  /// 集中線, about the paper's middle.
  focusLines('focusLines', 'Focus lines', [(EffectKind.focusLines, {})]),

  /// A drawing scanned on white paper, its lines alone.
  withoutWhite('withoutWhite', 'Remove white', [
    (EffectKind.unmult, {'unmultGround': 'offWhite'}),
  ]);

  const AppFxPreset(this.jsonValue, this.label, this.told);

  /// The key its name is found under in every language.
  final String jsonValue;

  /// Its name in English, the string tables' fallback.
  final String label;

  /// Its effects in their order, each by the values it makes the look by — a
  /// number, a choice by its id, or a colour — what they are not told being
  /// its kind's own.
  final List<(EffectKind, Map<String, Object>)> told;

  /// Whether it is a sound's.
  bool get filtersSound => told.first.$1.filtersSound;

  /// The effects it adds, in the order the chain runs them, their ids a
  /// paste's to mint.
  List<LayerEffect> get effects => [
    for (final (at, (kind, values)) in told.indexed)
      LayerEffect(
        id: EffectId('preset-$at'),
        kind: kind,
        parameters: {
          for (final spec in kind.parameters)
            if (values[spec.id] case final value? when spec.isANumber)
              spec.id: EffectParameter(value: _number(spec, value)),
        },
        colors: {
          for (final spec in kind.parameters)
            if (values[spec.id] case final int color
                when spec.unit == EffectParameterUnit.color)
              spec.id: PropertyTrack<int>.empty().withKey(0, color),
        },
      ),
  ];

  static double _number(EffectParameterSpec spec, Object value) =>
      value is num
      ? value.toDouble()
      : spec.choices.indexWhere((choice) => choice.id == value).toDouble();
}
