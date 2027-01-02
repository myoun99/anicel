import '../../models/attached_layer_resolve.dart' show attachedBaseOf;
import '../../models/brush_frame_key.dart';
import '../../models/cel_pictures.dart';
import '../../models/cut_id.dart';
import '../../models/direction_spans_normalize.dart';
import '../../models/exposure_instruction.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_link_join.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../../models/row_settings.dart';
import '../../models/track_id.dart';
import '../commands/convert_to_linked_cut_plan.dart'
    show LayerMergeResolution, mirrorsHeldBy, mirrorsHungOn, mirrorsReplaced;
import '../commands/one_key_a_name.dart' show LinkedRow;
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
  RowsBeingLinked(this.project);

  /// The project as it stood before the linking.
  final Project project;

  /// Each touched cut's working rows — what the linking writes.
  final layersByCut = <CutId, List<Layer>>{};

  /// The cels joining a bank, from where their row kept them to where the
  /// bank does.
  final rekeys = <CelRekey>[];

  /// The link table with every link made so far.
  LayerLinkRegistry get linked => _linking.links;
  late final _linking = LinksInTheMaking(project.linkRegistry);

  /// The cels of each row joined so far that are the origin's now, by it.
  final _reaimed = <LinkedRow, Map<FrameId, FrameId>>{};

  /// The rows joined so far, each with the origin row it joined.
  final _joined = <({LayerLinkMember row, LayerLinkMember origin})>[];

  /// [cutId]'s working rows.
  List<Layer> of(CutId cutId) => layersByCut.putIfAbsent(
    cutId,
    () => [...requireCutPosition(project, cutId).cut.layers],
  );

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

  /// Where the row [layerId] of [side] keeps the picture [pictureId] under
  /// its own name.
  BrushFrameKey celKeyOf(
    LinkingSide side,
    LayerId layerId,
    PictureId pictureId,
  ) => BrushFrameKey(
    projectId: project.id,
    trackId: side.trackId,
    cutId: side.cutId,
    layerId: layerId,
    pictureId: pictureId,
  );

  /// The address that picture is kept at — the canonical key of
  /// the table as it stood BEFORE the linking, which the store holds it
  /// under. ↩️F-398 ⑤: the cels a linking moved went from the rows' own
  /// keys, which hold nothing when another of the group keeps the pictures —
  /// the move found nothing, and the drawing was gone.
  BrushFrameKey keptKeyOf(
    LinkingSide side,
    LayerId layerId,
    PictureId pictureId,
  ) => project.linkRegistry.canonicalCelKey(celKeyOf(side, layerId, pictureId));

  /// The row [layerId] of [side] as the link table names it.
  LayerLinkMember memberOf(LinkingSide side, LayerId layerId) =>
      LayerLinkMember(
        trackId: side.trackId,
        cutId: side.cutId,
        layerId: layerId,
      );

  /// [cutId]'s row [layerId] as it joins a bank: with the cels of every row
  /// linked with it already ([rowNamingItsFamilysCels]).
  Layer namingItsFamilysCels(CutId cutId, LayerId layerId) =>
      rowNamingItsFamilysCels(
        _rowOf(memberOf(sideOf(cutId), layerId)),
        _familyOf(cutId, layerId).map(_rowOf),
      );

  /// The cels of the synced attach row [into] that [origin]'s take the place
  /// of, each with the one that does ([mirrorsReplaced]) — its base joined
  /// before it.
  Map<FrameId, FrameId> mirrorsReplacedBy(
    LinkedRow origin, {
    required LinkedRow into,
  }) => mirrorsReplaced(
    _mirrorsOf(into),
    origins: _mirrorsOf(origin),
    reaimed: _baseReaimed(into),
  );

  Map<FrameId, FrameId> _mirrorsOf(LinkedRow row) => mirrorsHeldBy([
    of(row.cutId).byId(row.layerId)!,
    ..._familyOf(row.cutId, row.layerId).map(_rowOf),
  ]);

  /// The cels of the base [row] rides that are the origin's now.
  Map<FrameId, FrameId> _baseReaimed(LinkedRow row) {
    final rows = of(row.cutId);
    final base = attachedBaseOf(rows.byId(row.layerId)!, rows);
    return base == null
        ? const {}
        : _reaimed[(cutId: row.cutId, layerId: base.id)] ?? const {};
  }

  /// Has [row] and every row linked with it by now ([linked]) name the cels
  /// any of them does ([rowNamingItsFamilysCels]).
  void holdOneBank(LayerLinkMember row) {
    final members = linked
        .groupOf(cutId: row.cutId, layerId: row.layerId)!
        .members;
    final family = [for (final member in members) _rowOf(member)];
    for (final member in members) {
      _rewrite(member, (row) => rowNamingItsFamilysCels(row, family));
    }
  }

  /// Links [joiner], and every row it is linked with, to [origin]: the two
  /// are one row ([LinksInTheMaking.join]).
  void link({
    required LayerLinkMember origin,
    required LayerLinkMember joiner,
    required String? plannedGroupId,
  }) => _linking.join(
    origin: origin,
    joiner: joiner,
    plannedGroupId: plannedGroupId,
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
    final mirrors = _mirrorsOf((cutId: from, layerId: originRow.id));
    for (final joiner in _familyOf(into, targetRow.id)) {
      final place = (cutId: joiner.cutId, layerId: joiner.layerId);
      _joined.add((row: joiner, origin: joined));
      (_reaimed[place] ??= {}).addAll(resolution.retargetedFrameIds);
      _rewrite(
        joiner,
        (row) => directionRowSaying(
          _joinedRow(
            row,
            origin: originRow,
            bank: mergedBank,
            retargets: resolution.retargetedFrameIds,
          ).copyWith(
            baseFrameLinks: {
              for (final MapEntry(key: cel, value: mirror) in mirrorsHungOn(
                row.baseFrameLinks,
                origins: mirrors,
                reaimed: _baseReaimed(place),
              ).entries)
                // ↩️One the origin's namesake took the place of stayed on
                // the base's cel by the id that was gone, and the row was
                // given an empty one there (2027-01-02, 1.0.1 too).
                cel: resolution.retargetedFrameIds[mirror] ?? mirror,
            },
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

  /// Has each row riding one joined so far go by the cels its base shows now
  /// ([mirrorsHungOn]), one that joined none itself among them: the origin
  /// has none for it to join, and what is drawn on it is on those cels still
  /// — but where one of its own is on that cel already, in its cut or in one
  /// it is linked with.
  void rehangTheRowsLeft() {
    for (final cutId in {for (final (:row, origin: _) in _joined) row.cutId}) {
      final rows = of(cutId);
      for (final (index, row) in rows.indexed) {
        final place = (cutId: cutId, layerId: row.id);
        final reaimed = _baseReaimed(place);
        if (reaimed.isNotEmpty) {
          rows[index] = row.copyWith(
            baseFrameLinks: mirrorsHungOn(
              row.baseFrameLinks,
              origins: {
                for (final MapEntry(key: cel, value: mirror)
                    in _mirrorsOf(place).entries)
                  if (!reaimed.containsKey(cel)) cel: mirror,
              },
              reaimed: reaimed,
            ),
          );
        }
      }
    }
  }

  /// Sets each row joined as the origin it joined is ([rowSetAs]). What it is
  /// set to may NAME other rows ([Layer.rowsRead]), each named as the joined
  /// row's own cut has it by [linked]: the table with every link of the
  /// linking in it, so once, after the last one.
  void setTheRowsAsTheOriginsAre() {
    for (final (:row, :origin) in _joined) {
      final from = _rowOf(origin);
      LayerId? there(LayerId id) => linked.counterpartIn(
        cutId: origin.cutId,
        layerId: id,
        targetCutId: row.cutId,
      );
      _rewrite(row, (layer) => rowSetAs(from, row: layer, there: there));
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
    void moves(FrameId from, FrameId to) => rekeys.addAll([
      for (final picture in picturesOfCelOn(target.target, from))
        (
          keptKeyOf(targetSide, target.target.id, picture),
          keptKeyOf(originSide, origin.origin.id, picture.of(to)),
        ),
    ]);
    for (final MapEntry(key: from, value: to)
        in resolution.picturesHandedOver.entries) {
      moves(from, to);
    }
    // Which picture of its file a cel is says nothing on a row of another.
    final sameFile =
        origin.origin.mediaReference?.assetPath ==
        target.target.mediaReference?.assetPath;
    final joiningFrames = <Frame>[];
    for (final frameId in resolution.joiningFrameIds) {
      final under = resolution.joiningUnder[frameId] ?? frameId;
      moves(frameId, under);
      final frame = target.target.frameById(frameId)!;
      joiningFrames.add(
        frame.copyWith(
          id: under,
          filePicture: sameFile ? frame.filePicture : null,
        ),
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
    // How the rail stands is the group's from here on
    // (`LinkMirroredLayerFieldCommand`), as its settings are ([rowSetAs]).
    collapsed: origin.collapsed,
    foldedAttaches: origin.foldedAttaches,
    lanesExpanded: origin.lanesExpanded,
    expandedLaneGroups: origin.expandedLaneGroups,
  );
}
