import '../../models/attached_layer_resolve.dart'
    show isAttachedLayer, newAttachedRowIndex;
import '../../models/attached_placement.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_folder.dart' show attachOrganizerBaseOf;
import '../../models/layer_id.dart';
import '../../models/layer_link_join.dart';
import '../../models/layer_link_registry.dart';
import '../../models/new_row_placement.dart' show newRowPlacement;
import '../../models/project.dart';
import '../brush_frame_store.dart';
import '../command.dart';
import '../editing/default_layer_helpers.dart';
import '../editing/links_without_cuts.dart' show CelRekey;
import '../editing/rows_being_linked.dart';
import '../project_lookup.dart';
import '../project_tree_editor.dart';
import '../project_repository.dart';
import 'convert_to_linked_cut_plan.dart';
import 'link_group_parts.dart' show LinkPartCopies, LinkPartCopy;
import 'link_mirror.dart' show linkedCutSiblings, mirroredInsertionIndex;
import 'linked_cut_field_command.dart' show withLinkedCutFieldsOf;

/// 겸용 변경 (L2b): links [targetCutId] to [originCutId] AFTER both were
/// drawn — the "타이밍까지 통째 겸용 = 복제→변경" path and the standalone
/// convert. Matches drawing layers by name and merges their banks with
/// **원본 승리**: conflicting target cels are superseded by the origin's;
/// unique target cels JOIN the shared bank; one-side-only layers UNION
/// into the other with empty timelines (완전 미러). The target's timeline
/// numbers stay put — only the pictures link ("겸용 설정은 그림만 잇는다").
///
/// The origin's other 겸용 siblings take the rows the origin takes in from
/// the target the same way, each its own copy linked with them, and the
/// target's siblings the rows the target takes in; a target 겸용 already
/// brings its family into the origin's (F-398).
///
/// The family it makes is one answer for the fields a 겸용 pair shares —
/// the guides, the colour label, the sheet, the conte room, the fixed lines
/// and the staff — and the answer is the origin's, as a 겸용 made of it
/// starts with them ([withLinkedCutFieldsOf]). 🗣️유저 2026-12-17 04:37
/// (a-duplicated-or-pasted-cut-drops-its-drawing-guides-Q1 = a): 「원본
/// 것으로 (그림처럼 원본 승리)」. ↩️Each cut kept its own until the next edit
/// of one of them wrote them all.
///
/// Undo is snapshot-based: every changed layer's before-state, the
/// registry, the joined-cel rekeys, and the union-copy ids — restored in
/// reverse. One undo step for the whole conversion.
class ConvertToLinkedCutCommand implements Command {
  ConvertToLinkedCutCommand({
    required this.repository,
    required this.brushFrameStore,
    required this.originCutId,
    required this.targetCutId,
    required this.unionLayerIdMap,
    required this.newGroupIdBySource,
    required this.coveringFrameIdBySource,
    this.siblingUnionLayerIdMap = const {},
    this.siblingCoveringFrameIds = const {},
  });

  final ProjectRepository repository;
  final BrushFrameStore brushFrameStore;
  final CutId originCutId;
  final CutId targetCutId;

  /// Planned ids for the union copies: source (cut, layer) → new layer id
  /// in the OTHER cut. Keyed by the owning cut so origin-only and
  /// target-only copies never collide.
  final Map<(CutId, LayerId), LayerId> unionLayerIdMap;

  /// Planned registry group ids for pairs/unions not linked yet, keyed by
  /// the origin-side (or origin-only / target-only) source layer id.
  final Map<LayerId, String> newGroupIdBySource;

  /// The planned fresh panel of each union copy born covering the cut it
  /// lands in (F-99), keyed like [unionLayerIdMap].
  final Map<(CutId, LayerId), FrameId> coveringFrameIdBySource;

  /// Planned ids for the copies the two cuts' other 겸용 siblings take of
  /// the rows only the other side holds: (sibling, source layer) → copy id.
  final Map<(CutId, LayerId), LayerId> siblingUnionLayerIdMap;

  /// The planned fresh panel of each sibling copy born covering its cut,
  /// keyed like [siblingUnionLayerIdMap].
  final Map<(CutId, LayerId), FrameId> siblingCoveringFrameIds;

  /// The siblings this conversion copies into, in plan order.
  List<CutId> get _siblings => [
    ...{for (final (sibling, _) in siblingUnionLayerIdMap.keys) sibling},
  ];

  LayerLinkRegistry? _registryBefore;
  List<CelRekey> _rekeys = const [];
  bool _hasExecuted = false;

  /// The pictures the copies' panels are born with (I-120-Q24), named as
  /// the copies are made and copied once the table links them
  /// ([_pictures]).
  final List<LinkPartCopy> _pictured = [];
  late final LinkPartCopies _pictures = LinkPartCopies(brushFrameStore);

  @override
  String get description => 'Convert cut $targetCutId to link $originCutId';

  @override
  void execute() {
    final project = repository.requireProject();
    final plan = planConvertToLinkedCut(
      project: project,
      originCut: requireCut(project, originCutId),
      targetCut: requireCut(project, targetCutId),
    );

    // Capture the exact pre-conversion state once (redo re-runs from the
    // restored state, so re-capturing would be wrong) — the rows of each
    // cut as [rows] first touches it.
    _registryBefore ??= project.linkRegistry;
    final rows = RowsBeingLinked(project, _snapshots);
    var groups = [...project.linkRegistry.groups];
    _pictured.clear();

    // 1. Matched pairs: merge banks (origin wins) and link.
    for (final pair in plan.layerPairs) {
      groups = _linkPair(pair, rows, groups);
    }
    groups = _unionOneSided(groups, rows, plan);
    rows.readTheRowsTheOriginsDo(
      project.linkRegistry.copyWith(groups: groups),
    );

    // Move the joining cels to canonical keys BEFORE the resolver links
    // them (raw rekey).
    brushFrameStore.rekeyFrames(_rekeys = rows.rekeys);

    repository.updateProject(
      (current) => _withTheOriginsFields(
        _withCutsLayers(
          current,
          rows.layersByCut,
        ).copyWith(linkRegistry: current.linkRegistry.copyWith(groups: groups)),
      ),
    );
    _pictures.keep(_pictured);
    _hasExecuted = true;
  }

  /// Step 2 of [execute]: a layer on ONE side only gets a linked copy on the
  /// other (empty timeline — the bank is shared, the rhythm is fresh) — and
  /// [groups] with the links that makes.
  ///
  /// ↩️F-99 (유저 2026-09-12): 「콘티레이어 생성시 기본적으로 프레임
  /// 생성되는데 그 법 그대로 재사용/통일」 — a row BORN WITH A FRAME, the
  /// conte row and (F-98) the image row, is born covering the cut it lands
  /// in with a fresh panel instead, and the panel joins the bank of the row
  /// it came from (`_unionCopyOf`).
  List<LayerLinkGroup> _unionOneSided(
    List<LayerLinkGroup> groups,
    RowsBeingLinked rows,
    ConvertToLinkedCutPlan plan,
  ) {
    final originSide = rows.sideOf(originCutId);
    final targetSide = rows.sideOf(targetCutId);
    groups = _unionInto(
      groups,
      rows,
      from: originSide,
      into: targetSide,
      onlyIds: plan.originOnlyLayerIds,
    );
    groups = _unionInto(
      groups,
      rows,
      from: targetSide,
      into: originSide,
      onlyIds: plan.targetOnlyLayerIds,
    );
    // Each sibling takes the rows planned for it: the origin's what the
    // origin takes in, the target's what the target does (F-398 ④⑤).
    for (final sibling in _siblings) {
      final side = rows.sideOf(sibling);
      for (final (from, onlyIds) in [
        (targetSide, plan.targetOnlyLayerIds),
        (originSide, plan.originOnlyLayerIds),
      ]) {
        groups = _unionInto(
          groups,
          rows,
          from: from,
          into: side,
          onlyIds: [
            for (final id in onlyIds)
              if (siblingUnionLayerIdMap.containsKey((sibling, id))) id,
          ],
        );
      }
    }
    return groups;
  }

  /// [pair] linked — step 1 of [execute] — and [groups] with the link
  /// ([RowsBeingLinked.linkPair]), by 원본 승리 ([resolveLayerMerge]).
  List<LayerLinkGroup> _linkPair(
    ({LayerId originLayerId, LayerId targetLayerId}) pair,
    RowsBeingLinked rows,
    List<LayerLinkGroup> groups,
  ) {
    final origin = rows.of(originCutId).byId(pair.originLayerId)!;
    final target = rows.of(targetCutId).byId(pair.targetLayerId)!;
    return rows.linkPair(
      groups,
      origin: (from: originCutId, origin: origin),
      target: (into: targetCutId, target: target),
      resolution: resolveLayerMerge(origin: origin, target: target),
      plannedGroupId: newGroupIdBySource[origin.id],
    );
  }

  @override
  void undo() {
    final registryBefore = _registryBefore;
    if (!_hasExecuted || registryBefore == null) {
      throw StateError('Command has not been executed.');
    }
    // The panels' pictures emptied while the table still links them.
    _pictures.takeBack();
    // Invert the cel moves first (keys self-resolve with the link gone).
    brushFrameStore.rekeyFrames([
      for (final (from, to) in _rekeys) (to, from),
    ]);
    // Restore the cuts' original layer lists, their fields and the registry.
    repository.updateProject(
      (current) => _withCutsFields(
        _withCutsLayers(current, _snapshots),
        _fieldsBefore,
      ).copyWith(linkRegistry: registryBefore),
    );
  }

  /// [linked] — the conversion's rows and links written — with every cut
  /// of the family it made carrying the origin's shared fields, each cut's
  /// own kept in [_fieldsBefore] the first time.
  Project _withTheOriginsFields(Project linked) {
    final origin = requireCut(linked, originCutId);
    final family = linkedCutSiblings(linked, cutId: originCutId);
    for (final cutId in family) {
      _fieldsBefore.putIfAbsent(cutId, () => requireCut(linked, cutId));
    }
    return _withCutsFields(linked, {
      for (final cutId in family) cutId: origin,
    });
  }

  /// [current] with each cut of [from] carrying the shared fields of the
  /// cut it maps to — execute takes the origin's, undo each cut's own back.
  static Project _withCutsFields(Project current, Map<CutId, Cut> from) =>
      from.entries.fold(
        current,
        (next, entry) =>
            updateCutAnywhere(
              next,
              entry.key,
              (cut) => withLinkedCutFieldsOf(cut, entry.value),
            ) ??
            (throw StateError('Cut not found: ${entry.key}')),
      );

  // The shared fields of every cut the conversion gave the origin's,
  // captured on the first execute.
  final Map<CutId, Cut> _fieldsBefore = {};

  /// [current] with each cut of [layers] holding its list — execute and
  /// undo swap the same lists.
  static Project _withCutsLayers(
    Project current,
    Map<CutId, List<Layer>> layers,
  ) => layers.entries.fold(
    current,
    (next, entry) =>
        updateCutAnywhere(
          next,
          entry.key,
          (cut) => cut.copyWith(layers: entry.value),
        ) ??
        (throw StateError('Cut not found: ${entry.key}')),
  );

  // The exact pre-conversion layer lists of every cut the conversion
  // writes, captured on the first execute.
  final Map<CutId, List<Layer>> _snapshots = {};

  /// The rows only [from] holds ([onlyIds]), each given a linked copy in
  /// [into] — step 2 of [execute], once for each way round — and [groups]
  /// with the links that makes.
  ///
  /// The side a row comes FROM is canonical for it (it holds the pixels);
  /// the other side gets the copy.
  List<LayerLinkGroup> _unionInto(
    List<LayerLinkGroup> groups,
    RowsBeingLinked rows, {
    required LinkingSide from,
    required LinkingSide into,
    required List<LayerId> onlyIds,
  }) {
    final copies = <LayerId>{};
    for (final sourceId in _inLandingOrder(from.layers, onlyIds)) {
      final index = from.layers.indexWhere((layer) => layer.id == sourceId);
      final registry = _registryBefore!.copyWith(groups: groups);
      final planned = _plannedCopy(from, into, sourceId);
      final union = _unionCopyOf(
        rows,
        from.layers[index],
        copyId: planned.copyId,
        panel: planned.panel,
        sides: (from: from, into: into),
      );
      from.layers[index] = union.source;
      final (:row, index: seat) = _seated(
        union.copy,
        above: index,
        from: from,
        into: into,
        registry: registry,
      );
      into.layers.insert(seat, row);
      copies.add(row.id);
      groups = linkGroupsJoined(
        groups,
        origin: LayerLinkMember(
          trackId: from.trackId,
          cutId: from.cutId,
          layerId: sourceId,
        ),
        joiner: LayerLinkMember(
          trackId: into.trackId,
          cutId: into.cutId,
          layerId: row.id,
        ),
        plannedGroupId: newGroupIdBySource[sourceId],
      );
    }
    // The rows a copy names, at their counterparts in [into] —
    // known once every copy is made, as a copy's base is ([_seated]); one
    // that reaches no row there names none.
    final registry = _registryBefore!.copyWith(groups: groups);
    for (final (index, row) in into.layers.indexed) {
      if (copies.contains(row.id)) {
        into.layers[index] = row.namingRows(
          (named) => registry.counterpartIn(
            cutId: from.cutId,
            layerId: named,
            targetCutId: into.cutId,
          ),
        );
      }
    }
    return groups;
  }

  /// The planned id and panel of [into]'s copy of [from]'s row [sourceId]:
  /// the other cut's of the two, keyed by the cut it comes from — a
  /// sibling's, keyed by the sibling.
  ({LayerId copyId, FrameId? panel}) _plannedCopy(
    LinkingSide from,
    LinkingSide into,
    LayerId sourceId,
  ) {
    if (into.cutId == originCutId || into.cutId == targetCutId) {
      return (
        copyId: unionLayerIdMap[(from.cutId, sourceId)]!,
        panel: coveringFrameIdBySource[(from.cutId, sourceId)],
      );
    }
    return (
      copyId: siblingUnionLayerIdMap[(into.cutId, sourceId)]!,
      panel: siblingCoveringFrameIds[(into.cutId, sourceId)],
    );
  }

  /// [onlyIds] in the order their copies are made: the folders first, an
  /// outer one before those in it, so what stands in one finds it; then a
  /// row that rides a base after every row that rides none — its base among
  /// them — and outward from the base, the rows above it bottom-up and the
  /// rows below it top-down. Each then lands at its group's outer end
  /// ([_seated]), and the group keeps the order it stood in.
  List<LayerId> _inLandingOrder(List<Layer> layers, List<LayerId> onlyIds) {
    final rows = [for (final id in onlyIds) layers.byId(id)!];
    bool ridesBelow(Layer row) =>
        isAttachedLayer(row) &&
        row.attachedPlacement == AttachedPlacement.below;
    bool ridesAbove(Layer row) => isAttachedLayer(row) && !ridesBelow(row);
    return [
      // A folder stands above all it holds.
      for (final row in rows.reversed)
        if (row.kind.groupsLayers) row.id,
      for (final row in rows)
        if (!isAttachedLayer(row) && !row.kind.groupsLayers) row.id,
      for (final row in rows)
        if (ridesAbove(row)) row.id,
      for (final row in rows.reversed)
        if (ridesBelow(row)) row.id,
    ];
  }

  /// [copy] as it stands in [into], and its seat there: where the row it was
  /// copied from — the one at [above] of [from] — stands in its own cut, by
  /// the law a row added to a 겸용 cut finds its place in the twin
  /// ([mirroredInsertionIndex]), in the folder linked to that row's.
  ///
  /// ↩️On top of the stack, out of every folder. A folder one cut held
  /// alone arrived empty with its rows loose above it, and where a row
  /// stands is what an adjustment grades, so that kind was kept out of the
  /// conversion altogether (F-744, 유저 2026-12-22: 「글로벌아닌이상
  /// 링크되야하고」).
  ///
  /// One that rides a base rides the row its base is linked to, at the outer
  /// end of that row's group as a new attach row does ([newAttachedRowIndex]).
  /// 「An attach row without its base is not a row at all」 — the add's own
  /// rule (`planAddLayerCommandInput`). ↩️The union copied the row with its
  /// link as it stood, naming the base in the cut it CAME from, so in the cut
  /// it joined it rode nothing: a row the rail and the composite both skip
  /// (found 2026-10-04, measured, with F-278 on the bench). Its base is
  /// always there to ride by now: paired in step 1, linked before this
  /// conversion, or copied a moment ago ([_inLandingOrder]).
  ///
  /// The folder comes with the seat: the group shares its base's folder, and
  /// a row with none inside a folder's run breaks the run
  /// (`FoldersAndAttachments.addAttachedLayer`) — but for a row in a folder
  /// of the group's own, an attach organizer, which stands in that one's.
  ///
  /// ⚠️A row whose base is already gone in [from] finds no counterpart and
  /// stays the dangling row it was.
  ({Layer row, int index}) _seated(
    Layer copy, {
    required int above,
    required LinkingSide from,
    required LinkingSide into,
    required LayerLinkRegistry registry,
  }) {
    LayerId? there(LayerId? row) => row == null
        ? null
        : registry.counterpartIn(
            cutId: from.cutId,
            layerId: row,
            targetCutId: into.cutId,
          );
    final source = from.layers[above];
    final base = switch (source.attachedToLayerId) {
      final id? => from.layers.byId(id),
      null => null,
    };
    final seat = switch (there(base?.id)) {
      final id? => into.layers.byId(id),
      null => null,
    };
    if (seat != null && source.folderId == base!.folderId) {
      return (
        row: copy.copyWith(
          attachedToLayerId: seat.id,
          folderId: seat.folderId,
        ),
        index: newAttachedRowIndex(
          seat.id,
          into.layers,
          copy.attachedPlacement,
        ),
      );
    }
    final folderId = there(source.folderId);
    final index = mirroredInsertionIndex(
      registry,
      source: (cutId: from.cutId, layers: from.layers),
      sourceIndex: above,
      sibling: (cutId: into.cutId, layers: into.layers),
      folderId: folderId,
    );
    return (
      row: copy.copyWith(
        attachedToLayerId: seat?.id ?? copy.attachedToLayerId,
        folderId: folderId,
      ),
      // A row of no group stands beside one, never in it.
      index: seat != null || attachOrganizerBaseOf(source, from.layers) != null
          ? index
          : newRowPlacement(into.layers, index).index,
    );
  }

  /// [source]'s union copy with [copyId] — an EMPTY timeline, the bank
  /// shared — and [source] itself, copied from one of [sides] into the
  /// other. A row born with a frame is born over its new cut's frames with
  /// [panel] instead, and the panel joins [source]'s bank too (F-99) — with
  /// the picture of the cel of [source] it is born with, noted for
  /// [_pictures] ([linkedCopyCoveringCelFor]).
  ({Layer source, Layer copy}) _unionCopyOf(
    RowsBeingLinked rows,
    Layer source, {
    required LayerId copyId,
    required FrameId? panel,
    required ({LinkingSide from, LinkingSide into}) sides,
  }) {
    final copy = source.copyWith(
      id: copyId,
      timeline: const {},
      folderId: null,
    );
    if (panel == null) {
      return (source: source, copy: copy);
    }
    final cel = linkedCopyCoveringCelFor(
      source,
      frameId: panel,
      cutDuration: sides.into.duration,
    );
    if (cel.picturedFrom case final picture?) {
      _pictured.add((
        from: rows.celKeyOf(sides.from, source.id, picture),
        to: rows.celKeyOf(sides.into, copyId, panel),
        canvasSize: requireCut(
          repository.requireProject(),
          sides.into.cutId,
        ).canvasSize,
      ));
    }
    final bank = [...source.frames, cel.frame];
    return (
      source: source.copyWith(frames: bank),
      copy: copy.copyWith(frames: bank, timeline: cel.timeline),
    );
  }
}
