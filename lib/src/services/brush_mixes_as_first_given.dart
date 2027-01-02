import '../models/brush_preset.dart';
import 'brush_preset_defaults.dart';
import 'brush_stamps_where_they_stood.dart';

/// Says that the brushes it stands beside — a library, a brush pack — were
/// written since a mixing stamp moves its ink half way, as Clip Studio's
/// does: the mixing built-ins of one without it are read with the values
/// picked for that ([asTheyDrew]).
const String mixesHalfWayAStamp = 'mixesHalfWayAStamp';

/// What a file of brushes written today says of the laws it was written
/// under.
const Map<String, Object?> brushesDrawAsWritten = {
  stampsStandAtTheGap: true,
  mixesHalfWayAStamp: true,
};

/// The flow, the 물감 농도 and the texture's density each of these mixing
/// built-ins was given till 2027-01-02 — picked again that day, so that a
/// stroke on bare paper lies as dark as it did.
const Map<String, ({double flow, double density, double texture})>
mixesAsFirstGiven = {
  'builtin-pastel': (flow: 0.6, density: 0.85, texture: 0.7),
  'builtin-wet-watercolor': (flow: 0.5775, density: 0.6, texture: 1.0),
  'builtin-flat-wash': (flow: 0.6392, density: 0.7, texture: 1.0),
  'builtin-palette-knife': (flow: 1.0, density: 1.0, texture: 0.25),
};

/// [presets] as they drew when [file], which holds them, was written — its
/// laws are told by what it says ([brushesDrawAsWritten]).
List<BrushPreset> asTheyDrew(
  List<BrushPreset> presets, {
  required Map<String, dynamic> file,
}) => [
  for (final preset in presets)
    _standing(
      _mixing(preset, asPicked: file[mixesHalfWayAStamp] == true),
      atItsGap: file[stampsStandAtTheGap] == true,
    ),
];

BrushPreset _standing(BrushPreset preset, {required bool atItsGap}) =>
    atItsGap ? preset : withItsStampsWhereTheyStood(preset);

/// [preset] with each of its values that is the one a mixing built-in was
/// given turned to the one picked since; what somebody set otherwise stays.
///
/// ⚠️A brush of somebody's own stays as it is written: 유저 2027-01-02 on
/// the mixing (a-mixing-brush-mixes-as-clip-studio-does-Q1), 「이런 브러시는
/// 클튜기준으로만 맞추면됨」.
BrushPreset _mixing(BrushPreset preset, {required bool asPicked}) {
  final given = mixesAsFirstGiven[preset.id.value];
  if (asPicked || given == null) {
    return preset;
  }
  final held = preset.settings;
  final now = defaultBrushPresets
      .firstWhere((builtIn) => builtIn.id == preset.id)
      .settings;
  return preset.copyWith(
    settings: held.copyWith(
      flow: held.flow == given.flow ? now.flow : null,
      paintDensity: held.paintDensity == given.density
          ? now.paintDensity
          : null,
      textureDensity: held.textureDensity == given.texture
          ? now.textureDensity
          : null,
    ),
  );
}
