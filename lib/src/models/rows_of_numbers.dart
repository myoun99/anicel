import '../core/mapped_or_same.dart';
import 'canvas_size.dart';
import 'layer_effect.dart';
import 'layer_id.dart';
import 'property_track.dart';
import 'se_name_tag.dart';
import 'se_sound.dart';
import 'transform_track.dart';

/// THE ROWS WHOSE VALUES ARE NUMBERS — every one an expression may give the
/// value of ([KeyValueSpace.parts]) and another may follow — walked in one
/// place, each under the name it goes by.
///
/// A row is called by the lane it is — `rotation`, `fx:…:amount` — and,
/// from another layer's, by that layer before it: `layer-3/rotation`. So a
/// layer copied, or its effects laid on another, follows its own.

/// What is done to a row of numbers met at [lane]: the row to stand there.
/// [rest] is what it is with no key, null where its holder does not say.
typedef RowOfNumbersEdit =
    PropertyTrack<T> Function<T extends Object>(
      String lane,
      PropertyTrack<T> row, {
      required T? rest,
      required KeyValueSpace<T> space,
      int firstPart,
    });

/// The edit that calls the rows expressions ask for in other layers by what
/// [rowOf] says those layers are now — a copy's. One it answers null for
/// keeps its name, and is not there.
RowOfNumbersEdit followedLayersNamed(LayerId? Function(LayerId layer) rowOf) {
  String named(String row) {
    final past = row.indexOf('/');
    final layer = past < 0 ? null : rowOf(LayerId(row.substring(0, past)));
    return layer == null ? row : '${layer.value}${row.substring(past)}';
  }

  return _followedNamed(named);
}

/// The edit that calls each row an expression asks for what [named] calls
/// it.
RowOfNumbersEdit _followedNamed(String Function(String row) named) =>
    <T extends Object>(
      lane,
      row, {
      required rest,
      required space,
      firstPart = 0,
    }) => row.withExpression(row.expression?.naming(named));

/// Copies of [effects], each an effect of its own under an id [mint] makes
/// — those of a folder copied with them in its copy, and the rest in the
/// folder [inFolder] says of the one they stood in. One whose expressions
/// follow another of them follows that one's copy, not what it was copied
/// from.
///
/// ⛔ONE WAY an effect is copied beside its own: a paste, a duplicate, a
/// kept bundle laid.
List<LayerEffect> effectsCopied(
  List<LayerEffect> effects, {
  required EffectId Function() mint,
  EffectId? Function(EffectId folder)? inFolder,
}) {
  // The copy each folder went into last: rows of one link group hold the
  // same ids, and a folder stands before what it holds.
  final folders = <EffectId, EffectId>{};
  // And what each of one row's went into, a row's own ids standing once.
  var row = <EffectId, EffectId>{};
  final made = <({LayerEffect copy, Map<EffectId, EffectId> row})>[];
  for (final effect in effects) {
    final id = mint();
    if (row.containsKey(effect.id)) {
      row = {};
    }
    row[effect.id] = id;
    made.add((
      copy: effect.copyWith(
        id: id,
        folderId: switch (effect.folderId) {
          null => null,
          final folder => folders[folder] ?? inFolder?.call(folder),
        },
      ),
      row: row,
    ));
    folders[effect.id] = id;
  }
  return [
    for (final (:copy, :row) in made)
      ...effectsWithRowsOfNumbers(
        [copy],
        _followedNamed((name) => _copiedName(name, row)),
        paper: null,
      ),
  ];
}

/// What an effect's lane [name] calls is called among the [copies] of the
/// effects beside it — as it was, where its effect is none of them.
String _copiedName(String name, Map<EffectId, EffectId> copies) {
  for (final MapEntry(key: was, value: now) in copies.entries) {
    final at = effectRowName(was, '');
    if (name.startsWith(at)) {
      return effectRowName(now, name.substring(at.length));
    }
  }
  return name;
}

/// [track] with each row of it as [edit] leaves it, itself where none is
/// another; [rest] is where its holder stands with no key, and [called] what
/// its rows' names begin with.
TransformTrack transformWithRowsOfNumbers(
  TransformTrack track,
  RowOfNumbersEdit edit, {
  required TransformPose? rest,
  String called = '',
}) {
  final middle = rest?.center;
  PropertyTrack<double>? half(
    String lane,
    PropertyTrack<double>? row,
    double? rest, {
    int firstPart = 0,
  }) => row == null
      ? null
      : _changed(
          row,
          edit(
            '$called$lane',
            row,
            rest: rest,
            space: doubleKeySpace,
            firstPart: firstPart,
          ),
        );
  final anchorPoint = _changed(
    track.anchorPoint,
    edit(
      '${called}anchor-point',
      track.anchorPoint,
      rest: middle,
      space: pathKeySpace,
    ),
  );
  final position = track.halves != null
      ? null
      : _changed(
          track.position,
          edit(
            '${called}position',
            track.position,
            rest: middle,
            space: pathKeySpace,
          ),
        );
  final x = half('position-x', track.halves?.x, middle?.x);
  final y = half('position-y', track.halves?.y, middle?.y, firstPart: 1);
  final scale = _changed(
    track.scale,
    edit(
      '${called}scale',
      track.scale,
      rest: rest?.scale,
      space: pointKeySpace,
    ),
  );
  final rotation = half('rotation', track.rotation, rest?.rotationDegrees);
  final opacity = half('opacity', track.opacity, 1);
  return [
        anchorPoint,
        position,
        x,
        y,
        scale,
        rotation,
        opacity,
      ].every((row) => row == null)
      ? track
      : track.copyWith(
          anchorPoint: anchorPoint,
          position: position,
          positionX: x,
          positionY: y,
          scale: scale,
          rotation: rotation,
          opacity: opacity,
        );
}

/// [now], or null where it is what it [was].
PropertyTrack<T>? _changed<T>(PropertyTrack<T> was, PropertyTrack<T> now) =>
    identical(was, now) ? null : now;

/// [transformWithRowsOfNumbers] of an S row's sound.
SeSound soundWithRowsOfNumbers(SeSound sound, RowOfNumbersEdit edit) {
  final volume = _changed(
    sound.volume,
    edit('sound:volume', sound.volume, rest: 1.0, space: doubleKeySpace),
  );
  final pan = _changed(
    sound.pan,
    edit('sound:pan', sound.pan, rest: 0.0, space: doubleKeySpace),
  );
  return volume == null && pan == null
      ? sound
      : sound.copyWith(volume: volume, pan: pan);
}

/// [transformWithRowsOfNumbers] of a name tag's letters.
SeNameTag tagWithRowsOfNumbers(SeNameTag tag, RowOfNumbersEdit edit) {
  final keys = tag.track;
  if (keys == null) {
    return tag;
  }
  final size = _changed(
    keys.fontSize,
    edit(
      'name-tag:size',
      keys.fontSize,
      rest: tag.style.fontSize,
      space: doubleKeySpace,
    ),
  );
  final tracking = _changed(
    keys.letterSpacing,
    edit(
      'name-tag:tracking',
      keys.letterSpacing,
      rest: tag.style.letterSpacing,
      space: doubleKeySpace,
    ),
  );
  return size == null && tracking == null
      ? tag
      : tag.copyWith(
          track: keys.copyWith(fontSize: size, letterSpacing: tracking),
        );
}

/// [transformWithRowsOfNumbers] of a chain laid on [paper].
List<LayerEffect> effectsWithRowsOfNumbers(
  List<LayerEffect> effects,
  RowOfNumbersEdit edit, {
  required CanvasSize? paper,
}) => mappedOrSame(
  effects,
  (effect) => _effectWith(effect, edit, paper: paper),
);

LayerEffect _effectWith(
  LayerEffect effect,
  RowOfNumbersEdit edit, {
  required CanvasSize? paper,
}) {
  var made = effect;
  for (final spec in effect.specs) {
    final parameter = effect.parameters[spec.id];
    if (parameter == null || spec.keySpace.parts == null) {
      continue;
    }
    final row = _changed(
      parameter.track,
      edit(
        effectRowName(effect.id, spec.id),
        parameter.track,
        rest: parameter.value,
        space: spec.keySpace,
      ),
    );
    if (row != null) {
      made = made.withParameter(spec.id, parameter.copyWith(track: row));
    }
  }
  for (final lane in [
    ...effect.points.keys,
    if (effect.kind.drawsItsOwnPicture) ...effectStandLanes,
  ]) {
    final (:keys, lane: kept) = made.transformLaneAt(lane)!;
    final rest = paper == null
        ? null
        : restPoseOn(paper, at: effect.restsAt(lane));
    final next = kept == 'scale'
        ? _changed(
            keys.scale,
            edit(
              effectRowName(effect.id, lane),
              keys.scale,
              rest: rest?.scale,
              space: pointKeySpace,
            ),
          )
        : _changed(
            keys.position,
            edit(
              effectRowName(effect.id, lane),
              keys.position,
              rest: rest?.center,
              space: pathKeySpace,
            ),
          );
    if (next != null) {
      made = made.withTransformKeysAt(
        lane,
        kept == 'scale'
            ? keys.copyWith(scale: next)
            : keys.copyWith(position: next),
      );
    }
  }
  return made;
}

/// What row [lane] of effect [effect] is called — its lane's id.
String effectRowName(EffectId effect, String lane) =>
    'fx:${effect.value}:$lane';
