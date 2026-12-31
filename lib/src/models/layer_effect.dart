import 'dart:collection';
import 'dart:math' as math;

import '../core/chain_upward.dart';
import '../core/collection_equality.dart';
import '../core/copy_with_sentinel.dart';
import '../core/frozen_collections.dart';
import '../core/read_each_once.dart';
import '../core/told_in_json.dart';
import 'canvas_point.dart';
import 'canvas_size.dart';
import 'color_strip.dart';
import 'drawn_value.dart';
import 'effect_parameter_spec.dart';
import 'fx_basis.dart';
import 'layer_color.dart';
import 'timeline_exposure.dart';
import 'fx_plugin_description.dart';
import 'fx_plugin_run.dart';
import 'layer_id.dart';
import 'mask_outline.dart';
import 'mesh_shape.dart';
import 'project_frame_rate.dart';
import 'property_track.dart';
import 'string_id.dart';
import 'tone_curve.dart';
import 'unread_json.dart';
import 'transform_track.dart'
    show
        TransformNamedChanges,
        TransformPose,
        TransformTrack,
        argbKeySpace,
        doubleKeySpace,
        layerIdentityPose,
        resolveAnchorTrackAtTime,
        transformLaneOf,
        transformNamedKeyChanges,
        transformPropertyOfLaneId,
        transformTrackWithNamedKeys;

// The specs are a file of their own so a plugin's description, which an
// effect keeps ([LayerEffect.plugin]), reads them without this one — the two
// would import each other (I-132, 2026-10-30).
export 'effect_parameter_spec.dart';

/// The words an effect that makes a picture of its own lays it by, over what
/// it was handed (`EffectOperation`, in this order).
const List<EffectChoice> effectOperations = [
  EffectChoice(id: 'none', label: 'None'),
  ...effectBlends,
];

/// Those of them that lay it over something.
const List<EffectChoice> effectBlends = [
  EffectChoice(id: 'operationNormal', label: 'Normal'),
  EffectChoice(id: 'operationAdd', label: 'Add'),
  EffectChoice(id: 'operationMultiply', label: 'Multiply'),
  EffectChoice(id: 'operationScreen', label: 'Screen'),
  EffectChoice(id: 'operationOverlay', label: 'Overlay'),
  EffectChoice(id: 'operationSoftLight', label: 'Soft Light'),
  EffectChoice(id: 'operationHardLight', label: 'Hard Light'),
  EffectChoice(id: 'operationDarken', label: 'Darken'),
  EffectChoice(id: 'operationLighten', label: 'Lighten'),
  EffectChoice(id: 'operationDifference', label: 'Difference'),
  EffectChoice(id: 'operationHue', label: 'Hue'),
  EffectChoice(id: 'operationSaturation', label: 'Saturation'),
  EffectChoice(id: 'operationColor', label: 'Color'),
  EffectChoice(id: 'operationLuminosity', label: 'Luminosity'),
  EffectChoice(id: 'operationColorDodge', label: 'Color Dodge'),
  EffectChoice(id: 'operationColorBurn', label: 'Color Burn'),
  EffectChoice(id: 'operationExclusion', label: 'Exclusion'),
];

/// Stable identity of one effect INSTANCE on a layer — the lane address
/// (`fx:<id>:<parameter>`) and the undo commands both name effects by this,
/// so reordering the chain never re-points a key edit at the wrong effect.
final class EffectId extends StringId {
  const EffectId(super.value);

  factory EffectId.fromJson(Map<String, dynamic> json) =>
      theOne(EffectId(json['value'] as String));
}

/// The effects a layer can carry (R6). Deliberately a SHORT list of things
/// whose math is exact on every backend: the color kinds fold into one
/// `ui.ColorFilter.matrix` and the blur is `ui.ImageFilter.blur`, so the
/// editing canvas, playback, the camera view and the exported video all
/// produce the same pixels. The directional blur is a box a fragment shader
/// draws, a raster at a time (`ShadedEffect`), on every one of those routes.
///
/// The COLOR KEYS (I-8) keep that premise by running on the CPU over the
/// cel's own tile bytes instead — see [runsOnSourcePixels]. A threshold
/// comparison is not linear, so no color matrix can express it; the two
/// ways out were a fragment shader or a CPU pass, and 유저 2026-08-27 chose
/// the CPU: *「거기가 아프면 셰이더가 답이 아니고 cpu에서 더 개선하는 방향을
/// 찾아야지. 정답은 cpu로 보이니까」*. ⛔A later round finding the CPU pass
/// slow must make the CPU pass faster — reaching for a GPU path would put a
/// SECOND answer under one effect (AE ships both and documents that their
/// results differ, which is the thing this list exists to avoid).
///
/// 🚨THE EFFECT-KIND CAPABILITY TABLE — `LayerKind`'s law (audit round 8):
/// every question the app asks about a kind is a COLUMN, and every kind
/// answers it in its own declaration as a REQUIRED named parameter, so a new
/// kind is a compile error until it has answered them all. 유저 I-132
/// (2026-10-26): 「fx 들 전체적으로 법 통일」 — a kind used to be answered in
/// five places (a label switch, `== EffectKind.x` tests, a parameter map,
/// two composite switches). ⛔TWO COLUMNS THAT MATCH TODAY ARE STILL TWO
/// COLUMNS: [drawsItsOwnPicture], [isBasic] and [staysOnItsRow] hold the
/// same trues and name three facts.
enum EffectKind {
  /// AE's Black & White: each colour a grey, by how light a grey each of the
  /// six colours is asked to be (`BlackAndWhite`) — laid in Tint Color's hue
  /// where Tint is on. Its first values are AE's, which take the colour out
  /// as it is added.
  blackAndWhite(
    'blackAndWhite',
    label: 'Black & White',
    parameters: [
      EffectParameterSpec(
        id: 'greyReds',
        label: 'Reds',
        defaultValue: 40,
        minimum: -200,
        maximum: 300,
      ),
      EffectParameterSpec(
        id: 'greyYellows',
        label: 'Yellows',
        defaultValue: 60,
        minimum: -200,
        maximum: 300,
      ),
      EffectParameterSpec(
        id: 'greyGreens',
        label: 'Greens',
        defaultValue: 40,
        minimum: -200,
        maximum: 300,
      ),
      EffectParameterSpec(
        id: 'greyCyans',
        label: 'Cyans',
        defaultValue: 60,
        minimum: -200,
        maximum: 300,
      ),
      EffectParameterSpec(
        id: 'greyBlues',
        label: 'Blues',
        defaultValue: 20,
        minimum: -200,
        maximum: 300,
      ),
      EffectParameterSpec(
        id: 'greyMagentas',
        label: 'Magentas',
        defaultValue: 80,
        minimum: -200,
        maximum: 300,
      ),
      EffectParameterSpec.flag(id: 'greyIsTinted', label: 'Tint'),
      EffectParameterSpec.color(
        id: 'greyTintColor',
        label: 'Tint Color',
        defaultValue: 0xFFE1D3B3,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  brightnessContrast(
    'brightnessContrast',
    label: 'Brightness & Contrast',
    parameters: [
      EffectParameterSpec.signedPercent(id: 'brightness', label: 'Brightness'),
      EffectParameterSpec.signedPercent(id: 'contrast', label: 'Contrast'),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// Change Color: the colours like its Color to Change, as far off as its
  /// Matching Tolerance has it by Red, Green and Blue, by Hue or by Chroma,
  /// turned and moved in OKLab (`ColorChange.by`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor-Q1 (유저 2026-12-22): 「AE 의 색
  /// 바꾸기 fx 들부터」. Its names, ranges and first values are AE's.
  changeColor(
    'changeColor',
    label: 'Change Color',
    parameters: [
      EffectParameterSpec.choice(
        id: 'changeColorView',
        label: 'View',
        choices: [
          EffectChoice(id: 'correctedLayer', label: 'Corrected Layer'),
          EffectChoice(
            id: 'colorCorrectionMask',
            label: 'Color Correction Mask',
          ),
        ],
      ),
      EffectParameterSpec(
        id: 'hueTransform',
        label: 'Hue Transform',
        defaultValue: 0,
        minimum: -1800,
        maximum: 1800,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.signedPercent(
        id: 'lightnessTransform',
        label: 'Lightness Transform',
      ),
      EffectParameterSpec.signedPercent(
        id: 'saturationTransform',
        label: 'Saturation Transform',
      ),
      EffectParameterSpec.color(
        id: 'colorToChange',
        label: 'Color To Change',
        defaultValue: 0xFF0000FF,
      ),
      EffectParameterSpec(
        id: 'matchingTolerance',
        label: 'Matching Tolerance',
        defaultValue: 15,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'matchingSoftness',
        label: 'Matching Softness',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.choice(
        id: 'matchColors',
        label: 'Match Colors',
        choices: [
          EffectChoice(id: 'usingRgb', label: 'Using RGB'),
          EffectChoice(id: 'usingHue', label: 'Using Hue'),
          EffectChoice(id: 'usingChroma', label: 'Using Chroma'),
        ],
      ),
      EffectParameterSpec.flag(
        id: 'invertColorCorrectionMask',
        label: 'Invert Color Correction Mask',
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// Change to Color: the colours like its From made To's hue — and
  /// lightness and strength, as Change says — or moved as far as From is
  /// from To, in OKLab (`ColorChange.to`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor-Q1 (유저 2026-12-22): 「AE 의 색
  /// 바꾸기 fx 들부터」. Its names, ranges and first values are AE's: From
  /// and To both white, and so a pale colour turned red's hue as it is
  /// added. AE's three tolerances stand in a group of that name; here the
  /// name goes with each.
  changeToColor(
    'changeToColor',
    label: 'Change to Color',
    parameters: [
      EffectParameterSpec.color(
        id: 'changeFrom',
        label: 'From',
        defaultValue: LayerColor.white,
      ),
      EffectParameterSpec.color(
        id: 'changeTo',
        label: 'To',
        defaultValue: LayerColor.white,
      ),
      EffectParameterSpec.choice(
        id: 'changeWhat',
        label: 'Change',
        choices: [
          EffectChoice(id: 'changeHue', label: 'Hue'),
          EffectChoice(id: 'changeHueLightness', label: 'Hue & Lightness'),
          EffectChoice(id: 'changeHueSaturation', label: 'Hue & Saturation'),
          EffectChoice(
            id: 'changeHueLightnessSaturation',
            label: 'Hue, Lightness & Saturation',
          ),
        ],
      ),
      EffectParameterSpec.choice(
        id: 'changeBy',
        label: 'Change By',
        choices: [
          EffectChoice(id: 'settingToColor', label: 'Setting To Color'),
          EffectChoice(
            id: 'transformingToColor',
            label: 'Transforming To Color',
          ),
        ],
      ),
      EffectParameterSpec(
        id: 'hueTolerance',
        label: 'Hue Tolerance',
        defaultValue: 5,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'lightnessTolerance',
        label: 'Lightness Tolerance',
        defaultValue: 50,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'saturationTolerance',
        label: 'Saturation Tolerance',
        defaultValue: 50,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'changeSoftness',
        label: 'Softness',
        defaultValue: 50,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.flag(
        id: 'viewCorrectionMatte',
        label: 'View Correction Matte',
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Arithmetic: red, green and blue each worked with a number of its
  /// own, by one of thirteen sums (`ChannelArithmetic`). Xor with nothing as
  /// it is added, as AE's is, which changes none.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — its name, ranges and first values are AE's.
  arithmetic(
    'arithmetic',
    label: 'Arithmetic',
    parameters: [
      EffectParameterSpec.choice(
        id: 'arithmeticOperator',
        label: 'Operator',
        choices: [
          EffectChoice(id: 'bitsAnd', label: 'And'),
          EffectChoice(id: 'bitsOr', label: 'Or'),
          EffectChoice(id: 'bitsXor', label: 'Xor'),
          EffectChoice(id: 'add', label: 'Add'),
          EffectChoice(id: 'subtract', label: 'Subtract'),
          EffectChoice(id: 'operationDifference', label: 'Difference'),
          EffectChoice(id: 'minimum', label: 'Minimum'),
          EffectChoice(id: 'maximum', label: 'Maximum'),
          EffectChoice(id: 'blockAbove', label: 'Block Above'),
          EffectChoice(id: 'blockBelow', label: 'Block Below'),
          EffectChoice(id: 'slice', label: 'Slice'),
          EffectChoice(id: 'operationMultiply', label: 'Multiply'),
          EffectChoice(id: 'operationScreen', label: 'Screen'),
        ],
        defaultValue: 2,
      ),
      EffectParameterSpec(
        id: 'redValue',
        label: 'Red Value',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'greenValue',
        label: 'Green Value',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'blueValue',
        label: 'Blue Value',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec.flag(
        id: 'clipResultValues',
        label: 'Clip Result Values',
        on: true,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.channel,
  ),

  /// AE's Channel Mixer: each of red, green and blue so many percent of the
  /// three and of a constant — or, by its Monochrome, the three all what red
  /// comes to (`mixedChannelsMatrix`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — of its fourth bundle, with Fast Box Blur; their names, ranges
  /// and first values are AE's.
  channelMixer(
    'channelMixer',
    label: 'Channel Mixer',
    parameters: [
      EffectParameterSpec(
        id: 'mixRedRed',
        label: 'Red-Red',
        defaultValue: 100,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixRedGreen',
        label: 'Red-Green',
        defaultValue: 0,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixRedBlue',
        label: 'Red-Blue',
        defaultValue: 0,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixRedConstant',
        label: 'Red-Const',
        defaultValue: 0,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixGreenRed',
        label: 'Green-Red',
        defaultValue: 0,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixGreenGreen',
        label: 'Green-Green',
        defaultValue: 100,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixGreenBlue',
        label: 'Green-Blue',
        defaultValue: 0,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixGreenConstant',
        label: 'Green-Const',
        defaultValue: 0,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixBlueRed',
        label: 'Blue-Red',
        defaultValue: 0,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixBlueGreen',
        label: 'Blue-Green',
        defaultValue: 0,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixBlueBlue',
        label: 'Blue-Blue',
        defaultValue: 100,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec(
        id: 'mixBlueConstant',
        label: 'Blue-Const',
        defaultValue: 0,
        minimum: -200,
        maximum: 200,
      ),
      EffectParameterSpec.flag(id: 'monochrome', label: 'Monochrome'),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Color Balance: what is dark, between and light of red, of green
  /// and of blue taken up or down, each on its own (`BalanceCurve`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — of its third bundle, the colour effects left: this, Exposure
  /// and Gamma/Pedestal/Gain, whose names and first values are AE's and
  /// whose laws are the app's (유저 2026-12-26, card
  /// effects-made-our-own-way).
  colorBalance(
    'colorBalance',
    label: 'Color Balance',
    parameters: [
      EffectParameterSpec.signedPercent(
        id: 'shadowRedBalance',
        label: 'Shadow Red Balance',
      ),
      EffectParameterSpec.signedPercent(
        id: 'shadowGreenBalance',
        label: 'Shadow Green Balance',
      ),
      EffectParameterSpec.signedPercent(
        id: 'shadowBlueBalance',
        label: 'Shadow Blue Balance',
      ),
      EffectParameterSpec.signedPercent(
        id: 'midtoneRedBalance',
        label: 'Midtone Red Balance',
      ),
      EffectParameterSpec.signedPercent(
        id: 'midtoneGreenBalance',
        label: 'Midtone Green Balance',
      ),
      EffectParameterSpec.signedPercent(
        id: 'midtoneBlueBalance',
        label: 'Midtone Blue Balance',
      ),
      EffectParameterSpec.signedPercent(
        id: 'highlightRedBalance',
        label: 'Highlight Red Balance',
      ),
      EffectParameterSpec.signedPercent(
        id: 'highlightGreenBalance',
        label: 'Highlight Green Balance',
      ),
      EffectParameterSpec.signedPercent(
        id: 'highlightBlueBalance',
        label: 'Highlight Blue Balance',
      ),
      EffectParameterSpec.flag(
        id: 'preserveLuminosity',
        label: 'Preserve Luminosity',
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Color Balance (HLS): every colour's hue turned, its lightness
  /// taken to white or to black and its saturation up or down
  /// (`ColorChange.ofAll`) — a grey stays one.
  colorBalanceHls(
    'colorBalanceHls',
    label: 'Color Balance (HLS)',
    parameters: [
      EffectParameterSpec(
        id: 'hlsHue',
        label: 'Hue',
        defaultValue: 0,
        minimum: -1800,
        maximum: 1800,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.signedPercent(id: 'hlsLightness', label: 'Lightness'),
      EffectParameterSpec.signedPercent(
        id: 'hlsSaturation',
        label: 'Saturation',
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Curves: a curve for the three colours together, one for each of
  /// them over what that makes, and the alpha's ([ToneCurve]) — a lane each,
  /// where After Effects' five are one value.
  ///
  /// 🗣️the-fx-system-grows-with-its-users (유저 2026-12-29, 1.0.2 의 새
  /// 이펙트들을 놓고): 「전부 넣고 낸다」.
  curves(
    'curves',
    label: 'Curves',
    parameters: [
      EffectParameterSpec.curve(id: 'rgbCurve', label: 'RGB'),
      EffectParameterSpec.curve(id: 'redCurve', label: 'Red'),
      EffectParameterSpec.curve(id: 'greenCurve', label: 'Green'),
      EffectParameterSpec.curve(id: 'blueCurve', label: 'Blue'),
      EffectParameterSpec.curve(id: 'alphaCurve', label: 'Alpha'),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Exposure: a picture's light made more or less, in stops, with an
  /// Offset over it and bent by a Gamma Correction (`ExposureCurve`) — the
  /// Master's three for red, green and blue alike, or each channel's own.
  ///
  /// Its Exposure goes 20 stops either way, not AE's 100: twenty take the
  /// darkest a byte can tell to white, and white to under a byte's one.
  exposure(
    'exposure',
    label: 'Exposure',
    parameters: [
      EffectParameterSpec.choice(
        id: 'exposureChannels',
        label: 'Channels',
        choices: [
          EffectChoice(id: 'masterChannel', label: 'Master'),
          EffectChoice(id: 'individualChannels', label: 'Individual Channels'),
        ],
      ),
      EffectParameterSpec(
        id: 'masterExposure',
        label: 'Exposure',
        defaultValue: 0,
        minimum: -20,
        maximum: 20,
      ),
      EffectParameterSpec(
        id: 'masterOffset',
        label: 'Offset',
        defaultValue: 0,
        minimum: -2,
        maximum: 2,
      ),
      EffectParameterSpec(
        id: 'masterGammaCorrection',
        label: 'Gamma Correction',
        defaultValue: 1,
        minimum: 0.1,
        maximum: 10,
      ),
      EffectParameterSpec(
        id: 'redExposure',
        label: 'Red Exposure',
        defaultValue: 0,
        minimum: -20,
        maximum: 20,
      ),
      EffectParameterSpec(
        id: 'redOffset',
        label: 'Red Offset',
        defaultValue: 0,
        minimum: -2,
        maximum: 2,
      ),
      EffectParameterSpec(
        id: 'redGammaCorrection',
        label: 'Red Gamma Correction',
        defaultValue: 1,
        minimum: 0.1,
        maximum: 10,
      ),
      EffectParameterSpec(
        id: 'greenExposure',
        label: 'Green Exposure',
        defaultValue: 0,
        minimum: -20,
        maximum: 20,
      ),
      EffectParameterSpec(
        id: 'greenOffset',
        label: 'Green Offset',
        defaultValue: 0,
        minimum: -2,
        maximum: 2,
      ),
      EffectParameterSpec(
        id: 'greenGammaCorrection',
        label: 'Green Gamma Correction',
        defaultValue: 1,
        minimum: 0.1,
        maximum: 10,
      ),
      EffectParameterSpec(
        id: 'blueExposure',
        label: 'Blue Exposure',
        defaultValue: 0,
        minimum: -20,
        maximum: 20,
      ),
      EffectParameterSpec(
        id: 'blueOffset',
        label: 'Blue Offset',
        defaultValue: 0,
        minimum: -2,
        maximum: 2,
      ),
      EffectParameterSpec(
        id: 'blueGammaCorrection',
        label: 'Blue Gamma Correction',
        defaultValue: 1,
        minimum: 0.1,
        maximum: 10,
      ),
      EffectParameterSpec.flag(
        id: 'bypassLinearLight',
        label: 'Bypass Linear Light Conversion',
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Gamma/Pedestal/Gain: what black and white of red, of green and of
  /// blue go to, a Gamma between them, and the dark lifted by a Black
  /// Stretch (`PedestalCurve`).
  ///
  /// AE's Gamma goes to 32,000 and its other two as far either way; here a
  /// gamma goes as far as [exposure]'s, and the others five times the
  /// whole.
  gammaPedestalGain(
    'gammaPedestalGain',
    label: 'Gamma/Pedestal/Gain',
    parameters: [
      EffectParameterSpec(
        id: 'blackStretch',
        label: 'Black Stretch',
        defaultValue: 1,
        minimum: 1,
        maximum: 4,
      ),
      EffectParameterSpec(
        id: 'redGamma',
        label: 'Red Gamma',
        defaultValue: 1,
        minimum: 0.1,
        maximum: 10,
      ),
      EffectParameterSpec(
        id: 'redPedestal',
        label: 'Red Pedestal',
        defaultValue: 0,
        minimum: -5,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'redGain',
        label: 'Red Gain',
        defaultValue: 1,
        minimum: -5,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'greenGamma',
        label: 'Green Gamma',
        defaultValue: 1,
        minimum: 0.1,
        maximum: 10,
      ),
      EffectParameterSpec(
        id: 'greenPedestal',
        label: 'Green Pedestal',
        defaultValue: 0,
        minimum: -5,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'greenGain',
        label: 'Green Gain',
        defaultValue: 1,
        minimum: -5,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'blueGamma',
        label: 'Blue Gamma',
        defaultValue: 1,
        minimum: 0.1,
        maximum: 10,
      ),
      EffectParameterSpec(
        id: 'bluePedestal',
        label: 'Blue Pedestal',
        defaultValue: 0,
        minimum: -5,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'blueGain',
        label: 'Blue Gain',
        defaultValue: 1,
        minimum: -5,
        maximum: 5,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// How bright each pixel is said in the colours of a strip ([ColorStrip])
  /// — Clip Studio's グラデーションマップ and Photoshop's Gradient Map; After
  /// Effects has a Colorama's Output Cycle for it. It opens as black to
  /// white: the picture in its greys.
  ///
  /// 🗣️the-fx-system-grows-with-its-users (유저 2026-12-29, 1.0.2 의 새
  /// 이펙트들을 놓고): 「전부 넣고 낸다」.
  gradientMap(
    'gradientMap',
    label: 'Gradient Map',
    parameters: [
      EffectParameterSpec.strip(
        id: 'mapGradient',
        label: 'Gradient',
        defaultStrip: ColorStrip([
          (at: 0, color: 0xFF000000),
          (at: 1, color: 0xFFFFFFFF),
        ]),
      ),
      EffectParameterSpec(
        id: 'mapGradientBlend',
        label: 'Blend With Original',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  // 🗣️I-132-Q4 (유저 2026-10-27): 「이름 · 범위만 AE 에 맞추고 식은 지금대로」
  // — the names and ranges are AE's Hue/Saturation (Adobe's help, read
  // 2026-10-27: Master Hue −180…180, Master Saturation and Lightness
  // −100…100), the matrix is ours. The ids stay: they address lanes and
  // strings, and no one sees them.
  hueSaturation(
    'hueSaturation',
    label: 'Hue/Saturation',
    parameters: [
      EffectParameterSpec(
        id: 'hue',
        label: 'Master Hue',
        defaultValue: 0,
        minimum: -180,
        maximum: 180,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.signedPercent(
        id: 'saturation',
        label: 'Master Saturation',
      ),
      EffectParameterSpec.signedPercent(
        id: 'lightness',
        label: 'Master Lightness',
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Invert: what its Channel names of every colour turned over — red,
  /// green and blue, or one of them, HLS or a part of it, YIQ or a part of
  /// it, or the alpha, which shows what is clear. Blend With Original of
  /// what was is kept.
  ///
  /// Its names, menu and first values are AE's: it inverts as it is added.
  invert(
    'invert',
    label: 'Invert',
    parameters: [
      EffectParameterSpec.choice(
        id: 'invertChannel',
        label: 'Channel',
        choices: [
          EffectChoice(id: 'rgb', label: 'RGB'),
          EffectChoice(id: 'red', label: 'Red'),
          EffectChoice(id: 'green', label: 'Green'),
          EffectChoice(id: 'blue', label: 'Blue'),
          EffectChoice(id: 'hls', label: 'HLS'),
          EffectChoice(id: 'hue', label: 'Hue'),
          EffectChoice(id: 'lightness', label: 'Lightness'),
          EffectChoice(id: 'saturation', label: 'Saturation'),
          EffectChoice(id: 'yiq', label: 'YIQ'),
          EffectChoice(id: 'luminance', label: 'Luminance'),
          EffectChoice(
            id: 'inPhaseChrominance',
            label: 'In Phase Chrominance',
          ),
          EffectChoice(
            id: 'quadratureChrominance',
            label: 'Quadrature Chrominance',
          ),
          EffectChoice(id: 'alpha', label: 'Alpha'),
        ],
      ),
      EffectParameterSpec(
        id: 'invertBlend',
        label: 'Blend With Original',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.channel,
  ),

  /// AE's Minimax: each pixel the most, or the least, of the square about
  /// it — a line made thicker or thinner —, of the channels it names
  /// (`ExtremeSquare`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — of its fourth bundle, with Mosaic; their names, ranges and
  /// first values are AE's, but a radius past 500.
  minimax(
    'minimax',
    label: 'Minimax',
    parameters: [
      EffectParameterSpec.choice(
        id: 'minimaxOperation',
        label: 'Operation',
        choices: [
          EffectChoice(id: 'minimum', label: 'Minimum'),
          EffectChoice(id: 'maximum', label: 'Maximum'),
          EffectChoice(id: 'minimumThenMaximum', label: 'Minimum Then Maximum'),
          EffectChoice(id: 'maximumThenMinimum', label: 'Maximum Then Minimum'),
        ],
        defaultValue: 1,
      ),
      EffectParameterSpec(
        id: 'minimaxRadius',
        label: 'Radius',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.choice(
        id: 'minimaxChannel',
        label: 'Channel',
        choices: [
          EffectChoice(id: 'color', label: 'Color'),
          EffectChoice(id: 'alphaAndColor', label: 'Alpha and Color'),
          EffectChoice(id: 'red', label: 'Red'),
          EffectChoice(id: 'green', label: 'Green'),
          EffectChoice(id: 'blue', label: 'Blue'),
          EffectChoice(id: 'alpha', label: 'Alpha'),
        ],
      ),
      EffectParameterSpec.choice(
        id: 'minimaxDirection',
        label: 'Direction',
        choices: _blurWays,
      ),
      EffectParameterSpec.flag(
        id: 'dontShrinkEdges',
        label: "Don't Shrink Edges",
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'minimaxRadius',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.channel,
  ),

  /// Set Matte: the picture as opaque as a number of another row's there
  /// (`MattedByARow.matte`) — what is left of its own alpha, or in its place
  /// with Composite Matte with Original off. Its names and first values are
  /// AE's. Left out: how AE lays a matte of another size, as Displacement
  /// Map's map.
  ///
  /// The row's track matte cuts by a row too, the picture as it is shown;
  /// this one stands in the chain, the effects after it on what it leaves.
  setMatte(
    'setMatte',
    label: 'Set Matte',
    parameters: [
      EffectParameterSpec.layer(
        id: 'takenMatte',
        label: 'Take Matte From Layer',
      ),
      EffectParameterSpec.choice(
        id: 'mattedBy',
        label: 'Use For Matte',
        choices: _mattes,
        defaultValue: 3,
      ),
      EffectParameterSpec.flag(id: 'invertMatte', label: 'Invert Matte'),
      EffectParameterSpec.flag(
        id: 'matteCutsTheOriginal',
        label: 'Composite Matte with Original',
        on: true,
      ),
      EffectParameterSpec.flag(
        id: 'premultiplyMatte',
        label: 'Premultiply Matte Layer',
        on: true,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.channel,
  ),

  /// AE's Shift Channels: the alpha, the red, the green and the blue each
  /// taken from another, or from what the colour is as a whole
  /// (`ChannelShift`) — each from itself as it is added.
  shiftChannels(
    'shiftChannels',
    label: 'Shift Channels',
    parameters: [
      EffectParameterSpec.choice(
        id: 'takeAlphaFrom',
        label: 'Take Alpha From',
        choices: _channelSources,
      ),
      EffectParameterSpec.choice(
        id: 'takeRedFrom',
        label: 'Take Red From',
        choices: _channelSources,
        defaultValue: 1,
      ),
      EffectParameterSpec.choice(
        id: 'takeGreenFrom',
        label: 'Take Green From',
        choices: _channelSources,
        defaultValue: 2,
      ),
      EffectParameterSpec.choice(
        id: 'takeBlueFrom',
        label: 'Take Blue From',
        choices: _channelSources,
        defaultValue: 3,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.channel,
  ),

  /// Solid Composite: a colour under the picture, that laid over it by a
  /// blend of its own (`solid.wgsl`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names, ranges and first values are AE's.
  solidComposite(
    'solidComposite',
    label: 'Solid Composite',
    parameters: [
      EffectParameterSpec(
        id: 'sourceOpacity',
        label: 'Source Opacity',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.color(
        id: 'solidColor',
        label: 'Color',
        defaultValue: 0xFFFFFFFF,
      ),
      EffectParameterSpec(
        id: 'solidOpacity',
        label: 'Opacity',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.choice(
        id: 'solidBlend',
        label: 'Blending Mode',
        choices: effectBlends,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.channel,
  ),

  /// AE's Leave Color: every colour but those like its Color to Leave taken
  /// to a grey, Amount to Decolor of the way (`ColorChange.leave`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor-Q2 a (유저 2026-12-22): 「첫
  /// 묶음에서 빼고 나중 목록에 둔다」 — this, the later one. Its names, ranges
  /// and first values are AE's.
  leaveColor(
    'leaveColor',
    label: 'Leave Color',
    parameters: [
      EffectParameterSpec(
        id: 'amountToDecolor',
        label: 'Amount to Decolor',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.color(
        id: 'colorToLeave',
        label: 'Color To Leave',
        defaultValue: 0xFFFF0000,
      ),
      EffectParameterSpec(
        id: 'leaveTolerance',
        label: 'Tolerance',
        defaultValue: 15,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'edgeSoftness',
        label: 'Edge Softness',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.choice(
        id: 'matchColors',
        label: 'Match Colors',
        choices: [
          EffectChoice(id: 'usingRgb', label: 'Using RGB'),
          EffectChoice(id: 'usingHue', label: 'Using Hue'),
        ],
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'amountToDecolor',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Levels (Individual Controls): what is in from Input Black to
  /// Input White spread over all there is, bent by Gamma and put from
  /// Output Black to Output White — red, green and blue together, each of
  /// the three on its own, and the alpha (`ChannelTables.wholeAndEach`), a
  /// channel's five values by [LevelsChannel]'s ids.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and first values are AE's, a level 0…255 as an 8-bit
  /// project shows it. Of AE's two it is the one each of whose values keys,
  /// and a script may set: the other's are one value of its Histogram.
  levels(
    'levels',
    label: 'Levels',
    parameters: [
      EffectParameterSpec(
        id: 'rgbInputBlack',
        label: 'Input Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'rgbInputWhite',
        label: 'Input White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'rgbGamma',
        label: 'Gamma',
        defaultValue: 1,
        minimum: 0,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'rgbOutputBlack',
        label: 'Output Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'rgbOutputWhite',
        label: 'Output White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'redInputBlack',
        label: 'Red Input Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'redInputWhite',
        label: 'Red Input White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'redGamma',
        label: 'Red Gamma',
        defaultValue: 1,
        minimum: 0,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'redOutputBlack',
        label: 'Red Output Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'redOutputWhite',
        label: 'Red Output White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'greenInputBlack',
        label: 'Green Input Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'greenInputWhite',
        label: 'Green Input White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'greenGamma',
        label: 'Green Gamma',
        defaultValue: 1,
        minimum: 0,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'greenOutputBlack',
        label: 'Green Output Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'greenOutputWhite',
        label: 'Green Output White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'blueInputBlack',
        label: 'Blue Input Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'blueInputWhite',
        label: 'Blue Input White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'blueGamma',
        label: 'Blue Gamma',
        defaultValue: 1,
        minimum: 0,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'blueOutputBlack',
        label: 'Blue Output Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'blueOutputWhite',
        label: 'Blue Output White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'alphaInputBlack',
        label: 'Alpha Input Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'alphaInputWhite',
        label: 'Alpha Input White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'alphaGamma',
        label: 'Alpha Gamma',
        defaultValue: 1,
        minimum: 0,
        maximum: 5,
      ),
      EffectParameterSpec(
        id: 'alphaOutputBlack',
        label: 'Alpha Output Black',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'alphaOutputWhite',
        label: 'Alpha Output White',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Photo Filter: the light a colour is, through one of twenty glasses
  /// or one of Color's own, by its Density, and as bright as it was where
  /// Preserve Luminosity is on (`PhotoFilter`). Its first values are AE's,
  /// which warm the picture as it is added.
  photoFilter(
    'photoFilter',
    label: 'Photo Filter',
    parameters: [
      EffectParameterSpec.choice(
        id: 'photoFilterGlass',
        label: 'Filter',
        choices: [
          EffectChoice(id: 'warming85', label: 'Warming Filter (85)'),
          EffectChoice(id: 'warmingLba', label: 'Warming Filter (LBA)'),
          EffectChoice(id: 'warming81', label: 'Warming Filter (81)'),
          EffectChoice(id: 'cooling80', label: 'Cooling Filter (80)'),
          EffectChoice(id: 'coolingLbb', label: 'Cooling Filter (LBB)'),
          EffectChoice(id: 'cooling82', label: 'Cooling Filter (82)'),
          EffectChoice(id: 'redGlass', label: 'Red'),
          EffectChoice(id: 'orangeGlass', label: 'Orange'),
          EffectChoice(id: 'yellowGlass', label: 'Yellow'),
          EffectChoice(id: 'greenGlass', label: 'Green'),
          EffectChoice(id: 'cyanGlass', label: 'Cyan'),
          EffectChoice(id: 'blueGlass', label: 'Blue'),
          EffectChoice(id: 'violetGlass', label: 'Violet'),
          EffectChoice(id: 'magentaGlass', label: 'Magenta'),
          EffectChoice(id: 'sepiaGlass', label: 'Sepia'),
          EffectChoice(id: 'deepRedGlass', label: 'Deep Red'),
          EffectChoice(id: 'deepBlueGlass', label: 'Deep Blue'),
          EffectChoice(id: 'deepEmeraldGlass', label: 'Deep Emerald'),
          EffectChoice(id: 'deepYellowGlass', label: 'Deep Yellow'),
          EffectChoice(id: 'underwaterGlass', label: 'Underwater'),
          EffectChoice(id: 'customGlass', label: 'Custom'),
        ],
      ),
      EffectParameterSpec.color(
        id: 'photoFilterColor',
        label: 'Color',
        defaultValue: 0xFFEC8A00,
      ),
      EffectParameterSpec(
        id: 'photoFilterDensity',
        label: 'Density',
        defaultValue: 25,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.flag(
        id: 'preserveLuminosity',
        label: 'Preserve Luminosity',
        on: true,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'photoFilterDensity',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// Selective Color: how much ink each of nine groups of colours has — as
  /// much more of what it has, or of the whole (`SelectiveColor`).
  ///
  /// Its lanes are those AE keeps in its Details; the menu it has over them
  /// but shows one group's at a time.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names, ranges and first values are AE's.
  selectiveColor(
    'selectiveColor',
    label: 'Selective Color',
    parameters: [
      EffectParameterSpec.choice(
        id: 'inkMethod',
        label: 'Method',
        choices: [
          EffectChoice(id: 'inkRelative', label: 'Relative'),
          EffectChoice(id: 'inkAbsolute', label: 'Absolute'),
        ],
      ),
      EffectParameterSpec.signedPercent(id: 'redsCyan', label: 'Reds Cyan'),
      EffectParameterSpec.signedPercent(
        id: 'redsMagenta',
        label: 'Reds Magenta',
      ),
      EffectParameterSpec.signedPercent(id: 'redsYellow', label: 'Reds Yellow'),
      EffectParameterSpec.signedPercent(id: 'redsBlack', label: 'Reds Black'),
      EffectParameterSpec.signedPercent(
        id: 'yellowsCyan',
        label: 'Yellows Cyan',
      ),
      EffectParameterSpec.signedPercent(
        id: 'yellowsMagenta',
        label: 'Yellows Magenta',
      ),
      EffectParameterSpec.signedPercent(
        id: 'yellowsYellow',
        label: 'Yellows Yellow',
      ),
      EffectParameterSpec.signedPercent(
        id: 'yellowsBlack',
        label: 'Yellows Black',
      ),
      EffectParameterSpec.signedPercent(id: 'greensCyan', label: 'Greens Cyan'),
      EffectParameterSpec.signedPercent(
        id: 'greensMagenta',
        label: 'Greens Magenta',
      ),
      EffectParameterSpec.signedPercent(
        id: 'greensYellow',
        label: 'Greens Yellow',
      ),
      EffectParameterSpec.signedPercent(
        id: 'greensBlack',
        label: 'Greens Black',
      ),
      EffectParameterSpec.signedPercent(id: 'cyansCyan', label: 'Cyans Cyan'),
      EffectParameterSpec.signedPercent(
        id: 'cyansMagenta',
        label: 'Cyans Magenta',
      ),
      EffectParameterSpec.signedPercent(
        id: 'cyansYellow',
        label: 'Cyans Yellow',
      ),
      EffectParameterSpec.signedPercent(id: 'cyansBlack', label: 'Cyans Black'),
      EffectParameterSpec.signedPercent(id: 'bluesCyan', label: 'Blues Cyan'),
      EffectParameterSpec.signedPercent(
        id: 'bluesMagenta',
        label: 'Blues Magenta',
      ),
      EffectParameterSpec.signedPercent(
        id: 'bluesYellow',
        label: 'Blues Yellow',
      ),
      EffectParameterSpec.signedPercent(id: 'bluesBlack', label: 'Blues Black'),
      EffectParameterSpec.signedPercent(
        id: 'magentasCyan',
        label: 'Magentas Cyan',
      ),
      EffectParameterSpec.signedPercent(
        id: 'magentasMagenta',
        label: 'Magentas Magenta',
      ),
      EffectParameterSpec.signedPercent(
        id: 'magentasYellow',
        label: 'Magentas Yellow',
      ),
      EffectParameterSpec.signedPercent(
        id: 'magentasBlack',
        label: 'Magentas Black',
      ),
      EffectParameterSpec.signedPercent(id: 'whitesCyan', label: 'Whites Cyan'),
      EffectParameterSpec.signedPercent(
        id: 'whitesMagenta',
        label: 'Whites Magenta',
      ),
      EffectParameterSpec.signedPercent(
        id: 'whitesYellow',
        label: 'Whites Yellow',
      ),
      EffectParameterSpec.signedPercent(
        id: 'whitesBlack',
        label: 'Whites Black',
      ),
      EffectParameterSpec.signedPercent(
        id: 'neutralsCyan',
        label: 'Neutrals Cyan',
      ),
      EffectParameterSpec.signedPercent(
        id: 'neutralsMagenta',
        label: 'Neutrals Magenta',
      ),
      EffectParameterSpec.signedPercent(
        id: 'neutralsYellow',
        label: 'Neutrals Yellow',
      ),
      EffectParameterSpec.signedPercent(
        id: 'neutralsBlack',
        label: 'Neutrals Black',
      ),
      EffectParameterSpec.signedPercent(id: 'blacksCyan', label: 'Blacks Cyan'),
      EffectParameterSpec.signedPercent(
        id: 'blacksMagenta',
        label: 'Blacks Magenta',
      ),
      EffectParameterSpec.signedPercent(
        id: 'blacksYellow',
        label: 'Blacks Yellow',
      ),
      EffectParameterSpec.signedPercent(
        id: 'blacksBlack',
        label: 'Blacks Black',
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Tint: black to `mapBlackTo`, white to `mapWhiteTo` and what lies
  /// between to the mix its luminance says — a layer colour's own matrix
  /// ([layerColor]) by how bright it is — at `amountToTint` of it.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor-Q1 (유저 2026-12-22): 「AE 의 색
  /// 바꾸기 fx 들부터」. Named and first set as AE's: it takes the hue out as
  /// it is added, as a colour key keys (🗣️I-226-Q5 「넣자마자 … 전혀
  /// 문제없음」).
  tint(
    'tint',
    label: 'Tint',
    parameters: [
      EffectParameterSpec.color(
        id: 'mapBlackTo',
        label: 'Map Black To',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec.color(
        id: 'mapWhiteTo',
        label: 'Map White To',
        defaultValue: LayerColor.white,
      ),
      EffectParameterSpec(
        id: 'amountToTint',
        label: 'Amount to Tint',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'amountToTint',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Tritone: how bright each pixel is said in three colours — its
  /// darks, what is half as bright as white, and its lights: a strip of
  /// three ([ColorStrip]). It colours as it is added, as AE's.
  tritone(
    'tritone',
    label: 'Tritone',
    parameters: [
      EffectParameterSpec.color(
        id: 'toneHighlights',
        label: 'Highlights',
        defaultValue: LayerColor.white,
      ),
      EffectParameterSpec.color(
        id: 'toneMidtones',
        label: 'Midtones',
        defaultValue: 0xFF7F6446,
      ),
      EffectParameterSpec.color(
        id: 'toneShadows',
        label: 'Shadows',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec(
        id: 'toneBlend',
        label: 'Blend With Original',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Vibrance: a colour made stronger, the more the weaker it is and
  /// the less a skin's, and its Saturation, which makes every one so
  /// (`Vibrance`).
  vibrance(
    'vibrance',
    label: 'Vibrance',
    parameters: [
      EffectParameterSpec.signedPercent(
        id: 'vibranceAmount',
        label: 'Vibrance',
      ),
      EffectParameterSpec.signedPercent(
        id: 'vibranceSaturation',
        label: 'Saturation',
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.colorCorrection,
  ),

  /// AE's Bulge: what lies round its centre pushed out as a drop of glass on
  /// it shows it — or, its height under 0, drawn in (`MovedAbout.bulge`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — the first of its fifth bundle, with Spherize and Twirl; their
  /// names, ranges and first values are AE's. Left out, of those it has: the
  /// Antialiasing a quality of AE's own asks for.
  bulge(
    'bulge',
    label: 'Bulge',
    parameters: [
      EffectParameterSpec(
        id: 'bulgeWidth',
        label: 'Horizontal Radius',
        defaultValue: 50,
        minimum: 0,
        maximum: 8000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'bulgeDown',
        label: 'Vertical Radius',
        defaultValue: 50,
        minimum: 0,
        maximum: 8000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.point(id: 'bulgeCenter', label: 'Bulge Center'),
      EffectParameterSpec(
        id: 'bulgeHeight',
        label: 'Bulge Height',
        defaultValue: 1,
        minimum: -4,
        maximum: 4,
      ),
      EffectParameterSpec(
        id: 'taperRadius',
        label: 'Taper Radius',
        defaultValue: 0,
        minimum: 0,
        maximum: 8000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.flag(id: 'pinAllEdges', label: 'Pin All Edges'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Corner Pin: the paper's picture laid between four corners
  /// (`PlacedPicture.pin`), and nothing of it anywhere else.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — with Magnify, Mirror, Offset, Polar Coordinates and Motion
  /// Tile; their names, ranges and first values are AE's.
  cornerPin(
    'cornerPin',
    label: 'Corner Pin',
    parameters: [
      EffectParameterSpec.point(
        id: 'pinUpperLeft',
        label: 'Upper Left',
        restsAt: (x: 0, y: 0),
      ),
      EffectParameterSpec.point(
        id: 'pinUpperRight',
        label: 'Upper Right',
        restsAt: (x: 1, y: 0),
      ),
      EffectParameterSpec.point(
        id: 'pinLowerLeft',
        label: 'Lower Left',
        restsAt: (x: 0, y: 1),
      ),
      EffectParameterSpec.point(
        id: 'pinLowerRight',
        label: 'Lower Right',
        restsAt: (x: 1, y: 1),
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// Displacement Map: each pixel read from as far off, across and down, as
  /// a number of another row's picture there says (`DisplacedByARow`) — the
  /// most one way at all of it and as much the other at none —, its names,
  /// ranges and first values AE's. Left out: how AE lays a map of another
  /// size, as every row here is of one paper, and Expand Output, as
  /// Magnify's Resize Layer is.
  displacementMap(
    'displacementMap',
    label: 'Displacement Map',
    parameters: [
      EffectParameterSpec.layer(
        id: 'displacementLayer',
        label: 'Displacement Map Layer',
      ),
      EffectParameterSpec.choice(
        id: 'displacedAcrossBy',
        label: 'Use For Horizontal Displacement',
        choices: _displacements,
      ),
      EffectParameterSpec(
        id: 'mostAcross',
        label: 'Max Horizontal Displacement',
        defaultValue: 5,
        minimum: -32000,
        maximum: 32000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.choice(
        id: 'displacedDownBy',
        label: 'Use For Vertical Displacement',
        choices: _displacements,
        defaultValue: 1,
      ),
      EffectParameterSpec(
        id: 'mostDown',
        label: 'Max Vertical Displacement',
        defaultValue: 5,
        minimum: -32000,
        maximum: 32000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.flag(
        id: 'wrapPixelsAround',
        label: 'Wrap Pixels Around',
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Magnify: what lies round its centre shown larger, in a disc or a
  /// square, over the picture by its Blending Mode (`PlacedPicture.lens`).
  /// Left out: Scaling, other ways to make pixels up than its Standard, and
  /// Resize Layer, as Optics Compensation's is.
  magnify(
    'magnify',
    label: 'Magnify',
    parameters: [
      EffectParameterSpec.choice(
        id: 'magnifyShape',
        label: 'Shape',
        choices: [
          EffectChoice(id: 'magnifyCircle', label: 'Circle'),
          EffectChoice(id: 'magnifySquare', label: 'Square'),
        ],
      ),
      EffectParameterSpec.point(id: 'magnifyCenter', label: 'Center'),
      EffectParameterSpec(
        id: 'magnification',
        label: 'Magnification',
        defaultValue: 150,
        minimum: 100,
        maximum: 20000,
      ),
      EffectParameterSpec.choice(
        id: 'magnifyLink',
        label: 'Link',
        choices: [
          EffectChoice(id: 'none', label: 'None'),
          EffectChoice(id: 'linkSize', label: 'Size To Magnification'),
          EffectChoice(
            id: 'linkSizeAndFeather',
            label: 'Size & Feather To Magnification',
          ),
        ],
      ),
      EffectParameterSpec(
        id: 'magnifySize',
        label: 'Size',
        defaultValue: 100,
        minimum: 1,
        maximum: 4000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'magnifyFeather',
        label: 'Feather',
        defaultValue: 0,
        minimum: 0,
        maximum: 1000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'magnifyOpacity',
        label: 'Opacity',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.choice(
        id: 'magnifyBlend',
        label: 'Blending Mode',
        choices: effectOperations,
        defaultValue: 1,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Mesh Warp: the picture drawn on by the handles of a mesh laid over
  /// it ([MeshShape]). Its Rows and Columns are how finely it is held, and
  /// change nothing of what is drawn. Left out: AE's Quality, which trades
  /// how near its lines are bent for speed — these are bent as they are.
  ///
  /// 🗣️the-fx-system-grows-with-its-users (유저 2026-12-29, 1.0.2 의 새
  /// 이펙트들을 놓고): 「전부 넣고 낸다」.
  meshWarp(
    'meshWarp',
    label: 'Mesh Warp',
    parameters: [
      EffectParameterSpec(
        id: meshRowsId,
        label: 'Rows',
        defaultValue: MeshShape.firstCells * 1.0,
        minimum: MeshShape.leastCells * 1.0,
        maximum: MeshShape.mostCells * 1.0,
      ),
      EffectParameterSpec(
        id: meshColumnsId,
        label: 'Columns',
        defaultValue: MeshShape.firstCells * 1.0,
        minimum: MeshShape.leastCells * 1.0,
        maximum: MeshShape.mostCells * 1.0,
      ),
      EffectParameterSpec.mesh(id: meshId, label: 'Distortion Mesh'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Mirror: past a line, what lies as far before it
  /// (`PlacedPicture.mirror`). The line stands at the paper's right edge as
  /// it is added, as AE's: what a layer of AE's has no pixels to show, a
  /// picture here goes on past its paper with.
  mirror(
    'mirror',
    label: 'Mirror',
    parameters: [
      EffectParameterSpec.point(
        id: 'mirrorCenter',
        label: 'Reflection Center',
        restsAt: (x: 1, y: 0.5),
      ),
      EffectParameterSpec(
        id: 'mirrorAngle',
        label: 'Reflection Angle',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Offset: the paper's picture moved, what leaves it on one side back
  /// on the other (`PlacedPicture.offset`).
  offset(
    'offset',
    label: 'Offset',
    parameters: [
      EffectParameterSpec.point(
        id: 'shiftCenterTo',
        label: 'Shift Center To',
      ),
      EffectParameterSpec(
        id: 'offsetBlend',
        label: 'Blend With Original',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Optics Compensation: the picture bent as by a lens, or made
  /// straight again (`MovedAbout.lens`). Left out: Optimal Pixels, another
  /// way to share out what is lost, and Resize — a picture here goes on past
  /// its paper, so none is cut off by a layer's edge to grow.
  opticsCompensation(
    'opticsCompensation',
    label: 'Optics Compensation',
    parameters: [
      EffectParameterSpec(
        id: 'fieldOfView',
        label: 'Field Of View (FOV)',
        defaultValue: 0,
        minimum: 0,
        maximum: 179.99,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.flag(
        id: 'reverseLensDistortion',
        label: 'Reverse Lens Distortion',
      ),
      EffectParameterSpec.choice(
        id: 'fovOrientation',
        label: 'FOV Orientation',
        choices: [
          EffectChoice(id: 'horizontal', label: 'Horizontal'),
          EffectChoice(id: 'vertical', label: 'Vertical'),
          EffectChoice(id: 'diagonal', label: 'Diagonal'),
        ],
      ),
      EffectParameterSpec.point(id: 'viewCenter', label: 'View Center'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Polar Coordinates: the paper's picture bent round its middle, its
  /// across once round and its down out from there, or one so bent rolled
  /// out again (`PolarTurn`) — as far of the way as its Interpolation.
  polarCoordinates(
    'polarCoordinates',
    label: 'Polar Coordinates',
    parameters: [
      EffectParameterSpec(
        id: 'polarInterpolation',
        label: 'Interpolation',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.choice(
        id: 'polarConversion',
        label: 'Type of Conversion',
        choices: [
          EffectChoice(id: 'rectToPolar', label: 'Rect to Polar'),
          EffectChoice(id: 'polarToRect', label: 'Polar to Rect'),
        ],
        defaultValue: 1,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
    strength: 'polarInterpolation',
  ),

  /// AE's Ripple: rings that run out from a centre, less and less to its
  /// radius (`MovedAbout.ripple`), at its Wave Speed ([running]).
  ripple(
    'ripple',
    label: 'Ripple',
    parameters: [
      EffectParameterSpec(
        id: 'rippleRadius',
        label: 'Radius',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.point(id: 'rippleCenter', label: 'Center of Ripple'),
      EffectParameterSpec.choice(
        id: 'rippleConversion',
        label: 'Type of Conversion',
        choices: [
          EffectChoice(id: 'asymmetric', label: 'Asymmetric'),
          EffectChoice(id: 'symmetric', label: 'Symmetric'),
        ],
      ),
      EffectParameterSpec(
        id: 'rippleSpeed',
        label: 'Wave Speed',
        defaultValue: 1,
        minimum: -15,
        maximum: 15,
        holds: true,
      ),
      EffectParameterSpec(
        id: 'rippleWidth',
        label: 'Wave Width',
        defaultValue: 20,
        minimum: 2,
        maximum: 100,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'rippleHeight',
        label: 'Wave Height',
        defaultValue: 20,
        minimum: 0,
        maximum: 400,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'ripplePhase',
        label: 'Ripple Phase',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
    ],
    strength: 'rippleRadius',
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Spherize: what lies round its centre as a drop of glass on it shows
  /// it (`MovedAbout.spherize`).
  spherize(
    'spherize',
    label: 'Spherize',
    parameters: [
      EffectParameterSpec(
        id: 'sphereRadius',
        label: 'Radius',
        defaultValue: 0,
        minimum: 0,
        maximum: 2500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.point(id: 'sphereCenter', label: 'Center of Sphere'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'sphereRadius',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// Transform: the picture set down elsewhere, as large, turned and skewed
  /// as it says, and as clear (`PlacedPicture.transformed`) — a layer's own
  /// transform, where its chain comes to it.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names, ranges and first values are AE's. Left out: its
  /// Shutter Angle, which blurs what its keys move, and its Sampling.
  transform(
    'transform',
    label: 'Transform',
    parameters: [
      EffectParameterSpec.point(id: 'transformAnchor', label: 'Anchor Point'),
      EffectParameterSpec.point(id: 'transformPosition', label: 'Position'),
      EffectParameterSpec.flag(
        id: 'uniformScale',
        label: 'Uniform Scale',
        on: true,
      ),
      EffectParameterSpec(
        id: 'scaleHeight',
        label: 'Scale Height',
        defaultValue: 100,
        minimum: -30000,
        maximum: 30000,
      ),
      EffectParameterSpec(
        id: 'scaleWidth',
        label: 'Scale Width',
        defaultValue: 100,
        minimum: -30000,
        maximum: 30000,
      ),
      EffectParameterSpec(
        id: 'skew',
        label: 'Skew',
        defaultValue: 0,
        minimum: -70,
        maximum: 70,
      ),
      EffectParameterSpec(
        id: 'skewAxis',
        label: 'Skew Axis',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'transformRotation',
        label: 'Rotation',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'transformOpacity',
        label: 'Opacity',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// Turbulent Displace: each pixel read from where a noise pushes it, Amount
  /// hundredths of its Size at the most for all of one — of Complexity noises,
  /// each half as large and half as strong as the one before —, another little
  /// by little as Evolution turns, and held still where it is pinned
  /// (`StirredAbout`, which has what each Displacement is).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names are AE's, and what it makes the app's own
  /// (effects-made-our-own-way, 유저 2026-12-26: 「공개된식을 기반으로」).
  /// ⚠️So there are no smoother kinds: this noise has no crease to smooth.
  turbulentDisplace(
    'turbulentDisplace',
    label: 'Turbulent Displace',
    parameters: [
      EffectParameterSpec.choice(
        id: 'displacement',
        label: 'Displacement',
        choices: [
          EffectChoice(id: 'turbulent', label: 'Turbulent'),
          EffectChoice(id: 'bulge', label: 'Bulge'),
          EffectChoice(id: 'twist', label: 'Twist'),
          EffectChoice(
            id: 'verticalDisplacement',
            label: 'Vertical Displacement',
          ),
          EffectChoice(
            id: 'horizontalDisplacement',
            label: 'Horizontal Displacement',
          ),
        ],
      ),
      EffectParameterSpec(
        id: 'displaceAmount',
        label: 'Amount',
        defaultValue: 50,
        minimum: -10000,
        maximum: 10000,
      ),
      EffectParameterSpec(
        id: 'displaceSize',
        label: 'Size',
        defaultValue: 100,
        minimum: 2,
        maximum: 1000,
      ),
      EffectParameterSpec.point(
        id: 'turbulenceOffset',
        label: 'Offset (Turbulence)',
      ),
      EffectParameterSpec(
        id: 'complexity',
        label: 'Complexity',
        defaultValue: 1,
        minimum: 1,
        maximum: 10,
      ),
      ..._evolutionSpecs,
      EffectParameterSpec.choice(
        id: 'displacePinning',
        label: 'Pinning',
        choices: _pinnings,
        defaultValue: 1,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Twirl: what lies round its centre turned about it, most at the
  /// centre and none at its radius (`MovedAbout.twirl`).
  twirl(
    'twirl',
    label: 'Twirl',
    parameters: [
      EffectParameterSpec(
        id: 'twirlAngle',
        label: 'Angle',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'twirlRadius',
        label: 'Twirl Radius',
        defaultValue: 30,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.point(id: 'twirlCenter', label: 'Twirl Center'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// Warp: the paper's picture bent to one of fifteen shapes (`WarpStyle`),
  /// and drawn nearer on one side of it than on the other.
  ///
  /// 🗣️유저 2026-12-29: 「다른프로툴기준. 없으면 알아서 판단해서」. Its names,
  /// ranges and first values are AE's, what each shape is our own.
  warp(
    'warp',
    label: 'Warp',
    parameters: [
      EffectParameterSpec.choice(
        id: 'warpStyle',
        label: 'Warp Style',
        // In the order of WarpStyle's own.
        choices: [
          EffectChoice(id: 'warpArc', label: 'Arc'),
          EffectChoice(id: 'warpArcLower', label: 'Arc Lower'),
          EffectChoice(id: 'warpArcUpper', label: 'Arc Upper'),
          EffectChoice(id: 'warpArch', label: 'Arch'),
          EffectChoice(id: 'warpBulge', label: 'Bulge'),
          EffectChoice(id: 'warpShellLower', label: 'Shell Lower'),
          EffectChoice(id: 'warpShellUpper', label: 'Shell Upper'),
          EffectChoice(id: 'warpFlag', label: 'Flag'),
          EffectChoice(id: 'warpWave', label: 'Wave'),
          EffectChoice(id: 'warpFish', label: 'Fish'),
          EffectChoice(id: 'warpRise', label: 'Rise'),
          EffectChoice(id: 'warpFisheye', label: 'Fisheye'),
          EffectChoice(id: 'warpInflate', label: 'Inflate'),
          EffectChoice(id: 'warpTwist', label: 'Twist'),
          EffectChoice(id: 'warpSqueeze', label: 'Squeeze'),
        ],
      ),
      EffectParameterSpec.choice(
        id: 'warpAxis',
        label: 'Warp Axis',
        choices: [
          EffectChoice(id: 'horizontal', label: 'Horizontal'),
          EffectChoice(id: 'vertical', label: 'Vertical'),
        ],
      ),
      EffectParameterSpec(
        id: 'warpBend',
        label: 'Bend',
        defaultValue: 50,
        minimum: -100,
        maximum: 100,
      ),
      EffectParameterSpec.signedPercent(
        id: 'horizontalDistortion',
        label: 'Horizontal Distortion',
      ),
      EffectParameterSpec.signedPercent(
        id: 'verticalDistortion',
        label: 'Vertical Distortion',
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's Wave Warp: waves that go one way over the picture, each pixel
  /// drawn to the side by as much (`MovedAbout.wave`), at its Wave Speed
  /// ([running]). Left out: the Antialiasing a quality of AE's own asks for.
  waveWarp(
    'waveWarp',
    label: 'Wave Warp',
    parameters: [
      EffectParameterSpec.choice(
        id: 'waveType',
        label: 'Wave Type',
        choices: [
          EffectChoice(id: 'sine', label: 'Sine'),
          EffectChoice(id: 'squareWave', label: 'Square'),
          EffectChoice(id: 'triangle', label: 'Triangle'),
          EffectChoice(id: 'sawtooth', label: 'Sawtooth'),
          EffectChoice(id: 'circle', label: 'Circle'),
          EffectChoice(id: 'semicircle', label: 'Semicircle'),
          EffectChoice(id: 'uncircle', label: 'Uncircle'),
          EffectChoice(id: 'noise', label: 'Noise'),
          EffectChoice(id: 'smoothNoise', label: 'Smooth Noise'),
        ],
      ),
      EffectParameterSpec(
        id: 'waveHeight',
        label: 'Wave Height',
        defaultValue: 10,
        minimum: -32000,
        maximum: 32000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'waveWidth',
        label: 'Wave Width',
        defaultValue: 40,
        minimum: 1,
        maximum: 32000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'waveDirection',
        label: 'Direction',
        defaultValue: 90,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'waveSpeed',
        label: 'Wave Speed',
        defaultValue: 1,
        minimum: -100,
        maximum: 100,
        holds: true,
      ),
      EffectParameterSpec.choice(
        id: 'wavePinning',
        label: 'Pinning',
        choices: _pinnings,
      ),
      EffectParameterSpec(
        id: 'wavePhase',
        label: 'Phase',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.distort,
  ),

  /// AE's 4-Color Gradient: whatever is drawn, in four colours of four
  /// points, each less the farther it lies (`FourColors`).
  fourColorGradient(
    'fourColorGradient',
    label: '4-Color Gradient',
    parameters: [
      EffectParameterSpec.point(
        id: 'fourPoint1',
        label: 'Point 1',
        restsAt: (x: 0.1, y: 0.1),
      ),
      EffectParameterSpec.color(
        id: 'fourColor1',
        label: 'Color 1',
        defaultValue: 0xFFFFFF00,
      ),
      EffectParameterSpec.point(
        id: 'fourPoint2',
        label: 'Point 2',
        restsAt: (x: 0.9, y: 0.1),
      ),
      EffectParameterSpec.color(
        id: 'fourColor2',
        label: 'Color 2',
        defaultValue: 0xFF00FF00,
      ),
      EffectParameterSpec.point(
        id: 'fourPoint3',
        label: 'Point 3',
        restsAt: (x: 0.1, y: 0.9),
      ),
      EffectParameterSpec.color(
        id: 'fourColor3',
        label: 'Color 3',
        defaultValue: 0xFFFF00FF,
      ),
      EffectParameterSpec.point(
        id: 'fourPoint4',
        label: 'Point 4',
        restsAt: (x: 0.9, y: 0.9),
      ),
      EffectParameterSpec.color(
        id: 'fourColor4',
        label: 'Color 4',
        defaultValue: 0xFF0000FF,
      ),
      EffectParameterSpec(
        id: 'fourBlend',
        label: 'Blend',
        defaultValue: 100,
        minimum: 5,
        maximum: 10000,
      ),
      EffectParameterSpec(
        id: 'fourJitter',
        label: 'Jitter',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
      ),
      _patternOpacitySpec,
      _patternBlendSpec,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// Beam: a soft line of two colours from its Starting Point to its Ending
  /// Point — as much of it as Length says, as far along as Time does
  /// (`DrawnBeam`) — by itself, or over the picture where Composite On
  /// Original is on.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names, ranges and first values are AE's.
  beam(
    'beam',
    label: 'Beam',
    parameters: [
      EffectParameterSpec.point(
        id: 'beamStart',
        label: 'Starting Point',
        restsAt: (x: 0.1, y: 0.5),
      ),
      EffectParameterSpec.point(
        id: 'beamEnd',
        label: 'Ending Point',
        restsAt: (x: 0.9, y: 0.5),
      ),
      EffectParameterSpec(
        id: 'beamLength',
        label: 'Length',
        defaultValue: 0.25,
        minimum: 0,
        maximum: 1,
      ),
      EffectParameterSpec(
        id: 'beamTime',
        label: 'Time',
        defaultValue: 0.5,
        minimum: 0,
        maximum: 1,
      ),
      EffectParameterSpec(
        id: 'beamStartThickness',
        label: 'Starting Thickness',
        defaultValue: 8,
        minimum: 0,
        maximum: 4000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'beamEndThickness',
        label: 'Ending Thickness',
        defaultValue: 8,
        minimum: 0,
        maximum: 4000,
        unit: EffectParameterUnit.pixels,
      ),
      ..._beamColourSpecs,
      EffectParameterSpec.flag(
        id: 'beamInDepth',
        label: '3D Perspective',
        on: true,
      ),
      _beamOverOriginalSpec,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// AE's Cell Pattern: cells about points thrown over the paper, each in a
  /// place of its own (`CellNoise`, which has what each pattern is), as clear
  /// as the picture is and by its blend, as Fractal Noise is laid. Left out
  /// of AE's: its HQ twins, for these are as fine as they come; Static Plates,
  /// for a plate keeps its grey here; Crystallize, which mosaics the picture
  /// itself; Mixed Crystals; and tiling.
  ///
  /// 🗣️the-fx-system-grows-with-its-users-Q4 (유저 2026-12-29), of cells for
  /// water's glitter, stones and scales, of speed lines and of a halftone:
  /// 「추천대로하고 점차 늘림」.
  cellPattern(
    'cellPattern',
    label: 'Cell Pattern',
    parameters: [
      EffectParameterSpec.choice(
        id: 'cellKind',
        label: 'Cell Pattern',
        choices: [
          EffectChoice(id: 'bubbles', label: 'Bubbles'),
          EffectChoice(id: 'crystals', label: 'Crystals'),
          EffectChoice(id: 'plates', label: 'Plates'),
          EffectChoice(id: 'pillow', label: 'Pillow'),
          EffectChoice(id: 'tubular', label: 'Tubular'),
        ],
      ),
      EffectParameterSpec.flag(id: 'cellInverted', label: 'Invert'),
      EffectParameterSpec(
        id: 'cellContrast',
        label: 'Contrast',
        defaultValue: 100,
        minimum: 0,
        maximum: 10000,
      ),
      EffectParameterSpec.choice(
        id: 'cellOverflow',
        label: 'Overflow',
        choices: _greyOverflows,
      ),
      EffectParameterSpec(
        id: 'cellDisperse',
        label: 'Disperse',
        defaultValue: 1,
        minimum: 0,
        maximum: 1.5,
      ),
      EffectParameterSpec(
        id: 'cellSize',
        label: 'Size',
        defaultValue: 60,
        minimum: 2,
        maximum: 5000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.point(id: 'cellOffset', label: 'Offset'),
      ..._evolutionSpecs,
      _patternOpacitySpec,
      _overBlendSpec,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// AE's Checkerboard: squares of one colour by turns, the first right of
  /// Anchor and down from it, and nothing between them (`LaidPattern`). As
  /// it is added it takes the picture's place, its Blending Mode None, as
  /// AE's; as Normal it is laid over the picture, on the paper alone, and by
  /// any other it changes the colour of what is drawn and nothing past it.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and first values are AE's, and its fellows' below.
  /// Left out of their Blending Mode: Stencil Alpha, which the app has no
  /// blend for (`EffectOperation`).
  checkerboard(
    'checkerboard',
    label: 'Checkerboard',
    parameters: [
      _patternAnchorSpec,
      EffectParameterSpec.choice(
        id: 'patternSizeFrom',
        label: 'Size From',
        choices: _patternSizes,
        defaultValue: 1,
      ),
      EffectParameterSpec.point(
        id: 'patternCorner',
        label: 'Corner',
        restsAt: (x: 0.58, y: 0.58),
      ),
      EffectParameterSpec(
        id: 'patternWidth',
        label: 'Width',
        defaultValue: 16,
        minimum: 1,
        maximum: 4000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'patternHeight',
        label: 'Height',
        defaultValue: 8,
        minimum: 1,
        maximum: 4000,
        unit: EffectParameterUnit.pixels,
      ),
      _patternFeatherWidthSpec,
      _patternFeatherHeightSpec,
      _patternColorSpec,
      _patternOpacitySpec,
      _patternBlendSpec,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// AE's Circle: a disc of one colour, or a ring by its Edge — or,
  /// inverted, all but that (`LaidPattern`), laid as [checkerboard]'s
  /// squares are.
  ///
  /// ⚠️AE's one slider is Edge Radius or Thickness by its Edge: here each
  /// stands under its own name, so picking the other moves none — as an
  /// [unmult]'s two levels do.
  circle(
    'circle',
    label: 'Circle',
    parameters: [
      EffectParameterSpec.point(id: 'circleCenter', label: 'Center'),
      EffectParameterSpec(
        id: 'circleRadius',
        label: 'Radius',
        defaultValue: 75,
        minimum: 0,
        maximum: 10000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.choice(
        id: 'circleEdge',
        label: 'Edge',
        choices: [
          EffectChoice(id: 'none', label: 'None'),
          EffectChoice(id: 'edgeRadius', label: 'Edge Radius'),
          EffectChoice(id: 'edgeThickness', label: 'Thickness'),
          EffectChoice(id: 'edgeThicknessByRadius', label: 'Thickness * Radius'),
          EffectChoice(
            id: 'edgeFeatherByRadius',
            label: 'Thickness & Feather * Radius',
          ),
        ],
      ),
      EffectParameterSpec(
        id: 'circleEdgeRadius',
        label: 'Edge Radius',
        defaultValue: 10,
        minimum: 0,
        maximum: 10000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'circleThickness',
        label: 'Thickness',
        defaultValue: 10,
        minimum: 0,
        maximum: 10000,
      ),
      EffectParameterSpec(
        id: 'circleFeatherOuter',
        label: 'Feather Outer Edge',
        defaultValue: 0,
        minimum: 0,
        maximum: 10000,
      ),
      EffectParameterSpec(
        id: 'circleFeatherInner',
        label: 'Feather Inner Edge',
        defaultValue: 0,
        minimum: 0,
        maximum: 10000,
      ),
      EffectParameterSpec.flag(id: 'circleInverted', label: 'Invert Circle'),
      _patternColorSpec,
      _patternOpacitySpec,
      _patternBlendSpec,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// Ellipse: the outline of one about its Center, soft and of two colours as
  /// [beam]'s line is (`DrawnBeam.round`).
  ellipse(
    'ellipse',
    label: 'Ellipse',
    parameters: [
      EffectParameterSpec.point(id: 'ellipseCenter', label: 'Center'),
      EffectParameterSpec(
        id: 'ellipseWidth',
        label: 'Width',
        defaultValue: 50,
        minimum: 0,
        maximum: 2000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'ellipseHeight',
        label: 'Height',
        defaultValue: 50,
        minimum: 0,
        maximum: 2000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'ellipseThickness',
        label: 'Thickness',
        defaultValue: 8,
        minimum: 0,
        maximum: 1000,
        unit: EffectParameterUnit.pixels,
      ),
      ..._beamColourSpecs,
      _beamOverOriginalSpec,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// AE's Fill: whatever is drawn, all of it in one Color, as opaque as its
  /// Opacity leaves it — what it fills shows through at none. Red to begin
  /// with, as AE's.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor-Q1 (유저 2026-12-22): 「AE 의 색
  /// 바꾸기 fx 들부터」. AE's Fill Mask, All Masks, Invert Mask and the two
  /// feathers say which of the layer's masks it fills: a mask here is an
  /// effect that cuts the row before every other ([mask]), so there is none
  /// to pick.
  fill(
    'fill',
    label: 'Fill',
    parameters: [
      EffectParameterSpec.color(
        id: 'fillColor',
        label: 'Color',
        defaultValue: 0xFFFF0000,
      ),
      EffectParameterSpec(
        id: 'fillOpacity',
        label: 'Opacity',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// Focus lines, 集中線: lines of one colour round Center, each from near an
  /// ellipse of the paper outward (`SpeedLines.round`). As it is added it
  /// lies on the picture and round it.
  ///
  /// 🗣️the-fx-system-grows-with-its-users-Q4 (유저 2026-12-29): 「추천대로하고
  /// 점차 늘림」 — cells, speed lines and halftone first. After Effects has
  /// none; two effects and not one of two words because Clip Studio has two
  /// tools, 集中線 and 流線, each with values of its own.
  focusLines(
    'focusLines',
    label: 'Focus Lines',
    parameters: [
      EffectParameterSpec.point(id: 'linesCenter', label: 'Center'),
      EffectParameterSpec(
        id: 'linesWidth',
        label: 'Width',
        defaultValue: 50,
        minimum: 0,
        maximum: 1000,
      ),
      EffectParameterSpec(
        id: 'linesHeight',
        label: 'Height',
        defaultValue: 50,
        minimum: 0,
        maximum: 1000,
      ),
      EffectParameterSpec(
        id: 'linesCount',
        label: 'Count',
        defaultValue: 160,
        minimum: 4,
        maximum: 5000,
      ),
      _lineThicknessSpec,
      _lineRandomnessSpec,
      EffectParameterSpec(
        id: 'lineTaper',
        label: 'Taper',
        defaultValue: 100,
        minimum: 0,
        maximum: 700,
      ),
      ..._evolutionSpecs,
      ..._lineInkSpecs,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// AE's Gradient Ramp: whatever is drawn, in a colour that goes from the
  /// one at Start of Ramp to the one at End of Ramp — straight along the way
  /// between them or all round the first — and as much of the picture's own
  /// colour as Blend With Original says (`ColorGradient`). It starts at the
  /// top of the paper and ends at its bottom, as AE's; Ramp Scatter breaks
  /// its bands up, each pixel's colour read some pixels off.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」.
  gradientRamp(
    'gradientRamp',
    label: 'Gradient Ramp',
    parameters: [
      EffectParameterSpec.point(
        id: 'rampStart',
        label: 'Start of Ramp',
        restsAt: (x: 0.5, y: 0),
      ),
      EffectParameterSpec.color(
        id: 'rampStartColor',
        label: 'Start Color',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec.point(
        id: 'rampEnd',
        label: 'End of Ramp',
        restsAt: (x: 0.5, y: 1),
      ),
      EffectParameterSpec.color(
        id: 'rampEndColor',
        label: 'End Color',
        defaultValue: 0xFFFFFFFF,
      ),
      EffectParameterSpec.choice(
        id: 'rampShape',
        label: 'Ramp Shape',
        choices: [
          EffectChoice(id: 'linearRamp', label: 'Linear Ramp'),
          EffectChoice(id: 'radialRamp', label: 'Radial Ramp'),
        ],
      ),
      EffectParameterSpec(
        id: 'rampScatter',
        label: 'Ramp Scatter',
        defaultValue: 0,
        minimum: 0,
        maximum: 512,
      ),
      EffectParameterSpec(
        id: 'rampBlend',
        label: 'Blend With Original',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// AE's Grid: lines of one colour through Anchor and as far apart as its
  /// size says — or, inverted, all but the lines (`LaidPattern`), laid as
  /// [checkerboard]'s squares are.
  grid(
    'grid',
    label: 'Grid',
    parameters: [
      _patternAnchorSpec,
      EffectParameterSpec.choice(
        id: 'patternSizeFrom',
        label: 'Size From',
        choices: _patternSizes,
      ),
      EffectParameterSpec.point(
        id: 'patternCorner',
        label: 'Corner',
        restsAt: (x: 0.6, y: 0.6),
      ),
      EffectParameterSpec(
        id: 'patternWidth',
        label: 'Width',
        defaultValue: 32,
        minimum: 1,
        maximum: 4000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'patternHeight',
        label: 'Height',
        defaultValue: 24,
        minimum: 1,
        maximum: 4000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'gridBorder',
        label: 'Border',
        defaultValue: 5,
        minimum: 0,
        maximum: 2000,
        unit: EffectParameterUnit.pixels,
      ),
      _patternFeatherWidthSpec,
      _patternFeatherHeightSpec,
      EffectParameterSpec.flag(id: 'gridInverted', label: 'Invert Grid'),
      _patternColorSpec,
      _patternOpacitySpec,
      _patternBlendSpec,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// Speed lines, 流線: lines of one colour along one way, each pointed at
  /// both ends (`SpeedLines.along`), laid as [focusLines] are. Offset is where
  /// they are laid from: carried on, the lines go by.
  speedLines(
    'speedLines',
    label: 'Speed Lines',
    parameters: [
      EffectParameterSpec(
        id: 'linesAngle',
        label: 'Angle',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'linesLength',
        label: 'Length',
        defaultValue: 800,
        minimum: 1,
        maximum: 30000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'linesSpacing',
        label: 'Spacing',
        defaultValue: 24,
        minimum: 1,
        maximum: 5000,
        unit: EffectParameterUnit.pixels,
      ),
      _lineThicknessSpec,
      _lineRandomnessSpec,
      EffectParameterSpec(
        id: 'lineTaper',
        label: 'Taper',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.point(id: 'linesOffset', label: 'Offset'),
      ..._evolutionSpecs,
      ..._lineInkSpecs,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.generate,
  ),

  /// AE's Gaussian Blur: `blurriness` each way along its `blurDimensions`.
  ///
  /// 🗣️I-132-Q3 (유저 2026-10-27): 「가우시안 · 방향 · 방사형 · 카메라 렌즈」 —
  /// this blur, Blur Width and Height, was a Gaussian already, so it takes
  /// AE's name and items: one Blurriness and the menu of the dimensions it
  /// runs along, where two radii stood. Its math stays (🗣️I-132-Q4:
  /// 「식은 지금대로」) — Blurriness is the radius the width and height were.
  /// The range is ours: no help page gives AE's.
  blur(
    'blur',
    label: 'Gaussian Blur',
    parameters: [
      EffectParameterSpec(
        id: 'blurriness',
        label: 'Blurriness',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      _blurDimensionsSpec,
      // Past the paper's edge the blur reads the edge's own pixels, and
      // what it draws stays on the paper — 🗣️I-132-Q14 (유저 2026-10-28):
      // the edge is the paper's (canvas's), on a layer and a folder alike,
      // AE's comp-sized solid and precomp; artwork on the pasteboard stays
      // out of sight while it is on. Off, as AE's is.
      blurEdgeSpec,
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'blurriness',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.blurAndSharpen,
  ),

  /// Every pixel the average of the line through it — AE's Directional
  /// Blur, a box [blurLength] long (`directionalBlurPasses`).
  ///
  /// 🗣️I-132-Q3 (유저 2026-10-27): 「가우시안 · 방향 · 방사형 · 카메라 렌즈」,
  /// AE's names and items. ★DIRECTION READS AS AN ANGLE DIAL: 0° up,
  /// clockwise, so 0° blurs up and down — 🗣️I-132-Q8 (유저 2026-10-27):
  /// 「0° 에서 세로로 번진다」; no help page says it. Its help does say the
  /// blur goes both ways from a pixel, so 0° and 180° are one blur. The
  /// length's range is ours: no help page gives AE's.
  directionalBlur(
    'directionalBlur',
    label: 'Directional Blur',
    parameters: [
      EffectParameterSpec(
        id: 'direction',
        label: 'Direction',
        defaultValue: 0,
        minimum: -180,
        maximum: 180,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'blurLength',
        label: 'Blur Length',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      blurEdgeSpec,
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'blurLength',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.blurAndSharpen,
  ),

  /// Every pixel the average of the arc through it about its `center`
  /// (Spin) or of the ray through it from there (Zoom) — AE's Radial Blur
  /// (`radialBlurPasses`).
  ///
  /// 🗣️I-132-Q3 (유저 2026-10-27): 「가우시안 · 방향 · 방사형 · 카메라 렌즈」,
  /// AE's items: Amount, Center, Type, and the antialiasing menu
  /// (🗣️I-132-Q13 a: 「메뉴를 둔다 — 드래프트는 표본을 줄여 빠르게」). The
  /// centre is a point of its own (🗣️I-132-Q12 b: 「효과 매개변수에 「점」
  /// 종류를 새로」). Adobe's help says Spin's Amount is degrees and Zoom's a
  /// length; the length's form is ours (🗣️I-132-Q4 「식은 지금대로」) — the
  /// streak a percent of the pixel's way from the centre — and so is the
  /// range: no help page gives AE's. The menu's words are ours
  /// (🗣️I-132-Q11 a), as the card asked them.
  radialBlur(
    'radialBlur',
    label: 'Radial Blur',
    parameters: [
      EffectParameterSpec(
        id: 'amount',
        label: 'Amount',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.point(id: 'center', label: 'Center'),
      EffectParameterSpec.choice(
        id: 'type',
        label: 'Type',
        choices: [
          EffectChoice(id: 'spin', label: 'Spin'),
          EffectChoice(id: 'zoom', label: 'Zoom'),
        ],
      ),
      EffectParameterSpec.choice(
        id: 'antialiasing',
        label: 'Antialiasing',
        choices: [
          EffectChoice(id: 'best', label: 'Best'),
          EffectChoice(id: 'draft', label: 'Draft'),
        ],
      ),
      blurEdgeSpec,
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'amount',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.blurAndSharpen,
  ),

  /// Every pixel the mean of the pixels about it its iris covers — AE's
  /// Camera Lens Blur (`cameraLensBlurPasses`): a polygon of its Shape,
  /// Blur Radius out, rounded, squeezed and turned by the iris's
  /// properties, its light pushed out to its edge by the Diffraction
  /// Fringe.
  ///
  /// 🗣️I-132-Q3 (유저 2026-10-27): 「가우시안 · 방향 · 방사형 · 카메라 렌즈」,
  /// AE's names and items — Adobe's help (read 2026-10-28): a blur radius
  /// up to 500; Iris Properties Shape, Roundness, Aspect Ratio, Rotation
  /// and Diffraction Fringe, whose 100 is a natural halo and 500 all the
  /// blur's energy on the ring; Repeat Edge Pixels. 🗣️I-132-Q15 a: 「모든
  /// 모양을 정확히 — 행 누적합」. The iris's forms are ours (🗣️I-132-Q4 b),
  /// and so are the ranges the help does not give, and the shape's words
  /// (🗣️I-132-Q11 a). The Square begins it (🗣️I-132-Q19 a): AE's first
  /// word is a Fast Rectangle, which drawn exact is the Square.
  ///
  /// Its Highlight and Use Linear Working Space, as the help has them: the
  /// gain boosts what lies past the threshold, the saturation keeps the
  /// boost's colour, and the light is read linear (`lens_light.glsl`, the
  /// forms ours). ⚠️The help gives no range or first value for the three:
  /// a threshold of 0…255 that begins at 255 and a gain and saturation of
  /// 0…100 that begin at 0 are the ones an Adobe community post's SDK code
  /// reads them with (2026-10-28) — the help's own threshold of 1, which
  /// leaves no highlight, is the 255 of an 8-bit picture.
  ///
  /// Its Blur Map, as the help has it: a Layer whose Channel sets each
  /// pixel's radius, in focus at its Blur Focal Distance, inverted by
  /// Invert Blur Map. 🗣️I-132-Q16 a: the layer is a row of the cut
  /// ([EffectParameterUnit.layer]). 🗣️I-132-Q21 a: it is read where the
  /// row shows — so no Placement, the help's way to set it over the
  /// picture. 🗣️I-132-Q22 a: one level — a map's own blur map is not read.
  /// 🗣️I-132-Q23 a: 「꺼도 맵으로 읽는다」 — its row's eye does not hide it.
  /// 🗣️I-132-Q24 b: 「넣는다 — 화면에 보이는 그대로」 — its opacity is in
  /// what is read.
  ///
  /// 🗣️a-tamaboke-is-made-with-the-lens-blur-Q1 a (유저 2026-12-30: 「프리셋 ·
  /// 둘레의 색 · 가장자리의 부드러움 · 밝은 빛의 색 지키기」): what a lamp out of
  /// focus shows, which AE's has no item for — how soft its circle's edge is,
  /// the rim of colour round it (Chromatic Aberration, Nuke's Bokeh's word),
  /// and how much of its colour light brighter than white keeps, which else is
  /// white as a photograph has it. Each begins at 0, the blur as it was before
  /// them.
  ///
  /// 🗣️THE RIM'S COLOUR IS CHOSEN, AND ITS ABERRATION IS HOW STRONG IT IS
  /// (유저 2026-12-31: 「초록색으로도 가능하게하려면?」 · 「테두리색 고르게하고 …
  /// 세기는 추천대로」, board the-tamaboke-rim-is-red-where-a-background-is-
  /// greenish-Q1): any, as Nuke's Bokeh parts red, green and blue each by its
  /// own. It begins as a lamp behind what is looked at has it (`irisColoursOf`)
  /// — ↩️the red's circle was the largest past 0 and the blue's below it.
  cameraLensBlur(
    'cameraLensBlur',
    label: 'Camera Lens Blur',
    parameters: [
      EffectParameterSpec(
        id: 'blurRadius',
        label: 'Blur Radius',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.choice(
        id: 'irisShape',
        label: 'Shape',
        choices: [
          EffectChoice(id: 'triangle', label: 'Triangle'),
          EffectChoice(id: 'square', label: 'Square'),
          EffectChoice(id: 'pentagon', label: 'Pentagon'),
          EffectChoice(id: 'hexagon', label: 'Hexagon'),
          EffectChoice(id: 'heptagon', label: 'Heptagon'),
          EffectChoice(id: 'octagon', label: 'Octagon'),
          EffectChoice(id: 'nonagon', label: 'Nonagon'),
          EffectChoice(id: 'decagon', label: 'Decagon'),
        ],
        defaultValue: 1,
      ),
      EffectParameterSpec(
        id: 'irisRoundness',
        label: 'Roundness',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'irisAspectRatio',
        label: 'Aspect Ratio',
        defaultValue: 1,
        minimum: 0.1,
        maximum: 10,
      ),
      EffectParameterSpec(
        id: 'irisRotation',
        label: 'Rotation',
        defaultValue: 0,
        minimum: -180,
        maximum: 180,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'irisDiffractionFringe',
        label: 'Diffraction Fringe',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
      ),
      EffectParameterSpec(
        id: 'irisSoftness',
        label: 'Edge Softness',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'irisAberration',
        label: 'Chromatic Aberration',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.color(
        id: 'irisEdgeColor',
        label: 'Edge Color',
        defaultValue: 0xFF0080FF,
      ),
      EffectParameterSpec.layer(id: 'blurMapLayer', label: 'Blur Map Layer'),
      EffectParameterSpec.choice(
        id: 'blurMapChannel',
        label: 'Blur Map Channel',
        choices: [
          EffectChoice(id: 'luminance', label: 'Luminance'),
          EffectChoice(id: 'red', label: 'Red'),
          EffectChoice(id: 'green', label: 'Green'),
          EffectChoice(id: 'blue', label: 'Blue'),
          EffectChoice(id: 'alpha', label: 'Alpha'),
        ],
      ),
      EffectParameterSpec(
        id: 'blurFocalDistance',
        label: 'Blur Focal Distance',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec.flag(id: 'invertBlurMap', label: 'Invert Blur Map'),
      EffectParameterSpec(
        id: 'highlightGain',
        label: 'Highlight Gain',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'highlightThreshold',
        label: 'Highlight Threshold',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'highlightSaturation',
        label: 'Highlight Saturation',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'highlightPreserve',
        label: 'Preserve Highlight Color',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      // The Gaussian's own (🗣️I-132-Q14 a): past the paper's edge the iris
      // reads the edge's pixels, and what it draws stays on the paper.
      blurEdgeSpec,
      EffectParameterSpec.flag(
        id: 'useLinearWorkingSpace',
        label: 'Use Linear Working Space',
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'blurRadius',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.blurAndSharpen,
  ),

  /// AE's Fast Box Blur: every pixel the mean of the box about it, laid
  /// `iterations` times over (`BoxBlur`) — three as it is added, near a
  /// Gaussian, and one a plain box.
  ///
  /// Its radius goes as far as the other blurs' here, its iterations as far
  /// as AE's. Its Border Type is the menu every blur has, off as theirs is.
  fastBoxBlur(
    'fastBoxBlur',
    label: 'Fast Box Blur',
    parameters: [
      EffectParameterSpec(
        id: 'blurRadius',
        label: 'Blur Radius',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'iterations',
        label: 'Iterations',
        defaultValue: 3,
        minimum: 1,
        maximum: 50,
      ),
      _blurDimensionsSpec,
      blurEdgeSpec,
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'blurRadius',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.blurAndSharpen,
  ),

  /// Channel Blur: the red, the green, the blue and the alpha each blurred
  /// by a blurriness of its own (`_channelBlurPart`) — as far as the other
  /// blurs' here. Its names, ranges and first values are AE's.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — of its sixth bundle, with Unsharp Mask.
  channelBlur(
    'channelBlur',
    label: 'Channel Blur',
    parameters: [
      EffectParameterSpec(
        id: 'redBlurriness',
        label: 'Red Blurriness',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'greenBlurriness',
        label: 'Green Blurriness',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'blueBlurriness',
        label: 'Blue Blurriness',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'alphaBlurriness',
        label: 'Alpha Blurriness',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      _blurDimensionsSpec,
      blurEdgeSpec,
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.blurAndSharpen,
  ),

  /// Compound Blur: each pixel laid by a Gaussian of its own, as wide as
  /// another row's picture is bright there (`BlurredByARow`), and where that
  /// is white as [blur]'s Blurriness is. Its names, ranges and first values
  /// are AE's. Left out: how AE lays a layer of another size, as Displacement
  /// Map's map.
  compoundBlur(
    'compoundBlur',
    label: 'Compound Blur',
    parameters: [
      EffectParameterSpec.layer(id: 'blurLayer', label: 'Blur Layer'),
      EffectParameterSpec(
        id: 'maximumBlur',
        label: 'Maximum Blur',
        defaultValue: 20,
        minimum: 0,
        maximum: 4000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.flag(id: 'invertBlur', label: 'Invert Blur'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'maximumBlur',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.blurAndSharpen,
  ),

  /// Unsharp Mask: every colour carried on, away from what the picture
  /// blurred is there, by its Amount of what the two are apart
  /// (`PaintedApart`). Its names and ranges are AE's, but its Amount ends at
  /// 0, where AE's goes on under it to no other picture; its Threshold is of
  /// 255, as AE shows its. Its Radius is as far as its blur goes, as every
  /// blur's here is — and so 3 as it is added, a Gaussian whose sigma is a
  /// pixel: of 1 the blur hardly reads the pixels beside.
  unsharpMask(
    'unsharpMask',
    label: 'Unsharp Mask',
    parameters: [
      EffectParameterSpec(
        id: 'unsharpAmount',
        label: 'Amount',
        defaultValue: 0,
        minimum: 0,
        maximum: 500,
      ),
      EffectParameterSpec(
        id: 'unsharpRadius',
        label: 'Radius',
        defaultValue: 3,
        minimum: 0.1,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'unsharpThreshold',
        label: 'Threshold',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'unsharpAmount',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.blurAndSharpen,
  ),

  /// Sharpen: every pixel carried on away from the four beside it, by its
  /// Amount in hundredths of what it is apart from them (`RoundLaw.sharpen`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — of its fourth bundle, with Color Emboss, Emboss and Find
  /// Edges; their names, ranges and first values are AE's.
  sharpen(
    'sharpen',
    label: 'Sharpen',
    parameters: [
      EffectParameterSpec(
        id: 'sharpenAmount',
        label: 'Sharpen Amount',
        defaultValue: 0,
        minimum: 0,
        maximum: 4000,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'sharpenAmount',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.blurAndSharpen,
  ),

  /// THE colour key: its Key Operation erases every pixel within the
  /// tolerance of the key colour (Key Colors), or gives back what the keys
  /// before it erased of those (Keep Colors) — AE's Linear Color Key
  /// (`CelColorKey`).
  ///
  /// 🗣️I-132-Q2 (유저 2026-10-27): 「하나로 + AE 뜻」. ↩️Two kinds, Delete
  /// Color and Keep Color, the second erasing every pixel the key did NOT
  /// name — AE keeps a colour by keying it twice, all out and then the
  /// colour back.
  ///
  /// 🗣️I-224-Q3 (유저 2026-12-16): 「AE 이름으로」 — named as AE names it in
  /// every language (Adobe's keying effects help, 2026-03-27); AE's plain
  /// Color Key is the Obsolete one, without Keep Colors. ↩️「Color Key」.
  ///
  /// 🗣️I-226-Q5 (유저 2026-12-17): it keys as it is added, as AE's does —
  /// 「넣자마자 선 사라져 보이는거 전혀 문제없음. fx를 넣은 시점에서 유저는 그걸
  /// 인지하고 넣기 때문임」. ↩️An Amount of 0 made a key just added change
  /// nothing (8c777a707, a session's call); its share is the effect
  /// opacity now ([takesEffectOpacity]), whole by default.
  ///
  /// 🗣️fx-color-key-opacity-Q1 (유저 2026-12-18): 「열되 컬러키만 경고로」 —
  /// written as `linearColorKey`, a word 1.0.0 has none for, so 1.0.0 opens
  /// a file this build saves and keeps each key as an effect it cannot read
  /// (its `unread`), said so, where it would read 1.0.0's `colorKey` as
  /// switched off and black. ↩️`colorKey`, the word 1.0.0 wrote — carried
  /// up to this one as it is read (`carryAnicelProjectUp`).
  colorKey(
    'linearColorKey',
    label: 'Linear Color Key',
    parameters: colorKeyParameterSpecs,
    spreadsPixels: false,
    runsOnSourcePixels: true,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.keying,
  ),

  /// AE's Luma Key: the pixels brighter than its Threshold gone, or the
  /// darker ones, or those as bright within its Tolerance, or all but those
  /// (`LightBand`) — the edge of what stays thinned and feathered. It keys
  /// as it is added, as AE's and the colour key do.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names, menu, ranges and first values are AE's.
  lumaKey(
    'lumaKey',
    label: 'Luma Key',
    parameters: [
      EffectParameterSpec.choice(
        id: 'lumaKeyType',
        label: 'Key Type',
        choices: [
          EffectChoice(id: 'keyOutBrighter', label: 'Key Out Brighter'),
          EffectChoice(id: 'keyOutDarker', label: 'Key Out Darker'),
          EffectChoice(id: 'keyOutSimilar', label: 'Key Out Similar'),
          EffectChoice(id: 'keyOutDissimilar', label: 'Key Out Dissimilar'),
        ],
        defaultValue: 1,
      ),
      EffectParameterSpec(
        id: 'lumaThreshold',
        label: 'Threshold',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'lumaTolerance',
        label: 'Tolerance',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'lumaThin',
        label: 'Edge Thin',
        defaultValue: 0,
        minimum: -5,
        maximum: 5,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'lumaFeather',
        label: 'Edge Feather',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
        unit: EffectParameterUnit.pixels,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.keying,
  ),

  /// AE's Unmult by name: a picture lifted off the black or the white it is
  /// laid on — line art scanned on white, a light rendered on black —, each
  /// pixel as opaque as it must be to have come of that (`Unmult`). It lifts
  /// as it is added, off black.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and first values are AE's. ⚠️AE's one level is Black
  /// Level or White Level by its Background Color, 0 or 255 as that is
  /// picked: here each stands with its own, so picking the other moves none.
  unmult(
    'unmult',
    label: 'Unmult',
    parameters: [
      EffectParameterSpec.choice(
        id: 'unmultGround',
        label: 'Background Color',
        choices: [
          EffectChoice(id: 'offBlack', label: 'Black'),
          EffectChoice(id: 'offWhite', label: 'White'),
        ],
      ),
      EffectParameterSpec(
        id: 'unmultBlack',
        label: 'Black Level',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'unmultWhite',
        label: 'White Level',
        defaultValue: 255,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec(
        id: 'unmultSoftness',
        label: 'Softness',
        defaultValue: 255,
        minimum: 0,
        maximum: 1020,
      ),
      EffectParameterSpec.flag(
        id: 'unmultLifts',
        label: 'Remove Color Matting',
        on: true,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.keying,
  ),

  /// The MASK (fx-masks-and-mattes): what of the row's picture shows, by a
  /// shape drawn on the row — AE's masks, its Mask Mode, Inverted, Mask
  /// Feather, Mask Opacity and Mask Expansion under their own names, each
  /// mask an effect of its own with lanes of its own.
  ///
  /// 🗣️(유저 2026-12-17): 「fx에 마스크라는 새 fx 만들어서, 그거 레이어에
  /// 추가하면 마스크fx생겨서, 거기서 작성 타입(폴리곤,사각형,원형 등?)이랑
  /// 작성버튼 누르면 해당 타입대로 마스크 작성」 — its shape is drawn by the
  /// [maskDrawId] command, and till it is the mask cuts nothing
  /// ([LayerEffect.drawn], [ResolvedLayerEffect.isNoOp]). One that is drawn
  /// cuts whatever its values: of no size, or at no opacity, it shows none
  /// of the row.
  ///
  /// 🚨BEFORE EVERY OTHER EFFECT, AND AT THE TOP OF ITS CHAIN
  /// ([standsFirst]): 🗣️fx-masks-and-mattes-Q2 (유저 2026-12-18): 「늘 맨
  /// 앞(AE 와 같게)」 — 「목록에서 맨 위에 붙어 다닌다」.
  mask(
    'mask',
    label: 'Mask',
    parameters: [
      EffectParameterSpec.choice(
        id: maskShapeId,
        label: 'Shape',
        choices: [
          EffectChoice(id: 'rect', label: 'Rectangle'),
          EffectChoice(id: 'ellipse', label: 'Ellipse'),
          EffectChoice(id: 'regularPolygon', label: 'Regular Polygon'),
          EffectChoice(id: 'polygon', label: 'Polygon'),
          EffectChoice(id: 'lasso', label: 'Lasso'),
        ],
      ),
      EffectParameterSpec.command(id: maskDrawId, label: 'Draw'),
      EffectParameterSpec.choice(
        id: maskModeId,
        label: 'Mode',
        choices: [
          EffectChoice(id: 'add', label: 'Add'),
          EffectChoice(id: 'subtract', label: 'Subtract'),
          EffectChoice(id: 'intersect', label: 'Intersect'),
        ],
      ),
      EffectParameterSpec.flag(id: maskInvertedId, label: 'Inverted'),
      EffectParameterSpec.point(id: maskCenterId, label: 'Center'),
      EffectParameterSpec(
        id: maskWidthId,
        label: 'Width',
        defaultValue: 600,
        minimum: 0,
        maximum: 10000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: maskHeightId,
        label: 'Height',
        defaultValue: 400,
        minimum: 0,
        maximum: 10000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        // A hand turns it on the canvas, round and round as it turns a row:
        // a hundred turns is no end one meets.
        id: maskRotationId,
        label: 'Rotation',
        defaultValue: 0,
        minimum: -36000,
        maximum: 36000,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.path(id: maskPathId, label: 'Path'),
      EffectParameterSpec(
        id: maskFeatherId,
        label: 'Mask Feather',
        defaultValue: 0,
        minimum: 0,
        maximum: 1000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: maskOpacityId,
        label: 'Mask Opacity',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: maskExpansionId,
        label: 'Mask Expansion',
        defaultValue: 0,
        minimum: -1000,
        maximum: 1000,
        unit: EffectParameterUnit.pixels,
      ),
    ],
    // It takes pixels away and puts none past what it is handed.
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.keying,
  ),

  /// AE's Matte Choker: the picture shrunk by Choke, or grown where it is
  /// under 0, by as many pixels, as [simpleChoker]'s is; and its corners
  /// rounded and what is small in it closed or lost by Geometric Softness,
  /// the edge left as soft as Gray Level Softness says of that. Again by the
  /// second three, and all of it as often as Iterations says.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and ranges are AE's.
  matteChoker(
    'matteChoker',
    label: 'Matte Choker',
    parameters: [
      EffectParameterSpec(
        id: 'geometricSoftness1',
        label: 'Geometric Softness 1',
        defaultValue: 4,
        minimum: 0,
        maximum: 100,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'choke1',
        label: 'Choke 1',
        defaultValue: 1,
        minimum: -127,
        maximum: 127,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'greyLevelSoftness1',
        label: 'Gray Level Softness 1',
        defaultValue: 10,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'geometricSoftness2',
        label: 'Geometric Softness 2',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'choke2',
        label: 'Choke 2',
        defaultValue: 0,
        minimum: -127,
        maximum: 127,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'greyLevelSoftness2',
        label: 'Gray Level Softness 2',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'iterations',
        label: 'Iterations',
        defaultValue: 1,
        minimum: 1,
        maximum: 100,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.matte,
  ),

  /// AE's Simple Choker: the picture shrunk by Choke Matte, or grown where
  /// it is under 0, by as many pixels (`RoundLaw.spread`).
  ///
  /// ⏳Its View is not here: the matte in white on black in place of the
  /// picture, for looking at while it is set.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and first value are AE's.
  simpleChoker(
    'simpleChoker',
    label: 'Simple Choker',
    parameters: [
      EffectParameterSpec(
        id: 'chokeMatte',
        label: 'Choke Matte',
        defaultValue: 0,
        minimum: -100,
        maximum: 100,
        unit: EffectParameterUnit.pixels,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.matte,
  ),

  /// Fractal Noise: clouds over the picture, as clear as that is — one noise
  /// after another, each finer than the one before by Sub Scaling and as
  /// strong as Sub Influence of it, another cloud little by little as
  /// Evolution turns (`CloudNoise`, which has what each Fractal Type is).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names are AE's but its types', and what it makes the app's
  /// own (effects-made-our-own-way, 유저 2026-12-26: 「공개된식을 기반으로」).
  /// ⚠️So there is no Noise Type — a noise by its slopes has the one run
  /// between its corners — and no Center Subscale, for it is nothing at
  /// every corner and would be so where they all met.
  fractalNoise(
    'fractalNoise',
    label: 'Fractal Noise',
    parameters: [
      EffectParameterSpec.choice(
        id: 'fractalType',
        label: 'Fractal Type',
        choices: [
          EffectChoice(id: 'basic', label: 'Basic'),
          EffectChoice(id: 'turbulent', label: 'Turbulent'),
          EffectChoice(id: 'ridged', label: 'Ridged'),
        ],
      ),
      EffectParameterSpec.flag(id: 'noiseInverted', label: 'Invert'),
      EffectParameterSpec(
        id: 'noiseContrast',
        label: 'Contrast',
        defaultValue: 100,
        minimum: 0,
        maximum: 10000,
      ),
      EffectParameterSpec(
        id: 'noiseBrightness',
        label: 'Brightness',
        defaultValue: 0,
        minimum: -10000,
        maximum: 10000,
      ),
      EffectParameterSpec.choice(
        id: 'noiseOverflow',
        label: 'Overflow',
        choices: _greyOverflows,
      ),
      EffectParameterSpec(
        id: 'noiseRotation',
        label: 'Rotation',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.flag(
        id: 'noiseUniformScaling',
        label: 'Uniform Scaling',
        on: true,
      ),
      EffectParameterSpec(
        id: 'noiseScale',
        label: 'Scale',
        defaultValue: 100,
        minimum: 1,
        maximum: 10000,
      ),
      EffectParameterSpec(
        id: 'noiseScaleWidth',
        label: 'Scale Width',
        defaultValue: 100,
        minimum: 1,
        maximum: 10000,
      ),
      EffectParameterSpec(
        id: 'noiseScaleHeight',
        label: 'Scale Height',
        defaultValue: 100,
        minimum: 1,
        maximum: 10000,
      ),
      EffectParameterSpec.point(
        id: 'turbulenceOffset',
        label: 'Offset Turbulence',
      ),
      EffectParameterSpec.flag(
        id: 'perspectiveOffset',
        label: 'Perspective Offset',
      ),
      EffectParameterSpec(
        id: 'complexity',
        label: 'Complexity',
        defaultValue: 6,
        minimum: 1,
        maximum: 20,
      ),
      EffectParameterSpec(
        id: 'subInfluence',
        label: 'Sub Influence (%)',
        defaultValue: 50,
        minimum: 0,
        maximum: 10000,
      ),
      EffectParameterSpec(
        id: 'subScaling',
        label: 'Sub Scaling',
        defaultValue: 50,
        minimum: 10,
        maximum: 10000,
      ),
      EffectParameterSpec(
        id: 'subRotation',
        label: 'Sub Rotation',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.point(
        id: 'subOffset',
        label: 'Sub Offset',
        restsAt: (x: 0, y: 0),
      ),
      ..._evolutionSpecs,
      _patternOpacitySpec,
      _overBlendSpec,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.noiseAndGrain,
  ),

  /// Median: each colour of a pixel the middle one of the square about it,
  /// Radius pixels either way (`MedianEffect`) — its alpha kept, or made so
  /// too with Operate On Alpha Channel. Its names and ranges are AE's.
  median(
    'median',
    label: 'Median',
    parameters: [
      EffectParameterSpec(
        id: 'medianRadius',
        label: 'Radius',
        defaultValue: 0,
        minimum: 0,
        maximum: 255,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.flag(
        id: 'operateOnAlpha',
        label: 'Operate On Alpha Channel',
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'medianRadius',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.noiseAndGrain,
  ),

  /// AE's Noise by name: each pixel thrown a little lighter or darker by a
  /// number of its own, by its Amount of Noise at the farthest and a little
  /// far oftener than far — each channel by its own with Use Color Noise
  /// (`Grain`, which has why there is no Clipping). Another grain at every
  /// frame its [LayerEffect.basis] reads, as film's is.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and first values are AE's.
  noise(
    'noise',
    label: 'Noise',
    parameters: [
      EffectParameterSpec(
        id: 'noiseAmount',
        label: 'Amount of Noise',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.flag(
        id: 'useColorNoise',
        label: 'Use Color Noise',
        on: true,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'noiseAmount',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.noiseAndGrain,
  ),

  /// AE's Bevel Alpha: the picture's colours lit where it ends towards the
  /// light and darkened where it ends away from it, by Light Intensity at
  /// its edge and by less from there, to none Edge Thickness pixels in
  /// (`PaintedBevel`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and ranges are AE's.
  bevelAlpha(
    'bevelAlpha',
    strength: 'lightIntensity',
    label: 'Bevel Alpha',
    parameters: [
      EffectParameterSpec(
        id: 'edgeThickness',
        label: 'Edge Thickness',
        defaultValue: 2,
        minimum: 0,
        maximum: 200,
        unit: EffectParameterUnit.pixels,
      ),
      ..._bevelLightSpecs,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.perspective,
  ),

  /// AE's Bevel Edges: [bevelAlpha]'s light on the paper's own edges, Edge
  /// Thickness of its shorter side in (`LitRim`).
  bevelEdges(
    'bevelEdges',
    strength: 'lightIntensity',
    label: 'Bevel Edges',
    parameters: [
      EffectParameterSpec(
        id: 'edgeThickness',
        label: 'Edge Thickness',
        defaultValue: 0.1,
        minimum: 0,
        maximum: 0.5,
      ),
      ..._bevelLightSpecs,
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.perspective,
  ),

  /// AE's Drop Shadow: one colour under the picture, fallen Distance pixels
  /// from it along Direction — up at 0, and clockwise — and blurred by
  /// Softness; with Shadow Only, that alone (`DropShadow`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and first values are AE's, its opacity in the
  /// percent AE shows it in.
  dropShadow(
    'dropShadow',
    label: 'Drop Shadow',
    parameters: [
      EffectParameterSpec.color(
        id: 'shadowColor',
        label: 'Shadow Color',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec(
        id: 'shadowOpacity',
        label: 'Opacity',
        defaultValue: 50,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'shadowDirection',
        label: 'Direction',
        defaultValue: 135,
        minimum: -1800,
        maximum: 1800,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'shadowDistance',
        label: 'Distance',
        defaultValue: 5,
        minimum: 0,
        maximum: 4000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'shadowSoftness',
        label: 'Softness',
        defaultValue: 0,
        minimum: 0,
        maximum: 1000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.flag(id: 'shadowOnly', label: 'Shadow Only'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.perspective,
  ),

  /// AE's Radial Shadow: one colour under the picture, thrown from its Light
  /// Source by Projection Distance — how far the picture stands of the way
  /// from where it falls to there, a percent — and blurred by Softness, as
  /// [dropShadow]'s; as Glass Edge, stained by the picture's own colour where
  /// that is half clear, by Color Influence (`PictureCast`,
  /// `PlacedPicture.thrown`).
  ///
  /// ⛔NO RESIZE LAYER: it says whether the shadow ends with After Effects'
  /// layer, and here what is drawn past the paper is drawn. It is handed on
  /// as on (`aeEffectOf`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and ranges are AE's.
  radialShadow(
    'radialShadow',
    label: 'Radial Shadow',
    parameters: [
      EffectParameterSpec.color(
        id: 'shadowColor',
        label: 'Shadow Color',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec(
        id: 'shadowOpacity',
        label: 'Opacity',
        defaultValue: 50,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.point(
        id: 'lightSource',
        label: 'Light Source',
        restsAt: (x: 0.25, y: 0.25),
      ),
      EffectParameterSpec(
        id: 'projectionDistance',
        label: 'Projection Distance',
        defaultValue: 10,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'shadowSoftness',
        label: 'Softness',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.choice(
        id: 'shadowRender',
        label: 'Render',
        choices: [
          EffectChoice(id: 'regularShadow', label: 'Regular'),
          EffectChoice(id: 'glassEdge', label: 'Glass Edge'),
        ],
      ),
      EffectParameterSpec(
        id: 'colorInfluence',
        label: 'Color Influence',
        defaultValue: 100,
        minimum: 0,
        maximum: 200,
      ),
      EffectParameterSpec.flag(id: 'shadowOnly', label: 'Shadow Only'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.perspective,
  ),

  /// AE's Color Emboss by name: the picture's own colours, lit as a surface
  /// that stands as high as the picture is opaque and bright, softened by
  /// Relief (`PaintedRelief`).
  colorEmboss(
    'colorEmboss',
    label: 'Color Emboss',
    parameters: _embossSpecs,
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// AE's Emboss by name: [colorEmboss]' surface, of a middle grey.
  emboss(
    'emboss',
    label: 'Emboss',
    parameters: _embossSpecs,
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// AE's Find Edges by name: a line where the picture changes, as dark as
  /// what lies on either side is unlike to look at, on white — or, inverted,
  /// as light on black (`RoundLaw.edges`).
  findEdges(
    'findEdges',
    label: 'Find Edges',
    parameters: [
      EffectParameterSpec.flag(id: 'invertEdges', label: 'Invert'),
      EffectParameterSpec(
        id: 'edgesBlend',
        label: 'Blend With Original',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// AE's Glow: the bright part of the picture — past Glow Threshold, in
  /// its colours or its alpha as Glow Based On says — blurred by Glow
  /// Radius and laid with the picture, in its own colours or in two, Color A
  /// where the light is whole and round and round to Color B as it fades
  /// (`Glow`).
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — the first of its second bundle. Its names, ranges and first
  /// values are AE's, its threshold and midpoint in the percent AE shows
  /// them in. Left out: Arbitrary Map, a curve kept in a file, and the seven
  /// Glow Operations the app has no blend for (`EffectOperation`).
  glow(
    'glow',
    label: 'Glow',
    parameters: [
      EffectParameterSpec.choice(
        id: 'glowBasedOn',
        label: 'Glow Based On',
        choices: [
          EffectChoice(id: 'alphaChannel', label: 'Alpha Channel'),
          EffectChoice(id: 'colorChannels', label: 'Color Channels'),
        ],
        defaultValue: 1,
      ),
      EffectParameterSpec(
        id: 'glowThreshold',
        label: 'Glow Threshold',
        defaultValue: 60,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'glowRadius',
        label: 'Glow Radius',
        defaultValue: 10,
        minimum: 0,
        maximum: 1000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'glowIntensity',
        label: 'Glow Intensity',
        defaultValue: 1,
        minimum: 0,
        maximum: 255,
      ),
      EffectParameterSpec.choice(
        id: 'compositeOriginal',
        label: 'Composite Original',
        choices: [
          EffectChoice(id: 'onTop', label: 'On Top'),
          EffectChoice(id: 'behind', label: 'Behind'),
          EffectChoice(id: 'none', label: 'None'),
        ],
        defaultValue: 1,
      ),
      EffectParameterSpec.choice(
        id: 'glowOperation',
        label: 'Glow Operation',
        choices: effectOperations,
        defaultValue: 2,
      ),
      EffectParameterSpec.choice(
        id: 'glowColors',
        label: 'Glow Colors',
        choices: [
          EffectChoice(id: 'originalColors', label: 'Original Colors'),
          EffectChoice(id: 'abColors', label: 'A & B Colors'),
        ],
      ),
      EffectParameterSpec.choice(
        id: 'colorLooping',
        label: 'Color Looping',
        choices: [
          EffectChoice(id: 'sawtoothAB', label: 'Sawtooth A>B'),
          EffectChoice(id: 'sawtoothBA', label: 'Sawtooth B>A'),
          EffectChoice(id: 'triangleABA', label: 'Triangle A>B>A'),
          EffectChoice(id: 'triangleBAB', label: 'Triangle B>A>B'),
        ],
        defaultValue: 2,
      ),
      EffectParameterSpec(
        id: 'colorLoops',
        label: 'Color Loops',
        defaultValue: 1,
        minimum: 1,
        maximum: 127,
      ),
      EffectParameterSpec(
        id: 'colorPhase',
        label: 'Color Phase',
        defaultValue: 0,
        minimum: -1800,
        maximum: 1800,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'glowMidpoint',
        label: 'A & B Midpoint',
        defaultValue: 50,
        minimum: 1,
        maximum: 99,
      ),
      EffectParameterSpec.color(
        id: 'glowColorA',
        label: 'Color A',
        defaultValue: LayerColor.white,
      ),
      EffectParameterSpec.color(
        id: 'glowColorB',
        label: 'Color B',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec.choice(
        id: 'glowDimensions',
        label: 'Glow Dimensions',
        choices: _blurWays,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// Halftone: the picture as a screen of dots, larger where it is dark
  /// (`Halftone`) — in one colour, a screentone, in its own colours, or as a
  /// press lays cyan, magenta and yellow over one another. What is clear stays
  /// so.
  ///
  /// 🗣️the-fx-system-grows-with-its-users-Q4 (유저 2026-12-29): 「추천대로하고
  /// 점차 늘림」. After Effects has none but a plugin's.
  halftone(
    'halftone',
    label: 'Halftone',
    parameters: [
      EffectParameterSpec.choice(
        id: 'halftoneShape',
        label: 'Shape',
        choices: [
          EffectChoice(id: 'dots', label: 'Dots'),
          EffectChoice(id: 'diamonds', label: 'Diamonds'),
          EffectChoice(id: 'lines', label: 'Lines'),
        ],
      ),
      EffectParameterSpec(
        id: 'halftoneSize',
        label: 'Size',
        defaultValue: 12,
        minimum: 2,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'halftoneAngle',
        label: 'Angle',
        defaultValue: 45,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.point(id: 'halftoneOffset', label: 'Offset'),
      EffectParameterSpec.choice(
        id: 'halftoneInk',
        label: 'Ink',
        choices: [
          EffectChoice(id: 'oneColor', label: 'One Color'),
          EffectChoice(id: 'pictureColors', label: 'Picture Colors'),
          EffectChoice(id: 'cyanMagentaYellow', label: 'CMY'),
        ],
      ),
      EffectParameterSpec.color(
        id: 'dotColor',
        label: 'Color',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec.color(
        id: 'groundColor',
        label: 'Background Color',
        defaultValue: 0xFFFFFFFF,
      ),
      EffectParameterSpec(
        id: 'groundOpacity',
        label: 'Background Opacity',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// AE's Mosaic: the paper cut into blocks alike, each one colour — the
  /// mean of what lies in it, or, by its Sharp Colors, its middle pixel's
  /// (`MosaicEffect`).
  mosaic(
    'mosaic',
    label: 'Mosaic',
    parameters: [
      EffectParameterSpec(
        id: 'horizontalBlocks',
        label: 'Horizontal Blocks',
        defaultValue: 10,
        minimum: 1,
        maximum: 4000,
      ),
      EffectParameterSpec(
        id: 'verticalBlocks',
        label: 'Vertical Blocks',
        defaultValue: 10,
        minimum: 1,
        maximum: 4000,
      ),
      EffectParameterSpec.flag(id: 'sharpColors', label: 'Sharp Colors'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// AE's Motion Tile: the paper's picture laid over and over, smaller
  /// (`TiledWall`), over as much as its Output Width and Height — of the
  /// paper's — say, and nothing past that. By its Phase every other column
  /// lies that much further down, or every other row to the right.
  motionTile(
    'motionTile',
    label: 'Motion Tile',
    parameters: [
      EffectParameterSpec.point(id: 'tileCenter', label: 'Tile Center'),
      EffectParameterSpec(
        id: 'tileWidth',
        label: 'Tile Width',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'tileHeight',
        label: 'Tile Height',
        defaultValue: 100,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec(
        id: 'tileOutputWidth',
        label: 'Output Width',
        defaultValue: 100,
        minimum: 0,
        maximum: 30000,
      ),
      EffectParameterSpec(
        id: 'tileOutputHeight',
        label: 'Output Height',
        defaultValue: 100,
        minimum: 0,
        maximum: 30000,
      ),
      EffectParameterSpec.flag(id: 'tileMirrors', label: 'Mirror Edges'),
      EffectParameterSpec(
        id: 'tilePhase',
        label: 'Phase',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.flag(
        id: 'tilePhaseAcross',
        label: 'Horizontal Phase Shift',
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// AE's Posterize: each channel cut to so many levels, black and white
  /// among them (`ColorSteps.posterize`). Seven as it is added, as AE's.
  posterize(
    'posterize',
    label: 'Posterize',
    parameters: [
      EffectParameterSpec(
        id: 'posterizeLevel',
        label: 'Level',
        defaultValue: 7,
        minimum: 2,
        maximum: 255,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// Roughen Edges: the picture eaten into from its edges, as far as Border
  /// at the most and as clouds say — how Edge Type has it (`RoughEdge`,
  /// `RoughKind`) —, all of Border where Fractal Influence is none; what is
  /// gone of the kinds of a colour that of Edge Color. The clouds lie by
  /// Offset, a quarter as large as fx Fractal Noise's at the same Scale, and
  /// ten times as wide or as high at the ends of Stretch.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」. Its names and ranges are AE's, and what it makes the app's own
  /// (effects-made-our-own-way, 유저 2026-12-26: 「공개된식을 기반으로」).
  roughenEdges(
    'roughenEdges',
    label: 'Roughen Edges',
    parameters: [
      EffectParameterSpec.choice(
        id: 'edgeType',
        label: 'Edge Type',
        choices: [
          EffectChoice(id: 'roughen', label: 'Roughen'),
          EffectChoice(id: 'roughenColor', label: 'Roughen Color'),
          EffectChoice(id: 'cut', label: 'Cut'),
          EffectChoice(id: 'spiky', label: 'Spiky'),
          EffectChoice(id: 'rusty', label: 'Rusty'),
          EffectChoice(id: 'rustyColor', label: 'Rusty Color'),
          EffectChoice(id: 'photocopy', label: 'Photocopy'),
          EffectChoice(id: 'photocopyColor', label: 'Photocopy Color'),
        ],
      ),
      EffectParameterSpec.color(
        id: 'edgeColor',
        label: 'Edge Color',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec(
        id: 'edgeBorder',
        label: 'Border',
        defaultValue: 8,
        minimum: 0,
        maximum: 500,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'edgeSharpness',
        label: 'Edge Sharpness',
        defaultValue: 1,
        minimum: 0,
        maximum: 10,
      ),
      EffectParameterSpec(
        id: 'fractalInfluence',
        label: 'Fractal Influence',
        defaultValue: 1,
        minimum: 0,
        maximum: 1,
      ),
      EffectParameterSpec(
        id: 'edgeScale',
        label: 'Scale',
        defaultValue: 100,
        minimum: 10,
        maximum: 1000,
      ),
      EffectParameterSpec(
        id: 'edgeStretch',
        label: 'Stretch Width or Height',
        defaultValue: 0,
        minimum: -100,
        maximum: 100,
      ),
      EffectParameterSpec.point(
        id: 'turbulenceOffset',
        label: 'Offset (Turbulence)',
      ),
      EffectParameterSpec(
        id: 'complexity',
        label: 'Complexity',
        defaultValue: 2,
        minimum: 1,
        maximum: 10,
      ),
      ..._evolutionSpecs,
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'edgeBorder',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// Texturize: the picture lit as though it lay on another row's
  /// (`TexturedByARow`), its names, ranges and first values AE's. Left out:
  /// Texture Placement, as every row here is of one paper.
  texturize(
    'texturize',
    label: 'Texturize',
    parameters: [
      EffectParameterSpec.layer(id: 'textureLayer', label: 'Texture Layer'),
      EffectParameterSpec(
        id: 'lightDirection',
        label: 'Light Direction',
        defaultValue: 135,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'textureContrast',
        label: 'Texture Contrast',
        defaultValue: 1,
        minimum: 0,
        maximum: 2,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'textureContrast',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// AE's Threshold: white where a pixel is brighter than its Level, of a
  /// byte's 255 as [levels]' are, and black elsewhere
  /// (`ColorSteps.threshold`). Half as it is added, as AE's.
  threshold(
    'threshold',
    label: 'Threshold',
    parameters: [
      EffectParameterSpec(
        id: 'thresholdLevel',
        label: 'Level',
        defaultValue: 127.5,
        minimum: 0,
        maximum: 255,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// Vignette: the picture in Color away from an ellipse, the more the
  /// farther — dark towards its corners as it is added, so that what stands
  /// in the middle is looked at (`LaidPattern.beside`). Width and Height are
  /// how large the ellipse is of the paper, where the colour is half of what
  /// it comes to; Feather how far on either side it goes from none to all,
  /// a hundred to half the paper's shorter side.
  ///
  /// 📐No lens's own falling off, which goes by the fourth power of a cosine
  /// and has one shape: the colour is laid as a soft circle's is, by the one
  /// softness of the app — so it may be of any size, colour and blend.
  ///
  /// 🗣️the-fx-system-grows-with-its-users (유저 2026-12-29, 1.0.2 의 새
  /// 이펙트들을 놓고): 「전부 넣고 낸다」.
  vignette(
    'vignette',
    label: 'Vignette',
    parameters: [
      EffectParameterSpec.point(id: 'vignetteCenter', label: 'Center'),
      EffectParameterSpec(
        id: 'vignetteWidth',
        label: 'Width',
        defaultValue: 100,
        minimum: 0,
        maximum: 1000,
      ),
      EffectParameterSpec(
        id: 'vignetteHeight',
        label: 'Height',
        defaultValue: 100,
        minimum: 0,
        maximum: 1000,
      ),
      EffectParameterSpec(
        id: 'vignetteFeather',
        label: 'Feather',
        defaultValue: 100,
        minimum: 0,
        maximum: 200,
      ),
      EffectParameterSpec.color(
        id: 'patternColor',
        label: 'Color',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec(
        id: 'patternOpacity',
        label: 'Opacity',
        defaultValue: 50,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.choice(
        id: 'patternBlend',
        label: 'Blending Mode',
        choices: effectOperations,
        // Multiply: it darkens what is drawn, and lies on no clear paper.
        defaultValue: 3,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.stylize,
  ),

  /// Gradient Wipe: the picture gone where another row's is dark first, and
  /// last where it is bright (`MattedByARow.wipe`). Its names and first
  /// values are AE's. Left out: how AE lays a gradient of another size, as
  /// Displacement Map's map.
  gradientWipe(
    'gradientWipe',
    label: 'Gradient Wipe',
    parameters: [
      _wipeCompletionSpec,
      EffectParameterSpec(
        id: 'wipeSoftness',
        label: 'Transition Softness',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
      EffectParameterSpec.layer(id: 'gradientLayer', label: 'Gradient Layer'),
      EffectParameterSpec.flag(id: 'invertGradient', label: 'Invert Gradient'),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'wipeCompletion',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.transition,
  ),

  /// AE's Iris Wipe: a star of nothing opened in the picture
  /// (`WipeShape.star`), its corners half as many as its points — half of
  /// those lie between two corners, After Effects' own count.
  ///
  /// 🗣️the-fx-list-grows-on-its-laid-floor (유저 2026-12-22): 「최대한
  /// 늘린다」 — AE's Transition effects but for Card Wipe, which takes another
  /// layer for its back, and Block Dissolve; names, ranges and first values
  /// are AE's, a feather's range as far as a box blur reaches.
  irisWipe(
    'irisWipe',
    label: 'Iris Wipe',
    parameters: [
      EffectParameterSpec.point(id: 'irisCenter', label: 'Iris Center'),
      EffectParameterSpec(
        id: 'irisPoints',
        label: 'Iris Points',
        defaultValue: 6,
        minimum: 6,
        maximum: 32,
      ),
      EffectParameterSpec(
        id: 'irisOuter',
        label: 'Outer Radius',
        defaultValue: 0,
        minimum: 0,
        maximum: 2000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec.flag(id: 'irisUsesInner', label: 'Use Inner Radius'),
      EffectParameterSpec(
        id: 'irisInner',
        label: 'Inner Radius',
        defaultValue: 0,
        minimum: 0,
        maximum: 2000,
        unit: EffectParameterUnit.pixels,
      ),
      EffectParameterSpec(
        id: 'irisTurn',
        label: 'Rotation',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'irisFeather',
        label: 'Feather',
        defaultValue: 0,
        minimum: 0,
        maximum: 1000,
        unit: EffectParameterUnit.pixels,
      ),
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.transition,
  ),

  /// AE's Linear Wipe: the picture gone behind a line that crosses it
  /// (`WipeShape.line`).
  linearWipe(
    'linearWipe',
    label: 'Linear Wipe',
    parameters: [
      _wipeCompletionSpec,
      EffectParameterSpec(
        id: 'wipeAngle',
        label: 'Wipe Angle',
        defaultValue: 90,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      _wipeFeatherSpec,
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'wipeCompletion',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.transition,
  ),

  /// AE's Radial Wipe: the picture gone behind a hand that goes round it
  /// (`WipeShape.sector`).
  radialWipe(
    'radialWipe',
    label: 'Radial Wipe',
    parameters: [
      _wipeCompletionSpec,
      EffectParameterSpec(
        id: 'wipeStart',
        label: 'Start Angle',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec.point(id: 'wipeCenter', label: 'Wipe Center'),
      EffectParameterSpec.choice(
        id: 'wipeWay',
        label: 'Wipe',
        choices: [
          EffectChoice(id: 'clockwise', label: 'Clockwise'),
          EffectChoice(id: 'counterclockwise', label: 'Counterclockwise'),
          EffectChoice(id: 'both', label: 'Both'),
        ],
      ),
      _wipeFeatherSpec,
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'wipeCompletion',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.transition,
  ),

  /// AE's Venetian Blinds: the picture gone a stripe at a time, all at once
  /// (`WipeShape.stripes`).
  venetianBlinds(
    'venetianBlinds',
    label: 'Venetian Blinds',
    parameters: [
      _wipeCompletionSpec,
      EffectParameterSpec(
        id: 'blindsDirection',
        label: 'Direction',
        defaultValue: 0,
        minimum: -3600,
        maximum: 3600,
        unit: EffectParameterUnit.degrees,
      ),
      EffectParameterSpec(
        id: 'blindsWidth',
        label: 'Width',
        defaultValue: 20,
        minimum: 1,
        maximum: 32000,
        unit: EffectParameterUnit.pixels,
      ),
      _wipeFeatherSpec,
    ],
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    strength: 'wipeCompletion',
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: EffectCategory.transition,
  ),

  /// The CEL NUMBER (I-65): the row's name and its drawing's, in letters
  /// laid over the row's picture — 「A1」 — where [LayerEffect.stand] puts
  /// them ([drawsItsOwnPicture]).
  ///
  /// 🗣️유저 08-07: 「종이에 매번 셀번호 적는 게 귀찮아서 … 납품 셀에도 셀번호
  /// 적는 거야. 그래서 fx 로 하는 거고」 · 「체인 위치 고정 반대 — 블러 걸고
  /// 싶은 상황을 막는 제한」: a link of the chain like any other, so what
  /// follows it reads the letters too. 10-24 (I-65-Q1 a): 「레이어 이름 + 셀
  /// 번호(A1) — 이름 없는 그림은 A●」 — the mark the unnamed head wears,
  /// picked in Preferences ▸ Display since F-489 (● to begin with).
  /// ↩️「A○」 from F-469 (기본마크 = 마크1) to F-489.
  celNumber(
    'celNumber',
    label: 'Cel Number',
    // Where the letters stand and how big is the effect's
    // [LayerEffect.stand], not parameters.
    parameters: [
      // 🗣️F-477 (유저 2026-10-26): 「se행의 이름표fx의 이름 잉크같은것처럼
      // 색 컬러팝오버로 고르는거 그대로 사용하라고. 쓸데없이 빨강파랑초록
      // 나누지말고」 — ONE colour lane, unkeyed the text tool's own black
      // (`TextLetterStyle.color`). ↩️Three number lanes, Red · Green · Blue
      // — the colour keys' shape, which I-65-Q1's 「색 키 고르는것」 was read
      // as; nobody asked for it. ↩️Then `LayerEffect.ink`, a lane beside
      // the parameters, until the colour key's colour was one too
      // (I-132-Q10): one kind of lane now, keyed in [LayerEffect.colors].
      EffectParameterSpec.color(
        id: 'ink',
        label: 'Ink',
        defaultValue: 0xFF000000,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: true,
    isBasic: true,
    staysOnItsRow: true,
    addedByItsKind: true,
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: EffectCategory.text,
  ),

  /// The EQUALIZER (board audio-fx-grows-like-the-pros ③): a sound row's
  /// lows and highs — a low cut, a high cut and a shelf each way, the
  /// shelves turning at [equalizerLowShelfHz] and [equalizerHighShelfHz] —
  /// baked into the row's sound a span at a time (`FilteredSpan`), never
  /// into its picture ([filtersSound]).
  ///
  /// 🗣️Q2 (유저 2026-11-17): 「시안 3 · 시안 1 + 성격 프리셋」 — the
  /// lanes drawn in design 1: ローカット (Hz) · ハイカット (Hz) · 低域 (dB) ·
  /// 高域 (dB). A cut at its end of the range is no cut (`AudioEqualizer`
  /// leaves out a corner at 0 Hz or past half the rate), so the effect
  /// just added changes nothing until a value is touched.
  equalizer(
    'equalizer',
    label: 'Equalizer',
    parameters: [
      EffectParameterSpec(
        id: 'lowCut',
        label: 'Low Cut',
        defaultValue: 0,
        minimum: 0,
        maximum: 1000,
        unit: EffectParameterUnit.hertz,
      ),
      EffectParameterSpec(
        id: 'highCut',
        label: 'High Cut',
        defaultValue: equalizerHighCutTop,
        minimum: 1000,
        maximum: equalizerHighCutTop,
        unit: EffectParameterUnit.hertz,
      ),
      EffectParameterSpec(
        id: 'lowGain',
        label: 'Low',
        defaultValue: 0,
        minimum: -24,
        maximum: 24,
        unit: EffectParameterUnit.decibels,
      ),
      EffectParameterSpec(
        id: 'highGain',
        label: 'High',
        defaultValue: 0,
        minimum: -24,
        maximum: 24,
        unit: EffectParameterUnit.decibels,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: true,
    category: null,
  ),

  /// The COMPRESSOR (board audio-fx-second-effect-and-presets ①): what
  /// rises over its Threshold is turned down by its Ratio, following the
  /// level with its Attack and letting go with its Release, and the whole
  /// raised by its Makeup — baked into the row's sound a span at a time
  /// (`FilteredSpan`), never into its picture ([filtersSound]).
  ///
  /// 🗣️Q2 (유저 2026-11-17): 「시안 3 · 시안 1 + 성격 프리셋」 — the
  /// menu's second, コンプレッサー. The design drew its head row alone:
  /// the five knobs and their ranges are my choice from a general guide
  /// to a compressor's knobs (board line 11-18 06:14), changed if the
  /// user says so. Its Ratio starts at 1, so the effect just added
  /// changes nothing until a value is touched, as every kind of the
  /// app's own that has such a value ([changesNothingAtItsDefaults]).
  compressor(
    'compressor',
    label: 'Compressor',
    parameters: [
      EffectParameterSpec(
        id: 'threshold',
        label: 'Threshold',
        defaultValue: -20,
        minimum: -60,
        maximum: 0,
        unit: EffectParameterUnit.decibels,
      ),
      EffectParameterSpec(
        id: 'ratio',
        label: 'Ratio',
        defaultValue: 1,
        minimum: 1,
        maximum: 20,
        unit: EffectParameterUnit.ratio,
      ),
      EffectParameterSpec(
        id: 'attack',
        label: 'Attack',
        defaultValue: 10,
        minimum: 0,
        maximum: 200,
        unit: EffectParameterUnit.milliseconds,
      ),
      EffectParameterSpec(
        id: 'release',
        label: 'Release',
        defaultValue: 100,
        minimum: 5,
        maximum: 2000,
        unit: EffectParameterUnit.milliseconds,
      ),
      EffectParameterSpec(
        id: 'makeup',
        label: 'Makeup',
        defaultValue: 0,
        minimum: 0,
        maximum: 24,
        unit: EffectParameterUnit.decibels,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: true,
    category: null,
  ),

  /// The NOISE REMOVAL (board audio-fx-second-effect-and-presets, Q1 = 1):
  /// the take's RNNoise over the row's sound, its Amount the share of the
  /// cleaned sound heard over the sound as it was — baked into the row's
  /// sound a span at a time (`FilteredSpan`), never into its picture
  /// ([filtersSound]), late by nothing (native/audio_mix denoiser.rs).
  ///
  /// 🗣️Q1 (유저 2026-11-18): 「둘로 시작 — ノイズ除去 는 다음 라운드에 효과로
  /// 지어 セリフ 에 더한다」 — the menu's next, after コンプレッサー (design 1).
  /// The design drew its head row alone: one Amount, 0 to 100, is my
  /// choice, after the noise reductions that go by one (board line 11-18
  /// 20:2x), changed if the user says so. It starts at 0, so the effect
  /// just added changes nothing ([changesNothingAtItsDefaults]).
  noiseRemoval(
    'noiseRemoval',
    label: 'Noise removal',
    parameters: [
      EffectParameterSpec(
        id: 'amount',
        label: 'Amount',
        defaultValue: 0,
        minimum: 0,
        maximum: 100,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: true,
    changesNothingAtItsDefaults: true,
    filtersSound: true,
    category: null,
  ),

  /// A plugin's effect: its parameters, the words they go by and what it
  /// does to the pixels are the plugin's ([LayerEffect.plugin],
  /// the fx SDK's README) — ONE kind for every plugin, told apart by the
  /// description it keeps, so a plugin's lanes, keys and values are the
  /// app's own code (🗣️I-132-Q29).
  ///
  /// 🗣️I-132 (유저 2026-10-26): 「fx는 ae처럼 플러그인화. 즉 유저가
  /// 커스텀해서 fx추가할수있게」.
  plugin(
    'plugin',
    label: 'Plugin',
    parameters: [],
    // How far past its input it reads and draws is the plugin's to say
    // (`anicel_reach`): a chain makes room for it as for a blur.
    spreadsPixels: true,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    // Added as one of the plugins this device has, never as the kind alone.
    addedByItsKind: false,
    // Its defaults are the plugin's to mean — an inversion changes every
    // pixel at its first value.
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: null,
  ),

  /// A row's LAYER COLOUR ([LayerColor]) as the composite lays it: black in
  /// its main colour, white in its sub, what lies between in their mix.
  ///
  /// ⛔NO LINK OF A CHAIN. The colour is the row's own, kept in
  /// `Layer.layerColor` beside its blend — never added, never in a file as
  /// an effect ([fromJson] passes over the word), in no lane. It is a kind
  /// so that what is laid after a row's chain — its colour's matrix — is
  /// carried, signed, cached and picked by what carries the chain
  /// ([layerColorStep]), on every route at once. So the columns that ask
  /// after a link's making are asked of none of these.
  layerColor(
    'layerColor',
    label: 'Layer Color',
    parameters: [
      EffectParameterSpec.color(
        id: 'layerColorMain',
        label: 'Layer Color',
        defaultValue: 0xFF000000,
      ),
      EffectParameterSpec.color(
        id: 'layerColorSub',
        label: 'Sub Color',
        defaultValue: LayerColor.white,
      ),
    ],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: true,
    staysOnItsRow: true,
    addedByItsKind: false,
    // Black and white at their own colours still take the hue out of the
    // rest.
    changesNothingAtItsDefaults: false,
    filtersSound: false,
    category: null,
  ),

  /// A FOLDER of the chain: what stands under it by [LayerEffect.folderId],
  /// on while it is — a layer's folder over again ([LayerKind.folder]), of
  /// effects. It declares no parameter and draws nothing of its own.
  ///
  /// 🗣️the-fx-system-grows-with-its-users-Q3 (유저 2026-12-29): an effect
  /// has a name of its own ([LayerEffect.name]) and stands with others under
  /// one. ⛔Never in a row's order of layers, and no layer in it (-Q6).
  folder(
    'folder',
    label: 'Folder',
    parameters: [],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: false,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: null,
  ),

  /// An effect of a kind this build has no word for — one a newer Anicel
  /// wrote, or a plugin's whose description it cannot read whole — kept as
  /// the file wrote it ([LayerEffect.unread]). It declares
  /// no parameter and changes nothing, so every sample of it is a no-op the
  /// resolver drops ([ResolvedLayerEffect.isNoOp]): it draws nothing, and
  /// its lane stands greyed with its warning lit, as a plugin's this device
  /// has not does (🗣️유저 12-10, card
  /// files-open-across-versions-from-the-public-release -Q3).
  ///
  /// ⛔Never read from a file nor written to one by this word: [fromJson]
  /// passes over it, and [LayerEffect.toJson] writes what the file said.
  unread(
    '',
    label: 'Unread',
    parameters: [],
    spreadsPixels: false,
    runsOnSourcePixels: false,
    drawsItsOwnPicture: false,
    isBasic: false,
    staysOnItsRow: false,
    addedByItsKind: false,
    changesNothingAtItsDefaults: true,
    filtersSound: false,
    category: null,
  );

  const EffectKind(
    this.jsonValue, {
    required this.label,
    required this.parameters,
    required this.spreadsPixels,
    required this.runsOnSourcePixels,
    required this.drawsItsOwnPicture,
    required this.isBasic,
    required this.staysOnItsRow,
    required this.addedByItsKind,
    required this.changesNothingAtItsDefaults,
    required this.filtersSound,
    required this.category,
    this.strength,
  });

  final String jsonValue;

  /// The parameter at whose zero this kind changes no pixel, whatever its
  /// others say — a blur of no length, whichever way it points — null for a
  /// kind that has none. A sample there is a no-op
  /// ([ResolvedLayerEffect.isNoOp]), dropped by the resolver, so nothing
  /// downstream pays for it: no step, no buffer grown past its input, no
  /// row read.
  final String? strength;

  /// The English menu/lane label — the vocabulary artists already read in
  /// AE and Photoshop.
  ///
  /// Japanese followed Clip Studio's terms (user rule 07-22: ja localized
  /// first; every other language keeps the shared English vocabulary artists
  /// already read — the exact rule the blend names followed). ↩️Every
  /// language has its own words now (유저 2026-09-15,
  /// blend-mode-names-language-Q1: 「블렌드 모드도 모든 언어로 번역」, which
  /// reversed that rule for every name a model carries), keyed by
  /// [jsonValue] in the string tables — `EffectKindWords` in
  /// `ui/text/model_vocabulary.dart`, which a model cannot import.
  final String label;

  /// The kind's parameters, in the order the lanes show them. The specs ARE
  /// the schema — the lane UI, the value parser, the JSON round-trip and the
  /// resolver all read this list instead of repeating a switch per effect.
  final List<EffectParameterSpec> parameters;

  /// Whether this kind SPREADS pixels outside their own coverage — the
  /// question the composite asks before deciding a folder must buffer, and
  /// the reason a blur can never be folded into a member's own draw.
  final bool spreadsPixels;

  /// Whether this kind is computed over the SOURCE pixels — the cel's own
  /// tile bytes, before anything is drawn — rather than over what the
  /// composite has already painted.
  ///
  /// 🚨THIS IS A SPLIT POINT, NOT A GATE. A threshold comparison has no
  /// colour-matrix form, so a colour key at the HEAD of a chain runs over
  /// the cel's own straight bytes — the engine's row keys, by one set of
  /// tables with the destructive button's — which is what keeps the two in
  /// exact agreement. ↩️Or the CPU's pass where a plugin followed it, until
  /// the plugin was a step of the chain
  /// (float-warp-resamples-in-the-c-engine (2), 2026-11-11).
  ///
  /// ⛔IT NO LONGER DECIDES WHERE A KIND MAY BE OFFERED. A gate called
  /// `effectKindsFor` used to hide these kinds wherever the input was not
  /// cel bytes; a folder keys the picture it composed now, through a
  /// fragment shader proven identical to this pass. `celSourceKeys` reads
  /// this to find the leading run and nothing else does.
  final bool runsOnSourcePixels;

  /// Whether this kind DRAWS a picture of its own over the row's — the cel
  /// number's letters — rather than filtering the picture it is handed. Such
  /// a link is never a no-op ([ResolvedLayerEffect.isNoOp]: the letters are
  /// what it does), splits the chain where it stands (`celNumberedRow`) and
  /// stands where its [LayerEffect.stand] puts it.
  ///
  /// ⚠️Only a row whose drawings carry cel numbers takes one — the letters
  /// print that number (`LayerKind.numbersItsDrawings`: the same fact the
  /// auto naming reads, the kinds whose drawings are named by number).
  final bool drawsItsOwnPicture;

  /// Whether an output that keeps only the BASIC fx keeps this kind
  /// (`ExportLayerFx.basic`, `layerAsOutput`).
  ///
  /// 🗣️I-65-Q3 (유저 2026-10-25): 「기본만 켬은 지금까지 말햇던 셀번호나
  /// 참조fx같은것만 키고 트랜스폼 포함해서 나머지 끄는것」. The reference fx is
  /// the row's, not a link of this chain ([Layer.mediaReference]).
  final bool isBasic;

  /// Whether only the row that carries this link wears it — an attach row
  /// wears its base's chain short of it (`chainWornBy`).
  ///
  /// 🗣️I-65-Q4 (유저 2026-10-25): 「fx 를 단 행만 적는다 — 어태치는 번호 없이
  /// 나머지 fx 만 입는다」.
  final bool staysOnItsRow;

  /// Whether the kind ALONE is added — an entry of the Fx list and an action
  /// of its own. A plugin's effect is added as one of the plugins this
  /// device has (I-132), its description with it.
  final bool addedByItsKind;

  /// Whether a sample at its parameters' defaults changes no pixel — every
  /// kind of the app's own is built so («an effect you just added must
  /// change nothing until you touch a value», [LayerEffect.defaults]) but
  /// the cel number, whose letters are what it does, the colour key, the
  /// tint, the fill, the black & white, the photo filter, the invert, the
  /// threshold, the posterize, the gradient ramp, the beam, the ellipse, the
  /// solid, the bulge, the matte choker, the two bevels, the two shadows, the
  /// two embosses, the edge finder, the mosaic and the glow,
  /// which do as they are added what AE's do, the mask, which cuts by its
  /// shape once one is drawn, and a plugin's, whose defaults are the
  /// plugin's to mean ([ResolvedLayerEffect.isNoOp]).
  final bool changesNothingAtItsDefaults;

  /// Whether this kind filters the row's SOUND, not its picture — a sound
  /// row's only kind (`LayerKind.playsSound`), and no other row's: the
  /// rows a kind is offered on are the rows that answer this the same
  /// (`canAddEffectToActiveLayer`). Its sample changes no pixel
  /// ([ResolvedLayerEffect.isNoOp]), so no picture's chain runs it.
  ///
  /// 🗣️audio-fx-grows-like-the-pros Q3 (유저 2026-11-17): 「s행은 그냥
  /// 영상fx안붙게? 오디오fx만 기본으로」 — and no picture row takes a sound's.
  final bool filtersSound;

  /// The category of After Effects' Effect menu this kind stands in — the
  /// Fx list's 映像 level lists a row a category, and a category its kinds
  /// ([EffectCategory]). Null for a kind no category holds: a sound's (the
  /// 音声 level lists them as they are, as AE's Audio lists its own), a
  /// plugin's (a level of its own) and the unread.
  ///
  /// 🗣️I-224-Q1 (유저 2026-12-16): 「리스트안 리스트식으로 ae처럼 … 영상항목에서
  /// 블러나 색 조정이나 이런식으로 ae 기반/이름따라서 항목화」. Each kind stands
  /// where AE keeps the effect it is (Adobe's effect list, read 2026-12-16)
  /// — the colour key in Keying, being AE's Linear Color Key. The cel
  /// number is no effect of AE's: it stands in Text, beside AE's Timecode,
  /// the one effect there that letters a layer — 🗣️I-224-Q2 (유저
  /// 2026-12-16): 「テキスト 분류」.
  final EffectCategory? category;

  /// Whether it runs before every other kind of its chain, wherever it is
  /// put, and so stands before them in the list ([effectsInTheirOrder]) —
  /// a mask's, AE's own order: masks, then effects, then the transform.
  ///
  /// 🗣️fx-masks-and-mattes-Q2 (유저 2026-12-18): 「늘 맨 앞(AE 와 같게)」.
  bool get standsFirst => this == mask;

  /// Whether other effects of its chain stand under it
  /// ([LayerEffect.folderId]) — as [LayerKind.groupsLayers] says of a row.
  bool get groupsEffects => this == folder;

  /// Whether the chain of a row that [playsSound] (`LayerKind.playsSound`)
  /// takes this kind — a sound's filter on a sound's row, a picture's on a
  /// picture's, never across ([filtersSound]). Every gate an add passes
  /// asks it (`canAddEffect`). A folder's holds what its row's does.
  bool isTakenByARow({required bool playsSound}) =>
      groupsEffects || filtersSound == playsSound;

  /// Whether an effect of this kind lays what it makes over what it was
  /// handed at a share of its own, its last parameter
  /// ([effectOpacitySpec]) — AE's Compositing Options ▸ Effect Opacity.
  ///
  /// 🗣️I-226-Q1 (유저 2026-12-16): 「공통 바닥부터」 — one mix for every
  /// effect, the chain's (`Op::Mix`, I-226 ②). The colour key's is folded
  /// into its one pass over the cel's pixels (`CelColorKey.amount`): its
  /// Amount was that share by another name, and became it as I-226-Q5 was
  /// answered (유저 2026-12-17). 🚧Two take it later, each its own piece of
  /// I-226 ②: a plug-in's step puts a picture the chain's run did not make,
  /// so what it was handed is its read's; a cel number's letters are a
  /// picture of their own laid over the row (`celNumberedRow`). A sound's
  /// filter and an unread kind lay no picture.
  bool get takesEffectOpacity => switch (this) {
    brightnessContrast || hueSaturation || tint || fill => true,
    changeColor || changeToColor || channelMixer || leaveColor => true,
    arithmetic || curves || gradientMap => true,
    levels || exposure || gammaPedestalGain || tritone => true,
    colorBalance || colorBalanceHls || invert || gradientRamp => true,
    beam || ellipse || solidComposite || selectiveColor => true,
    cellPattern || checkerboard || grid || circle || fourColorGradient => true,
    focusLines || speedLines => true,
    posterize || shiftChannels || threshold || unmult || vignette => true,
    displacementMap || gradientWipe || setMatte || texturize => true,
    blackAndWhite || photoFilter || vibrance || roughenEdges => true,
    blur || directionalBlur || radialBlur || fastBoxBlur => true,
    channelBlur || compoundBlur || unsharpMask => true,
    cameraLensBlur || sharpen || colorEmboss || emboss || findEdges => true,
    minimax || mosaic || motionTile || halftone => true,
    cornerPin || magnify || mirror || offset || polarCoordinates => true,
    bulge || opticsCompensation || ripple => true,
    spherize || transform || turbulentDisplace || twirl || waveWarp => true,
    warp || meshWarp => true,
    median || noise || fractalNoise || dropShadow || radialShadow || glow => true,
    matteChoker || simpleChoker || bevelAlpha || bevelEdges => true,
    irisWipe || linearWipe || radialWipe || venetianBlinds => true,
    lumaKey || colorKey => true,
    // A mask's own Opacity is how much of the row its shape shows, AE's
    // Mask Opacity, not a share of what it makes.
    mask => false,
    celNumber || plugin || layerColor => false,
    equalizer || compressor || noiseRemoval || folder || unread => false,
  };

  /// Whether an effect of this kind runs apart — its step run over what
  /// its chain had come to, a round of the plan each (`FxPluginStages`):
  /// a plug-in's (🗣️I-132-Q34 a), and a camera lens blur's
  /// (🗣️lens-blur-sends-every-band-in-one-submit-Q1 a, 유저 2026-12-18:
  /// 「렌즈도 플러그인처럼 따로 돈다(항상)」). Where it is worn is named
  /// ([ResolvedLayerEffect.worn]).
  bool get runsApart => switch (this) {
    plugin || cameraLensBlur => true,
    brightnessContrast || hueSaturation || tint || fill => false,
    changeColor || changeToColor || channelMixer || leaveColor => false,
    arithmetic || curves || gradientMap => false,
    levels || exposure || gammaPedestalGain => false,
    colorBalance || colorBalanceHls || invert || gradientRamp => false,
    beam || ellipse || solidComposite || selectiveColor => false,
    cellPattern || checkerboard || grid || circle || fourColorGradient => false,
    focusLines || speedLines => false,
    posterize || shiftChannels || threshold || vignette => false,
    displacementMap || gradientWipe || setMatte || texturize => false,
    blackAndWhite || photoFilter || vibrance || roughenEdges => false,
    blur || directionalBlur || radialBlur || fastBoxBlur => false,
    channelBlur || compoundBlur || unsharpMask => false,
    sharpen || colorEmboss || emboss || findEdges => false,
    minimax || mosaic || motionTile || halftone => false,
    cornerPin || magnify || mirror || offset || polarCoordinates => false,
    bulge || opticsCompensation || ripple => false,
    spherize || transform || turbulentDisplace || twirl || waveWarp => false,
    warp || meshWarp => false,
    median || noise || fractalNoise || dropShadow || radialShadow || glow => false,
    matteChoker || simpleChoker || bevelAlpha || bevelEdges => false,
    irisWipe || linearWipe || radialWipe || venetianBlinds => false,
    tritone || lumaKey || unmult => false,
    colorKey || celNumber || mask || layerColor => false,
    equalizer || compressor || noiseRemoval || folder || unread => false,
  };

  /// Whether another row's picture tells what an effect of this kind makes of
  /// each pixel (`ToldByARow`): one that names no row changes none, whatever
  /// its values — and a camera lens blur does, by its radius alone.
  bool get isToldByARow => switch (this) {
    displacementMap || gradientWipe || setMatte || texturize => true,
    compoundBlur => true,
    _ => false,
  };

  /// Whether what an effect of this kind makes is another at another frame
  /// though its values stand still, so a sample of it says which frame it is
  /// of ([ResolvedLayerEffect.frame]): a plug-in is told its frame, and
  /// grain is thrown anew at each.
  ///
  /// One that runs on by itself says how far it has run instead ([running],
  /// [ResolvedLayerEffect.ran]).
  bool get readsTheFrame => this == plugin || this == noise;

  /// What an effect of this kind runs on by while its lanes stand still —
  /// null for one that stands still with them.
  ///
  /// A phase is the integral of the frequency it goes by, over time (Carson
  /// and Fry, "Variable frequency electric circuit theory", 1937): each frame
  /// from the row's start on takes it as far as the speed shown there does
  /// ([ResolvedLayerEffect.ran]). So where a speed is keyed the waves go
  /// faster or slower from there on, and never leap. And against the way its
  /// phase goes, so a ripple runs out from its middle.
  ///
  /// ↩️Till 2026-12-28 it was the speed at a moment times all the time up to
  /// it, and past a key the waves leaped. Till the 26th it said here: 「🔬After
  /// Effects 2027 (검증/메인PC 12-24, on what-moves-the-pixels-joins-the-fx-
  /// list): the speed at a moment times all the time up to it, from the
  /// layer's start — not what the speeds before it came to, so past a key the
  /// waves leap — and out from a ripple's middle, against the way its phase
  /// goes. Its keys hold there too」. 🗣️유저 12-28 (card effects-made-our-own-
  /// way-Q1): each such spot anew.
  EffectRunning? get running => switch (this) {
    ripple => (speed: 'rippleSpeed', phase: 'ripplePhase', turn: 360),
    waveWarp => (speed: 'waveSpeed', phase: 'wavePhase', turn: 360),
    _ => null,
  };

  /// Every parameter an effect of this kind has: its own ([parameters]),
  /// then its effect opacity where it takes one ([takesEffectOpacity]).
  List<EffectParameterSpec> get specs => _specs[index];

  static final List<List<EffectParameterSpec>> _specs = [
    for (final kind in values)
      frozenList([
        ...kind.parameters,
        if (kind.takesEffectOpacity) effectOpacitySpec,
      ]),
  ];

  /// The parameter [id] of this kind — null for an id it does not declare.
  EffectParameterSpec? parameterSpec(String id) => _specOf(specs, id);

  String toJson() => jsonValue;

  /// [toJson] read back — null for a word this build has none for, an
  /// effect [LayerEffect.fromJson] keeps as [unread]. ↩️🗣️It was refused,
  /// and with it the whole file (유저 12-10, card
  /// files-open-across-versions-from-the-public-release -Q3).
  static EffectKind? fromJson(Object? json) {
    for (final kind in EffectKind.values) {
      if (kind != unread && kind != layerColor && json == kind.jsonValue) {
        return kind;
      }
    }
    return null;
  }
}

/// A category of After Effects' Effect menu that a kind of this app stands
/// in ([EffectKind.category]) — the Fx list's 映像 level, a row each, in
/// the order Adobe's effect list gives them.
///
/// [label] is AE's English; every other language reads its own AE's
/// (`EffectCategoryWords`, keyed by [name] in the string tables).
enum EffectCategory {
  blurAndSharpen(label: 'Blur & Sharpen'),
  channel(label: 'Channel'),
  colorCorrection(label: 'Color Correction'),
  distort(label: 'Distort'),
  generate(label: 'Generate'),
  keying(label: 'Keying'),
  matte(label: 'Matte'),
  noiseAndGrain(label: 'Noise & Grain'),
  perspective(label: 'Perspective'),
  stylize(label: 'Stylize'),
  text(label: 'Text'),
  transition(label: 'Transition');

  const EffectCategory({required this.label});

  final String label;
}

/// The kinds added as themselves ([EffectKind.addedByItsKind]), in their
/// order — the Fx list's own rows and the actions that press them.
final List<EffectKind> effectKindsAddedAlone = frozenList([
  for (final kind in EffectKind.values)
    if (kind.addedByItsKind) kind,
]);

/// [effects] as a chain holds them: the ones that stand first
/// ([EffectKind.standsFirst]) before the rest, a folder's right under it
/// ([LayerEffect.folderId]), each as they came otherwise — themselves where
/// they stand so already.
///
/// ⛔WHERE A CHAIN IS KEPT, not where one is run ([Layer.effects],
/// [Track.effects]): a list that could hold a mask under a blur would show
/// an order its picture does not have — and one that could hold a folder's
/// effects apart from it, a folder no rail can draw. So no caller keeps
/// either: one that puts an effect in a folder says its [folderId] alone.
List<LayerEffect> effectsInTheirOrder(List<LayerEffect> effects) {
  final under = <EffectId?, List<LayerEffect>>{};
  for (final effect in effects) {
    final folder = effect.kind.standsFirst ? null : effects._holderOf(effect);
    (under[folder] ??= []).add(
      folder == effect.folderId ? effect : effect.copyWith(folderId: folder),
    );
  }
  Iterable<LayerEffect> withTheirs(LayerEffect effect) => [
    effect,
    for (final held in under[effect.id] ?? const <LayerEffect>[])
      ...withTheirs(held),
  ];
  final outermost = under[null] ?? const [];
  final ordered = [
    for (final effect in outermost)
      if (effect.kind.standsFirst) effect,
    for (final effect in outermost)
      if (!effect.kind.standsFirst) ...withTheirs(effect),
  ];
  final stoodSo = ordered.indexed.every(
    (each) => identical(each.$2, effects[each.$1]),
  );
  return stoodSo ? effects : ordered;
}

/// Folder queries over one chain, in the words a stack of layers asks its
/// own by (`LayerFolderQueries`).
extension EffectFolderQueries on List<LayerEffect> {
  LayerEffect? folderById(EffectId? id) => id == null
      ? null
      : where((each) => each.id == id && each.kind.groupsEffects).firstOrNull;

  /// The folders [folderId] names and stands in, NEAREST FIRST.
  List<LayerEffect> ancestryOf(EffectId? folderId) => chainUpward(
    folderById(folderId),
    keyOf: (folder) => folder.id,
    above: (folder) => folderById(folder.folderId),
  );

  /// What stands under [folderId], however deep, in the chain's order —
  /// folders with it.
  List<LayerEffect> subtreeMembersOf(EffectId folderId) => [
    for (final effect in this)
      if (ancestryOf(effect.folderId).any((above) => above.id == folderId))
        effect,
  ];

  /// What a verb on [effectId]'s header acts on: the effect, or what stands
  /// under it — no folder, for a folder holds no value.
  List<LayerEffect> headedBy(EffectId effectId) => switch (folderById(
    effectId,
  )) {
    null => [...where((effect) => effect.id == effectId)],
    _ => [
      ...subtreeMembersOf(effectId).where((each) => !each.kind.groupsEffects),
    ],
  };

  /// Whether [effect] runs at all: its own switch, and every folder's it
  /// stands in — as a row's eye and its folders' ([LayerFolderQueries
  /// .rowVisible]).
  bool isOn(LayerEffect effect) =>
      effect.enabled &&
      (effect.folderId == null ||
          ancestryOf(effect.folderId).every((folder) => folder.enabled));

  /// The folder [effect] is held in: none where it names none of this chain,
  /// or one that leads back to it.
  EffectId? _holderOf(LayerEffect effect) {
    if (effect.folderId == null) {
      return null;
    }
    final above = ancestryOf(effect.folderId);
    return above.any((folder) => folder.id == effect.id)
        ? null
        : above.firstOrNull?.id;
  }
}

/// [effects] with their folders gone into them: each on where it and all it
/// stands in are ([EffectFolderQueries.isOn]), in no folder, and no folder
/// among them — themselves where they have none.
///
/// ⛔WHAT EVERY READER OF A CHAIN'S EFFECTS READS that draws them, writes
/// them out or plays them: a switch read off [LayerEffect.enabled] alone
/// would run what its folder has off.
List<LayerEffect> effectsAsTheyAct(List<LayerEffect> effects) =>
    effects.every((each) => each.folderId == null && !each.kind.groupsEffects)
    ? effects
    : [
        for (final effect in effects)
          if (!effect.kind.groupsEffects)
            effect.copyWith(enabled: effects.isOn(effect), folderId: null),
      ];

/// A bevel's light, AE's Bevel Alpha's and Bevel Edges' alike: where it
/// comes from — up at 0, and clockwise —, its colour and how strong it is.
const _bevelLightSpecs = [
  EffectParameterSpec(
    id: 'lightAngle',
    label: 'Light Angle',
    defaultValue: -60,
    minimum: -3600,
    maximum: 3600,
    unit: EffectParameterUnit.degrees,
  ),
  EffectParameterSpec.color(
    id: 'lightColor',
    label: 'Light Color',
    defaultValue: 0xFFFFFFFF,
  ),
  EffectParameterSpec(
    id: 'lightIntensity',
    label: 'Light Intensity',
    defaultValue: 0.4,
    minimum: 0,
    maximum: 1,
  ),
];

/// An emboss's lanes, AE's Emboss's and Color Emboss's alike by name: where
/// the light is, up at 0 and clockwise; how wide a slope an edge is, in
/// pixels; how steep it is, a hundred of a hard one at forty-five degrees;
/// and how much of the picture stays.
const _embossSpecs = [
  EffectParameterSpec(
    id: 'embossDirection',
    label: 'Direction',
    defaultValue: 45,
    minimum: -1800,
    maximum: 1800,
    unit: EffectParameterUnit.degrees,
  ),
  EffectParameterSpec(
    id: 'relief',
    label: 'Relief',
    defaultValue: 1,
    minimum: 0,
    maximum: 1000,
    unit: EffectParameterUnit.pixels,
  ),
  EffectParameterSpec(
    id: 'embossContrast',
    label: 'Contrast',
    defaultValue: 100,
    minimum: 0,
    maximum: 32767,
  ),
  EffectParameterSpec(
    id: 'embossBlend',
    label: 'Blend With Original',
    defaultValue: 0,
    minimum: 0,
    maximum: 100,
  ),
];

/// How a beam is coloured from its middle to its edge and how soft that is,
/// AE's Beam's and Ellipse's alike.
const _beamColourSpecs = [
  EffectParameterSpec(
    id: 'beamSoftness',
    label: 'Softness',
    defaultValue: 0.5,
    minimum: 0,
    maximum: 1,
  ),
  EffectParameterSpec.color(
    id: 'insideColor',
    label: 'Inside Color',
    defaultValue: 0xFFFFBEFA,
  ),
  EffectParameterSpec.color(
    id: 'outsideColor',
    label: 'Outside Color',
    defaultValue: 0xFFFF1919,
  ),
];

/// Whether what is drawn lies over the picture, or is there by itself.
const _beamOverOriginalSpec = EffectParameterSpec.flag(
  id: 'overOriginal',
  label: 'Composite On Original',
);

/// The ways a blur runs along, AE's menu: both, across alone, up and down
/// alone.
const _blurWays = [
  EffectChoice(id: 'horizontalAndVertical', label: 'Horizontal and Vertical'),
  EffectChoice(id: 'horizontal', label: 'Horizontal'),
  EffectChoice(id: 'vertical', label: 'Vertical'),
];

const _blurDimensionsSpec = EffectParameterSpec.choice(
  id: 'blurDimensions',
  label: 'Blur Dimensions',
  choices: _blurWays,
);

/// What an effect that lays a pattern of one colour is told by, After
/// Effects' of its Checkerboard, Grid and Circle — how much of it is laid
/// and by what, its 4-Color Gradient's too.
const _patternAnchorSpec = EffectParameterSpec.point(
  id: 'patternAnchor',
  label: 'Anchor',
);

/// What a square of a checkerboard or a grid is as wide and as high as: as
/// Corner lies from Anchor, as wide as Width both ways, or as Width and
/// Height.
const _patternSizes = [
  EffectChoice(id: 'cornerPoint', label: 'Corner Point'),
  EffectChoice(id: 'widthSlider', label: 'Width Slider'),
  EffectChoice(id: 'widthAndHeightSliders', label: 'Width & Height Sliders'),
];

const _patternFeatherWidthSpec = EffectParameterSpec(
  id: 'patternFeatherWidth',
  label: 'Feather Width',
  defaultValue: 0,
  minimum: 0,
  maximum: 400,
  unit: EffectParameterUnit.pixels,
);

const _patternFeatherHeightSpec = EffectParameterSpec(
  id: 'patternFeatherHeight',
  label: 'Feather Height',
  defaultValue: 0,
  minimum: 0,
  maximum: 400,
  unit: EffectParameterUnit.pixels,
);

const _patternColorSpec = EffectParameterSpec.color(
  id: 'patternColor',
  label: 'Color',
  defaultValue: 0xFFFFFFFF,
);

const _patternOpacitySpec = EffectParameterSpec(
  id: 'patternOpacity',
  label: 'Opacity',
  defaultValue: 100,
  minimum: 0,
  maximum: 100,
);

const _patternBlendSpec = EffectParameterSpec.choice(
  id: 'patternBlend',
  label: 'Blending Mode',
  choices: effectOperations,
);

/// The same of what as it is added lies on the picture: greys (`GreyTone`),
/// and lines.
const _overBlendSpec = EffectParameterSpec.choice(
  id: 'patternBlend',
  label: 'Blending Mode',
  choices: effectOperations,
  defaultValue: 1,
);

/// What a line is as wide as, of the place it has, how much of it is left to
/// chance, and what lines are drawn in ([EffectKind.focusLines]).
const _lineThicknessSpec = EffectParameterSpec(
  id: 'lineThickness',
  label: 'Thickness',
  defaultValue: 40,
  minimum: 0,
  maximum: 100,
);

const _lineRandomnessSpec = EffectParameterSpec(
  id: 'lineRandomness',
  label: 'Randomness',
  defaultValue: 70,
  minimum: 0,
  maximum: 100,
);

const _lineInkSpecs = [
  EffectParameterSpec.color(
    id: 'patternColor',
    label: 'Color',
    defaultValue: 0xFF000000,
  ),
  _patternOpacitySpec,
  _overBlendSpec,
];

/// What becomes of greys past black and white.
const _greyOverflows = [
  EffectChoice(id: 'clip', label: 'Clip'),
  EffectChoice(id: 'softClamp', label: 'Soft Clamp'),
  EffectChoice(id: 'wrapBack', label: 'Wrap Back'),
];

/// What holds a picture still while its pixels are moved (`Pinning`).
const _pinnings = [
  EffectChoice(id: 'none', label: 'None'),
  EffectChoice(id: 'allEdges', label: 'All Edges'),
  EffectChoice(id: 'center', label: 'Center'),
  EffectChoice(id: 'leftEdge', label: 'Left Edge'),
  EffectChoice(id: 'topEdge', label: 'Top Edge'),
  EffectChoice(id: 'rightEdge', label: 'Right Edge'),
  EffectChoice(id: 'bottomEdge', label: 'Bottom Edge'),
  EffectChoice(id: 'horizontalEdges', label: 'Horizontal Edges'),
  EffectChoice(id: 'verticalEdges', label: 'Vertical Edges'),
];

/// How far on in its evolution a noise is, whether it comes round, after how
/// many turns, and which of all there are it is.
const _evolutionSpecs = [
  EffectParameterSpec(
    id: 'evolution',
    label: 'Evolution',
    defaultValue: 0,
    minimum: -36000,
    maximum: 36000,
    unit: EffectParameterUnit.degrees,
  ),
  EffectParameterSpec.flag(id: 'cycleEvolution', label: 'Cycle Evolution'),
  EffectParameterSpec(
    id: 'cycle',
    label: 'Cycle (in Revolutions)',
    defaultValue: 1,
    minimum: 1,
    maximum: 88,
  ),
  EffectParameterSpec(
    id: 'randomSeed',
    label: 'Random Seed',
    defaultValue: 0,
    minimum: 0,
    maximum: 100000,
  ),
];

/// How far a wipe has come and how soft its edge is, AE's of its Linear and
/// Radial Wipe and its Venetian Blinds — the feather as many pixels as
/// `PaintedWipe.feather` is told.
const _wipeCompletionSpec = EffectParameterSpec(
  id: 'wipeCompletion',
  label: 'Transition Completion',
  defaultValue: 0,
  minimum: 0,
  maximum: 100,
);

const _wipeFeatherSpec = EffectParameterSpec(
  id: 'wipeFeather',
  label: 'Feather',
  defaultValue: 0,
  minimum: 0,
  maximum: 1000,
  unit: EffectParameterUnit.pixels,
);

/// What fx Shift Channels takes a channel from, in the order of
/// `ChannelSource`.
const _channelSources = [
  _ofAlpha,
  _ofRed,
  _ofGreen,
  _ofBlue,
  ..._ofTheColour,
  EffectChoice(id: 'fullOn', label: 'Full On'),
  EffectChoice(id: 'fullOff', label: 'Full Off'),
];

/// Which number of another row's pixel a Displacement Map goes by, in AE's
/// order — its last two move nothing.
const _displacements = [
  _ofRed,
  _ofGreen,
  _ofBlue,
  _ofAlpha,
  ..._ofTheColour,
  _full,
  EffectChoice(id: 'half', label: 'Half'),
  _off,
];

/// And which a Set Matte does.
const _mattes = [
  _ofRed,
  _ofGreen,
  _ofBlue,
  _ofAlpha,
  ..._ofTheColour,
  _full,
  _off,
];

const _full = EffectChoice(id: 'full', label: 'Full');
const _off = EffectChoice(id: 'off', label: 'Off');

const _ofAlpha = EffectChoice(id: 'alpha', label: 'Alpha');
const _ofRed = EffectChoice(id: 'red', label: 'Red');
const _ofGreen = EffectChoice(id: 'green', label: 'Green');
const _ofBlue = EffectChoice(id: 'blue', label: 'Blue');
const _ofTheColour = [
  EffectChoice(id: 'luminance', label: 'Luminance'),
  EffectChoice(id: 'hue', label: 'Hue'),
  EffectChoice(id: 'lightness', label: 'Lightness'),
  EffectChoice(id: 'saturation', label: 'Saturation'),
];

/// The ids of what the canvas edits of a mask ([EffectKind.mask]): what it
/// is drawn as and the command that draws it, and where its shape lies.
const String maskShapeId = 'maskShape';
const String maskDrawId = 'maskDraw';
const String maskCenterId = 'maskCenter';
const String maskWidthId = 'maskWidth';
const String maskHeightId = 'maskHeight';
const String maskRotationId = 'maskRotation';
const String maskPathId = 'maskPath';

/// The ids of fx Mesh Warp's: how many cells its mesh is held by, and the
/// mesh.
const String meshRowsId = 'meshRows';
const String meshColumnsId = 'meshColumns';
const String meshId = 'mesh';

/// The ids of how a mask cuts with its shape.
const String maskModeId = 'maskMode';
const String maskInvertedId = 'maskInverted';
const String maskFeatherId = 'maskFeather';
const String maskOpacityId = 'maskOpacity';
const String maskExpansionId = 'maskExpansion';

/// The top of an equalizer's High Cut ([EffectKind.equalizer]), where it
/// cuts nothing — the end of what is heard, as a mixing desk's high cut
/// runs out at 20 kHz.
///
/// ⛔NOT HALF A RATE: a project of 96 kHz (`audioSampleRatePresets`)
/// hears to 48 kHz, so a top at 48 kHz's half would cut it at 24 kHz. The
/// top is no cut at every rate — `soundFilterOf` leaves it out.
const double equalizerHighCutTop = 20000;

/// Where an equalizer's Low shelf turns, Hz ([EffectKind.equalizer]).
const double equalizerLowShelfHz = 250;

/// Where an equalizer's High shelf turns, Hz ([EffectKind.equalizer]).
const double equalizerHighShelfHz = 4000;

/// AE's Compositing Options ▸ Effect Opacity: how much of what an effect
/// makes is laid over what it was handed — (1 − m)·handed + m·made on
/// premultiplied pixels, no fade (R6b) —, 100 the effect whole and 0 none
/// of it ([ResolvedLayerEffect.isNoOp]). Every kind that takes it
/// ([EffectKind.takesEffectOpacity]) has it last ([LayerEffect.specs]).
const EffectParameterSpec effectOpacitySpec = EffectParameterSpec(
  id: 'effectOpacity',
  label: 'Effect Opacity',
  defaultValue: 100,
  minimum: 0,
  maximum: 100,
);

/// What a blur reads past the paper — Resolve's Border Type, a menu of four
/// where AE's Gaussian and Camera Lens Blur have the checkbox Repeat Edge
/// Pixels and its Directional and Radial Blur nothing (🗣️I-226-Q4 A, 유저
/// 2026-12-16: 「가우스 · 렌즈 · 방향 · 방사 블러 넷 다」): nothing; the edge
/// pixels again; the paper mirrored about its edge; its far side
/// ([BlurEdge]). Every blur's alike. Its first two words are the checkbox's
/// off and on, under the checkbox's id, so a file that holds the checkbox
/// reads as it did.
/// Its words are Resolve's own in Japanese; ⏳Korean, French and Chinese
/// read its English till Resolve's own in them are found (I-226).
const EffectParameterSpec blurEdgeSpec = EffectParameterSpec.choice(
  id: 'repeatEdgePixels',
  label: 'Border Type',
  choices: [
    EffectChoice(id: 'black', label: 'Black'),
    EffectChoice(id: 'replicate', label: 'Replicate'),
    EffectChoice(id: 'reflect', label: 'Reflect'),
    EffectChoice(id: 'wrapAround', label: 'Wrap Around'),
  ],
);

/// The words of [blurEdgeSpec], in order.
enum BlurEdge {
  black,
  replicate,
  reflect,
  wrapAround;

  /// [effect]'s, by its [blurEdgeSpec].
  factory BlurEdge.of(ResolvedLayerEffect effect) =>
      values[effect.parameter(blurEdgeSpec.id).round()];

  /// Whether it reads past the paper, and so keeps to it — every word but
  /// Black, which reads nothing past what it is handed.
  bool get keepsToThePaper => this != black;
}

/// The spec of [specs] whose id is [id] — null for none.
EffectParameterSpec? _specOf(List<EffectParameterSpec> specs, String id) {
  for (final spec in specs) {
    if (spec.id == id) {
      return spec;
    }
  }
  return null;
}

/// The colour key's parameters ([EffectKind.colorKey]).
///
/// 🗣️I-132-Q10 (유저 2026-10-27): its colour is ONE colour lane
/// ([EffectParameterUnit.color]) — 「ae 기준으로 맞춤. 대체 어느 기준으로
/// 빨강파랑초록 나눳는지 의문일정도」. ↩️Three number lanes, Key Red · Key
/// Green · Key Blue, from 유저 2026-08-27's *「블러 3개 있는것처럼 새로운 fx를
/// 만들잔거야」* read as 「a colour is three of the `double` parameters the
/// lane substrate already animates, not a new parameter TYPE」.
const List<EffectParameterSpec> colorKeyParameterSpecs = [
  // AE's Key Operation — a menu lane (I-132-Q6 a): what the key does to the
  // pixels it names. First, as AE's help sets it first (keying-effects,
  // read 2026-10-27: Key Operation, then Match Colors, then the colour);
  // the panel's own order the help does not give.
  EffectParameterSpec.choice(
    id: 'keyOperation',
    label: 'Key Operation',
    choices: [
      EffectChoice(id: 'keyColors', label: 'Key Colors'),
      EffectChoice(id: 'keepColors', label: 'Keep Colors'),
    ],
  ),
  // The bytes the eyedropper and the surface both speak, so a key colour
  // picked off a pixel round-trips exactly. Its alpha names nothing: a key
  // compares red, green and blue (`CelColorKey.matches`).
  //
  // 🗣️I-226-Q5 (유저 2026-12-17): pure blue, AE's Linear Color Key's own —
  // 「순 파랑(0000FF)이었음」. ↩️Black, which a file of format 41 means where
  // it names none (`carryAnicelProjectUp`).
  EffectParameterSpec.color(
    id: 'keyColor',
    label: 'Key Color',
    defaultValue: 0xFF0000FF,
  ),
  // How far a pixel may sit from the key color and still count as it —
  // the largest single-channel difference, in bytes. 0 means exact.
  EffectParameterSpec(
    id: 'tolerance',
    label: 'Tolerance',
    defaultValue: 0,
    minimum: 0,
    maximum: 255,
  ),
];

/// One animatable effect parameter, in the AE property shape: a VALUE plus
/// an optional key [track]. Keys win where they exist — an empty track
/// means "not animated", and then the static [value] is the whole answer.
/// Same division the layer already draws between [Layer.opacity] and the
/// Opacity lane, so the lane substrate needs no new vocabulary.
class EffectParameter {
  EffectParameter({this.value = 0, PropertyTrack<double>? track})
    : track = track ?? PropertyTrack<double>.empty();

  final double value;
  final PropertyTrack<double> track;

  bool get isAnimated => track.goesInTime;

  /// The value at [frameIndex] — the key track when it has keys, the
  /// static value otherwise, walking between keys as [space] does — a
  /// spec's own ([EffectParameterSpec.keySpace]): a menu steps.
  double resolveAt(
    int frameIndex, {
    KeyValueSpace<double> space = doubleKeySpace,
  }) => resolveAtTime(frameIndex.toDouble(), space: space);

  /// [resolveAt] at a [time] between frames as well — a header graph's
  /// curve (I-89 ③).
  double resolveAtTime(
    double time, {
    KeyValueSpace<double> space = doubleKeySpace,
  }) => track.resolveAtTime(
    time: time,
    orElse: () => value,
    space: space,
  );

  EffectParameter copyWith({double? value, PropertyTrack<double>? track}) =>
      EffectParameter(value: value ?? this.value, track: track ?? this.track);

  Map<String, dynamic> toJson() => {
    if (value != 0) 'value': value,
    if (track.isNotEmpty) 'keys': track.toJson((value) => value),
    if (track.expression case final expression?)
      'expression': expression.toJson(),
  };

  factory EffectParameter.fromJson(Map<String, dynamic> json) {
    return EffectParameter(
      value: (json['value'] as num?)?.toDouble() ?? 0,
      track: PropertyTrack.fromJson(
        json['keys'] as List?,
        (value) => (value! as num).toDouble(),
        expression: json['expression'],
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EffectParameter && other.value == value && other.track == track;

  @override
  int get hashCode => Object.hash(value, track);

  @override
  String toString() => 'EffectParameter($value, animated: $isAnimated)';
}

/// One effect on a layer: a kind, an enable switch and its parameters.
///
/// Effects apply over the layer's own picture in list order (AE's Effects
/// panel read top to bottom), BEFORE the transform and before the layer's
/// opacity/blend meet the stack.
///
/// R9 #24 corrected this: it used to say "after the transform", which is
/// backwards and contradicts the code it describes — the pose wraps the
/// draw (`canvas.save()` + `applyLayerPlacement`) while the effect
/// filters ride the paint INSIDE it, so the transform is last, exactly as
/// in AE. Anyone who implemented from the old sentence got the pipeline
/// reversed.
class LayerEffect {
  /// [parameters] is NORMALIZED to the kind's spec: every parameter the kind
  /// declares is materialized (missing ones at their default) and anything
  /// else is dropped.
  ///
  /// That canonical form is what makes `==` mean what it says. Without it,
  /// a chain built with a partial map and the same chain reloaded from JSON
  /// (which omits parameters at their default) would compare UNEQUAL while
  /// resolving to identical pixels — and this class's equality feeds the
  /// composite cache key, the autosave dirty check and the thumbnail
  /// signature.
  ///
  /// [colors], [points], [layers] and [stand] are normalized the same way:
  /// a colour, a point or a row the kind declares is materialized (unkeyed,
  /// or none, where it was missing), and a kind that draws no picture of
  /// its own stands none, whatever it was handed.
  ///
  /// The specs are the [plugin]'s for a plugin's effect, which keeps one
  /// ([EffectKind.plugin]) — and the kind's own for every other, which keeps
  /// none, whatever it was handed.
  LayerEffect({
    required this.id,
    required this.kind,
    FxPluginDescription? plugin,
    this.name,
    this.folderId,
    this.enabled = true,
    this.basis = FxBasis.frame,
    Map<String, EffectParameter>? parameters,
    Map<String, PropertyTrack<int>>? colors,
    Map<String, TransformTrack>? points,
    Map<String, LayerId?>? layers,
    Map<String, PropertyTrack<DrawnValue>>? handDrawn,
    MaskShape? drawn,
    TransformTrack? stand,
    UnreadJson? unread,
  }) : plugin = kind == EffectKind.plugin
           ? ArgumentError.checkNotNull(plugin, 'plugin')
           : null,
       drawn = kind == EffectKind.mask ? drawn : null,
       unread = kind == EffectKind.unread
           ? ArgumentError.checkNotNull(unread, 'unread')
           : null,
       parameters = frozenMapOrSame(parameters, {
         for (final spec in _specsOf(kind, plugin))
           if (spec.isANumber)
             spec.id:
                 parameters?[spec.id] ??
                 EffectParameter(value: spec.defaultValue),
       }),
       colors = frozenMapOrSame(colors, {
         for (final spec in _specsOf(kind, plugin))
           if (spec.unit == EffectParameterUnit.color)
             spec.id: colors?[spec.id] ?? PropertyTrack<int>.empty(),
       }),
       points = frozenMapOrSame(points, {
         for (final spec in _specsOf(kind, plugin))
           if (spec.unit == EffectParameterUnit.point)
             spec.id: points?[spec.id] ?? TransformTrack.empty(),
       }),
       layers = frozenMapOrSame(layers, {
         for (final spec in _specsOf(kind, plugin))
           if (spec.unit == EffectParameterUnit.layer)
             spec.id: layers?[spec.id],
       }),
       handDrawn = frozenMapOrSame(handDrawn, {
         for (final spec in _specsOf(kind, plugin))
           if (spec.restsDrawn != null)
             spec.id: handDrawn?[spec.id] ?? PropertyTrack<DrawnValue>.empty(),
       }),
       stand = kind.drawsItsOwnPicture && stand != null
           ? stand
           : TransformTrack.empty();

  /// A fresh effect of [kind] — of [plugin], for a plugin's — every
  /// parameter at its spec default: what "Add effect" creates. The plain
  /// constructor normalizes to exactly this; the name is here because the
  /// call sites read better.
  factory LayerEffect.defaults({
    required EffectId id,
    required EffectKind kind,
    FxPluginDescription? plugin,
  }) => LayerEffect(id: id, kind: kind, plugin: plugin);

  final EffectId id;
  final EffectKind kind;

  /// The plugin a plugin's effect ([EffectKind.plugin]) is of — its
  /// description as the plugin gave it, kept by the project so a machine
  /// without the plugin still shows its lanes, values and keys
  /// (🗣️I-132-Q28 「fx 줄은 남기고, 걸리지 않은 채 「플러그인 없음」으로
  /// 둔다」). Null for every other kind.
  final FxPluginDescription? plugin;

  /// What the file wrote of an effect of a kind this build has no word for,
  /// a plugin's it cannot read the description of among them
  /// ([EffectKind.unread]) — all but what every effect holds and this one
  /// may be told, which stand in its own fields: its [id], whether it is
  /// [enabled], its [basis]. Written back as it came, with those ([toJson]).
  /// Null for every other kind.
  final UnreadJson? unread;

  /// Every parameter of this effect, in its order — the [plugin]'s, or the
  /// kind's own. ⛔Ask here, never [EffectKind.parameters]: a plugin's kind
  /// declares none.
  List<EffectParameterSpec> get specs => _specsOf(kind, plugin);

  /// What a mask ([EffectKind.mask]) is drawn as — null till it is drawn,
  /// and for every other kind. A rectangle and an ellipse are one box: the
  /// Shape menu's word says which of the two it is ([maskDrawnAt]).
  final MaskShape? drawn;

  /// The parameter [id] of this effect ([specs]) — null for an id it does
  /// not declare.
  EffectParameterSpec? specOf(String id) => _specOf(specs, id);

  /// What a person named it — null for one that goes by its kind's name.
  final String? name;

  /// The folder of its chain it stands in ([EffectKind.folder]), null for
  /// none.
  final EffectId? folderId;

  /// Its English name: its own, its kind's ([labelOf]) — or, [unread], the
  /// word the file named its kind by; the program's language reads
  /// `LayerEffectWords`.
  String get label => name ?? unread?.kindWord ?? labelOf(kind, plugin);

  /// The English name of an effect of [kind] — of [plugin], for a plugin's:
  /// the plugin's own ([FxPluginDescription.name]).
  static String labelOf(EffectKind kind, FxPluginDescription? plugin) =>
      plugin?.name ?? kind.label;

  static List<EffectParameterSpec> _specsOf(
    EffectKind kind,
    FxPluginDescription? plugin,
  ) => kind == EffectKind.plugin ? plugin!.parameters : kind.specs;

  /// The effect's own switch (AE's per-effect fx eyeball). A disabled
  /// effect resolves to nothing at all — it keeps its keys for later.
  final bool enabled;

  /// What its keys are read at ([FxBasis]) — the effect's bundle's own,
  /// worn as part of the chain's SHAPE as [enabled] is
  /// ([effectChainWithSharedShape]).
  final FxBasis basis;

  /// Parameter id → parameter, always the kind's FULL spec set of numbers
  /// (see the constructor) — its colours are [colors]. A parameter added to
  /// a spec later therefore appears at its default on old data, with no
  /// migration.
  final Map<String, EffectParameter> parameters;

  /// Colour id → the KEYS of that colour's ONE lane ([EffectParameterUnit
  /// .color]), every colour the kind declares: as an SE row's name tag keys
  /// its name's ink (`SeNameTagTrack.nameInk`), in the same key space
  /// ([argbKeySpace]) and type. Unkeyed, the spec's default ([effectColorAt]).
  final Map<String, PropertyTrack<int>> colors;

  /// Point id → the KEYS of that point's ONE lane ([EffectParameterUnit
  /// .point]), every point the kind declares: a transform's track whose
  /// Position alone is keyed — so the transform's own verbs key it, walk
  /// it and name it, as they do [stand]'s ([transformLaneAt]). Unkeyed,
  /// where its spec has it rest ([EffectParameterSpec.restsAt]).
  final Map<String, TransformTrack> points;

  /// Row id → the row of the effect's cut that row parameter
  /// ([EffectParameterUnit.layer]) names, every row parameter the kind
  /// declares — null for none. No keys: one row at every frame.
  final Map<String, LayerId?> layers;

  /// What is drawn by hand ([DrawnValue]): its id → the KEYS of its ONE
  /// lane, every one the kind declares — a mask's corners, in its box's
  /// measure, a curve, a strip of colours. Unkeyed, as its spec has it
  /// ([EffectParameterSpec.restsDrawn]).
  ///
  /// ↩️The corners' alone (`paths`) until the curve and the strip came
  /// beside them, 2026-12-30: the three are keyed, named, copied, cut and
  /// baked by the one code.
  final Map<String, PropertyTrack<DrawnValue>> handDrawn;

  /// Where the picture a kind that draws its own ([EffectKind
  /// .drawsItsOwnPicture]) stands on the row's paper, and how big — the KEYS
  /// of its Position and Scale, in the transform lanes' own words, as the
  /// reference fx keeps its file's (`MediaReference.fx`). Unkeyed, it stands
  /// where a row does at rest: the paper's middle, at its size
  /// ([effectStandPose]). Empty for every other kind.
  ///
  /// 🗣️I-65-Q2 메모 (유저 2026-10-24): 「셀번호 fx 자체적으로 위치/크기값
  /// 구현. 트랜스폼에 있는거처럼 위치/비율 두개 키. 공용화된거 사용하면서」 ·
  /// 08-07: 「위치는 기본값으로 — 기본 트랜스폼 fx 의 위치 기준, 늘 하던 대로
  /// 공통된 거 사용」.
  final TransformTrack stand;

  /// The named parameter. Non-null for every id the kind declares (the
  /// constructor materializes them); an id from another kind answers a
  /// zero-valued placeholder rather than throwing, so a stale lane address
  /// cannot crash a paint.
  EffectParameter parameterOf(String id) =>
      parameters[id] ??
      EffectParameter(
        value: specOf(id)?.defaultValue ?? 0,
      );

  /// [id] is for a copy that stands beside its source — a paste, a
  /// duplicate — which has to be an effect of its own (F-476).
  LayerEffect copyWith({
    EffectId? id,
    EffectKind? kind,
    Object? name = copyWithSentinel,
    Object? folderId = copyWithSentinel,
    bool? enabled,
    FxBasis? basis,
    Map<String, EffectParameter>? parameters,
    Map<String, PropertyTrack<int>>? colors,
    Map<String, TransformTrack>? points,
    Map<String, LayerId?>? layers,
    Map<String, PropertyTrack<DrawnValue>>? handDrawn,
    MaskShape? drawn,
    TransformTrack? stand,
  }) {
    return LayerEffect(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      plugin: plugin,
      name: identical(name, copyWithSentinel) ? this.name : name as String?,
      folderId: identical(folderId, copyWithSentinel)
          ? this.folderId
          : folderId as EffectId?,
      enabled: enabled ?? this.enabled,
      basis: basis ?? this.basis,
      parameters: parameters ?? this.parameters,
      colors: colors ?? this.colors,
      points: points ?? this.points,
      layers: layers ?? this.layers,
      handDrawn: handDrawn ?? this.handDrawn,
      drawn: drawn ?? this.drawn,
      stand: stand ?? this.stand,
      unread: unread,
    );
  }

  /// [parameters] with one entry replaced — the shape every key/value edit
  /// commits.
  LayerEffect withParameter(String parameterId, EffectParameter parameter) {
    return copyWith(parameters: {...parameters, parameterId: parameter});
  }

  /// [colors] with colour [colorId]'s keys replaced, [withParameter]'s twin.
  LayerEffect withColor(String colorId, PropertyTrack<int> keys) {
    return copyWith(colors: {...colors, colorId: keys});
  }

  /// [handDrawn] with [drawnId]'s keys replaced, [withParameter]'s twin.
  LayerEffect withDrawn(String drawnId, PropertyTrack<DrawnValue> keys) {
    return copyWith(handDrawn: {...handDrawn, drawnId: keys});
  }

  /// [layers] with row parameter [layerId] naming [row] — none for null.
  LayerEffect withLayer(String layerId, LayerId? row) {
    return copyWith(layers: {...layers, layerId: row});
  }

  /// The keys lane [lane] keeps as a transform's lane, and which lane of
  /// theirs it is, by the transform lane's id: where a kind that draws its
  /// own picture stands it — a stand lane, by that id ([effectStandLanes])
  /// — or one of its [points], their Position; null for every other lane:
  /// a parameter's or a colour's.
  ///
  /// ⛔ONE QUESTION for both: every verb that keys, values, resets, walks
  /// or names such a lane asks it here and hands the answer to the
  /// transform's own verbs — 🗣️I-65-Q2 「공용화된거 사용하면서」.
  ({TransformTrack keys, String lane})? transformLaneAt(String lane) {
    if (points[lane] case final keys?) {
      return (keys: keys, lane: 'position');
    }
    if (kind.drawsItsOwnPicture && effectStandLanes.contains(lane)) {
      return (keys: stand, lane: lane);
    }
    return null;
  }

  /// Where what lane [lane] keys as a transform's ([transformLaneAt]) stands
  /// with no key: a point where its spec says, the picture the effect stands
  /// in the paper's middle.
  PaperShare restsAt(String lane) => specOf(lane)?.restsAt ?? paperMiddle;

  /// [keys] put back where lane [lane] keeps them ([transformLaneAt]) —
  /// [stand] or the point's; this effect as it is for any other lane.
  LayerEffect withTransformKeysAt(String lane, TransformTrack keys) =>
      points.containsKey(lane)
      ? copyWith(points: {...points, lane: keys})
      : transformLaneAt(lane) == null
      ? this
      : copyWith(stand: keys);

  /// The keys lane [lane] of this effect holds — a parameter's or a
  /// colour's by its id, a transform's lane ([transformLaneAt]) — read
  /// without knowing their value type; null for a lane the effect has not.
  PropertyTrack<Object?>? laneTrack(String lane) =>
      switch (transformLaneAt(lane)) {
        (:final keys, lane: final kept) => transformLaneOf(
          keys,
          transformPropertyOfLaneId(kept)!,
        ),
        // A row keeps no keys, and a command nothing at all: its lane's
        // track is an empty one.
        null when keepsNoKeysAt(lane) => PropertyTrack<Object?>.empty(),
        null => colors[lane] ?? handDrawn[lane] ?? parameters[lane]?.track,
      };

  /// Whether lane [lane] of this effect is one that is never keyed — a
  /// row's, picked for every frame at once, and a command's.
  bool keepsNoKeysAt(String lane) =>
      layers.containsKey(lane) ||
      specOf(lane)?.unit == EffectParameterUnit.command;

  /// Every lane of this effect, in the order its rows show them: where it
  /// stands first ([effectStandLanes]), as a transform's lanes lead, then
  /// its parameters — a mask's corners only where it is drawn as them
  /// ([MaskShape.isItsBox]).
  List<String> get lanes => [
    if (kind.drawsItsOwnPicture) ...effectStandLanes,
    for (final spec in specs)
      if (spec.unit != EffectParameterUnit.path ||
          !(drawn?.isItsBox ?? true))
        spec.id,
  ];

  /// Every lane of this effect that may be keyed, shown or not ([lanes]
  /// leaves a mask's corners out while it is its box).
  Iterable<String> get keyedLanes => {
    ...lanes,
    ...handDrawn.keys,
  }.where((lane) => !keepsNoKeysAt(lane));

  /// Whether it draws alike at every frame, as far as it says itself: off,
  /// or no lane of it going in time, and its sample neither tells its frame nor runs
  /// on ([sampleLayerEffectAt]).
  bool get drawsAlike =>
      !enabled ||
      !keyedLanes.any((lane) => laneTrack(lane)?.goesInTime ?? false) &&
          !kind.readsTheFrame &&
          _ranBy(this, 0) == null;

  /// What every effect writes of itself, whatever its kind — all an
  /// [unread] one may be told here.
  Map<String, dynamic> get _toldOfAny => {
    'id': id.toJson(),
    'name': ?name,
    'folderId': ?folderId?.toJson(),
    if (!enabled) 'enabled': false,
    if (basis != FxBasis.frame) 'basis': basis.toJson(),
  };

  /// The effect as a file holds it — an [unread] one as the file wrote it,
  /// with what it may be told here ([_toldOfAny]).
  Map<String, dynamic> toJson() => switch (unread) {
    final unread? => {...unread.json, ..._toldOfAny},
    null => _ownJson(),
  };

  /// Every key [_toldOfAny] may write: kept on the effect's own fields, so
  /// [unread] holds none of them — a file's `enabled: false` the user turns
  /// on is gone from what is written, as a known kind's would be.
  static const _toldKeys = {'id', 'name', 'folderId', 'enabled', 'basis'};

  Map<String, dynamic> _ownJson() => {
    ..._toldOfAny,
    'kind': kind.toJson(),
    if (plugin case final plugin?) 'plugin': plugin.toJson(),
    'parameters': {
      for (final entry in parameters.entries)
        // A parameter sitting at its default with no keys says nothing.
        if (entry.value.value != (specOf(entry.key)?.defaultValue ?? 0) ||
            entry.value.isAnimated)
          entry.key: entry.value.toJson(),
    },
    if (colors.values.any((keys) => keys.isNotEmpty))
      'colors': {
        for (final entry in colors.entries)
          if (entry.value.isNotEmpty)
            entry.key: entry.value.toJson((value) => value),
      },
    if (points.values.any((keys) => keys.isNotEmpty))
      'points': {
        for (final entry in points.entries)
          if (entry.value.isNotEmpty) entry.key: entry.value.toJson(),
      },
    if (layers.values.any((row) => row != null))
      'layers': {
        for (final MapEntry(key: id, value: row) in layers.entries)
          if (row != null) id: row.toJson(),
      },
    // By the name the corners' had, which files in use are written with.
    if (handDrawn.values.any((keys) => keys.isNotEmpty))
      'paths': {
        for (final entry in handDrawn.entries)
          if (entry.value.isNotEmpty)
            entry.key: entry.value.toJson((drawn) => drawn.toJson()),
      },
    if (drawn case final drawn?) 'drawn': drawn.toJson(),
    if (stand.isNotEmpty) 'stand': stand.toJson(),
  };

  static EffectId? _folderToldIn(Map<String, dynamic> json) =>
      switch (json['folderId']) {
        final Map<String, dynamic> id => EffectId.fromJson(id),
        _ => null,
      };

  factory LayerEffect.fromJson(Map<String, dynamic> json) {
    final kind = EffectKind.fromJson(json['kind']);
    // A plugin's effect is of a kind this build reads as far as it reads
    // the plugin's description: a later SDK's may hold what this one has no
    // word for. ↩️It was refused, and with it the whole file (card
    // a-plugin-from-a-newer-anicel-refuses-the-whole-file, 2026-12-29).
    final plugin = kind == EffectKind.plugin
        ? FxPluginDescription.fromJson(json['plugin'])
        : null;
    if (kind == null || (kind == EffectKind.plugin && plugin == null)) {
      return LayerEffect(
        id: EffectId.fromJson(json['id'] as Map<String, dynamic>),
        kind: EffectKind.unread,
        name: json['name'] as String?,
        folderId: _folderToldIn(json),
        unread: UnreadJson({
          for (final MapEntry(:key, :value) in json.entries)
            if (!_toldKeys.contains(key)) key: value,
        }, kind: FxPluginDescription.nameIn(json['plugin']) ?? json['kind']),
        enabled: json['enabled'] as bool? ?? true,
        basis: FxBasis.fromJson(json['basis']),
      );
    }
    final stand = json['stand'] as Map<String, dynamic>?;
    // The constructor fills whatever the file left out.
    return LayerEffect(
      id: EffectId.fromJson(json['id'] as Map<String, dynamic>),
      kind: kind,
      plugin: plugin,
      name: json['name'] as String?,
      folderId: _folderToldIn(json),
      enabled: json['enabled'] as bool? ?? true,
      basis: FxBasis.fromJson(json['basis']),
      parameters: eachToldIn(
        json['parameters'],
        (json) => EffectParameter.fromJson(json! as Map<String, dynamic>),
      ),
      colors: eachToldIn(
        json['colors'],
        (json) => PropertyTrack.fromJson(
          json as List?,
          (value) => (value! as num).toInt(),
        ),
      ),
      points: eachToldIn(
        json['points'],
        (json) => TransformTrack.fromJson(json! as Map<String, dynamic>),
      ),
      layers: eachToldIn(
        json['layers'],
        (json) => LayerId.fromJson(json! as Map<String, dynamic>),
      ),
      handDrawn: {
        for (final MapEntry(key: id, value: keys)
            in (json['paths'] as Map<String, dynamic>? ?? const {}).entries)
          if (_specOf(kind.specs, id) case final spec?
              when spec.restsDrawn != null)
            id: PropertyTrack.fromJson(keys as List?, spec.drawnOf),
      },
      drawn: MaskShape.fromJson(json['drawn']),
      stand: stand == null ? null : TransformTrack.fromJson(stand),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LayerEffect &&
          other.id == id &&
          other.kind == kind &&
          other.plugin == plugin &&
          other.unread == unread &&
          other.name == name &&
          other.folderId == folderId &&
          other.enabled == enabled &&
          other.basis == basis &&
          mapEquals(other.parameters, parameters) &&
          mapEquals(other.colors, colors) &&
          mapEquals(other.points, points) &&
          mapEquals(other.layers, layers) &&
          mapEquals(other.handDrawn, handDrawn) &&
          other.drawn == drawn &&
          other.stand == stand;

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    plugin,
    unread,
    name,
    folderId,
    enabled,
    basis,
    drawn,
    Object.hashAll([
      for (final entry in handDrawn.entries)
        Object.hash(entry.key, entry.value),
    ]),
    Object.hashAll([
      for (final entry in parameters.entries)
        Object.hash(entry.key, entry.value),
    ]),
    Object.hashAll([
      for (final entry in colors.entries) Object.hash(entry.key, entry.value),
    ]),
    Object.hashAll([
      for (final entry in points.entries) Object.hash(entry.key, entry.value),
    ]),
    Object.hashAll([
      for (final entry in layers.entries) Object.hash(entry.key, entry.value),
    ]),
    stand,
  );

  @override
  String toString() =>
      'LayerEffect($kind, enabled: $enabled, parameters: $parameters)';
}

/// What an effect runs on by ([EffectKind.running]): the lane of its
/// [speed], the turns a second, and the lane of its [phase] they take back,
/// [turn] of it each.
typedef EffectRunning = ({String speed, String phase, double turn});

/// Whose chain an effect is sampled in ([resolveLayerEffectsAt]): the row —
/// or the V row's track — whose lanes it is ([owner]), and the row whose
/// picture it runs over ([wearer]) — the owner itself but on an attach row,
/// which wears its base's chain (`chainWornBy`).
typedef EffectWorn = ({StringId owner, StringId wearer});

/// An effect run apart where it is worn — [effect] of [owner]'s chain, run
/// over [wearer]'s picture ([EffectWorn]): a plug-in's, where its run tells
/// how it went (`FxPluginOutcomes`) and its header asks; and a plug-in's or
/// a lens blur's, where its step is run since the last there
/// (`FxPluginStages`).
typedef FxPluginWorn = ({StringId owner, EffectId effect, StringId wearer});

/// What a picture's plug-in steps told as they ran or were kept — whether
/// the last at each place it is worn failed: told again, as the frame it is
/// shown for, each time the picture is shown (`EngineFramePicture.tellAs`)
/// — a frame whose key is the picture's, so its steps are the same.
///
/// 🚨BY WHERE IT IS WORN, NOT BY WHO HEARD (card the-first-stroke-on-a-frame-
/// come-to-runs-its-plugins-once ③, 2026-11-25): one picture is the frame
/// of every frame whose key is its — a plug-in that reads no moment draws
/// a cel alike at each frame it is held ([ResolvedLayerEffect.frame]) —
/// and who hears a run is its frame's ([FxPluginRun.told]). ↩️Kept by who
/// heard the run that made it and told again to that one, a picture shown
/// at another frame of its key told the frame it was made at, and the
/// other's header never greyed.
typedef FxPluginRunsTold = Map<FxPluginWorn, bool>;

/// An effect with its parameters SAMPLED at one frame — what the composite
/// carries and what the caches compare. Values are in [specs]' order, which
/// is the only order anything builds them in.
class ResolvedLayerEffect {
  ResolvedLayerEffect({
    required this.kind,
    this.plugin,
    required List<double> values,
    this.stand,
    Map<String, CanvasPoint?> points = const {},
    Map<String, LayerId?> layers = const {},
    Map<String, DrawnValue> handDrawn = const {},
    this.drawn,
    this.frame,
    this.ran,
    this.worn,
    this.run,
  }) : values = frozenList(values),
       points = frozenMap(points),
       layers = frozenMap(layers),
       handDrawn = frozenMap(handDrawn);

  final EffectKind kind;

  /// The plugin a plugin's effect is of ([LayerEffect.plugin]).
  final FxPluginDescription? plugin;

  /// Every parameter of the effect, in [values]' order ([LayerEffect.specs]).
  List<EffectParameterSpec> get specs => LayerEffect._specsOf(kind, plugin);

  /// A point's or a row's is its spec's 0: neither is a number ([points],
  /// [layers]).
  final List<double> values;

  /// Where a kind that draws its own picture stands it at this frame
  /// ([LayerEffect.stand] sampled); null for every other kind.
  final EffectStand? stand;

  /// Where each of the kind's points stands at this frame
  /// ([LayerEffect.points] sampled, [effectPointAt]) — null for one at
  /// rest, which only the paper says where that is ([pointOnPaper]).
  final Map<String, CanvasPoint?> points;

  /// Where point [id] stands on [paper] at this frame: where its keys put
  /// it, or at rest ([EffectParameterSpec.restsAt]).
  CanvasPoint pointOnPaper(String id, CanvasSize paper) =>
      points[id] ??
      restPoseOn(paper, at: _specOf(specs, id)?.restsAt ?? paperMiddle).center;

  /// The row each of the kind's row parameters names ([LayerEffect.layers])
  /// — null for none. Its id alone: what that row draws at this frame is
  /// the cut's to say, and its signature's.
  final Map<String, LayerId?> layers;

  /// What each of the kind's curves and strips of colours is at this frame
  /// ([drawnAt]) — a mask's corners are with its shape ([drawn]).
  final Map<String, DrawnValue> handDrawn;

  /// The curve parameter [id] holds ([EffectParameterUnit.curve]).
  ToneCurve curve(String id) => _drawnFor(id) as ToneCurve;

  /// The strip of colours parameter [id] holds ([EffectParameterUnit
  /// .strip]).
  ColorStrip strip(String id) => _drawnFor(id) as ColorStrip;

  /// The mesh parameter [id] holds ([EffectParameterUnit.mesh]).
  MeshShape mesh(String id) => _drawnFor(id) as MeshShape;

  DrawnValue _drawnFor(String id) =>
      handDrawn[id] ?? _specOf(specs, id)!.restsDrawn!;

  /// What a mask is drawn as at this frame ([maskDrawnAt]) — null for one
  /// not drawn yet, which cuts nothing ([isNoOp]), and for every other
  /// kind.
  final MaskDrawn? drawn;

  /// The frame the sample is of, of a kind that is another at another frame
  /// ([EffectKind.readsTheFrame]) — null for every other's.
  ///
  /// ★A plugin is told the frame it runs at (anicel_frame), so its
  /// picture may move from frame to frame where its values stand still, and
  /// grain does: a sample of theirs is not its values alone. Every reader
  /// that asks whether two frames show the same picture (the signature a run
  /// of frames shares, `computeCutFrameCompositeSignature`) compares
  /// samples, so a plugin's frames are never taken for one another unbound,
  /// nor a grain's ever.
  ///
  /// 🚨★BOUND, ITS RUN SAYS IT ([==]; card the-first-stroke-on-a-frame-
  /// come-to-runs-its-plugins-once ③, 2026-11-25): the run is told this
  /// frame (`deviceFxBinding`) and is signed by it only where its
  /// plugin reads the moment (`FxPluginRunner.readsTheMoment` — card
  /// a-plugin-step-is-keyed-by-a-moment-it-may-not-read, 11-16). ↩️This
  /// was compared beside the run, so a plug-in that reads no moment was
  /// another sample at every frame all the same: a frame made ahead never
  /// read the step the pen's frame kept, ran its own, and no two frames of
  /// one cel shared a picture — 🔬main PC, S5_BA cut 354 copy, an invert on
  /// the pen's row, seven strokes back and forth over frames 1 and 40:
  /// 33–95 plug-in runs before a stroke's first ink, the frames' pictures
  /// 1.1–2.2 GB (64 MiB with it off) — 1–18 and 128–160 MiB since. The
  /// tests built their samples with no frame, so none saw it.
  final int? frame;

  /// How far one that runs on by itself ([EffectKind.running]) has by its
  /// frame, its speed at each before it summed: turns a second times frames,
  /// till a rate says how long one of those is ([onTheClock]). Null for one
  /// that stands and never ran, and for every other kind's.
  final double? ran;

  /// Where the sample of a kind that runs apart is worn
  /// ([EffectKind.runsApart]) — null for every other kind's, and on a route
  /// that names no row: where a plug-in's run tells how it went
  /// ([FxPluginRun.told]), and its fx row's header asks (`FxPluginOutcomes`);
  /// and where the pen's frame's step there is run since the last there, a
  /// plug-in's or a lens blur's (`FxPluginStages._sinceTheLast`).
  ///
  /// ↩️A plug-in's alone till 2026-12-19: a lens blur under a stroke ran
  /// whole each time (관제, a-stroke-under-a-lens-blurs-the-whole-row-again
  /// 「since 법은 플러그인과 하나로」).
  ///
  /// ⛔By the ids of its row and its effect, not by the effect's object
  /// (↩️`instance`, until card a-cached-failed-picture-loses-its-mark,
  /// 2026-11-08): an edit that leaves what it draws as it was — a key set at
  /// the value it had, the effect switched off and on — makes the effect
  /// anew, and the picture of the old one comes back from every cache with
  /// no run to tell the new one (🔬the whole app under test: neither the
  /// cel pass nor the V row's step told once after either; the Surface's
  /// verifier saw the V row's ⚠ stay off, 2/2); and a row copied keeps its
  /// chain's objects (`effectsWithRowsRenamed`), as an attach row wears its
  /// base's, so two rows told one record.
  /// ⛔NOT IN [==]: it names whose outcome a run is, not what is drawn —
  /// two samples equal in all else draw one picture and fail alike.
  final FxPluginWorn? worn;

  /// What a plugin's effect is run with at this frame ([FxPluginRun]) —
  /// null for every other kind, and for a plugin's where it does not run:
  /// 🗣️I-132-Q34 a, anywhere in any chain, on a route that binds it, on a
  /// device that has the plugin (`deviceFxBinding`). A plugin's
  /// effect without one changes no pixel.
  final FxPluginRun? run;

  /// This sample, a mask's outline laid where [laid] carries the space it
  /// is drawn in — the sample itself where it is no mask drawn.
  ResolvedLayerEffect maskLaid(MaskLaid laid) => switch (drawn) {
    null => this,
    (:final shape, :final path, laid: _) => _but(
      drawn: (shape: shape, path: path, laid: laid),
    ),
  };

  /// This sample run with [run].
  ResolvedLayerEffect withRun(FxPluginRun run) => _but(run: run);

  /// This sample as it stands when its frame comes at [rate]: where it runs
  /// on by itself ([EffectKind.running]), its phase as far on as its speeds
  /// have taken it ([ran]), at no speed and nothing left to run — so two
  /// frames it stands alike at show one picture, as any other's do.
  ResolvedLayerEffect onTheClock(ProjectFrameRate rate) {
    final running = kind.running;
    final ran = this.ran;
    if (running == null || ran == null) {
      return this;
    }
    final (:speed, :phase, :turn) = running;
    final gone = turn * ran * rate.denominator / rate.numerator;
    return _but(
      onTime: [
        for (final EffectParameterSpec(:id) in specs)
          if (id == speed)
            0
          else if (id == phase)
            parameter(id) - gone
          else
            parameter(id),
      ],
    );
  }

  /// This sample but for what is given — [onTime] its values where its
  /// frame's second has them, which leaves it nothing to run.
  ResolvedLayerEffect _but({
    List<double>? onTime,
    Map<String, LayerId?>? layers,
    MaskDrawn? drawn,
    FxPluginRun? run,
  }) => ResolvedLayerEffect(
    kind: kind,
    plugin: plugin,
    values: onTime ?? values,
    stand: stand,
    points: points,
    layers: layers ?? this.layers,
    handDrawn: handDrawn,
    drawn: drawn ?? this.drawn,
    frame: frame,
    ran: onTime == null ? ran : null,
    worn: worn,
    run: run ?? this.run,
  );

  double parameter(String id) {
    final index = specs.indexWhere((spec) => spec.id == id);
    if (index < 0) {
      return 0;
    }
    return index < values.length ? values[index] : specs[index].defaultValue;
  }

  /// The ARGB colour parameter [id] holds ([EffectParameterUnit.color]).
  int color(String id) => parameter(id).toInt();

  /// Whether the flag parameter [id] is on ([EffectParameterUnit.flag]).
  bool flag(String id) => effectFlagIsOn(parameter(id));

  /// How much of what it makes it lays over what it was handed, 0…1
  /// ([effectOpacitySpec]) — whole for a kind that takes no such share
  /// ([EffectKind.takesEffectOpacity]).
  double get effectOpacity => kind.takesEffectOpacity
      ? parameter(effectOpacitySpec.id) / effectOpacitySpec.maximum
      : 1;

  /// This sample naming no row ([layers]) — as a row a chain reads wears
  /// its own: 🗣️I-132-Q22 a, a blur map's own blur map is not read.
  ResolvedLayerEffect get namingNoRow => _namesNoRow
      ? this
      : _but(layers: {for (final parameter in layers.keys) parameter: null});

  bool get _namesNoRow => layers.values.every((row) => row == null);

  /// Whether this sample changes no pixel: at its defaults, at its kind's
  /// [EffectKind.strength] of nothing, or laying none of what it makes
  /// ([effectOpacity]). Such an effect is dropped by the resolver, so
  /// nothing downstream ever pays for a filter that does nothing.
  ///
  /// A kind whose defaults change pixels never is
  /// ([EffectKind.changesNothingAtItsDefaults]): a cel number's letters are
  /// what it does, and what a plugin does at its defaults is the plugin's.
  ///
  /// A mask cuts from when it is drawn, whatever its values ([drawn]), and
  /// one another row tells runs from when it names one
  /// ([EffectKind.isToldByARow]).
  ///
  /// A sound's filter changes none at any value ([EffectKind.filtersSound]):
  /// what it does is the row's sound's, baked a span at a time.
  bool get isNoOp {
    if (kind.filtersSound) {
      return true;
    }
    if (kind == EffectKind.mask) {
      return drawn == null;
    }
    if (kind.takesEffectOpacity && effectOpacity <= 0) {
      return true;
    }
    if (kind.strength case final strength? when parameter(strength) <= 0) {
      return true;
    }
    if (kind.isToldByARow) {
      return _namesNoRow;
    }
    // A point put anywhere may move a pixel: its kind's part says whether.
    if (!kind.changesNothingAtItsDefaults ||
        points.values.any((at) => at != null) ||
        handDrawn.entries.any(
          (drawn) => drawn.value != _specOf(specs, drawn.key)?.restsDrawn,
        )) {
      return false;
    }
    for (
      var index = 0;
      index < specs.length && index < values.length;
      index++
    ) {
      if (values[index] != specs[index].defaultValue) {
        return false;
      }
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResolvedLayerEffect &&
          other.kind == kind &&
          other.plugin == plugin &&
          listEquals(other.values, values) &&
          other.stand == stand &&
          mapEquals(other.points, points) &&
          mapEquals(other.layers, layers) &&
          mapEquals(other.handDrawn, handDrawn) &&
          other.drawn == drawn &&
          other.ran == ran &&
          other.run == run &&
          (run != null || other.frame == frame);

  @override
  int get hashCode => Object.hash(
    kind,
    plugin,
    Object.hashAll(values),
    stand,
    Object.hashAll([
      for (final entry in points.entries) Object.hash(entry.key, entry.value),
    ]),
    Object.hashAll([
      for (final entry in layers.entries) Object.hash(entry.key, entry.value),
    ]),
    Object.hashAll([
      for (final entry in handDrawn.entries)
        Object.hash(entry.key, entry.value),
    ]),
    drawn,
    ran,
    run == null ? frame : null,
    run,
  );

  @override
  String toString() =>
      'ResolvedLayerEffect($kind, $values, $stand, $points, $layers)';
}

/// Where point [keys] ([LayerEffect.points]) stand at [time], a frame or
/// between two — their Position walked as a transform's is — null while
/// unkeyed: then the point is at rest, which only the paper says where that
/// is ([ResolvedLayerEffect.pointOnPaper]).
CanvasPoint? effectPointAt(TransformTrack keys, double time) =>
    resolveAnchorTrackAtTime(keys.position, time);

/// The pose what an effect keys as a transform's keeps with no key: a row's
/// at rest on [paper] ([layerIdentityPose]) — or that, its middle standing
/// [at] another place of it ([LayerEffect.restsAt]).
TransformPose restPoseOn(CanvasSize paper, {PaperShare at = paperMiddle}) =>
    layerIdentityPose(paper).copyWith(
      center: CanvasPoint(x: paper.width * at.x, y: paper.height * at.y),
    );

/// Where the picture of an effect that draws its own stands at one time:
/// [LayerEffect.stand]'s keys and the time to read them at — a frame, or
/// between two. The pose they make is the transform's own resolve of them
/// on the row's paper ([effectStandPose]); the paper is not the effect's to
/// know. Unkeyed, every time is 0: one stand, whatever the frame.
typedef EffectStand = ({TransformTrack keys, double time});

/// The lanes of [LayerEffect.stand] an effect keys, by the ids the
/// transform's lanes go by: Position and Scale, in that order.
///
/// 🗣️I-65-Q2 메모: 「위치/비율 두개 키」 — no Rotation.
const List<String> effectStandLanes = ['position', 'scale'];

/// [stand] at [time] ([EffectStand]).
EffectStand effectStandAt(TransformTrack stand, double time) =>
    (keys: stand, time: stand.isEmpty ? 0 : time);

/// Where [stand] puts the picture on [paper]: its keys resolved as a
/// transform's are ([TransformTrack.resolveAtTime]) — unkeyed, where a row
/// stands at rest: the paper's middle, at its size. A point, whose keys are
/// a transform's too, rests [at] its own place ([restPoseOn]).
///
/// 🗣️08-07: 「위치는 기본값으로 — 기본 트랜스폼 fx 의 위치 기준, 늘 하던 대로
/// 공통된 거 사용」.
TransformPose effectStandPose(
  EffectStand stand,
  CanvasSize paper, {
  PaperShare at = paperMiddle,
}) => stand.keys.resolveAtTime(
  time: stand.time,
  orElse: () => restPoseOn(paper, at: at),
);

/// Colour [keys] at [time], a frame or between two, walking channel by
/// channel ([argbKeySpace]) — unkeyed, [rest].
int effectColorAt(PropertyTrack<int> keys, double time, {required int rest}) =>
    keys.resolveAtTime(time: time, orElse: () => rest, space: argbKeySpace);

/// What the mask [effect] is drawn as at [time], a frame or between two —
/// null for one not drawn ([LayerEffect.drawn]). A box reads as whichever
/// box its Shape menu names there, and stays what it was drawn as while the
/// menu names a shape that is no box: that is what the next Draw draws.
///
/// 🗣️fx-masks-and-mattes (유저 2026-12-17): 「사각/원형은 ae처럼 바꿀수있고,
/// 폴리곤으로는 못바꾸고」.
MaskDrawn? maskDrawnAt(LayerEffect effect, double time) {
  final drawn = effect.drawn;
  if (drawn == null) {
    return null;
  }
  if (!drawn.isItsBox) {
    return (
      shape: drawn,
      path: drawnAt(effect, effect.specOf(maskPathId)!, time) as MaskPath,
      laid: null,
    );
  }
  final named = maskShapeAt(effect, time);
  return (
    shape: named.isItsBox ? named : drawn,
    path: MaskPath.none,
    laid: null,
  );
}

/// The word the Shape menu of the mask [effect] holds at [time], a frame or
/// between two: what it is drawn as next — and, drawn as a box, which box it
/// is ([maskDrawnAt]).
MaskShape maskShapeAt(LayerEffect effect, double time) =>
    MaskShape.values[effectValueAt(
      effect,
      effect.specOf(maskShapeId)!,
      time,
    ).round()];

/// How large the box of the mask [effect] is at [time], a frame or between
/// two.
({double width, double height}) maskSizeAt(LayerEffect effect, double time) {
  double at(String id) => effectValueAt(effect, effect.specOf(id)!, time);
  return (width: at(maskWidthId), height: at(maskHeightId));
}

/// What is drawn for [spec] of [effect] at [time], a frame or between two —
/// unkeyed, as the spec has it.
DrawnValue drawnAt(LayerEffect effect, EffectParameterSpec spec, double time) =>
    effect.handDrawn[spec.id]!.resolveAtTime(
      time: time,
      orElse: () => spec.restsDrawn!,
      space: drawnValueKeySpace,
    );

/// What lane [spec] of [effect] holds at [time], a frame or between two, as
/// the number [ResolvedLayerEffect.values] carries: a colour its ARGB
/// ([effectColorAt]), what is no number ([EffectParameterSpec.isANumber])
/// its spec's 0 ([ResolvedLayerEffect.points], [ResolvedLayerEffect.layers],
/// [ResolvedLayerEffect.drawn]) — any other its parameter's walk.
double effectValueAt(
  LayerEffect effect,
  EffectParameterSpec spec,
  double time,
) => switch (effect.colors[spec.id]) {
  final keys? => effectColorAt(
    keys,
    time,
    rest: spec.defaultValue.toInt(),
  ).toDouble(),
  null when !spec.isANumber => spec.defaultValue,
  null => effect
      .parameterOf(spec.id)
      .resolveAtTime(time, space: spec.keySpace),
};

/// Samples [effects] at [frameIndex], dropping the disabled ones and the
/// ones that resolve to a no-op. An empty result is the overwhelmingly
/// common case and every consumer treats it as "no filter work at all".
///
/// Each effect reads its keys where its [LayerEffect.basis] says, over
/// [blocks] — the blocks of the row whose chain this is, null for one that
/// has none ([fxReadFrame]). ⛔REQUIRED so every route answers whose blocks
/// it reads: a chain sampled without them goes on moving through the holds.
///
/// [worn] says whose chain it is, and whose picture it runs over — what a
/// plugin's sample tells its run's outcome by ([ResolvedLayerEffect.worn]);
/// null on a route that runs no plugin. ⛔REQUIRED for [blocks]' reason: a
/// route that forgot it would draw a failed plugin with no mark to say so.
List<ResolvedLayerEffect> resolveLayerEffectsAt({
  required List<LayerEffect> effects,
  required int frameIndex,
  required SplayTreeMap<int, TimelineExposure>? blocks,
  required EffectWorn? worn,
}) {
  if (effects.isEmpty) {
    return const [];
  }
  final resolved = <ResolvedLayerEffect>[];
  for (final effect in effectsAsTheyAct(effects)) {
    if (!effect.enabled) {
      continue;
    }
    final sample = sampleLayerEffectAt(
      effect,
      frameIndex: frameIndex,
      blocks: blocks,
      worn: worn,
    );
    if (sample.isNoOp) {
      continue;
    }
    resolved.add(sample);
  }
  return resolved.isEmpty ? const [] : frozenList(resolved);
}

/// [effect] sampled for what shows at [frameIndex] on a row whose blocks
/// are [blocks] — at the frame its basis reads its keys at ([fxReadFrame])
/// — every lane, whether or not the sample changes a pixel
/// ([resolveLayerEffectsAt] drops the ones that do not, and the
/// switched-off ones), worn as [worn] says.
///
/// 🚨★**THE ONE SAMPLER — the chain's, the After Effects script's and the
/// canvas box's.** A box asks where an effect STANDS, and a radial blur of
/// no Amount stands somewhere all the same. ↩️The box took the chain's
/// answer (`resolveLayerEffectsAt(…).single`), which drops what changes no
/// pixel: a radial blur freshly added threw where its centre was asked,
/// and the release build's grey error box veiled the canvas over a cross
/// no drag could take (a-radial-blur-centre-lane-veils-the-canvas).
/// ⛔[blocks] is REQUIRED for [resolveLayerEffectsAt]'s reason.
ResolvedLayerEffect sampleLayerEffectAt(
  LayerEffect effect, {
  required int frameIndex,
  required SplayTreeMap<int, TimelineExposure>? blocks,
  required EffectWorn? worn,
}) {
  final read = fxReadFrame(effect.basis, blocks, frameIndex);
  final time = read.toDouble();
  return ResolvedLayerEffect(
    kind: effect.kind,
    plugin: effect.plugin,
    values: [
      for (final spec in effect.specs) _sampledValueAt(effect, spec, time),
    ],
    stand: effect.kind.drawsItsOwnPicture
        ? effectStandAt(effect.stand, time)
        : null,
    points: {
      for (final MapEntry(key: id, value: keys) in effect.points.entries)
        id: effectPointAt(keys, time),
    },
    layers: effect.layers,
    handDrawn: {
      for (final spec in effect.specs)
        if (spec.restsDrawn != null && spec.unit != EffectParameterUnit.path)
          spec.id: drawnAt(effect, spec, time),
    },
    drawn: maskDrawnAt(effect, time),
    frame: effect.kind.readsTheFrame ? read : null,
    ran: _ranBy(effect, read),
    worn: switch ((effect.kind.runsApart, worn)) {
      (true, (:final owner, :final wearer)) => (
        owner: owner,
        effect: effect.id,
        wearer: wearer,
      ),
      _ => null,
    },
  );
}

double _sampledValueAt(
  LayerEffect effect,
  EffectParameterSpec spec,
  double time,
) => spec.clamp(effectValueAt(effect, spec, time));

/// How far [effect] has run by [frame] ([ResolvedLayerEffect.ran]): the speed
/// each frame from the first on shows, summed — and taken off for one before
/// the first. A speed stands from a key to the next
/// ([EffectParameterSpec.holds]), so each stretch is one product.
double? _ranBy(LayerEffect effect, int frame) {
  final running = effect.kind.running;
  if (running == null) {
    return null;
  }
  final spec = effect.kind.parameterSpec(running.speed)!;
  final keys = effect.parameterOf(spec.id).track.keys;
  double speedAt(int at) => _sampledValueAt(effect, spec, at.toDouble());
  final (from, to) = frame < 0 ? (frame, 0) : (0, frame);
  var ran = 0.0;
  for (var at = from; at < to;) {
    final next = math.min(keys.firstKeyAfter(at) ?? to, to);
    ran += speedAt(at) * (next - at);
    at = next;
  }
  if (ran == 0 && speedAt(frame) == 0) {
    return null;
  }
  return frame < 0 ? -ran : ran;
}

/// [effects] each as it stands when its frame comes at [rate]
/// ([ResolvedLayerEffect.onTheClock]) — [effects] itself where none of them
/// runs on by itself.
List<ResolvedLayerEffect> effectsOnTheClock(
  List<ResolvedLayerEffect> effects,
  ProjectFrameRate rate,
) =>
    effects.any((effect) => effect.ran != null)
    ? frozenList([for (final effect in effects) effect.onTheClock(rate)])
    : effects;

/// [color] as the step the composite lays ([EffectKind.layerColor]): after
/// everything a row's chain makes of its picture, before the row's strength
/// and blend.
///
/// 🚨★LAST, SO A ROW ON SHOWS IN ITS COLOUR WHATEVER ITS FX: the colour is
/// how the row is laid, as its strength and blend are, so whatever is baked
/// into the row's pictures — an fx over some of its frames, two blocks made
/// one — leaves it on the row and the picture as it was. Before the chain,
/// an fx baked into the cels would have run under the colour it ran over.
ResolvedLayerEffect layerColorStep(LayerColor color) => ResolvedLayerEffect(
  kind: EffectKind.layerColor,
  values: [color.main.toDouble(), color.sub.toDouble()],
);

/// Whether any of [effects] spreads pixels beyond their own coverage — the
/// blur question the folder-buffer decision and the dirty-bounds math ask.
bool resolvedEffectsSpreadPixels(List<ResolvedLayerEffect> effects) =>
    effects.any((effect) => effect.kind.spreadsPixels);

/// A NAMED key whose value moved in a chain edit — what the "same name,
/// same value" link has to carry to every other use of that name.
///
/// The naming space is one LANE of one effect: Blur A's radius and Blur
/// B's radius are different properties, so a name means nothing across
/// them. Linked rows share effect ids by construction, which is what lets
/// the same space span 겸용 cuts.
class NamedEffectKeyChange {
  const NamedEffectKeyChange({
    required this.effectId,
    required this.lane,
    required this.name,
    required this.held,
  });

  final EffectId effectId;

  /// The lane: a parameter's id, or one where the effect stands
  /// ([LayerEffect.standLaneOf]).
  final String lane;
  final String name;

  /// The value and both sides, carried together (F-84 실기, 유저
  /// 2026-09-12: 「싹다링크해야하는데」) — a number on a parameter, a point
  /// where the effect stands.
  final NamedKeyValue<Object?> held;
}

/// The named keys whose VALUE differs between [before] and [after] — the
/// propagation a chain write starts.
List<NamedEffectKeyChange> namedEffectKeyChanges(
  List<LayerEffect> before,
  List<LayerEffect> after,
) {
  if (before.isEmpty || after.isEmpty) {
    return const [];
  }
  final previous = {for (final effect in before) effect.id: effect};
  final changes = <NamedEffectKeyChange>[];
  for (final effect in after) {
    final old = previous[effect.id];
    if (old == null) {
      continue;
    }
    void moved(String lane, Map<String, NamedKeyValue<Object?>> keys) {
      for (final MapEntry(key: name, value: held) in keys.entries) {
        changes.add(
          NamedEffectKeyChange(
            effectId: effect.id,
            lane: lane,
            name: name,
            held: held,
          ),
        );
      }
    }

    for (final entry in effect.parameters.entries) {
      final oldTrack = old.parameters[entry.key]?.track;
      if (oldTrack == null) {
        continue;
      }
      // What counts as "moved" is the LANE's predicate ([movedNamedKeys]),
      // not this loop's: an effect parameter and a transform lane are the
      // same kind of thing to the link, and deciding it twice is how the
      // two would drift.
      moved(entry.key, movedNamedKeys(oldTrack, entry.value.track));
    }
    for (final MapEntry(key: lane, value: keys) in effect.colors.entries) {
      if (old.colors[lane] case final oldKeys?) {
        moved(lane, movedNamedKeys(oldKeys, keys));
      }
    }
    for (final MapEntry(key: lane, value: keys)
        in effect.handDrawn.entries) {
      if (old.handDrawn[lane] case final oldKeys?) {
        moved(lane, movedNamedKeys(oldKeys, keys));
      }
    }
    // Where it stands and its points are read as a transform's keys are,
    // by the transform's own reading of them.
    final stand = transformNamedKeyChanges(old.stand, effect.stand);
    moved('position', stand.position);
    moved('scale', stand.scale);
    for (final MapEntry(key: lane, value: keys) in effect.points.entries) {
      if (old.points[lane] case final oldKeys?) {
        moved(lane, transformNamedKeyChanges(oldKeys, keys).position);
      }
    }
  }
  return changes;
}

/// Every name [effects] use, with what it holds, lane by lane — what a row
/// that joins their naming space takes ([effectsWithNamedValues]).
List<NamedEffectKeyChange> effectNamesHeld(List<LayerEffect> effects) => [
  for (final effect in effects)
    for (final lane in effect.keyedLanes)
      for (final MapEntry(key: name, value: held)
          in effect.laneTrack(lane)!.heldByName.entries)
        NamedEffectKeyChange(
          effectId: effect.id,
          lane: lane,
          name: name,
          held: held,
        ),
];

/// The key [name] ALREADY holds in [effects], on one effect's one lane —
/// null when the name is free there.
///
/// This is the rename's pull: a key joining an existing name takes that
/// name's value rather than imposing its own. Callers ask it across the
/// whole naming space (this row AND its 겸용 siblings, which share effect
/// ids), so a free name here can still be taken next door.
PropertyKey<Object?>? namedEffectKey(
  List<LayerEffect> effects, {
  required EffectId effectId,
  required String lane,
  required String name,
  Set<int> excludeFrames = const {},
}) {
  for (final effect in effects) {
    if (effect.id == effectId) {
      return effect
          .laneTrack(lane)
          ?.keyForName(name, excludeFrames: excludeFrames);
    }
  }
  return null;
}

/// [effectId]'s [parameterId] in [effects], resolved at [frameIndex] — 0 when
/// the chain holds no such effect. The value a parameter lane shows and a key
/// freezes, whichever row's chain it is: a layer's or a track's, on either
/// panel (F-101 found the loop written three times).
double effectParameterValueAt(
  List<LayerEffect> effects,
  EffectId effectId,
  String parameterId,
  int frameIndex,
) => effectParameterValueAtTime(
  effects,
  effectId,
  parameterId,
  frameIndex.toDouble(),
);

/// [effectParameterValueAt] at a [time] between frames as well (I-89 ③).
double effectParameterValueAtTime(
  List<LayerEffect> effects,
  EffectId effectId,
  String parameterId,
  double time,
) {
  for (final effect in effects) {
    if (effect.id == effectId) {
      return switch (effect.specOf(parameterId)) {
        final spec? => effectValueAt(effect, spec, time),
        null => effect.parameterOf(parameterId).resolveAtTime(time),
      };
    }
  }
  return 0;
}

/// [effects] with every key carrying a change's name — on that change's own
/// lane — set to its value AND type. The other half of the link.
List<LayerEffect> effectsWithNamedValues(
  List<LayerEffect> effects,
  List<NamedEffectKeyChange> changes,
) {
  if (changes.isEmpty || effects.isEmpty) {
    return effects;
  }
  var result = effects;
  for (final change in changes) {
    final index = result.indexWhere((effect) => effect.id == change.effectId);
    if (index == -1) {
      continue;
    }
    final effect = result[index];
    final next = _withNamedValue(effect, change);
    if (next == null || next == effect) {
      continue;
    }
    result = [...result]..[index] = next;
  }
  return result;
}

/// [effect] with [change]'s name set on its lane — null where the effect
/// has no such lane. Where it stands takes the name as a transform's keys
/// do ([transformTrackWithNamedKeys]).
LayerEffect? _withNamedValue(
  LayerEffect effect,
  NamedEffectKeyChange change,
) {
  final named = {change.name: change.held};
  switch (effect.transformLaneAt(change.lane)) {
    case (:final keys, lane: 'position'):
      return effect.withTransformKeysAt(
        change.lane,
        transformTrackWithNamedKeys(
          keys,
          TransformNamedChanges(position: named.cast()),
        ),
      );
    case (:final keys, lane: 'scale'):
      return effect.withTransformKeysAt(
        change.lane,
        transformTrackWithNamedKeys(
          keys,
          TransformNamedChanges(scale: named.cast()),
        ),
      );
    case _:
      if (effect.colors[change.lane] case final keys?) {
        return effect.withColor(
          change.lane,
          keys.withNamedKeys(named.cast()),
        );
      }
      if (effect.handDrawn[change.lane] case final keys?) {
        return effect.withDrawn(change.lane, keys.withNamedKeys(named.cast()));
      }
      final parameter = effect.parameters[change.lane];
      if (parameter == null) {
        return null;
      }
      return effect.withParameter(
        change.lane,
        EffectParameter(
          value: parameter.value,
          track: parameter.track.withNamedKeys(named.cast()),
        ),
      );
  }
}

/// [effects] with every row they name ([LayerEffect.layers]) put through
/// [rowOf] — a copy's, whose rows are the copies of its source's (a
/// duplicated cut's, a linked cut's): what [rowOf] answers null for, they
/// name none. [effects] themselves where they name none.
///
/// ⛔ONE WAY a copy re-names its effects' rows — a copied row's with the
/// other rows it names (`Layer.namingRows`).
List<LayerEffect> effectsWithRowsRenamed(
  List<LayerEffect> effects,
  LayerId? Function(LayerId row) rowOf,
) => effects.every((effect) => effect.layers.values.every((row) => row == null))
    ? effects
    : [
        for (final effect in effects)
          effect.copyWith(
            layers: {
              for (final MapEntry(key: id, value: row)
                  in effect.layers.entries)
                id: row == null ? null : rowOf(row),
            },
          ),
      ];

/// [shape]'s chain STRUCTURE — which effects, in what order and folder, each
/// by its name and on or off — laid over [onto]'s own parameter values and
/// keyframe tracks.
///
/// This is what a 겸용 mirror writes into a sibling: which effects a row
/// carries is shared structure, but their numbers are lane content and
/// stay per-use ("존재는 공유, 내용은 각자"). Copying the chain verbatim
/// instead would wipe the sibling's keyframes, which is the whole reason
/// this merge exists.
///
/// Effects are matched by [LayerEffect.id] — linked rows are created by
/// copying, so a shared effect carries the same id in every use site. An
/// id present only in [shape] is genuinely new and arrives with its
/// defaults; one only in [onto] was removed and drops out.
List<LayerEffect> effectChainWithSharedShape(
  List<LayerEffect> shape, {
  required List<LayerEffect> onto,
}) {
  if (onto.isEmpty) {
    return shape;
  }
  final kept = {for (final effect in onto) effect.id: effect};
  return [
    for (final effect in shape)
      switch (kept[effect.id]) {
        // New here, or the id was reused for a different effect kind:
        // take the incoming one whole.
        null => effect,
        final existing when existing.kind != effect.kind => effect,
        // Same effect: keep this cut's numbers, take the shared switch, what
        // it is called, where it stands and what the keys are read at.
        final existing => existing.copyWith(
          name: effect.name,
          folderId: effect.folderId,
          enabled: effect.enabled,
          basis: effect.basis,
        ),
      },
  ];
}

/// Whether [a] and [b] are chains of one SHAPE ([effectChainWithSharedShape]
/// lays [b]'s over [a] as [a]): the same effects in the same order and
/// folders, each called and switched the same way and read at the same
/// basis — whatever their numbers.
bool sameEffectChainShape(List<LayerEffect> a, List<LayerEffect> b) {
  Object shapeOf(LayerEffect effect) => (
    effect.id,
    effect.kind,
    effect.name,
    effect.folderId,
    effect.enabled,
    effect.basis,
  );
  return a.length == b.length &&
      a.indexed.every((each) => shapeOf(each.$2) == shapeOf(b[each.$1]));
}
