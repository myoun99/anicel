import '../../models/cut_camera.dart';
import '../../models/cut_id.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/project.dart';
import '../../models/property_track.dart';
import '../../models/transform_track.dart';
import '../project_lookup.dart' show requireLayerAnywhere;
import '../project_tree_editor.dart'
    show updateCutAnywhere, updateLayerAnywhere;
import 'link_mirror.dart' show linkMirrorTargets, transformTrackOfRow;

/// A row as a link group names it.
typedef LinkedRow = ({CutId cutId, LayerId layerId});

/// What a row's lanes hold: its transform — its cut's camera, for the
/// camera row ([transformTrackOfRow]) — and its effects.
typedef RowLanes = ({TransformTrack transform, List<LayerEffect> effects});

/// Names whose key becomes another, by the lane each is on: a transform's,
/// and an effect's.
typedef NamesReplaced = ({
  List<({TransformPropertyId lane, String name})> transform,
  List<({LayerEffect effect, String lane, String name})> effects,
});

/// [project] with [row] and every row 겸용 with it holding one key a name,
/// [row]'s word first — what rows just made one owe the link's law, "same
/// name, same key". Each key stays on its own frame, and a key of no name as
/// it was.
///
/// What an edit of a named key writes over its 겸용 siblings
/// ([transformTrackWithNamedKeys] · [effectsWithNamedValues]), of every name
/// at once, and of a camera's keys as of a transform's (🗣️유저 2026-09-11,
/// F-84: 「트랜스폼이나 카메라나 똑같으니까 법 싹 하나로 통일해줘」).
///
/// ↩️Two cuts converted to 겸용 each kept their own key of a name until the
/// first edit of either wrote it over the other's with no word (card
/// `a-conversion-leaves-same-named-keys-apart`).
Project withOneKeyAName(Project project, LinkedRow row) {
  final rows = _rowsLinkedWith(project, row);
  final held = [for (final each in rows) _lanesOf(project, each)];
  var next = project;
  for (final (index, each) in rows.indexed) {
    final named = _named(held[index], held);
    if (named != held[index]) {
      next = _withLanes(next, each, named);
    }
  }
  return next;
}

/// The names on [target]'s lanes whose key becomes another once it is linked
/// to [origin] ([withOneKeyAName]) — for the 안내문 to name, as it does the
/// drawings and the effects that go. None of an effect whose values the
/// group wears as one ([LayerKind.mirrorsEffects]): that one is named whole.
NamesReplaced namesReplacedByLinking(
  Project project, {
  required LinkedRow origin,
  required LinkedRow target,
}) {
  final before = _lanesOf(project, target);
  final after = _named(before, [
    for (final row in _rowsLinkedWith(project, origin)) _lanesOf(project, row),
  ]);
  return (
    transform: [
      for (final lane in TransformPropertyId.values)
        for (final name in _heldElse(
          transformLaneOf(before.transform, lane),
          transformLaneOf(after.transform, lane),
        ))
          (lane: lane, name: name),
    ],
    effects: [
      if (!requireLayerAnywhere(project, origin.layerId).kind.mirrorsEffects)
        for (final (index, effect) in before.effects.indexed)
          for (final lane in effect.keyedLanes)
            for (final name in _heldElse(
              effect.laneTrack(lane)!,
              after.effects[index].laneTrack(lane)!,
            ))
              (effect: effect, lane: lane, name: name),
    ],
  );
}

/// [row], then every other row 겸용 with it.
List<LinkedRow> _rowsLinkedWith(Project project, LinkedRow row) => [
  row,
  for (final other in linkMirrorTargets(
    project,
    cutId: row.cutId,
    layerId: row.layerId,
  ))
    if (other != row) other,
];

RowLanes _lanesOf(Project project, LinkedRow row) => (
  transform: transformTrackOfRow(
    project,
    cutId: row.cutId,
    layerId: row.layerId,
  ),
  effects: requireLayerAnywhere(project, row.layerId).effects,
);

Project _withLanes(Project project, LinkedRow row, RowLanes lanes) =>
    requireLayerAnywhere(project, row.layerId).kind == LayerKind.camera
    ? updateCutAnywhere(
        project,
        row.cutId,
        (cut) => cut.copyWith(camera: CutCamera.fromTrack(lanes.transform)),
      )!
    : updateLayerAnywhere(
        project,
        row.layerId,
        (layer) => layer.copyWith(
          transformTrack: lanes.transform,
          effects: lanes.effects,
        ),
      )!;

/// [lanes] with every name one of [rows] uses holding what the FIRST of them
/// to use it does.
RowLanes _named(RowLanes lanes, List<RowLanes> rows) {
  var (:transform, :effects) = lanes;
  // The first word is given last, so it is the one that stands.
  for (final row in rows.reversed) {
    transform = transformTrackWithNamedKeys(
      transform,
      transformNamesHeld(row.transform),
    );
    effects = effectsWithNamedValues(effects, effectNamesHeld(row.effects));
  }
  return (transform: transform, effects: effects);
}

/// The names of [before]'s keys that hold something else in [after].
Iterable<String> _heldElse(
  PropertyTrack<Object?> before,
  PropertyTrack<Object?> after,
) sync* {
  final now = after.heldByName;
  for (final MapEntry(key: name, value: held) in before.heldByName.entries) {
    if (now[name] != held) {
      yield name;
    }
  }
}
