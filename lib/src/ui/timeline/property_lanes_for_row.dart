import '../../models/attached_layer_resolve.dart';
import '../../models/canvas_size.dart';
import '../../models/fx_basis.dart';
import '../../models/fx_plugin_description.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_effect.dart'
    show
        effectParameterValueAtTime,
        effectStandAt,
        effectStandPose,
        paperMiddle;
import '../../models/layer_kind.dart';
import '../../models/reference_swap.dart' show referenceRedrawFor;
import '../../models/se_name_tag.dart' show SeNameTag;
import '../../models/track_transform_lane_carrier.dart';
import '../../models/transform_track.dart';
import '../../services/fx_plugins/fx_plugin_outcomes.dart';
import '../session/lane_edit_subject.dart' show rowLaneKeysOf;
import '../session/lane_homes.dart' show rowLaneExpression;
import 'effect_lane_policy.dart' show effectPropertyLanes, parseEffectLaneId;
import 'memo_token.dart' show ByList, BySet;
import 'number_lane.dart' show withNumberLanes;
import 'property_lane_model.dart';
import 'reference_lane_policy.dart'
    show referenceGroupHeader, referenceGroupLaneId, referencePropertyLanes;
import 'scale_lane_form.dart';
import 'se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId, seNameTagPropertyLanes;
import 'se_sound_lane_policy.dart'
    show seSoundGroupLaneId, seSoundPropertyLanes;
import 'transform_lane_policy.dart'
    show
        transformGroupHeaderLane,
        transformPropertyLanes,
        transformUnionHeader;

/// Whether [layer], among [rows], has any lane to twirl down — the question
/// a row's twirl asks, and the one [propertyLanesForRow] asks first: its
/// list is empty exactly where this says no. A camera row's lanes are its
/// cut's camera track, never none.
///
/// 🚨Card a-cut-change-rebuilds-the-conte-seats-looking-up-every-layer
/// (검증/메인PC 12-10, the AMMI OP): a conte seat's head built its whole list
/// of lanes, valued, at every cut a scrub crossed — the seat wears the new
/// cut's row — to read whether the list was empty: half of what laying the
/// head took.
bool rowTwirlsLanes(Layer layer, List<Layer> rows) => switch (layer.kind) {
  // An attach row riding its base's composite has no lanes of its own —
  // the header of where its file stands alone, where it shows one.
  _ when attachRowWearsBaseComposite(layer, rows) =>
    referenceRedrawFor(layer) != null && layer.mediaReference != null,
  // Spans of the global axis, no authoring inside a cut; and a row of a
  // kind this build has no word for, which is only deleted (🗣️ files-open-
  // across-versions-from-the-public-release-Q4, 12-10).
  LayerKind.transition || LayerKind.unread => false,
  // An adjustment row's twirl is its effects alone.
  LayerKind.adjustment => layer.effects.isNotEmpty,
  LayerKind.animation ||
  LayerKind.image ||
  LayerKind.storyboard ||
  LayerKind.instruction ||
  LayerKind.folder ||
  LayerKind.se ||
  LayerKind.camera => true,
};

/// THE property lanes a row contributes on the rail that asks, in display
/// order.
///
/// 🚨F-101 (유저 2026-09-12): 「스토리보드패널 se랑 타임라인패널 se랑 통일
/// 안되어있음. 뭐냐면 타임라인패널 se엔 네임태그등 fx 있는데 스토리보드패널엔
/// 네임태그가 없음. 이런거 다른거 확인해서 법 하나로 통일」. The storyboard built
/// its S rows' lanes itself — the Transform group, with Audio beside it — so
/// the name tag and the effects this list gives an SE row never reached it.
///
/// A row is read on one of two rails. A CUT's (the timeline, the X-sheet)
/// shows a track-SE row as the projection of the track's row; a TRACK's (the
/// storyboard) stands on that row's own axis. Which lanes, in which order and
/// which groups are open is one law on both, so it is this function, and the
/// two things that ARE the rail's come in as arguments:
///
///  * [valueSourceAt] — the row and frame a lane's value at a rail frame is
///    read off. Null leaves the lanes without a value: a rail with no cut to
///    read them in (the storyboard's conte rows in a gap, I-73 ④ⓔ). An S row
///    is never read so, and its name tag would resolve on the row itself;
///  * [poseCentre] — the frame an unkeyed pose sits in the middle of: the
///    open cut's canvas on a cut's rail, the camera frame on a track's rail,
///    where a row spans cuts and following the open one showed another
///    track's S row its defaults. Null leaves the pose and anchor lanes
///    without a value.
///
/// [rows] are the rows the attach question is asked among, and the ones
/// an effect's row parameter may name — what of them is read, a host keeps
/// its lanes by ([rowsLanesRead]). No session is read here, so a rail
/// that has none — the storyboard panel — asks it too; and for the same
/// reason [hasPlugin] comes in — whether this device has the plugin an
/// effect is of, the app's one list that every rail reads alike
/// (I-132-Q28). Null on a rail that is not told it: its effect headers read
/// as the app's own. [pluginOutcomes] comes in the same way: how this
/// device's plugin runs went, which a plugin's header shows.
///
/// The camera row is not read here: its lanes are the cut's camera track,
/// which only a cut's rail stands on (`timelineLanesForLayer`).
///
/// A V row is, by its lane carrier ([trackLaneCarrier]): its effects and
/// its burn-in, as an S row's effects and name tag — with no sound, and no
/// blocks for an fx to step on.
List<PropertyLaneRow> propertyLanesForRow({
  required Layer layer,
  required List<Layer> rows,
  required Set<String> expandedGroupKeys,
  required ({Layer layer, int frame}) Function(int frameIndex)? valueSourceAt,
  required CanvasSize? poseCentre,
  required bool Function(FxPluginDescription plugin)? hasPlugin,
  required FxPluginOutcomes? pluginOutcomes,
}) {
  if (!rowTwirlsLanes(layer, rows)) {
    return const [];
  }
  final source = valueSourceAt;
  final trackId = trackIdOfTransformLaneCarrier(layer.id);
  final hasBlocks = trackId == null && layer.fxBlocks != null;

  /// I-120-Q12: the rail frame whose value the canvas shows at rail
  /// [frame] for a group read by [basis] — on 「블록」 the head of the block
  /// it shows on the row its value is read off, carried back as far as the
  /// projection carried it (a projection moves a row's frames, never their
  /// spacing — [_sourceAtTime]).
  int shownFrame(FxBasis basis, int frame) {
    final at = source?.call(frame);
    if (at == null) {
      return frame;
    }
    return frame - at.frame + fxReadFrame(basis, at.layer.fxBlocks, at.frame);
  }

  /// I-68: a row that SHOWS a file has its reference fx — where the file
  /// stands, laid when its pixels are made, before any effect or transform
  /// reads them.
  final reference = referenceRedrawFor(layer) == null
      ? null
      : layer.mediaReference;
  final referenceExpanded = expandedGroupKeys.contains(
    laneGroupKey(layer.id, referenceGroupLaneId),
  );
  List<PropertyLaneRow> referenceLanes() => reference == null
      ? const []
      : referencePropertyLanes(
          reference,
          expanded: referenceExpanded,
          poseAt: source == null
              ? null
              : (time) {
                  final at = _sourceAtTime(source, time);
                  return (at.layer.mediaReference ?? reference).poseAtTime(
                    at.time,
                  );
                },
        );

  // Attach rows ride their BASE's transform/opacity lanes (W5 fx sharing)
  // — no lanes of their own; a row riding the conte authors its own fx and
  // has them (I-99). R9: the 공정 ORGANIZER folder joins
  // them. It follows its base like its members do, so a transform or
  // effect chain here would be a second answer competing with the base's;
  // leaving the lanes up while the label has no fx switch would also let a
  // chain be added that nothing could bypass.
  //
  // 🗣️I-120-Q25 (유저 2026-11-07 「어태치된 참조 행도 「参照」 묶음 하나만
  // 보인다」): that group alone stands, and its header's RASTERIZE is the
  // row's door. ↩️It stood nowhere: keys inside it had no place to be seen
  // or set.
  //
  // 🗣️attach-rows-lose-the-base-move-when-it-bakes-Q4 (유저 2026-11-11
  // 「기준만 따른다 — 어태치 줄의 참조 fx 이동은 없앤다」 · 「참조라고 법
  // 다른거 두지않고 법 통일.」): where its file stands is its base's, as its
  // transform is — the header alone, keyless, its RASTERIZE still the
  // row's door. ↩️Q25 read it as the row's own, and the group's lanes keyed
  // the row's file over its base's move.
  if (attachRowWearsBaseComposite(layer, rows)) {
    return [
      if (reference != null)
        referenceGroupHeader(
          TransformTrack.empty(),
          expanded: referenceExpanded,
        ),
    ];
  }

  // I-120-Q9: the transform's basis chip only where the row has blocks of
  // its own to step on — a folder's transform reads every frame.
  final transformBasisChip = hasBlocks ? layer.transformBasis : null;

  /// AE group collapse: the Transform group header always shows; its member
  /// lanes only while the layer's group is twirled open (default collapsed,
  /// host-owned per layer so it survives tab switches).
  List<PropertyLaneRow> collapsibleTransformGroup(
    List<PropertyLaneRow> group,
  ) {
    final expanded = expandedGroupKeys.contains(
      laneGroupKey(layer.id, transformGroupHeaderLane.laneId),
    );
    return [
      // The header carries the member lanes' KEY UNION (UI-R20 #13) —
      // one glance shows where the layer's transform keys sit even while
      // the group is collapsed. [transformUnionHeader] is THE union
      // derivation, shared with the camera row's summary markers (B4).
      transformUnionHeader(
        track: layer.transformTrack,
        expanded: expanded,
        // R8: the group's own switch — on every row that owns a transform.
        // The camera's lives on the cut's track, so its header shows none
        // and the row-level master covers it.
        enabled: layer.kind.hasLayerTransform
            ? layer.transformEnabled
            : null,
        basis: transformBasisChip,
      ),
      if (expanded) ...group.where((lane) => !lane.isGroupHeader),
    ];
  }

  /// The full AE Transform group — Anchor Point / Position / Scale /
  /// Rotation / Opacity — identical on EVERY layer-track kind (R6-④:
  /// SE/instruction match the drawing layers exactly; unified feel is the
  /// point, per user).
  List<PropertyLaneRow> layerTransformLanes() {
    final centre = poseCentre;
    return transformPropertyLanes(
      layer.transformTrack,
      scaleForm: scaleLaneFormOf(layer),
      includeAnchorAndOpacity: true,
      tellsApart: true,
      shownFrame: (frame) => shownFrame(layer.transformBasis, frame),
      poseAt: centre == null || source == null
          ? null
          : (time) {
              final at = _sourceAtTime(source, time);
              return at.layer.transformTrack.resolveAtTime(
                time: at.time,
                orElse: () => layerIdentityPose(centre),
              );
            },
      anchorAt: centre == null || source == null
          ? null
          : (time) {
              final at = _sourceAtTime(source, time);
              return resolveAnchorTrackAtTime(
                    at.layer.transformTrack.anchorPoint,
                    at.time,
                  ) ??
                  layerIdentityPose(centre).center;
            },
      opacityAt: source == null
          ? null
          : (time) {
              final at = _sourceAtTime(source, time);
              return resolveOpacityTrackAtTime(
                at.layer.transformTrack.opacity,
                at.time,
              );
            },
    );
  }

  /// The row's EFFECT lanes (R6), below its Transform group: one
  /// collapsible header per effect with its parameter lanes inside. Empty
  /// for every row that carries no effects, which is the default
  /// everywhere.
  List<PropertyLaneRow> layerEffectLanes() {
    final centre = poseCentre;
    if (layer.effects.isEmpty) {
      return const [];
    }
    return effectPropertyLanes(
      layer.effects,
      cutRows: rows,
      isExpanded: (header) =>
          expandedGroupKeys.contains(laneGroupKey(layer.id, header)),
      valueAt: source == null
          ? null
          : (effectId, parameterId, time) {
              final at = _sourceAtTime(source, time);
              return effectParameterValueAtTime(
                at.layer.effects,
                effectId,
                parameterId,
                at.time,
              );
            },
      // Where an effect stands its picture rests in the middle of the frame
      // an unkeyed pose sits in, as the row's own transform does, and a
      // point where the effect says ([LayerEffect.restsAt]).
      standAt: centre == null || source == null
          ? null
          : (effectId, lane, time) {
              final at = _sourceAtTime(source, time);
              final effect = at.layer.effects
                  .where((effect) => effect.id == effectId)
                  .firstOrNull;
              final keys = effect?.transformLaneAt(lane)?.keys;
              return effectStandPose(
                effectStandAt(keys ?? TransformTrack.empty(), at.time),
                centre,
                at: effect?.restsAt(lane) ?? paperMiddle,
              );
            },
      hasPlugin: hasPlugin,
      pluginOutcomes: switch (pluginOutcomes) {
        final outcomes? => (outcomes: outcomes, owner: trackId ?? layer.id),
        null => null,
      },
      rowHasBlocks: hasBlocks,
      shownFrame: shownFrame,
    );
  }

  List<PropertyLaneRow> lanesOfItsKind() {
    switch (layer.kind) {
      case LayerKind.camera:
        throw ArgumentError.value(
          layer.kind,
          'layer',
          'a camera row reads its cut — ask timelineLanesForLayer',
        );
      case LayerKind.se:
        // The row's sound leads the SE twirl-down (the row's main tool); the
        // name tag sits below, collapsed by default.
        //
        // R5 #7: the NAME TAG group is no effect. The row simply HAS one, the
        // way it has a transform track. I-140: so does its 「오디오」 group,
        // where its waveform lane stood. And its transform is the tag's pose,
        // a member of it ([SeNameTagPose], audio-fx-grows-like-the-pros-Q3 ·
        // Q4). ↩️R5 #7 stood the tag beside a Transform group of its own.
        final nameTag = layer.seNameTag ?? const SeNameTag();
        return [
          if (trackId == null)
            ...seSoundPropertyLanes(
              layer.seSound,
              expanded: expandedGroupKeys.contains(
                laneGroupKey(layer.id, seSoundGroupLaneId),
              ),
              soundAt: source == null
                  ? null
                  : (time) {
                      final at = _sourceAtTime(source, time);
                      return (sound: at.layer.seSound, time: at.time);
                    },
            ),
          ...layerEffectLanes(),
          ...seNameTagPropertyLanes(
            nameTag,
            expanded: expandedGroupKeys.contains(
              laneGroupKey(layer.id, seNameTagGroupLaneId),
            ),
            resolveAt: (frameIndex) {
              final at =
                  source?.call(frameIndex) ?? (layer: layer, frame: frameIndex);
              return (at.layer.seNameTag ?? const SeNameTag()).resolveAt(
                at.frame,
              );
            },
            pose: (
              track: layer.transformTrack,
              enabled: layer.transformEnabled,
              basis: transformBasisChip,
              lanes: [
                for (final lane in layerTransformLanes())
                  if (!lane.isGroupHeader) lane,
              ],
            ),
          ),
        ];
      case LayerKind.adjustment:
        // R6b: an adjustment row has no picture to move, so its twirl-down is
        // the Effects groups alone — its whole content.
        return layerEffectLanes();
      case LayerKind.transition:
        // Nothing to twirl down ([rowTwirlsLanes] said so before here): the
        // row carries transition spans and no authoring of its own inside a
        // cut. A lane here would be a second place to edit what the global
        // axis owns.
        return const [];
      case LayerKind.unread:
        // A row of a kind this build has no word for has nothing here to
        // set ([rowTwirlsLanes] said so before here): it is only deleted
        // (🗣️-Q4 12-10).
        return const [];
      case LayerKind.animation:
      case LayerKind.image:
      case LayerKind.storyboard:
      case LayerKind.instruction:
      // A folder's FX lanes ARE layer lanes (R27 #26 asked for the layer lane
      // grammar verbatim; now it is literally the same code path).
      case LayerKind.folder:
        // R9 #24: the list IS the pipeline — further from the row means
        // applied later. Effects first, then Transform at the bottom, which
        // is both AE's twirl-down (Masks → Effects → Transform) and what this
        // app already DOES: the pose wraps the draw while the effect filters
        // sit inside it, so the transform is genuinely last. Only the reading
        // order was upside down.
        //
        // A row that shows a file has its reference fx before them all.
        return [
          ...referenceLanes(),
          ...layerEffectLanes(),
          ...collapsibleTransformGroup(layerTransformLanes()),
        ];
    }
  }

  /// The number at [place] of what lane [laneId] goes by, at rail [frame] —
  /// at the frame its group is read at there, as the lane's value is.
  double? numberAt(String laneId, int place, int frame) {
    final basis = switch (parseEffectLaneId(laneId)?.effectId) {
      final id? =>
        layer.effects.where((effect) => effect.id == id).firstOrNull?.basis,
      null =>
        transformPropertyOfLaneId(laneId) == null
            ? null
            : layer.transformBasis,
    };
    final at = source!(basis == null ? frame : shownFrame(basis, frame));
    return rowLaneExpression(
      rowLaneKeysOf(at.layer),
      laneId,
    )?.numberAt(place, at.frame.toDouble());
  }

  return withNumberLanes(
    lanesOfItsKind(),
    numberAt: source == null ? null : numberAt,
    isOpen: (laneId) =>
        expandedGroupKeys.contains(laneGroupKey(layer.id, laneId)),
  );
}

/// Where a lane on a row reads its value at [time] — a frame, or between
/// two (a header graph's curve, I-89 ③): the row and frame [source] reads
/// the time's own frame off, carried the rest of the way. A projection
/// moves a row's frames, never the time between them.
({Layer layer, double time}) _sourceAtTime(
  ({Layer layer, int frame}) Function(int frameIndex) source,
  double time,
) {
  final frame = time.floor();
  final at = source(frame);
  return (layer: at.layer, time: at.frame + (time - frame));
}

/// What [propertyLanesForRow] reads of its rows, as a host keeps the lanes
/// by (`KeptLaneLists`): each row's id, name, kind, folder and the row it
/// is attached to, in their order — what the attach question
/// ([attachRowWearsBaseComposite]) and an effect's row parameter
/// (`effectPropertyLanes`' `cutRows`) read of them.
///
/// 🔬Card the-conte-rails-lane-rows-are-built-again-with-the-rail
/// (2026-11-21): ↩️each host kept the lanes by the list itself, and a twirl
/// — the rows handed over anew, one row's `lanesExpanded` the change —
/// read every other row's lanes again: folding S1 on the conte drew S2's
/// lane labels again, and they let their images go.
///
/// ⛔Every field either read takes of a row: one added there and left out
/// here is a lane kept across a change of it.
Object rowsLanesRead(List<Layer> rows) => ByList([
  for (final row in rows)
    (row.id, row.name, row.kind, row.folderId, row.attachedToLayerId),
]);

/// The groups open on [row] of [expandedGroupKeys], as a host keeps the
/// lanes by: all [propertyLanesForRow] reads of them — each read asks for
/// a group of the row's own ([laneGroupKey]).
///
/// 🔬Same card, the same day: ↩️kept by the set itself, a group twirled
/// open on one row — the set handed over anew — read every row's lanes
/// again.
Object groupsOpenOn(LayerId row, Set<String> expandedGroupKeys) => BySet({
  for (final key in expandedGroupKeys)
    if (parseLaneGroupKey(key)?.layerId == row) key,
});
