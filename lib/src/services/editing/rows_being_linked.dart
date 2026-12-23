import '../../models/brush_frame_key.dart';
import '../../models/cut_id.dart';
import '../../models/direction_spans_normalize.dart';
import '../../models/exposure_instruction.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart'
    show effectChainWithSharedShape, effectsWithRowsRenamed;
import '../../models/layer_id.dart';
import '../../models/layer_link_join.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../../models/track_id.dart';
import '../commands/convert_to_linked_cut_plan.dart' show LayerMergeResolution;
import '../project_lookup.dart' show requireCutPosition;
import 'links_without_cuts.dart' show CelRekey;

/// One of the cuts rows are linked between: where it lives, the working
/// copy of its rows, and how long it runs.
typedef LinkingSide = ({
  TrackId trackId,
  CutId cutId,
  List<Layer> layers,
  int duration,
});

/// The rows of every cut a linking writes, as it writes them — each cut's
/// working copy, made the first time the linking touches the cut — with the
/// table that links them ([linked]) and the cels it moves ([rekeys]).
///
/// 🚨ONE way two rows that were each their own become one, whoever asks: a
/// cut converted to 겸용 (`ConvertToLinkedCutCommand`, whose private half
/// this was), and a file from before direction rows linked, as it opens
/// (`projectWithItsDirectionRowsLinked`, F-744).
final class RowsBeingLinked {
  RowsBeingLinked(this.project, [Map<CutId, List<Layer>>? before])
    : _before = before ?? {};

  /// The project as it stood before the linking.
  final Project project;

  /// The rows each touched cut had then, kept the first time only — a redo
  /// re-runs from the restored state.
  final Map<CutId, List<Layer>> _before;

  /// Each touched cut's working rows — what the linking writes.
  final layersByCut = <CutId, List<Layer>>{};

  /// The cels joining a bank, from where their row kept them to where the
  /// bank does.
  final rekeys = <CelRekey>[];

  /// The link table with every link made so far.
  LayerLinkRegistry get linked => _linked;
  late LayerLinkRegistry _linked = project.linkRegistry;

  /// The rows joined so far, each with the origin row it joined.
  final _joined = <({LayerLinkMember row, LayerLinkMember origin})>[];

  /// [cutId]'s working rows.
  List<Layer> of(CutId cutId) => layersByCut.putIfAbsent(cutId, () {
    final layers = requireCutPosition(project, cutId).cut.layers;
    _before.putIfAbsent(cutId, () => [...layers]);
    return [...layers];
  });

  /// [cutId] as a side a linking works on.
  LinkingSide sideOf(CutId cutId) {
    final position = requireCutPosition(project, cutId);
    return (
      trackId: position.track.id,
      cutId: cutId,
      layers: of(cutId),
      duration: position.cut.duration,
    );
  }

  /// Where the row [layerId] of [side] keeps the cel [frameId] under its
  /// own name.
  BrushFrameKey celKeyOf(LinkingSide side, LayerId layerId, FrameId frameId) =>
      BrushFrameKey(
        projectId: project.id,
        trackId: side.trackId,
        cutId: side.cutId,
        layerId: layerId,
        frameId: frameId,
      );

  /// The address the picture of that cel is kept at — the canonical key of
  /// the table as it stood BEFORE the linking, which the store holds it
  /// under. ↩️F-398 ⑤: the cels a linking moved went from the rows' own
  /// keys, which hold nothing when another of the group keeps the pictures —
  /// the move found nothing, and the drawing was gone.
  BrushFrameKey keptKeyOf(
    LinkingSide side,
    LayerId layerId,
    FrameId frameId,
  ) => project.linkRegistry.canonicalCelKey(celKeyOf(side, layerId, frameId));

  /// The row [layerId] of [side] as the link table names it.
  LayerLinkMember memberOf(LinkingSide side, LayerId layerId) =>
      LayerLinkMember(
        trackId: side.trackId,
        cutId: side.cutId,
        layerId: layerId,
      );

  /// Links [joiner], and every row it is linked with, to [origin]
  /// ([linkGroupsJoined]).
  void link({
    required LayerLinkMember origin,
    required LayerLinkMember joiner,
    required String? plannedGroupId,
  }) => _linked = _linked.copyWith(
    groups: linkGroupsJoined(
      _linked.groups,
      origin: origin,
      joiner: joiner,
      plannedGroupId: plannedGroupId,
    ),
  );

  /// The row [target] of the cut [into] is linked to [origin] of the cut
  /// [from] as [resolution] says: the target row adopts the merged bank, its
  /// superseded drawings re-aimed at the origin's, and so does every row it
  /// was 겸용 with already (F-398 ⑤: the target's family joins the origin's,
  /// and its rows would still show the drawings the origin's replaced).
  void linkPair({
    required ({CutId from, Layer origin}) origin,
    required ({CutId into, Layer target}) target,
    required LayerMergeResolution resolution,
    required String? plannedGroupId,
  }) {
    final (:from, origin: originRow) = origin;
    final (:into, target: targetRow) = target;
    final mergedBank = _mergedBank(origin, target, resolution);
    final family = _familyOf(from, originRow.id);
    // What the drawings the target's blocks are re-aimed at say: a drawing
    // says one thing wherever it is shown ([directionRowSaying]).
    final said = <FrameId, ExposureInstruction?>{
      if (originRow.kind.spansRideBlocks)
        for (final member in family)
          ...saidByDirectionDrawings(_rowOf(member)),
    };
    _adopt(mergedBank, family);

    final joined = memberOf(sideOf(from), originRow.id);
    for (final joiner in _familyOf(into, targetRow.id)) {
      _joined.add((row: joiner, origin: joined));
      _rewrite(
        joiner,
        (row) => directionRowSaying(
          _joinedRow(
            row,
            origin: originRow,
            bank: mergedBank,
            retargets: resolution.retargetedFrameIds,
          ),
          said,
        ),
      );
    }

    link(
      origin: joined,
      joiner: memberOf(sideOf(into), targetRow.id),
      plannedGroupId: plannedGroupId,
    );
  }

  /// The origin and every row 겸용 with it already, its [family], adopt the
  /// merged [bank] — a group's rows hold one bank — each keeping any cel it
  /// held that the origin's list did not. ↩️The origin's row alone did, the
  /// rest left to gain the joiners "on their next bank edit": a group parted
  /// before that (링크 해제, 동기 해제) copied the pictures each part's rows
  /// list, and a joiner's picture was gone from the part that had not gained
  /// it (F-555's linked paste, which converts, 2026-11-04).
  void _adopt(List<Frame> bank, List<LayerLinkMember> family) {
    final banked = {for (final frame in bank) frame.id};
    for (final member in family) {
      _rewrite(
        member,
        (row) => row.copyWith(
          frames: [
            ...bank,
            for (final frame in row.frames)
              if (!banked.contains(frame.id)) frame,
          ],
        ),
      );
    }
  }

  /// Gives each row joined the rest of what its group wears as one
  /// ([_joinedRow]) — what may NAME other rows ([Layer.rowsRead]), each
  /// named as the joined row's own cut has it by [linked]: the table with
  /// every link of the linking in it, so once, after the last one.
  ///
  /// - The effects: the chain's shape, and its values too of a kind whose
  ///   chain is what the row is ([LayerKind.mirrorsEffects]) — as a write
  ///   of them crosses (`CutCommandCoordinator.layerEffectsCommands`).
  /// - The matte. One lent that reaches no row there leaves the joined row
  ///   as it was (`UpdateLayerMatteCommand`).
  void readTheRowsTheOriginsDo() {
    for (final (:row, :origin) in _joined) {
      final from = _rowOf(origin);
      LayerId? there(LayerId id) => linked.counterpartIn(
        cutId: origin.cutId,
        layerId: id,
        targetCutId: row.cutId,
      );
      final chain = effectsWithRowsRenamed(from.effects, there);
      final matte = from.matte;
      final lent = matte == null ? null : there(matte.row);
      _rewrite(
        row,
        (layer) => layer.copyWith(
          effects: from.kind.mirrorsEffects
              ? chain
              : effectChainWithSharedShape(chain, onto: layer.effects),
          matte: matte == null
              ? null
              : lent == null
              ? layer.matte
              : matte.copyWith(row: lent),
        ),
      );
    }
  }

  Layer _rowOf(LayerLinkMember member) =>
      of(member.cutId).firstWhere((layer) => layer.id == member.layerId);

  void _rewrite(LayerLinkMember member, Layer Function(Layer row) update) {
    final layers = of(member.cutId);
    final index = layers.indexWhere((layer) => layer.id == member.layerId);
    layers[index] = update(layers[index]);
  }

  /// The origin's bank with the target's joining cels after it — the cels
  /// moved, as [rekeys], from where the target's family keeps them to
  /// where the origin's does ([keptKeyOf]).
  List<Frame> _mergedBank(
    ({CutId from, Layer origin}) origin,
    ({CutId into, Layer target}) target,
    LayerMergeResolution resolution,
  ) {
    final originSide = sideOf(origin.from);
    final targetSide = sideOf(target.into);
    void moves(FrameId from, FrameId to) => rekeys.add((
      keptKeyOf(targetSide, target.target.id, from),
      keptKeyOf(originSide, origin.origin.id, to),
    ));
    for (final MapEntry(key: from, value: to)
        in resolution.picturesHandedOver.entries) {
      moves(from, to);
    }
    final joiningFrames = <Frame>[];
    for (final frameId in resolution.joiningFrameIds) {
      final under = resolution.joiningUnder[frameId] ?? frameId;
      moves(frameId, under);
      final frame = target.target.frameById(frameId)!;
      joiningFrames.add(
        under == frameId ? frame : frame.copyWith(id: under),
      );
    }
    return [...origin.origin.frames, ...joiningFrames];
  }

  /// [cutId]'s row [layerId] and every row it was 겸용 with already — its
  /// family. A pair joins the target's to the origin's (F-398 ⑤), and none
  /// of the one is the other's: a pair 겸용 already is no pair
  /// (`planConvertToLinkedCut`).
  List<LayerLinkMember> _familyOf(CutId cutId, LayerId layerId) =>
      project.linkRegistry
          .groupOf(cutId: cutId, layerId: layerId)
          ?.members ??
      [memberOf(sideOf(cutId), layerId)];

  /// [row], a row of the target's family, joined to [origin]'s: it adopts
  /// the merged [bank] and its exposures RE-TARGET conflicting frames onto
  /// the origin's ([retargets], 원본 승리) — the timeline numbers stay.
  Layer _joinedRow(
    Layer row, {
    required Layer origin,
    required List<Frame> bank,
    required Map<FrameId, FrameId> retargets,
  }) => row.copyWith(
    frames: bank,
    timeline: {
      for (final MapEntry(:key, value: entry) in row.timeline.entries)
        key: switch (retargets[entry.frameId]) {
          final replacement? => entry.copyWith(frameId: replacement),
          null => entry,
        },
    },
    // What a link group wears as one (`LinkMirroredLayerFieldCommand`) is
    // the group's from here on — the origin's, as its pictures are, and as
    // the fields the two CUTS share are (🗣️유저 2026-12-17: 「원본 것으로
    // (그림처럼 원본 승리)」). ↩️The folds and the twirls alone were (F-302,
    // F-360): the label, the blend, the opacity and the rest stayed apart
    // until the next press of one wrote them all.
    mark: origin.mark,
    blendMode: origin.blendMode,
    opacity: origin.opacity,
    layerColor: origin.layerColor,
    onTimesheet: origin.onTimesheet,
    clipsToBelow: origin.clipsToBelow,
    transformEnabled: origin.transformEnabled,
    transformBasis: origin.transformBasis,
    collapsed: origin.collapsed,
    foldedAttaches: origin.foldedAttaches,
    lanesExpanded: origin.lanesExpanded,
    expandedLaneGroups: origin.expandedLaneGroups,
  );
}
