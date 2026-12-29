// Per-lane key edits on a layer's EFFECT CHAIN, keyed by the lane ids
// [effectPropertyLanes] emits. Every function returns the edited chain (or
// null when the edit is a no-op / not an effect lane) — callers commit it as
// ONE undo step, exactly like the transform-lane helpers next door.
//
// The chain is a LIST, so each edit finds its effect by id, rebuilds that one
// entry and leaves the rest identical.
//
// 🚨WHERE AN EFFECT STANDS ITS PICTURE IS A TRANSFORM'S LANES (I-65): a cel
// number's Position and Scale ([LayerEffect.stand]) are edited by the
// transform's own verbs on that track — the reference fx's way (F-374) —
// so they key, take values, reset and name as a layer's do. So is a point
// (I-132-Q12 b, [LayerEffect.points]): a Position of its own. Every such
// lane is found by ONE question ([LayerEffect.transformLaneAt]). Its
// colours ([LayerEffect.colors]) are colour lanes, as an SE name tag's
// inks are (F-477): a key of the colour typed or picked, `#RRGGBB`. What is
// drawn by hand ([LayerEffect.handDrawn]) is keyed as it stands: a curve and
// a strip of colours as their windows write them ([drawnValueOf]), a mask's
// corners and a mesh's handles on the canvas alone.

import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/drawn_value.dart';
import '../../models/effect_layouts.dart' show lanesUnder;
import '../../models/fx_basis.dart';
import '../../models/layer_effect.dart';
import '../../models/mask_outline.dart';
import '../../models/mesh_shape.dart';
import '../../models/mesh_surface.dart';
import '../../models/property_track.dart';
import '../../models/transform_track.dart';
import 'drawn_value_text.dart';
import 'effect_lane_policy.dart';
import 'property_lane_lens.dart';
import 'se_name_tag_lane_editing.dart' show parseArgbInput;
import 'transform_lane_editing.dart'
    show
        laneResetAt,
        laneResetOver,
        transformLaneLens,
        transformTrackWithGroupReset,
        transformTrackWithLaneKeyToggled,
        transformTrackWithLaneValueEdited,
        transformTrackWithPositionDragged;

/// Adds a key at [frameIndex] holding the lane's RESOLVED value there (AE
/// behaviour: keying a property freezes its current value), or removes the
/// existing one — the keyframe navigator's diamond toggle.
///
/// Where an effect stands, and a point, is resolved on [paper], the paper
/// its row stands on, which says where it rests ([LayerEffect.restsAt]);
/// without one such a lane keys nothing.
List<LayerEffect>? effectsWithLaneKeyToggled(
  List<LayerEffect> effects, {
  required String laneId,
  required int frameIndex,
  CanvasSize? paper,
}) {
  if (frameIndex < 0) {
    return null;
  }
  if (_keptAsATransformOn(effects, laneId)) {
    return paper == null
        ? null
        : _editTransformLane(
            effects,
            laneId,
            (keys, lane) => transformTrackWithLaneKeyToggled(
              keys,
              laneId: lane,
              frameIndex: frameIndex,
              resolvedPose: effectStandPose(
                effectStandAt(keys, frameIndex.toDouble()),
                paper,
                at: _restOf(effects, laneId),
              ),
            ),
          );
  }
  if (_colorsOn(effects, laneId)) {
    return _editColor(
      effects,
      laneId,
      (keys, rest) => keys.keyAt(frameIndex) != null
          ? keys.withoutKey(frameIndex)
          : keys.withKey(
              frameIndex,
              effectColorAt(keys, frameIndex.toDouble(), rest: rest),
            ),
    );
  }
  if (_isDrawnOn(effects, laneId)) {
    return _editDrawn(
      effects,
      laneId,
      (effect, spec, keys) => keys.keyAt(frameIndex) != null
          ? keys.withoutKey(frameIndex)
          : keys.withKey(
              frameIndex,
              drawnAt(effect, spec, frameIndex.toDouble()),
            ),
    );
  }
  return _editParameter(effects, laneId, (parameter, spec) {
    if (parameter.track.keyAt(frameIndex) != null) {
      return parameter.copyWith(track: parameter.track.withoutKey(frameIndex));
    }
    return _keyedToShow(
      parameter,
      spec,
      frameIndex,
      parameter.resolveAt(frameIndex, space: spec.keySpace),
    );
  });
}

// 2026-08-08: `effectsWithLaneKeyMoved` went with the key marker's private
// drag. Re-timing is the span's move now — select the span, move the span
// ([laneSpanKeysShifted] on [effectLaneLens], every home's one move since
// F-374) — and a dead single-key mover left lying here is an invitation to
// wire the second grammar back.

/// The key window's write on effect lane [laneId] (F-17 · I-89): the keys
/// inside [frames] named as [naming] says (a null name un-names them) — all
/// collapsed onto ONE value, [adopted] where the name already holds one
/// elsewhere in the naming space — and then given [pick]: its sides alone
/// where the keys walk no path ([KeyTypePick.sidesAlone]) — a parameter's
/// — and all of it where they do, as a transform's Position's
/// ([effectLaneWalksAPath]). ONE write of the lane
/// ([PropertyTrack.withKeysWritten]), as a transform lane's. Null when
/// nothing changed.
///
/// The range form of naming — see [PropertyTrack.withRangeNamed] for why
/// the collapse is the intent rather than a side effect.
List<LayerEffect>? effectsWithLaneKeysWritten(
  List<LayerEffect> effects, {
  required String laneId,
  required Set<int> frames,
  ({String? name, int? preferredFrame})? naming,
  PropertyKey<Object?>? adopted,
  KeyTypePick pick = const KeyTypePick(),
}) {
  final walks = effectLaneWalksAPath(effects, laneId);
  return effectLaneLens(laneId)?.update(
    effects,
    <U>(PropertyTrack<U> lane) => lane.withKeysWritten(
      frames: frames,
      naming: naming == null
          ? null
          : (
              name: naming.name,
              adopted: adopted as PropertyKey<U>?,
              preferredFrame: naming.preferredFrame,
            ),
      pick: walks ? pick : pick.sidesAlone,
    ),
  );
}

/// Applies a value typed into a lane's value editor.
///
/// Editing a lane's value KEYS it at the playhead — always (R9 #18).
///
/// It used to write the static value while the parameter was unanimated,
/// which imitated AE's stopwatch: no stopwatch, no key. This app has no
/// stopwatch, and its ONE key affordance is the diamond — so the imitation
/// only meant that effects behaved unlike transforms, which key
/// unconditionally. One rule now: a value the user typed is a key.
///
/// The pixels do not move on the first edit: a track with a single key
/// resolves to that key at every frame, exactly as the static slot did.
///
/// [EffectParameter.value] STAYS — it carries the kind's spec default, and
/// it is the slot an AE-style stopwatch would switch off into if this app
/// ever grows one (the user's note when #18 was decided).
///
/// Where an effect stands, and a point, is typed as a transform's Position
/// and Scale are ([transformTrackWithLaneValueEdited]) — the Scale by the
/// transform tool's 「배율 연동」, [scaleLinked], as a layer's.
List<LayerEffect>? effectsWithLaneValueEdited(
  List<LayerEffect> effects, {
  required String laneId,
  required int frameIndex,
  required String input,
  required bool scaleLinked,
}) {
  if (frameIndex < 0) {
    return null;
  }
  if (_keptAsATransformOn(effects, laneId)) {
    return _editTransformLane(
      effects,
      laneId,
      (keys, lane) => transformTrackWithLaneValueEdited(
        keys,
        laneId: lane,
        frameIndex: frameIndex,
        input: input,
        scaleForm: effectStandScaleForm,
        scaleLinked: scaleLinked,
      ),
    );
  }
  // A row is picked, not keyed: the one row at every frame.
  if (_namesARowOn(effects, laneId)) {
    final row = effectLaneRowOf(input);
    return _editLane(
      effects,
      laneId,
      (effect, lane) =>
          effect.layers[lane] == row ? null : effect.withLayer(lane, row),
    );
  }
  if (_colorsOn(effects, laneId)) {
    final argb = parseArgbInput(input);
    return argb == null
        ? null
        : _editColor(
            effects,
            laneId,
            (keys, _) => keys.withKey(frameIndex, argb),
          );
  }
  if (_isDrawnOn(effects, laneId)) {
    return _editDrawn(
      effects,
      laneId,
      (_, spec, keys) => switch (drawnValueOf(spec, input)) {
        final drawn? => keys.withKey(frameIndex, drawn),
        null => null,
      },
    );
  }
  return _effectsWithNumberTyped(effects, laneId, frameIndex, input);
}

/// [effects] with lane [laneId]'s number keyed at [frameIndex] as [input] has
/// it; null where that is none.
List<LayerEffect>? _effectsWithNumberTyped(
  List<LayerEffect> effects,
  String laneId,
  int frameIndex,
  String input,
) => _editParameter(effects, laneId, (parameter, spec) {
  final value = parseEffectLaneValue(spec, input);
  return value == null
      ? null
      : _keyedToShow(parameter, spec, frameIndex, value);
});

/// AE's group Reset for ONE effect header (R5, user 2026-08-09) — the same
/// rule the transform group's takes: **키를 삭제하진 않고 값만 리셋**.
///
/// An effect parameter has BOTH a static slot and a track, so the two cases
/// separate cleanly: an unkeyed parameter resets its static value (no key is
/// authored — a reset must not turn a static property into an animated one),
/// and a keyed one takes the spec default at the scope frames with its
/// existing interpolation kept. Where the effect stands is reset as a
/// transform group is ([transformTrackWithGroupReset]): to where a row
/// stands at rest on [paper] — left as it is without one.
///
/// [keyedFramesOnly] tells the two scopes apart, exactly as it does for the
/// transform group: at the playhead a keyed lane MUST take a key (the only
/// way the value THERE can be the default), while a lane-range selection
/// means "reset the selected keys" and invents none.
///
/// Null when [laneId] is no header — an effect's, or one of a part of it,
/// which resets the values that stand in the part — or nothing changed.
List<LayerEffect>? effectsWithGroupReset(
  List<LayerEffect> effects, {
  required String laneId,
  required Iterable<int> frameIndexes,
  bool keyedFramesOnly = false,
  CanvasSize? paper,
}) {
  final header = effectHeaderOf(laneId);
  if (header == null) {
    return null;
  }
  final frames = frameIndexes.where((frame) => frame >= 0).toSet();
  if (frames.isEmpty) {
    return null;
  }
  return _editEffects(effects, header.effectId, (effect) {
    var next = effect;
    var changed = false;
    // Shown or not, where the whole effect is what is reset.
    final heads = header.part == null
        ? null
        : lanesUnder(effect, header.part).toSet();
    bool isHeaded(String lane) => heads?.contains(lane) ?? true;
    PropertyTrack<T> atRest<T>(
      PropertyTrack<T> keys,
      T rest,
      KeyValueSpace<T> space, {
      KeyExit? outgoing,
    }) => laneResetOver(
      keys,
      frames,
      (next, frame) =>
          laneResetAt(next, frame, rest, space: space, outgoing: outgoing),
      keyedFramesOnly: keyedFramesOnly,
    );
    for (final spec in effect.specs) {
      // A point goes back as where the effect stands does, below.
      if (!isHeaded(spec.id) || effect.points.containsKey(spec.id)) {
        continue;
      }
      // A mask's corners are what was drawn, and have no rest to go back
      // to; a command holds nothing.
      if (spec.unit == EffectParameterUnit.path ||
          spec.unit == EffectParameterUnit.command) {
        continue;
      }
      // Nor has a curve or a strip a static value, as a colour has none.
      if (effect.handDrawn[spec.id] case final keys?) {
        final reset = atRest(keys, spec.restsDrawn!, drawnValueKeySpace);
        if (reset != keys) {
          next = next.withDrawn(spec.id, reset);
          changed = true;
        }
        continue;
      }
      // A row has no keys: it goes back to none as an unkeyed parameter
      // goes back to its default.
      if (effect.layers.containsKey(spec.id)) {
        if (effect.layers[spec.id] != null) {
          next = next.withLayer(spec.id, null);
          changed = true;
        }
        continue;
      }
      // A colour has no static value: unkeyed it is already the rest.
      if (effect.colors[spec.id] case final keys?) {
        final reset = atRest(keys, spec.defaultValue.toInt(), argbKeySpace);
        if (reset != keys) {
          next = next.withColor(spec.id, reset);
          changed = true;
        }
        continue;
      }
      final parameter = effect.parameterOf(spec.id);
      if (parameter.track.isEmpty) {
        if (parameter.value == spec.defaultValue) {
          continue;
        }
        next = next.withParameter(
          spec.id,
          parameter.copyWith(value: spec.defaultValue),
        );
        changed = true;
        continue;
      }
      final track = atRest(
        parameter.track,
        spec.defaultValue,
        spec.keySpace,
        outgoing: spec.keyExit,
      );
      if (track == parameter.track) {
        continue;
      }
      next = next.withParameter(spec.id, parameter.copyWith(track: track));
      changed = true;
    }
    // Where it stands and each point, as a transform group is.
    TransformTrack? reset(TransformTrack keys, PaperShare at) {
      if (paper == null) {
        return null;
      }
      final rest = restPoseOn(paper, at: at);
      return transformTrackWithGroupReset(
        keys,
        frameIndexes: frames,
        identity: rest,
        // No anchor lane: nothing is reset to it.
        defaultAnchorPoint: rest.center,
        keyedFramesOnly: keyedFramesOnly,
      );
    }

    if (heads == null) {
      if (reset(effect.stand, paperMiddle) case final stand?) {
        next = next.copyWith(stand: stand);
        changed = true;
      }
    }
    for (final MapEntry(key: lane, value: keys) in effect.points.entries) {
      if (!isHeaded(lane)) {
        continue;
      }
      if (reset(keys, effect.restsAt(lane)) case final point?) {
        next = next.withTransformKeysAt(lane, point);
        changed = true;
      }
    }
    return changed ? next : null;
  });
}

/// The effect family's lane table. A lane is addressed by its parsed
/// (effectId, lane) over the chain — a different key law from the
/// fixed-field tracks, so the lens walks the list rather than reading a
/// field: a parameter's through [_editParameter], and where the effect
/// stands and a point through the transform's own table
/// ([transformLaneLens]) on the keys it keeps them in
/// ([LayerEffect.transformLaneAt]). The group header is a lane too (its keyed frames
/// are its members' union) but holds no track of its own, so an edit
/// through it answers null. Null for an id that is not an effect lane at
/// all.
///
/// The shared shift loop — transform/name-tag families ride the same one:
/// `LaneKeysShift.keysShifted` over this table.
LaneLens<List<LayerEffect>>? effectLaneLens(String laneId) =>
    parseEffectLaneId(laneId) == null ? null : _EffectLaneLens(laneId);

class _EffectLaneLens implements LaneLens<List<LayerEffect>> {
  const _EffectLaneLens(this.laneId);

  final String laneId;

  @override
  List<LayerEffect>? update(List<LayerEffect> effects, PropertyLaneEdit edit) =>
      _keptAsATransformOn(effects, laneId)
      ? _editTransformLane(
          effects,
          laneId,
          (keys, lane) => transformLaneLens(lane)?.update(keys, edit),
        )
      : _colorsOn(effects, laneId)
      ? _editColor(effects, laneId, (keys, _) => edit(keys))
      : _isDrawnOn(effects, laneId)
      ? _editDrawn(effects, laneId, (_, _, keys) => edit(keys))
      // A row and a command keep no keys to edit: no parameter's lane.
      : _editParameter(effects, laneId, (parameter, spec) {
          final next = edit(parameter.track);
          return next == null ? null : parameter.copyWith(track: next);
        });

  @override
  Set<int> keyFrames(List<LayerEffect> effects) =>
      effectLaneKeyFrames(effects, laneId);

  /// A lane's keys — none on a header, which keeps none of its own (its
  /// keys are its members').
  @override
  Map<int, PropertyKey<Object?>> keysOf(List<LayerEffect> effects) =>
      _readLane(
        effects,
        laneId,
        (effect, lane) => effect.laneTrack(lane)?.keys,
      ) ??
      const {};

  /// A parameter shows the number it holds ([formatEffectLaneValue]); a
  /// header holds none, where the effect stands and a point are points, as
  /// a transform's Position and Scale are, a colour is a colour and a row a
  /// row — as the effect holds them ([LayerEffect.parameters]), not as the
  /// lane's id would say: a plugin's ids are its own (I-132), and one may
  /// be an id of the app's of another unit. A copy off another row asks
  /// that row's chain, as it is copied (`LaneKeys.shown`).
  @override
  double? numberShown(List<LayerEffect> effects, double held) => _readLane(
    effects,
    laneId,
    (effect, lane) => effect.parameters.containsKey(lane) ? held : null,
  );

  /// A number given a parameter is held clamped to its range, as its value
  /// editor takes it typed ([parseEffectLaneValue]); a colour, a point and
  /// a row take none.
  @override
  double? numberHeld(List<LayerEffect> effects, double shown) => _readLane(
    effects,
    laneId,
    (effect, lane) => effect.parameters.containsKey(lane)
        ? effect.specOf(lane)!.clamp(shown)
        : null,
  );
}

/// Whether the keys of effect lane [laneId] of [effects] walk a path: where
/// an effect stands its picture, and a point — a Position of its own — as
/// a transform's Position does ([laneWalksAPath]); a parameter's never do.
/// Asked of the effect the lane is of ([LayerEffect.transformLaneAt]), not
/// of the id alone: a plugin's ids are its own (I-132).
bool effectLaneWalksAPath(List<LayerEffect> effects, String laneId) =>
    _readLane(
      effects,
      laneId,
      (effect, lane) => switch (effect.transformLaneAt(lane)) {
        (keys: _, lane: final kept) => laneWalksAPath(kept),
        null => false,
      },
    ) ??
    false;

/// What [read] answers of the effect a lane addresses, given the lane — a
/// parameter's id or one where the effect stands — null when the lane is a
/// header or its effect is not in the chain: the read twin of
/// [_editLane].
R? _readLane<R>(
  List<LayerEffect> effects,
  String laneId,
  R? Function(LayerEffect effect, String lane) read,
) {
  final address = parseEffectLaneId(laneId);
  final lane = address?.parameterId;
  if (address == null || lane == null) {
    return null;
  }
  for (final effect in effects) {
    if (effect.id == address.effectId) {
      return read(effect, lane);
    }
  }
  return null;
}

/// Rebuilds the effect a lane addresses through [edit], given the lane — a
/// parameter's id or one where the effect stands; null when the lane is a
/// header, its effect is not in the chain, or [edit] declines the change —
/// every lane's edit ([_editTransformLane], [_editParameter]) finds its
/// effect here.
List<LayerEffect>? _editLane(
  List<LayerEffect> effects,
  String laneId,
  LayerEffect? Function(LayerEffect effect, String lane) edit,
) {
  final address = parseEffectLaneId(laneId);
  final lane = address?.parameterId;
  if (address == null || lane == null) {
    return null;
  }
  return _editEffect(effects, address.effectId, (effect) => edit(effect, lane));
}

/// Where what [laneId] keys as a transform's stands with no key
/// ([LayerEffect.restsAt]).
PaperShare _restOf(List<LayerEffect> effects, String laneId) =>
    _readLane(effects, laneId, (effect, lane) => effect.restsAt(lane)) ??
    paperMiddle;

/// Whether [laneId] is one its effect in [effects] keeps as a transform's
/// lane — where it stands its picture, or a point
/// ([LayerEffect.transformLaneAt]).
bool _keptAsATransformOn(List<LayerEffect> effects, String laneId) =>
    _readLane(
      effects,
      laneId,
      (effect, lane) => effect.transformLaneAt(lane),
    ) !=
    null;

/// Rebuilds the keys a lane its effect keeps as a transform's lane
/// ([LayerEffect.transformLaneAt]) through [edit], handed the transform
/// lane it is, by its id; null when the lane is not one, the effect is
/// gone, or [edit] declines the change.
List<LayerEffect>? _editTransformLane(
  List<LayerEffect> effects,
  String laneId,
  TransformTrack? Function(TransformTrack keys, String lane) edit,
) => _editLane(
  effects,
  laneId,
  _keptEdited(
    (effect, lane) => effect.transformLaneAt(lane),
    (kept) => edit(kept.keys, kept.lane),
    (effect, lane, next) => effect.withTransformKeysAt(lane, next),
  ),
);

/// The edit [_editLane] makes of what an effect keeps at a lane — [keptAt]
/// reads it, null where it keeps none — rebuilt through [edit] and written
/// back by [put]; null when it keeps nothing there or [edit] declines the
/// change. ONE walk for a lane of every kind — a parameter's
/// ([_editParameter]), a colour's ([_editColor]), a mask's corners'
/// ([_editDrawn]), a transform's ([_editTransformLane]): each says only what
/// it keeps and how it is written.
LayerEffect? Function(LayerEffect effect, String lane)
_keptEdited<K extends Object, T extends Object>(
  K? Function(LayerEffect effect, String lane) keptAt,
  T? Function(K kept) edit,
  LayerEffect Function(LayerEffect effect, String lane, T next) put,
) => (effect, lane) {
  final kept = keptAt(effect, lane);
  final next = kept == null ? null : edit(kept);
  return next == null ? null : put(effect, lane, next);
};

/// [effects] with the keys effect lane [laneId] keeps as a transform's
/// lane rebuilt through [edit] — a canvas box's drag over the picture an
/// effect draws, on its stand's (F-477), or a point's cross, as a lane of
/// it is edited ([_editTransformLane]); null when the lane keeps none,
/// the effect is gone, or [edit] declines the change.
List<LayerEffect>? effectsWithTransformKeysEdited(
  List<LayerEffect> effects,
  String laneId,
  TransformTrack? Function(TransformTrack keys) edit,
) => _editTransformLane(effects, laneId, (keys, _) => edit(keys));

/// Whether [laneId] is a row of its effect in [effects] ([LayerEffect
/// .layers]).
bool _namesARowOn(List<LayerEffect> effects, String laneId) =>
    _readLane(
      effects,
      laneId,
      (effect, lane) => effect.layers.containsKey(lane),
    ) ??
    false;

/// Whether [laneId] is a colour of its effect in [effects] ([LayerEffect
/// .colors]).
bool _colorsOn(List<LayerEffect> effects, String laneId) =>
    _readLane(effects, laneId, (effect, lane) => effect.colors[lane] != null) ??
    false;

/// Whether [laneId] is drawn by hand on its effect in [effects]
/// ([LayerEffect.handDrawn]).
bool _isDrawnOn(List<LayerEffect> effects, String laneId) =>
    _readLane(
      effects,
      laneId,
      (effect, lane) => effect.handDrawn[lane] != null,
    ) ??
    false;

/// Rebuilds what is drawn on the lane [laneId] addresses through [edit],
/// handed its effect, its spec and its keys; null when the lane is not one,
/// the effect is gone, or [edit] declines the change.
List<LayerEffect>? _editDrawn(
  List<LayerEffect> effects,
  String laneId,
  PropertyTrack<DrawnValue>? Function(
    LayerEffect effect,
    EffectParameterSpec spec,
    PropertyTrack<DrawnValue> keys,
  )
  edit,
) => _editLane(effects, laneId, (effect, lane) {
  final (keys, spec) = (effect.handDrawn[lane], effect.specOf(lane));
  final next = keys == null || spec == null ? null : edit(effect, spec, keys);
  return next == null ? null : effect.withDrawn(lane, next);
});

/// Rebuilds the colour an effect's colour lane addresses through [edit],
/// handed its keys and its rest (the spec's default); null when the lane
/// is not one, the effect is gone, or [edit] declines the change.
List<LayerEffect>? _editColor(
  List<LayerEffect> effects,
  String laneId,
  PropertyTrack<int>? Function(PropertyTrack<int> keys, int rest) edit,
) => _editLane(
  effects,
  laneId,
  _keptEdited(
    (effect, lane) => switch ((effect.colors[lane], effect.specOf(lane))) {
      (final keys?, final spec?) => (keys: keys, rest: spec.defaultValue),
      _ => null,
    },
    (kept) => edit(kept.keys, kept.rest.toInt()),
    (effect, lane, next) => effect.withColor(lane, next),
  ),
);

/// Whether the key at [frameIndex] of effect lane [laneId] may give its
/// time up (I-89 ④): where the effect stands its picture, and a point,
/// as a transform's may ([transformLaneKeyCanRove]); a parameter's keys
/// walk no path, so none of theirs.
bool effectLaneKeyCanRove(
  List<LayerEffect> effects,
  String laneId,
  int frameIndex,
) =>
    _readLane(
      effects,
      laneId,
      (effect, lane) => switch (effect.transformLaneAt(lane)) {
        (:final keys, lane: final kept) => transformLaneKeyCanRove(
          keys,
          transformPropertyOfLaneId(kept)!,
          frameIndex,
        ),
        null => false,
      },
    ) ??
    false;

/// The lane's keyed frames — the keyframe navigator's ◀/▶ jump targets. A
/// header's are its members' ([lanesUnder]).
Set<int> effectLaneKeyFrames(List<LayerEffect> effects, String laneId) {
  final address = parseEffectLaneId(laneId);
  if (address == null) {
    return const {};
  }
  return {
    for (final effect in effects.headedBy(address.effectId))
      for (final lane in lanesUnder(effect, address.parameterId))
        ...?effect.laneTrack(lane)?.keys.keys,
  };
}

/// [effects] with the effect [effectId] rebuilt through [edit] — a mask
/// drawn, or its box or a corner dragged, which moves several of its lanes
/// at once; null when it is not there, or [edit] declines the change.
List<LayerEffect>? effectsWithEffectEdited(
  List<LayerEffect> effects,
  EffectId effectId,
  LayerEffect? Function(LayerEffect effect) edit,
) => _editEffect(effects, effectId, edit);

/// [parameter] keyed at [frame] for its lane to show [value] there, held to
/// its range.
EffectParameter _keyedToShow(
  EffectParameter parameter,
  EffectParameterSpec spec,
  int frame,
  double value,
) => parameter.copyWith(
  track: parameter.track.withKey(
    frame,
    spec.clamp(parameter.track.heldToShow(frame, spec.clamp(value))),
    outgoing: spec.keyExit,
  ),
);

/// [effect] with each of [values] keyed at [frame], by the parameter's id
/// and kept to its range — a mark or a mask's box dragged on the canvas,
/// which keys as a value typed into its lane does
/// ([effectsWithLaneValueEdited]).
LayerEffect effectKeyedAt(
  LayerEffect effect,
  int frame,
  Map<String, double> values,
) {
  var next = effect;
  for (final MapEntry(key: id, :value) in values.entries) {
    final spec = next.specOf(id)!;
    final parameter = next.parameterOf(id);
    next = next.withParameter(
      id,
      _keyedToShow(parameter, spec, frame, value),
    );
  }
  return next;
}

/// [effect] with its colour [colorId] keyed [argb] at [frame] — as one
/// picked in its lane is ([effectsWithLaneValueEdited]).
LayerEffect effectColouredAt(
  LayerEffect effect,
  int frame,
  String colorId,
  int argb,
) => effect.withColor(
  colorId,
  effect.colors[colorId]!.withKey(frame, argb),
);

/// [mask] at [frame] as the canvas has it — drawn there, or its box or one
/// of its corners dragged: each value handed keyed there, as one typed into
/// its lane is ([effectsWithLaneValueEdited]).
///
/// 🚨DRAWN ANEW AS ANOTHER SORT OF SHAPE, IT STARTS OVER: a box's keys say
/// nothing of a polygon's corners, nor a polygon's of a box, so a mask
/// [drawn] as the other sort keeps none of them. Drawn again as the sort it
/// was, it is the shape at that frame beside the shapes at the others —
/// and walks between them.
LayerEffect maskKeyedAt(
  LayerEffect mask,
  int frame, {
  CanvasPoint? center,
  double? width,
  double? height,
  double? rotation,
  MaskPath? path,
  MaskDrawn? drawn,
}) {
  var next = mask;
  if (drawn != null) {
    if (mask.drawn?.isItsBox != drawn.shape.isItsBox) {
      next = _maskUnkeyed(next);
    }
    next = next.copyWith(drawn: drawn.shape);
  }
  if (center != null) {
    next = next.withTransformKeysAt(
      maskCenterId,
      transformTrackWithPositionDragged(
        next.points[maskCenterId]!,
        frameIndex: frame,
        position: center,
      ),
    );
  }
  next = effectKeyedAt(next, frame, {
    maskWidthId: ?width,
    maskHeightId: ?height,
    maskRotationId: ?rotation,
  });
  final corners = path ??
      (drawn == null || drawn.shape.isItsBox ? null : drawn.path);
  return corners == null
      ? next
      : next.withDrawn(
          maskPathId,
          next.handDrawn[maskPathId]!.withKey(frame, corners),
        );
}

/// [effect], fx Mesh Warp, with handle [index] of the mesh as it is held at
/// [frame] ([meshCellsAt]) keyed there, carried [to]: a share of the paper.
LayerEffect meshKeyedAt(
  LayerEffect effect,
  int frame, {
  required int index,
  required CanvasPoint to,
}) {
  final time = frame.toDouble();
  final shape = drawnAt(effect, effect.specOf(meshId)!, time) as MeshShape;
  final (:columns, :rows) = meshCellsAt(effect, time);
  final was = MeshSurface(shape).goes(
    MeshShape.restOf(index, columns: columns, rows: rows),
  );
  return effect.withDrawn(
    meshId,
    effect.handDrawn[meshId]!.withKey(
      frame,
      shape.carriedOn(
        index,
        columns: columns,
        rows: rows,
        by: CanvasPoint(x: to.x - was.x, y: to.y - was.y),
      ),
    ),
  );
}

/// How many cells the mesh of [effect], fx Mesh Warp, is held by at [time].
({int columns, int rows}) meshCellsAt(LayerEffect effect, double time) {
  int cells(String id) {
    final spec = effect.specOf(id)!;
    return spec.clamp(effectValueAt(effect, spec, time)).round();
  }

  return (columns: cells(meshColumnsId), rows: cells(meshRowsId));
}

/// [mask] with no key of where it lies left.
LayerEffect _maskUnkeyed(LayerEffect mask) {
  var next = mask
      .withTransformKeysAt(maskCenterId, TransformTrack.empty())
      .withDrawn(maskPathId, PropertyTrack<DrawnValue>.empty());
  for (final id in const [maskWidthId, maskHeightId, maskRotationId]) {
    next = next.withParameter(
      id,
      next.parameterOf(id).copyWith(track: PropertyTrack<double>.empty()),
    );
  }
  return next;
}

/// [effects] with [effect] appended — "Add effect".
List<LayerEffect> effectsWithAdded(
  List<LayerEffect> effects,
  LayerEffect effect,
) => [...effects, effect];

/// [effects] without the one named by [effectId]; null when it is not there
/// (so the caller commits nothing).
List<LayerEffect>? effectsWithRemoved(
  List<LayerEffect> effects,
  EffectId effectId,
) {
  final next = [
    for (final effect in effects)
      if (effect.id != effectId) effect,
  ];
  return next.length == effects.length ? null : next;
}

/// [effects] with one entry's enable switch flipped (AE's per-effect fx
/// eyeball); null when the id is not present.
List<LayerEffect>? effectsWithEnabledToggled(
  List<LayerEffect> effects,
  EffectId effectId,
) => _editEffect(
  effects,
  effectId,
  (effect) => effect.copyWith(enabled: !effect.enabled),
);

/// [effects] with one entry called [name], null for its kind's own name
/// again; null when the id is not present or it is called so already.
List<LayerEffect>? effectsWithName(
  List<LayerEffect> effects,
  EffectId effectId,
  String? name,
) => _editEffect(
  effects,
  effectId,
  (effect) => effect.name == name ? null : effect.copyWith(name: name),
);

/// [effects] with [folder] over those of [held], standing where the first of
/// them did — holding none, right before [above], or at the end.
List<LayerEffect> effectsInAFolder(
  List<LayerEffect> effects,
  LayerEffect folder,
  Set<EffectId> held, {
  EffectId? above,
}) {
  // One whose folder goes in goes with it.
  bool goesIn(LayerEffect effect) =>
      held.contains(effect.id) &&
      !effects.ancestryOf(effect.folderId).any((up) => held.contains(up.id));
  final first =
      effects.where(goesIn).firstOrNull ??
      effects.where((effect) => effect.id == above).firstOrNull;
  return [
    for (final effect in effects) ...[
      if (effect.id == first?.id) folder.copyWith(folderId: first?.folderId),
      if (goesIn(effect))
        effect.copyWith(folderId: folder.id)
      else
        effect,
    ],
    if (first == null) folder,
  ];
}

/// [effects] in one folder called [name] — the one they all stand in already,
/// or one of their own under an id [mint] makes.
List<LayerEffect> effectsInOneFolder(
  List<LayerEffect> effects,
  String name, {
  required EffectId Function() mint,
}) {
  final outermost = [
    for (final effect in effects)
      if (effect.folderId == null) effect,
  ];
  if (outermost case [final sole] when sole.kind.groupsEffects) {
    return effectsWithName(effects, sole.id, name) ?? effects;
  }
  return effectsInAFolder(
    effects,
    LayerEffect(id: mint(), kind: EffectKind.folder, name: name),
    {for (final effect in outermost) effect.id},
  );
}

/// [effects] with one entry reading its keys by [basis] (I-120-Q10); null
/// when the id is not present or it already does.
List<LayerEffect>? effectsWithBasis(
  List<LayerEffect> effects,
  EffectId effectId,
  FxBasis basis,
) => _editEffect(
  effects,
  effectId,
  (effect) => effect.basis == basis ? null : effect.copyWith(basis: basis),
);

/// Rebuilds the ONE effect [effectId] names through [edit], returning the
/// chain with that slot replaced — null when the effect is not in the
/// chain, or [edit] declines the change by answering null.
///
/// The chain is a LIST, so every edit in this file is this walk: find by
/// id, rebuild the one entry, copy the list with that slot replaced. What
/// to DO with the found effect is the closure, which is why the group
/// reset, the parameter edits and the enable toggle can share it without
/// anything choosing between them.
List<LayerEffect>? _editEffect(
  List<LayerEffect> effects,
  EffectId effectId,
  LayerEffect? Function(LayerEffect effect) edit,
) {
  for (var index = 0; index < effects.length; index += 1) {
    final effect = effects[index];
    if (effect.id != effectId) {
      continue;
    }
    final edited = edit(effect);
    if (edited == null) {
      return null;
    }
    final next = List<LayerEffect>.of(effects);
    next[index] = edited;
    return next;
  }
  return null;
}

/// Every effect [effectId]'s header heads ([EffectFolderQueries.headedBy])
/// rebuilt through [edit] — null where none of them changes.
List<LayerEffect>? _editEffects(
  List<LayerEffect> effects,
  EffectId effectId,
  LayerEffect? Function(LayerEffect effect) edit,
) {
  List<LayerEffect>? edited;
  for (final effect in effects.headedBy(effectId)) {
    edited = _editEffect(edited ?? effects, effect.id, edit) ?? edited;
  }
  return edited;
}

/// Rebuilds the ONE effect a parameter lane addresses through [edit]; null
/// when the lane is not an effect parameter lane — one that holds a number
/// ([EffectParameterSpec.isANumber]) — the effect is gone, the parameter is
/// not part of its kind, or [edit] declines the change.
List<LayerEffect>? _editParameter(
  List<LayerEffect> effects,
  String laneId,
  EffectParameter? Function(EffectParameter parameter, EffectParameterSpec spec)
  edit,
) => _editLane(
  effects,
  laneId,
  _keptEdited(
    (effect, lane) => switch (effect.specOf(lane)) {
      final spec? when spec.isANumber => (
        parameter: effect.parameterOf(lane),
        spec: spec,
      ),
      _ => null,
    },
    (kept) => edit(kept.parameter, kept.spec),
    (effect, lane, next) => effect.withParameter(lane, next),
  ),
);
